-- 20261227_crm_stage_approval_gate.sql
-- Hard gate: a customer can only move to «تم التحويل» (converted) with an
-- approved conversion request, unless the actor may decide approvals
-- (managers and super admins keep their power).
--
-- Additive only: a new function and a new trigger. No table or column changes.

create or replace function public.crm_guard_lead_stage()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_req uuid;
begin
  -- Only an actual stage change matters.
  if new.stage is not distinct from old.stage then
    return new;
  end if;

  -- The only money-bearing stage in the pipeline is «تم التحويل».
  if new.stage <> 'converted' then
    return new;
  end if;

  -- Service role, SQL console and migrations run without an auth context.
  if auth.uid() is null then
    return new;
  end if;

  -- Managers keep their power: whoever may decide approvals may also convert.
  if public.crm_has_permission('approvals.decide') then
    return new;
  end if;

  -- Otherwise the staff member needs an approved, unused request for this customer.
  select r.id into v_req
    from public.crm_approval_requests r
   where r.lead_id = new.id
     and r.request_type = 'lead_convert'
     and r.status = 'approved'
     and r.applied_at is null
   order by r.decided_at desc nulls last
   limit 1;

  if v_req is not null then
    update public.crm_approval_requests set applied_at = now() where id = v_req;
    return new;
  end if;

  raise exception 'تحويل العميل إلى «تم التحويل» محتاج موافقة مدير. ابعت طلب موافقة من صفحة العميل أو من «طلبات الموافقة».'
    using errcode = '42501';
end;
$function$;

drop trigger if exists trg_crm_leads_stage_gate on public.crm_leads;
create trigger trg_crm_leads_stage_gate
before update on public.crm_leads
for each row execute function public.crm_guard_lead_stage();

comment on function public.crm_guard_lead_stage() is
  'Blocks moving a lead to converted without an approved lead_convert request; managers (approvals.decide) are exempt.';
