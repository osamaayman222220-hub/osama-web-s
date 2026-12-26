-- 20261227_crm_approval_notifications.sql
-- Every approval request notifies the managers who can decide it.
-- Additive only: a new function and a new trigger on crm_approval_requests.

create or replace function public.crm_notify_approval_request()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_manager record;
begin
  for v_manager in
    select s.id
      from public.crm_staff s
     where s.is_active
       and exists (
         select 1 from public.crm_role_permissions rp
          where rp.role_key = s.role
            and rp.permission_key = 'approvals.decide'
       )
  loop
    insert into public.crm_notifications (recipient_staff_id, type, title, message, related_lead_id)
    values (
      v_manager.id,
      'approval_request',
      'طلب موافقة جديد',
      coalesce(new.requested_by_name, 'موظف') || ' — ' || new.title,
      new.lead_id
    );
  end loop;
  return new;
end;
$function$;

drop trigger if exists trg_crm_approval_notify on public.crm_approval_requests;
create trigger trg_crm_approval_notify
after insert on public.crm_approval_requests
for each row execute function public.crm_notify_approval_request();

comment on function public.crm_notify_approval_request() is
  'Inserts a crm_notifications row for every active staff member who may decide approvals.';

-- The notification type check predates this trigger: widen it to a superset so
-- 'approval_request' is allowed. Nothing that was valid before stops being valid.
alter table public.crm_notifications drop constraint if exists crm_notifications_type_check;
alter table public.crm_notifications add constraint crm_notifications_type_check
  check (type = any (array['lead_assigned', 'stage_changed', 'task_assigned',
                           'task_overdue', 'follow_up_due', 'system_alert',
                           'approval_request']));
