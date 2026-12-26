-- ============================================================================
-- CARAK CRM — make the system owner's grants explicit (2026-12-26)
-- crm_has_permission() already returns true for super_admin on every key, so
-- nothing was broken; these rows make the role matrix and any DB-driven UI
-- show the truth instead of relying on that shortcut. Additive, idempotent.
-- ============================================================================

insert into public.crm_role_permissions (role_key, permission_key) values
  ('super_admin', 'targets.view'), ('super_admin', 'targets.manage'),
  ('super_admin', 'approvals.view'), ('super_admin', 'approvals.request'), ('super_admin', 'approvals.decide'),
  ('super_admin', 'customers.view_360'), ('super_admin', 'roles.view'),
  ('super_admin', 'deals.close'), ('super_admin', 'discounts.grant'), ('super_admin', 'money.refund')
on conflict (role_key, permission_key) do nothing;
