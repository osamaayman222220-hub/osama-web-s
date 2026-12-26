-- ============================================================================
-- CARAK CRM — two more roles + the key-accounts segment owner (2026-12-26)
-- Additive: two catalog rows, their permission defaults, and one settings row.
-- Existing rows are not touched. Idempotent.
-- ============================================================================

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'crm_staff_role_check' and conrelid = 'public.crm_staff'::regclass
      and pg_get_constraintdef(oid) ilike '%key_account_manager%'
  ) then
    alter table public.crm_staff drop constraint if exists crm_staff_role_check;
    alter table public.crm_staff add constraint crm_staff_role_check
      check (role = any (array['super_admin','admin','cs_manager','sales_manager',
                               'sales_employee','followup_agent','customer_support',
                               'key_account_manager','pr_manager']::text[]));
  end if;

  if not exists (
    select 1 from pg_constraint
    where conname = 'crm_roles_role_key_check' and conrelid = 'public.crm_roles'::regclass
      and pg_get_constraintdef(oid) ilike '%key_account_manager%'
  ) then
    alter table public.crm_roles drop constraint if exists crm_roles_role_key_check;
    alter table public.crm_roles add constraint crm_roles_role_key_check
      check (role_key = any (array['super_admin','admin','cs_manager','sales_manager',
                                   'sales_employee','followup_agent','customer_support',
                                   'key_account_manager','pr_manager']::text[]));
  end if;
end $$;

begin;

insert into public.crm_roles (role_key, display_name_ar, display_name_en, hierarchy_level, description) values
  ('key_account_manager', 'مسؤول كبار العملاء', 'Key Account Manager', 50,
   'مسؤول عن شريحة كبار العملاء: يتابعهم ويغيّر المسؤول عنهم ويرفع الطلبات للمدير'),
  ('pr_manager', 'مدير علاقات عامة', 'PR Manager', 45,
   'اطلاع على العملاء والأنشطة والتقارير والإشعارات بدون تعديل أو حذف أو صلاحيات مالية')
on conflict (role_key) do nothing;

insert into public.crm_role_permissions (role_key, permission_key) values
  ('key_account_manager', 'leads.view_all'),
  ('key_account_manager', 'leads.edit'),
  ('key_account_manager', 'leads.assign'),
  ('key_account_manager', 'activities.view'),
  ('key_account_manager', 'activities.create'),
  ('key_account_manager', 'pipeline.move_stage'),
  ('key_account_manager', 'tasks.view_all'),
  ('key_account_manager', 'tasks.manage'),
  ('key_account_manager', 'requests.view'),
  ('key_account_manager', 'reports.view'),
  ('key_account_manager', 'customers.view_360'),
  ('key_account_manager', 'targets.view'),
  ('key_account_manager', 'approvals.request'),

  ('pr_manager', 'leads.view_all'),
  ('pr_manager', 'activities.view'),
  ('pr_manager', 'tasks.view_all'),
  ('pr_manager', 'reports.view'),
  ('pr_manager', 'customers.view_360')
on conflict (role_key, permission_key) do nothing;

-- Which staff member owns the key-accounts segment. Read by the CRM UI;
-- written only by someone with settings.manage (RLS on crm_settings).
insert into public.crm_settings (setting_key, setting_value, description) values
  ('key_accounts_owner', '{}'::jsonb, 'الموظف المسؤول عن شريحة كبار العملاء')
on conflict (setting_key) do nothing;

commit;
