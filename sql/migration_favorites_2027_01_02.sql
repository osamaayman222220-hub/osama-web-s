-- Rebuilt from the live catalog on 2027-01-02: the sandbox rebuild ate the
-- original commit and its text. This is the definition that is actually running,
-- read back with pg_get_functiondef / pg_get_triggerdef, not retyped.

create table if not exists public.favorites (
  patient_id       uuid not null references public.profiles(id) on delete cascade,
  provider_user_id uuid not null references public.profiles(id) on delete cascade,
  created_at       timestamptz not null default now(),
  primary key (patient_id, provider_user_id),
  constraint favorites_not_self check (patient_id <> provider_user_id)
);

create index if not exists favorites_patient_idx on public.favorites (patient_id, created_at desc);

alter table public.favorites enable row level security;

CREATE OR REPLACE FUNCTION public.favorites_provider_only()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_role text;
begin
  select role into v_role from public.profiles where id = new.provider_user_id;
  if v_role is null then
    raise exception 'الكادر غير موجود.' using errcode = 'P0001';
  end if;
  if v_role not in ('nurse', 'physiotherapist') then
    raise exception 'المفضلة للكادر بس.' using errcode = 'P0001';
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_favorites_provider_only on public.favorites;
create trigger trg_favorites_provider_only
  before insert or update of provider_user_id on public.favorites
  for each row execute function public.favorites_provider_only();

drop policy if exists favorites_read_own   on public.favorites;
drop policy if exists favorites_insert_own on public.favorites;
drop policy if exists favorites_delete_own on public.favorites;

create policy favorites_delete_own on public.favorites for delete to authenticated using ((patient_id = auth.uid()) OR is_admin());
create policy favorites_insert_own on public.favorites for insert to authenticated with check (patient_id = auth.uid());
create policy favorites_read_own on public.favorites for select to authenticated using ((patient_id = auth.uid()) OR is_admin());
