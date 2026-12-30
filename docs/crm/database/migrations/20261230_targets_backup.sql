-- Order targets per staff month, and a server-side backup snapshot function that a
-- scheduler can call. Additive: one nullable column, two functions.

alter table public.crm_staff_targets
  add column if not exists target_orders integer;

create or replace function public.crm_backup_snapshot(p_action text default 'BACKUP')
returns uuid
language plpgsql security definer set search_path = public, extensions as $$
declare
  v_id uuid;
  v_counts jsonb := '{}'::jsonb;
  t text;
  n bigint;
begin
  if p_action not in ('BACKUP','RESTORE') then p_action := 'BACKUP'; end if;
  foreach t in array array['crm_leads','crm_partners','crm_orders','crm_quotes','crm_activities',
                           'crm_tasks','crm_staff','crm_stage_history','crm_audit_logs',
                           'crm_notifications','crm_approval_requests','crm_staff_targets']
  loop
    execute format('select count(*) from public.%I', t) into n;
    v_counts := v_counts || jsonb_build_object(t, n);
  end loop;

  insert into public.crm_backup_snapshots (schema_version, action, row_counts, checksum_sha256)
  values ('2026-12-30', p_action, v_counts,
          encode(extensions.digest(coalesce(v_counts::text,'') || now()::text, 'sha256'), 'hex'))
  returning id into v_id;
  return v_id;
end $$;

-- pg_cron is not installed in this project; enable it in the dashboard, then:
--   select cron.schedule('carak-backup', '0 2 * * *', $$select public.crm_backup_snapshot();$$);
revoke all on function public.crm_backup_snapshot(text) from public;
grant execute on function public.crm_backup_snapshot(text) to service_role;
