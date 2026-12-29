/**
 * CARAK CRM - Audit & Activity Monitoring Controller (audit-logs.html)
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { t } from './i18n.js?v=2';
import { escapeHtml, formatDateTime } from './app.js';

export async function mountAuditPage(ctx) {
  const { lang } = ctx;
  const actorSel = document.getElementById('aud-actor');
  const actionSel = document.getElementById('aud-action');
  const fromInp = document.getElementById('aud-from');
  const toInp = document.getElementById('aud-to');
  const listEl = document.getElementById('aud-list');

  if (!isSupabaseConfigured()) {
    listEl.innerHTML = `<div class="crm-empty">${escapeHtml(t('common.notConnectedTitle', lang))}</div>`;
    return;
  }

  try {
    const supabase = getSupabaseClient();
    const { data: staffData } = await supabase.from('crm_staff').select('id, full_name').order('full_name');
    (staffData || []).forEach((s) => actorSel.insertAdjacentHTML('beforeend', `<option value="${escapeHtml(s.id)}">${escapeHtml(s.full_name)}</option>`));
  } catch { /* ignore */ }

  async function load() {
    listEl.innerHTML = `<div class="crm-loading">${escapeHtml(t('common.loading', lang))}</div>`;
    try {
      const supabase = getSupabaseClient();
      let q = supabase
        .from('crm_audit_logs')
        .select('*, actor:crm_staff(id, full_name, role)')
        .order('created_at', { ascending: false })
        .limit(150);

      if (actorSel.value) q = q.eq('actor_staff_id', actorSel.value);
      if (actionSel.value) q = q.eq('action', actionSel.value);
      if (fromInp.value) q = q.gte('created_at', fromInp.value);
      if (toInp.value) q = q.lte('created_at', `${toInp.value}T23:59:59.999Z`);

      const { data, error } = await q;
      if (error) throw error;
      const rows = data || [];

      listEl.innerHTML = rows.length
        ? `<div class="crm-table-wrap"><table class="crm-table">
            <thead>
              <tr>
                <th>${lang === 'ar' ? 'الموظف' : 'Staff'}</th>
                <th>${lang === 'ar' ? 'العملية' : 'Action'}</th>
                <th>${lang === 'ar' ? 'الكيان' : 'Entity'}</th>
                <th>${lang === 'ar' ? 'التفاصيل' : 'Details'}</th>
                <th>${lang === 'ar' ? 'التاريخ والوقت' : 'Timestamp'}</th>
              </tr>
            </thead>
            <tbody>
              ${rows.map((r) => `
                <tr>
                  <td><strong>${escapeHtml(r.actor?.full_name || 'System')}</strong></td>
                  <td><span class="crm-pill">${escapeHtml(r.action)}</span></td>
                  <td><code>${escapeHtml(r.entity_type)}</code></td>
                  <td><code>${escapeHtml(JSON.stringify(r.metadata || {}).slice(0, 120))}</code></td>
                  <td>${escapeHtml(formatDateTime(r.created_at, lang))}</td>
                </tr>
              `).join('')}
            </tbody>
          </table></div>`
        : `<div class="crm-empty">${escapeHtml(t('common.noData', lang))}</div>`;
    } catch (err) {
      listEl.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
    }
  }

  document.getElementById('aud-filter-form').addEventListener('submit', (e) => {
    e.preventDefault();
    load();
  });

  await load();
}
