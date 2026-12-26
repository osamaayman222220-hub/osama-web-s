-- ============================================================================
-- CARAK CRM — employee code (2026-12-26)
-- Additive: one new column on crm_staff, its unique index, a backfill of that
-- new column only, and a trigger that assigns the next code to new staff.
-- Existing columns and rows are otherwise untouched. Idempotent.
-- ============================================================================

alter table public.crm_staff
  add column if not exists staff_code text;

comment on column public.crm_staff.staff_code is
  'كود الموظف: EMP-001 … يُسند تلقائيًا مرة واحدة ولا يتغير';

-- Backfill in creation order, only for rows that have no code yet.
with numbered as (
  select id,
         'EMP-' || lpad((row_number() over (order by created_at, id))::text, 3, '0') as code
  from public.crm_staff
  where staff_code is null
)
update public.crm_staff s
   set staff_code = n.code
  from numbered n
 where s.id = n.id;

create unique index if not exists crm_staff_code_uidx
  on public.crm_staff (staff_code)
  where staff_code is not null;

-- Next code for a new employee: highest numeric suffix + 1.
create or replace function public.crm_staff_next_code() returns text
language plpgsql security definer set search_path = public, pg_temp as $fn$
declare
  v_next integer;
begin
  select coalesce(max(nullif(regexp_replace(staff_code, '\D', '', 'g'), '')::integer), 0) + 1
    into v_next
  from public.crm_staff
  where staff_code ~ '^EMP-[0-9]+$';

  return 'EMP-' || lpad(v_next::text, 3, '0');
end $fn$;

create or replace function public.crm_staff_assign_code() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $fn$
begin
  if new.staff_code is null or btrim(new.staff_code) = '' then
    new.staff_code := public.crm_staff_next_code();
  end if;
  return new;
end $fn$;

drop trigger if exists crm_staff_assign_code_trg on public.crm_staff;
create trigger crm_staff_assign_code_trg
  before insert on public.crm_staff
  for each row execute function public.crm_staff_assign_code();

grant execute on function public.crm_staff_next_code() to authenticated;
