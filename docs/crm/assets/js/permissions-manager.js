/**
 * CARAK CRM - Granular Staff Permissions Manager (permissions.html)
 * Edits per-staff overrides in crm_staff_permissions (enforced by RLS + triggers).
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { STAFF_ROLES } from './config.js';
import { labelOf, t } from './i18n.js';
import { escapeHtml, showToast } from './app.js';

export async function mountPermissionsPage(ctx) {
  const { lang } = ctx;
  const staffSel = document.getElementById('perm-staff-select');
  const grid = document.getElementById('perm-grid');

  if (!isSupabaseConfigured()) {
    grid.innerHTML = `<div class="crm-empty">${escapeHtml(t('common.notConnectedTitle', lang))}</div>`;
    return;
  }

  try {
    const supabase = getSupabaseClient();
    const [staffRes, permsRes, rolePermsRes] = await Promise.all([
      supabase.from('crm_staff').select('*').order('full_name'),
      supabase.from('crm_permissions').select('*').order('module'),
      supabase.from('crm_role_permissions').select('*'),
    ]);

    if (staffRes.error) throw staffRes.error;
    const staffList = staffRes.data || [];
    const catalog = permsRes.data || [];
    const rolePerms = rolePermsRes.data || [];

    staffList.forEach((s) => {
      staffSel.insertAdjacentHTML(
        'beforeend',
        `<option value="${escapeHtml(s.id)}">${escapeHtml(s.full_name)} (${escapeHtml(labelOf(STAFF_ROLES, s.role, lang))})</option>`
      );
    });

    async function loadStaffOverrides(staffId) {
      if (!staffId) {
        grid.innerHTML = `<div class="crm-empty">${lang === 'ar' ? 'اختر موظفًا لعرض وتعديل صلاحياته' : 'Select a staff member to manage permissions'}</div>`;
        return;
      }
      const staff = staffList.find((s) => s.id === staffId);
      const { data: overrides, error } = await supabase
        .from('crm_staff_permissions')
        .select('*')
        .eq('staff_id', staffId);
      if (error) throw error;

      const overrideMap = new Map((overrides || []).map((o) => [o.permission_key, o.granted]));
      const roleSet = new Set(rolePerms.filter((rp) => rp.role_key === staff.role).map((rp) => rp.permission_key));

      grid.innerHTML = `
        <div class="crm-alert crm-alert-warning mb-12" style="margin:0 0 12px">
          ${lang === 'ar'
            ? `الموظف: <strong>${escapeHtml(staff.full_name)}</strong> — الدور: <strong>${escapeHtml(labelOf(STAFF_ROLES, staff.role, lang))}</strong>. التعديلات هنا تُطبق مباشرة في قاعدة البيانات (RLS).`
            : `Staff: <strong>${escapeHtml(staff.full_name)}</strong> — Role: <strong>${escapeHtml(staff.role)}</strong>. Changes are enforced in PostgreSQL RLS.`}
        </div>
        <div class="crm-table-wrap">
          <table class="crm-table">
            <thead>
              <tr>
                <th>${lang === 'ar' ? 'القسم' : 'Module'}</th>
                <th>${lang === 'ar' ? 'الصلاحية' : 'Permission'}</th>
                <th>${lang === 'ar' ? 'افتراضي الدور' : 'Role Default'}</th>
                <th>${lang === 'ar' ? 'الحالة الفعلية' : 'Effective'}</th>
              </tr>
            </thead>
            <tbody>
              ${catalog.map((p) => {
                const hasDefault = staff.role === 'super_admin' || roleSet.has(p.permission_key);
                const effective = overrideMap.has(p.permission_key) ? overrideMap.get(p.permission_key) : hasDefault;
                return `
                  <tr>
                    <td><code>${escapeHtml(p.module)}</code></td>
                    <td><strong>${escapeHtml(lang === 'ar' ? p.description_ar : p.description_en)}</strong><br/><small class="text-muted">${escapeHtml(p.permission_key)}</small></td>
                    <td>${hasDefault ? '✅' : '—'}</td>
                    <td>
                      <input type="checkbox" class="perm-chk" data-key="${escapeHtml(p.permission_key)}" ${effective ? 'checked' : ''} ${staff.role === 'super_admin' ? 'disabled' : ''} />
                    </td>
                  </tr>
                `;
              }).join('')}
            </tbody>
          </table>
        </div>
      `;

      grid.querySelectorAll('.perm-chk').forEach((chk) => {
        chk.addEventListener('change', async (e) => {
          try {
            const { error: upErr } = await supabase
              .from('crm_staff_permissions')
              .upsert(
                {
                  staff_id: staffId,
                  permission_key: chk.dataset.key,
                  granted: e.target.checked,
                },
                { onConflict: 'staff_id,permission_key' }
              );
            if (upErr) throw upErr;
            showToast(lang === 'ar' ? 'تم تحديث الصلاحية وتسجيلها في Audit Log' : 'Permission updated', 'success');
          } catch (err) {
            showToast(err.message, 'error');
            e.target.checked = !e.target.checked;
          }
        });
      });
    }

    staffSel.addEventListener('change', (e) => loadStaffOverrides(e.target.value));
    await loadStaffOverrides('');
  } catch (err) {
    grid.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
  }
}
