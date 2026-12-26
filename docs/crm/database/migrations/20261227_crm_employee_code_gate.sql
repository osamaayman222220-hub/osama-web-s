-- 20261227_crm_employee_code_gate.sql
-- Employee code gate: a staff member unlocks customer screens once per session by
-- typing their own employee code. Every unlock is recorded (who, when, which page)
-- and written to the audit trail.
--
-- Additive only: one new table, one new function, one view, RLS policies.

create table if not exists public.crm_code_unlocks (
  id           uuid primary key default gen_random_uuid(),
  staff_id     uuid not null references public.crm_staff(id) on delete cascade,
  auth_uid     uuid,
  page_key     text not null,
  unlocked_at  timestamptz not null default now()
);

create index if not exists crm_code_unlocks_day_idx
  on public.crm_code_unlocks (unlocked_at desc);

alter table public.crm_code_unlocks enable row level security;

-- A person sees their own unlocks; managers/super admins see everyone's.
drop policy if exists crm_code_unlocks_select on public.crm_code_unlocks;
create policy crm_code_unlocks_select on public.crm_code_unlocks
  for select using (
    staff_id = public.crm_current_staff_id()
    or public.crm_has_permission('staff.view')
    or public.crm_has_permission('staff.manage')
  );

drop policy if exists crm_code_unlocks_insert on public.crm_code_unlocks;
create policy crm_code_unlocks_insert on public.crm_code_unlocks
  for insert with check (staff_id = public.crm_current_staff_id());

/**
 * Verifies the signed-in staff member's employee code and records the unlock.
 * Returns {ok:true, unlocked_at} or {ok:false, reason}.
 */
create or replace function public.crm_unlock_with_code(p_code text, p_page text default 'customer')
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_staff uuid := public.crm_current_staff_id();
  v_row   public.crm_staff;
  v_id    uuid;
begin
  if v_staff is null then
    return jsonb_build_object('ok', false, 'reason', 'no_staff');
  end if;

  select * into v_row from public.crm_staff where id = v_staff;
  if not found or v_row.is_active is not true then
    return jsonb_build_object('ok', false, 'reason', 'inactive');
  end if;

  if v_row.staff_code is null or btrim(v_row.staff_code) = '' then
    return jsonb_build_object('ok', false, 'reason', 'no_code');
  end if;

  if upper(btrim(coalesce(p_code, ''))) <> upper(btrim(v_row.staff_code)) then
    insert into public.crm_audit_logs (actor_staff_id, actor_auth_uid, action, entity_type, entity_id, metadata)
    values (v_staff, auth.uid(), 'code_unlock_failed', 'crm_staff', v_staff,
            jsonb_build_object('page', p_page));
    return jsonb_build_object('ok', false, 'reason', 'wrong_code');
  end if;

  insert into public.crm_code_unlocks (staff_id, auth_uid, page_key)
  values (v_staff, auth.uid(), coalesce(nullif(btrim(p_page), ''), 'customer'))
  returning id into v_id;

  insert into public.crm_audit_logs (actor_staff_id, actor_auth_uid, action, entity_type, entity_id, metadata)
  values (v_staff, auth.uid(), 'code_unlock', 'crm_staff', v_staff,
          jsonb_build_object('page', p_page, 'unlock_id', v_id));

  return jsonb_build_object('ok', true, 'unlock_id', v_id, 'unlocked_at', now());
end;
$function$;

comment on function public.crm_unlock_with_code(text, text) is
  'Checks the employee code of the signed-in staff member and records the unlock with page and time.';

/** Today's unlocks, for the «مين دخل النهاردة» view. */
create or replace view public.crm_v_code_unlocks_today
with (security_invoker = true) as
select u.id,
       u.staff_id,
       s.full_name,
       s.staff_code,
       s.role,
       u.page_key,
       u.unlocked_at
  from public.crm_code_unlocks u
  join public.crm_staff s on s.id = u.staff_id
 where u.unlocked_at >= date_trunc('day', now());
