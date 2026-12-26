-- ============================================================================
-- CARAK CRM — Upgrade 2026-12-26
-- Adds: staff role catalog + role permissions, per-staff targets,
--       manager approval requests, customer 360 timeline.
--
-- RULES FOLLOWED
--   * Additive only: new tables, new columns, new functions, new views.
--     No column, table or row is dropped or rewritten.
--   * Idempotent: every object is created with an existence guard, so running
--     this file twice changes nothing the second time.
--   * The only DDL that touches an existing object is the CHECK constraint on
--     crm_staff.role (section A): it is widened to a superset that keeps every
--     existing value valid, and only when the current definition does not
--     already allow the new role keys.
--   * ids are stored as text and joined with ::text so the script works
--     whatever the id type of the existing tables is.
-- ============================================================================


-- ============================================================================
-- SECTION A — role keys (runs outside the main transaction)
-- Widens the crm_staff.role check constraint to allow the two new role keys.
-- Skips itself when there is no check constraint, or when it already allows
-- the new keys, or when role is an enum (enum values are added below instead).
-- ============================================================================
do $$
declare
  c record;
  is_enum boolean;
begin
  select (t.typtype = 'e') into is_enum
  from pg_attribute a
  join pg_class rel on rel.oid = a.attrelid
  join pg_namespace n on n.oid = rel.relnamespace
  join pg_type t on t.oid = a.atttypid
  where n.nspname = 'public' and rel.relname = 'crm_staff' and a.attname = 'role' and a.attnum > 0;

  if coalesce(is_enum, false) then
    if not exists (select 1 from pg_enum e join pg_type t on t.oid = e.enumtypid
                   join pg_attribute a on a.atttypid = t.oid
                   join pg_class rel on rel.oid = a.attrelid
                   where rel.relname = 'crm_staff' and a.attname = 'role' and e.enumlabel = 'cs_manager') then
      execute 'alter type public.crm_staff_role add value if not exists ''cs_manager''';
    end if;
    if not exists (select 1 from pg_enum e join pg_type t on t.oid = e.enumtypid
                   join pg_attribute a on a.atttypid = t.oid
                   join pg_class rel on rel.oid = a.attrelid
                   where rel.relname = 'crm_staff' and a.attname = 'role' and e.enumlabel = 'followup_agent') then
      execute 'alter type public.crm_staff_role add value if not exists ''followup_agent''';
    end if;
    return;
  end if;

  for c in
    select con.conname, pg_get_constraintdef(con.oid) as def
    from pg_constraint con
    join pg_class rel on rel.oid = con.conrelid
    join pg_namespace n on n.oid = rel.relnamespace
    where n.nspname = 'public' and rel.relname = 'crm_staff' and con.contype = 'c'
      and pg_get_constraintdef(con.oid) ilike '%role%'
  loop
    if c.def not ilike '%cs_manager%' then
      execute format('alter table public.crm_staff drop constraint %I', c.conname);
      execute 'alter table public.crm_staff add constraint crm_staff_role_check
                 check (role in (''super_admin'',''admin'',''cs_manager'',''sales_manager'',
                                 ''sales_employee'',''followup_agent'',''customer_support''))';
    end if;
  end loop;
end $$;


begin;

-- ============================================================================
-- SECTION B — permission helpers
-- ============================================================================
create or replace function public.crm_current_staff_id() returns text
language sql stable security definer set search_path = public as $fn$
  select s.id::text
  from public.crm_staff s
  where s.user_id = auth.uid() and coalesce(s.is_active, true)
  limit 1
$fn$;

create or replace function public.crm_current_staff_role() returns text
language sql stable security definer set search_path = public as $fn$
  select s.role::text
  from public.crm_staff s
  where s.user_id = auth.uid() and coalesce(s.is_active, true)
  limit 1
$fn$;

-- True when the signed-in staff member holds a permission, either through the
-- role default or through a per-staff grant in crm_staff_permissions.
create or replace function public.crm_has_perm(p_perm text) returns boolean
language sql stable security definer set search_path = public as $fn$
  select exists (
    select 1
    from public.crm_staff s
    where s.user_id = auth.uid() and coalesce(s.is_active, true)
      and (
        s.role::text = 'super_admin'
        or exists (
          select 1 from public.crm_staff_permissions sp
          where sp.staff_id::text = s.id::text and sp.permission_key = p_perm and sp.granted
        )
        or (
          not exists (
            select 1 from public.crm_staff_permissions sp
            where sp.staff_id::text = s.id::text and sp.permission_key = p_perm
          )
          and exists (
            select 1 from public.crm_role_permissions rp
            where rp.role_key = s.role::text and rp.permission_key = p_perm
          )
        )
      )
  )
$fn$;

-- Permission check for an explicit staff id (used by functions that act on
-- behalf of another member, e.g. deciding someone else's request).
create or replace function public.crm_staff_has_perm(p_staff_id text, p_perm text) returns boolean
language sql stable security definer set search_path = public as $fn$
  select exists (
    select 1
    from public.crm_staff s
    where s.id::text = p_staff_id and coalesce(s.is_active, true)
      and (
        s.role::text = 'super_admin'
        or exists (
          select 1 from public.crm_staff_permissions sp
          where sp.staff_id::text = s.id::text and sp.permission_key = p_perm and sp.granted
        )
        or (
          not exists (
            select 1 from public.crm_staff_permissions sp
            where sp.staff_id::text = s.id::text and sp.permission_key = p_perm
          )
          and exists (
            select 1 from public.crm_role_permissions rp
            where rp.role_key = s.role::text and rp.permission_key = p_perm
          )
        )
      )
  )
$fn$;


-- ============================================================================
-- SECTION C — role catalog
-- ============================================================================
create table if not exists public.crm_roles (
  role_key      text primary key,
  name_ar       text not null,
  name_en       text not null,
  level         integer not null default 10,
  description_ar text,
  description_en text,
  is_system     boolean not null default false,
  created_at    timestamptz not null default now()
);

insert into public.crm_roles (role_key, name_ar, name_en, level, description_ar, description_en, is_system) values
  ('super_admin',     'مدير عام للنظام',  'System Owner',        100, 'صلاحية كاملة على النظام والموظفين والموافقات', 'Full control over the system, staff and approvals', true),
  ('admin',           'مدير إداري',        'Administrator',        80, 'إدارة العملاء والموظفين والتقارير',           'Manages leads, staff and reports', true),
  ('cs_manager',      'مدير خدمة العملاء', 'Customer Service Mgr', 70, 'إدارة فريق خدمة العملاء ومتابعة الردود',      'Runs the customer service team and follow-ups', false),
  ('sales_manager',   'مشرف مبيعات',       'Sales Supervisor',     60, 'متابعة فريق المبيعات واعتماد الصفقات',        'Supervises the sales team and approves deals', true),
  ('sales_employee',  'مندوب مبيعات',      'Sales Agent',          40, 'إدارة عملائه المسندة إليه وتسجيل الأنشطة',     'Works the leads assigned to them', true),
  ('followup_agent',  'مسؤول متابعة',      'Follow-up Agent',      30, 'متابعة العملاء القدامى والمواعيد',             'Follows up old leads and appointments', false),
  ('customer_support', 'دعم العملاء',      'Customer Support',     30, 'الرد على طلبات العملاء واستقبال المكالمات',    'Answers customer requests and calls', true)
on conflict (role_key) do nothing;


-- ============================================================================
-- SECTION D — permission catalog additions
-- ============================================================================
insert into public.crm_permissions (permission_key, module, description_ar, description_en) values
  ('roles.view',        'roles',     'عرض الأدوار والصلاحيات',              'View roles and permissions'),
  ('roles.manage',      'roles',     'تعديل صلاحيات الأدوار',               'Edit role permissions'),
  ('targets.view',      'targets',   'عرض الأهداف والأداء',                 'View targets and performance'),
  ('targets.manage',    'targets',   'تحديد أهداف الموظفين',                'Set staff targets'),
  ('approvals.view',    'approvals', 'عرض طلبات الموافقة',                  'View approval requests'),
  ('approvals.request', 'approvals', 'إرسال طلب موافقة',                    'Submit an approval request'),
  ('approvals.decide',  'approvals', 'اعتماد أو رفض طلبات الموظفين',        'Approve or refuse staff requests'),
  ('customers.view_360','customers', 'فتح صفحة العميل الكاملة',             'Open the full customer page'),
  ('deals.close',       'leads',     'إغلاق صفقة وتحويل العميل',            'Close a deal and convert a lead'),
  ('discounts.grant',   'leads',     'منح خصم على طلب',                     'Grant a discount on a request'),
  ('money.refund',      'requests',  'رد مبالغ أو إلغاء طلبات مدفوعة',      'Refund money or cancel paid requests')
on conflict (permission_key) do nothing;

-- Role defaults for the new permissions. Existing rows are never touched.
insert into public.crm_role_permissions (role_key, permission_key) values
  ('super_admin', 'roles.view'), ('super_admin', 'roles.manage'),
  ('super_admin', 'targets.view'), ('super_admin', 'targets.manage'),
  ('super_admin', 'approvals.view'), ('super_admin', 'approvals.request'), ('super_admin', 'approvals.decide'),
  ('super_admin', 'customers.view_360'), ('super_admin', 'deals.close'),
  ('super_admin', 'discounts.grant'), ('super_admin', 'money.refund'),

  ('admin', 'roles.view'), ('admin', 'roles.manage'),
  ('admin', 'targets.view'), ('admin', 'targets.manage'),
  ('admin', 'approvals.view'), ('admin', 'approvals.request'), ('admin', 'approvals.decide'),
  ('admin', 'customers.view_360'), ('admin', 'deals.close'), ('admin', 'discounts.grant'),

  ('cs_manager', 'roles.view'),
  ('cs_manager', 'targets.view'), ('cs_manager', 'targets.manage'),
  ('cs_manager', 'approvals.view'), ('cs_manager', 'approvals.request'), ('cs_manager', 'approvals.decide'),
  ('cs_manager', 'customers.view_360'),

  ('sales_manager', 'roles.view'),
  ('sales_manager', 'targets.view'), ('sales_manager', 'targets.manage'),
  ('sales_manager', 'approvals.view'), ('sales_manager', 'approvals.request'), ('sales_manager', 'approvals.decide'),
  ('sales_manager', 'customers.view_360'), ('sales_manager', 'deals.close'), ('sales_manager', 'discounts.grant'),

  ('sales_employee', 'targets.view'),
  ('sales_employee', 'approvals.request'),
  ('sales_employee', 'customers.view_360'),

  ('followup_agent', 'targets.view'),
  ('followup_agent', 'approvals.request'),
  ('followup_agent', 'customers.view_360'),

  ('customer_support', 'targets.view'),
  ('customer_support', 'approvals.request'),
  ('customer_support', 'customers.view_360')
on conflict (role_key, permission_key) do nothing;


-- ============================================================================
-- SECTION E — targets
-- ============================================================================
create table if not exists public.crm_staff_targets (
  id                 uuid primary key default gen_random_uuid(),
  staff_id           text not null,
  period_start       date not null,
  period_end         date not null,
  target_contacts    integer not null default 0,
  target_new_leads   integer not null default 0,
  target_conversions integer not null default 0,
  target_revenue_egp numeric(14,2) not null default 0,
  note               text,
  created_by         text,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  constraint crm_staff_targets_period_ck check (period_end >= period_start)
);

create unique index if not exists crm_staff_targets_staff_period_uidx
  on public.crm_staff_targets (staff_id, period_start, period_end);

create index if not exists crm_staff_targets_period_idx
  on public.crm_staff_targets (period_start, period_end);

create or replace function public.crm_staff_targets_touch() returns trigger
language plpgsql as $fn$
begin
  new.updated_at := now();
  return new;
end $fn$;

drop trigger if exists crm_staff_targets_touch_trg on public.crm_staff_targets;
create trigger crm_staff_targets_touch_trg
  before update on public.crm_staff_targets
  for each row execute function public.crm_staff_targets_touch();

-- Actuals for one staff member in one window.
create or replace function public.crm_target_actuals(
  p_staff_id text,
  p_start date,
  p_end date
) returns table (
  contacts integer,
  new_leads integer,
  conversions integer,
  revenue_egp numeric
)
language sql stable security definer set search_path = public as $fn$
  with win as (
    select p_start::timestamptz as t_from,
           (p_end + 1)::timestamptz as t_to
  ),
  a as (
    select count(*)::int as c
    from public.crm_activities act, win
    where act.staff_id::text = p_staff_id
      and act.activity_date >= win.t_from and act.activity_date < win.t_to
  ),
  l as (
    select count(*)::int as c
    from public.crm_leads ld, win
    where ld.assigned_to::text = p_staff_id
      and coalesce(ld.deleted_at, ld.created_at) is not null
      and ld.created_at >= win.t_from and ld.created_at < win.t_to
  ),
  sh as (
    select h.lead_id, max(h.changed_at) as changed_at
    from public.crm_stage_history h, win
    where h.to_stage = 'converted'
      and coalesce(h.changed_by::text, '') = p_staff_id
      and h.changed_at >= win.t_from and h.changed_at < win.t_to
    group by h.lead_id
  ),
  conv as (
    select count(*)::int as c, coalesce(sum(ld.estimated_value_egp), 0)::numeric as amount
    from sh
    join public.crm_leads ld on ld.id::text = sh.lead_id::text
    where ld.deleted_at is null
  )
  select a.c, l.c, conv.c, conv.amount from a, l, conv
$fn$;


-- ============================================================================
-- SECTION F — approval requests
-- ============================================================================
create table if not exists public.crm_approval_requests (
  id            uuid primary key default gen_random_uuid(),
  request_type  text not null,
  lead_id       text,
  entity_type   text,
  entity_id     text,
  title         text not null,
  details       text,
  payload       jsonb not null default '{}'::jsonb,
  amount_egp    numeric(14,2),
  requested_by  text,
  requested_by_name text,
  status        text not null default 'pending',
  decided_by    text,
  decided_by_name text,
  decided_at    timestamptz,
  decision_note text,
  applied_at    timestamptz,
  created_at    timestamptz not null default now(),
  constraint crm_approval_requests_status_ck
    check (status in ('pending', 'approved', 'refused', 'cancelled'))
);

create index if not exists crm_approval_requests_status_idx
  on public.crm_approval_requests (status, created_at desc);
create index if not exists crm_approval_requests_lead_idx
  on public.crm_approval_requests (lead_id);

-- Staff member asks the manager for something.
create or replace function public.crm_request_approval(
  p_request_type text,
  p_lead_id text,
  p_title text,
  p_details text,
  p_payload jsonb,
  p_amount_egp numeric
) returns uuid
language plpgsql security definer set search_path = public as $fn$
declare
  v_staff text := public.crm_current_staff_id();
  v_name text;
  v_id uuid;
begin
  if v_staff is null then
    raise exception 'لا يوجد موظف مرتبط بهذا الحساب.' using errcode = '42501';
  end if;

  select s.full_name into v_name from public.crm_staff s where s.id::text = v_staff;

  insert into public.crm_approval_requests (
    request_type, lead_id, entity_type, entity_id, title, details,
    payload, amount_egp, requested_by, requested_by_name
  ) values (
    p_request_type, p_lead_id, 'crm_leads', p_lead_id, p_title, p_details,
    coalesce(p_payload, '{}'::jsonb), p_amount_egp, v_staff, v_name
  ) returning id into v_id;

  insert into public.crm_audit_logs (actor_staff_id, action, entity_type, entity_id, metadata)
  values (v_staff::uuid, 'approval_requested', 'crm_approval_requests', v_id::text,
          jsonb_build_object('request_type', p_request_type, 'lead_id', p_lead_id,
                             'title', p_title, 'amount_egp', p_amount_egp));

  return v_id;
exception
  when invalid_text_representation then
    insert into public.crm_audit_logs (actor_staff_id, action, entity_type, entity_id, metadata)
    values (null, 'approval_requested', 'crm_approval_requests', v_id::text,
            jsonb_build_object('request_type', p_request_type, 'lead_id', p_lead_id));
    return v_id;
end $fn$;

-- Manager decides. Applies the effect for the request types the CRM owns.
create or replace function public.crm_decide_approval(
  p_id uuid,
  p_decision text,
  p_note text default null
) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare
  v_staff text := public.crm_current_staff_id();
  v_name text;
  v_req public.crm_approval_requests;
  v_new_status text;
begin
  if p_decision not in ('approved', 'refused') then
    raise exception 'قرار غير معروف: %', p_decision using errcode = '22023';
  end if;

  if not public.crm_has_perm('approvals.decide') then
    raise exception 'لا تملك صلاحية اعتماد الطلبات.' using errcode = '42501';
  end if;

  select * into v_req from public.crm_approval_requests where id = p_id for update;
  if not found then
    raise exception 'الطلب غير موجود.' using errcode = 'P0002';
  end if;
  if v_req.status <> 'pending' then
    raise exception 'تم البت في هذا الطلب بالفعل (%).', v_req.status using errcode = '22023';
  end if;

  v_new_status := p_decision;
  select s.full_name into v_name from public.crm_staff s where s.id::text = v_staff;

  update public.crm_approval_requests
     set status = v_new_status,
         decided_by = v_staff,
         decided_by_name = v_name,
         decided_at = now(),
         decision_note = p_note
   where id = p_id;

  if v_new_status = 'approved' then
    begin
      if v_req.request_type = 'lead_convert' and v_req.lead_id is not null then
        update public.crm_leads
           set stage = 'converted',
               highest_stage = 'converted',
               updated_at = now()
         where id::text = v_req.lead_id;
      elsif v_req.request_type = 'lead_delete' and v_req.lead_id is not null then
        update public.crm_leads
           set deleted_at = now(),
               deleted_reason = coalesce(v_req.details, 'طلب حذف معتمد')
         where id::text = v_req.lead_id and deleted_at is null;
      elsif v_req.request_type = 'request_discount' and v_req.entity_id is not null then
        update public.crm_lead_requests
           set estimated_amount_egp = coalesce((v_req.payload->>'new_amount_egp')::numeric, estimated_amount_egp),
               status = coalesce(v_req.payload->>'new_status', status)
         where id::text = v_req.entity_id;
      elsif v_req.request_type = 'request_refund' and v_req.entity_id is not null then
        update public.crm_lead_requests
           set status = 'cancelled'
         where id::text = v_req.entity_id;
      end if;

      update public.crm_approval_requests set applied_at = now() where id = p_id;
    exception
      when others then
        -- The decision is recorded even when the effect could not be applied;
        -- the manager sees the reason instead of a silent half-write.
        update public.crm_approval_requests
           set decision_note = coalesce(decision_note, '') || ' | تعذر التنفيذ: ' || sqlerrm
         where id = p_id;
    end;
  end if;

  insert into public.crm_audit_logs (actor_staff_id, action, entity_type, entity_id, metadata)
  values (
    case when v_staff ~ '^[0-9a-fA-F-]{36}$' then v_staff::uuid else null end,
    case when v_new_status = 'approved' then 'approval_approved' else 'approval_refused' end,
    'crm_approval_requests', p_id::text,
    jsonb_build_object('request_type', v_req.request_type, 'lead_id', v_req.lead_id,
                       'requested_by', v_req.requested_by, 'note', p_note)
  );

  return jsonb_build_object('id', p_id, 'status', v_new_status);
end $fn$;

-- Staff cancels their own pending request.
create or replace function public.crm_cancel_approval(p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare
  v_staff text := public.crm_current_staff_id();
begin
  update public.crm_approval_requests
     set status = 'cancelled', decided_at = now()
   where id = p_id and status = 'pending' and requested_by = v_staff;
  if not found then
    raise exception 'لا يمكن إلغاء هذا الطلب.' using errcode = '42501';
  end if;
  return jsonb_build_object('id', p_id, 'status', 'cancelled');
end $fn$;


-- ============================================================================
-- SECTION G — customer 360 timeline
-- ============================================================================
create or replace function public.crm_customer_timeline(p_lead_id text)
returns table (
  event_at   timestamptz,
  kind       text,
  title      text,
  body       text,
  actor_name text,
  amount_egp numeric,
  meta       jsonb
)
language sql stable security definer set search_path = public as $fn$
  with lead_row as (
    select ld.* from public.crm_leads ld where ld.id::text = p_lead_id
  ),
  events as (
    -- first contact / creation
    select ld.created_at as event_at, 'created'::text as kind,
           'تسجيل العميل في النظام'::text as title,
           coalesce(ld.notes, '')::text as body,
           coalesce(ld.created_by_name, '')::text as actor_name,
           null::numeric as amount_egp,
           jsonb_build_object('stage', ld.stage, 'source', ld.source, 'type', ld.type) as meta
    from lead_row ld

    union all
    -- stage changes
    select h.changed_at, 'stage'::text,
           'تغيير المرحلة: ' || coalesce(h.from_stage, '—') || ' ← ' || coalesce(h.to_stage, '—'),
           coalesce(h.reason, '')::text,
           coalesce(s.full_name, 'النظام')::text,
           null::numeric,
           jsonb_build_object('from', h.from_stage, 'to', h.to_stage)
    from public.crm_stage_history h
    left join public.crm_staff s on s.id::text = h.changed_by::text
    where h.lead_id::text = p_lead_id

    union all
    -- activities: calls, messages, meetings, notes
    select a.activity_date, 'activity'::text,
           coalesce(a.activity_type, 'نشاط')::text,
           coalesce(a.outcome, '')::text,
           coalesce(s.full_name, '')::text,
           null::numeric,
           jsonb_build_object('next_follow_up_at', a.next_follow_up_at)
    from public.crm_activities a
    left join public.crm_staff s on s.id::text = a.staff_id::text
    where a.lead_id::text = p_lead_id

    union all
    -- customer requests (orders, quotes, payments)
    select r.created_at, 'request'::text,
           coalesce(r.title, 'طلب')::text,
           concat_ws(' • ', r.request_type, r.status, nullif(r.external_order_ref, ''))::text,
           coalesce(s.full_name, '')::text,
           r.estimated_amount_egp,
           jsonb_build_object('status', r.status, 'request_type', r.request_type)
    from public.crm_lead_requests r
    left join public.crm_staff s on s.id::text = r.assigned_to::text
    where r.lead_id::text = p_lead_id

    union all
    -- tasks
    select t.created_at, 'task'::text,
           coalesce(t.title, 'مهمة')::text,
           concat_ws(' • ', t.status, t.priority)::text,
           coalesce(s.full_name, '')::text,
           null::numeric,
           jsonb_build_object('due_date', t.due_date, 'status', t.status)
    from public.crm_tasks t
    left join public.crm_staff s on s.id::text = t.assigned_to::text
    where t.lead_id::text = p_lead_id

    union all
    -- approvals raised about this customer
    select ap.created_at, 'approval'::text,
           coalesce(ap.title, 'طلب موافقة')::text,
           concat_ws(' • ', ap.request_type, ap.status, ap.decision_note)::text,
           coalesce(ap.requested_by_name, '')::text,
           ap.amount_egp,
           jsonb_build_object('status', ap.status, 'decided_by', ap.decided_by_name)
    from public.crm_approval_requests ap
    where ap.lead_id = p_lead_id

    union all
    -- audit trail entries that name this customer
    select al.created_at, 'audit'::text,
           coalesce(al.action, 'تغيير')::text,
           coalesce(al.entity_type, '')::text,
           coalesce(s.full_name, '')::text,
           null::numeric,
           coalesce(al.metadata, '{}'::jsonb)
    from public.crm_audit_logs al
    left join public.crm_staff s on s.id::text = al.actor_staff_id::text
    where al.entity_id = p_lead_id and al.entity_type in ('crm_leads', 'crm_lead_requests')
  )
  select e.event_at, e.kind, e.title, e.body, e.actor_name, e.amount_egp, e.meta
  from events e
  where e.event_at is not null
  order by e.event_at asc
$fn$;


-- ============================================================================
-- SECTION H — targets dashboard view
-- ============================================================================
create or replace view public.crm_v_targets_progress as
select
  t.id                                   as target_id,
  t.staff_id,
  s.full_name                            as staff_name,
  s.role::text                           as staff_role,
  coalesce(s.is_active, true)            as staff_active,
  t.period_start,
  t.period_end,
  t.target_contacts,
  t.target_new_leads,
  t.target_conversions,
  t.target_revenue_egp,
  act.contacts                           as actual_contacts,
  act.new_leads                          as actual_new_leads,
  act.conversions                        as actual_conversions,
  act.revenue_egp                        as actual_revenue_egp,
  case
    when t.target_contacts + t.target_new_leads + t.target_conversions = 0 then 0
    else round(
      100.0 * (
        least(1, case when t.target_contacts > 0 then act.contacts::numeric / t.target_contacts else 1 end) +
        least(1, case when t.target_new_leads > 0 then act.new_leads::numeric / t.target_new_leads else 1 end) +
        least(1, case when t.target_conversions > 0 then act.conversions::numeric / t.target_conversions else 1 end)
      ) / nullif(
        (case when t.target_contacts > 0 then 1 else 0 end) +
        (case when t.target_new_leads > 0 then 1 else 0 end) +
        (case when t.target_conversions > 0 then 1 else 0 end), 0
      ), 0)
  end                                    as achievement_pct
from public.crm_staff_targets t
join public.crm_staff s on s.id::text = t.staff_id
cross join lateral public.crm_target_actuals(t.staff_id, t.period_start, t.period_end) act;


-- ============================================================================
-- SECTION I — row level security
-- ============================================================================
alter table public.crm_roles             enable row level security;
alter table public.crm_staff_targets     enable row level security;
alter table public.crm_approval_requests enable row level security;

do $$
begin
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='crm_roles' and policyname='crm_roles_read') then
    create policy crm_roles_read on public.crm_roles for select to authenticated using (true);
  end if;
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='crm_roles' and policyname='crm_roles_write') then
    create policy crm_roles_write on public.crm_roles for all to authenticated
      using (public.crm_has_perm('roles.manage')) with check (public.crm_has_perm('roles.manage'));
  end if;

  if not exists (select 1 from pg_policies where schemaname='public' and tablename='crm_staff_targets' and policyname='crm_targets_read') then
    create policy crm_targets_read on public.crm_staff_targets for select to authenticated
      using (public.crm_has_perm('targets.view') or public.crm_has_perm('targets.manage'));
  end if;
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='crm_staff_targets' and policyname='crm_targets_write') then
    create policy crm_targets_write on public.crm_staff_targets for all to authenticated
      using (public.crm_has_perm('targets.manage')) with check (public.crm_has_perm('targets.manage'));
  end if;

  if not exists (select 1 from pg_policies where schemaname='public' and tablename='crm_approval_requests' and policyname='crm_approvals_read') then
    create policy crm_approvals_read on public.crm_approval_requests for select to authenticated
      using (
        public.crm_has_perm('approvals.decide')
        or public.crm_has_perm('approvals.view')
        or requested_by = public.crm_current_staff_id()
      );
  end if;
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='crm_approval_requests' and policyname='crm_approvals_insert') then
    create policy crm_approvals_insert on public.crm_approval_requests for insert to authenticated
      with check (public.crm_has_perm('approvals.request'));
  end if;
  if not exists (select 1 from pg_policies where schemaname='public' and tablename='crm_approval_requests' and policyname='crm_approvals_update') then
    create policy crm_approvals_update on public.crm_approval_requests for update to authenticated
      using (public.crm_has_perm('approvals.decide')) with check (public.crm_has_perm('approvals.decide'));
  end if;
end $$;

grant select on public.crm_roles to authenticated;
grant select, insert, update, delete on public.crm_staff_targets to authenticated;
grant select, insert, update on public.crm_approval_requests to authenticated;
grant select on public.crm_v_targets_progress to authenticated;

grant execute on function public.crm_current_staff_id() to authenticated;
grant execute on function public.crm_current_staff_role() to authenticated;
grant execute on function public.crm_has_perm(text) to authenticated;
grant execute on function public.crm_staff_has_perm(text, text) to authenticated;
grant execute on function public.crm_target_actuals(text, date, date) to authenticated;
grant execute on function public.crm_request_approval(text, text, text, text, jsonb, numeric) to authenticated;
grant execute on function public.crm_decide_approval(uuid, text, text) to authenticated;
grant execute on function public.crm_cancel_approval(uuid) to authenticated;
grant execute on function public.crm_customer_timeline(text) to authenticated;

commit;
