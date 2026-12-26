-- 20261227_crm_backup_full_restore.sql
-- Restores a full CRM backup (the JSON the «النسخ الاحتياطي» page downloads).
-- Additive: inserts rows that are missing and never deletes or overwrites.
-- Runs as the caller; intended for a Super Admin in the SQL editor or from the app.

create or replace function public.crm_restore_backup_full(p_backup jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_tables text[] := array[
    'crm_roles', 'crm_permissions', 'crm_role_permissions', 'crm_staff',
    'crm_staff_permissions', 'crm_leads', 'crm_stage_history', 'crm_activities',
    'crm_tasks', 'crm_lead_requests', 'crm_approval_requests', 'crm_notifications',
    'crm_staff_targets', 'crm_settings', 'crm_backup_snapshots', 'crm_audit_logs'
  ];
  v_table text;
  v_rows  jsonb;
  v_count int;
  v_report jsonb := '{}'::jsonb;
begin
  if p_backup is null or p_backup->'data' is null then
    raise exception 'ملف النسخة الاحتياطية غير صالح: مفيش قسم data.' using errcode = '22023';
  end if;

  foreach v_table in array v_tables loop
    v_rows := p_backup->'data'->v_table;
    if v_rows is null or jsonb_typeof(v_rows) <> 'array' or jsonb_array_length(v_rows) = 0 then
      v_report := v_report || jsonb_build_object(v_table, 0);
      continue;
    end if;
    execute format(
      'insert into public.%I select * from json_populate_recordset(null::public.%I, $1::json) on conflict do nothing',
      v_table, v_table
    ) using v_rows;
    get diagnostics v_count = row_count;
    v_report := v_report || jsonb_build_object(v_table, v_count);
  end loop;

  return jsonb_build_object('restored', v_report, 'finished_at', now());
end;
$function$;

comment on function public.crm_restore_backup_full(jsonb) is
  'Inserts missing rows from a full CRM backup JSON. Never deletes or overwrites existing rows.';
