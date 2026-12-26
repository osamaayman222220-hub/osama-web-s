/**
 * CARAK CRM - Client-side UI Permission Hints
 * Note: Real authorization is ALWAYS enforced in PostgreSQL RLS & Triggers.
 */

const ROLE_DEFAULTS = {
  super_admin: ['*'],
  cs_manager: [
    'leads.view_team', 'leads.create', 'leads.edit', 'leads.assign',
    'pipeline.move_stage', 'activities.view', 'activities.create',
    'tasks.view_all', 'tasks.manage', 'requests.view', 'requests.manage',
    'staff.view', 'reports.view',
    'roles.view', 'targets.view', 'targets.manage',
    'approvals.view', 'approvals.request', 'approvals.decide', 'customers.view_360',
  ],
  key_account_manager: [
    'leads.view_all', 'leads.edit', 'leads.assign', 'pipeline.move_stage',
    'activities.view', 'activities.create', 'tasks.view_all', 'tasks.manage',
    'requests.view', 'reports.view', 'customers.view_360', 'targets.view', 'approvals.request',
  ],
  pr_manager: [
    'leads.view_all', 'activities.view', 'tasks.view_all', 'reports.view', 'customers.view_360',
  ],
  followup_agent: [
    'leads.view_assigned', 'leads.create', 'activities.view', 'activities.create',
    'tasks.manage', 'requests.view',
    'targets.view', 'approvals.request', 'customers.view_360',
  ],
  admin: [
    'leads.view_all', 'leads.create', 'leads.edit', 'leads.assign',
    'pipeline.move_stage', 'activities.view', 'activities.create',
    'tasks.view_all', 'tasks.manage', 'requests.view', 'requests.manage',
    'staff.view', 'staff.manage', 'reports.view', 'reports.export', 'audit.view',
    'roles.view', 'roles.manage', 'targets.view', 'targets.manage',
    'approvals.view', 'approvals.request', 'approvals.decide', 'customers.view_360',
    'deals.close', 'discounts.grant',
  ],
  sales_manager: [
    'leads.view_team', 'leads.create', 'leads.edit', 'leads.assign',
    'pipeline.move_stage', 'activities.view', 'activities.create',
    'tasks.manage', 'requests.view', 'requests.manage',
    'staff.view', 'reports.view', 'reports.export',
    'roles.view', 'targets.view', 'targets.manage',
    'approvals.view', 'approvals.request', 'approvals.decide', 'customers.view_360',
    'deals.close', 'discounts.grant',
  ],
  sales_employee: [
    'leads.view_assigned', 'leads.create', 'leads.edit',
    'pipeline.move_stage', 'activities.view', 'activities.create',
    'tasks.manage', 'requests.view', 'requests.manage', 'reports.view',
    'targets.view', 'approvals.request', 'customers.view_360',
  ],
  customer_support: [
    'leads.view_assigned', 'leads.create', 'activities.view',
    'activities.create', 'tasks.manage', 'requests.view', 'requests.manage',
    'targets.view', 'approvals.request', 'customers.view_360',
  ],
};

export function hasRolePermission(staffProfile, permissionKey) {
  if (!staffProfile || !staffProfile.is_active) return false;
  const list = ROLE_DEFAULTS[staffProfile.role] || [];
  return list.includes('*') || list.includes(permissionKey);
}
