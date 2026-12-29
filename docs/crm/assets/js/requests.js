/**
 * CARAK CRM - Lead Requests Controller (requests.html)
 * Manages repeated customer requests linked to existing crm_leads.
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { REQUEST_TYPES } from './config.js';
import { labelOf, t } from './i18n.js?v=2';
import { escapeHtml, formatCurrencyEGP, formatDateTime, showToast, withSubmitLock } from './app.js';

const REQUEST_STATUSES = [
  { key: 'open', ar: 'مفتوح', en: 'Open' },
  { key: 'in_progress', ar: 'قيد التنفيذ', en: 'In Progress' },
  { key: 'quoted', ar: 'تم التسعير', en: 'Quoted' },
  { key: 'converted_to_order', ar: 'تم التحويل لطلب CARAK', en: 'Converted to Order' },
  { key: 'closed', ar: 'مغلق', en: 'Closed' },
  { key: 'cancelled', ar: 'ملغى', en: 'Cancelled' },
];

export async function mountRequestsPage(ctx) {
  const { lang, currentStaff } = ctx;
  const leadSel = document.getElementById('req-lead');
  const typeSel = document.getElementById('req-type');
  const filterType = document.getElementById('req-filter-type');
  const filterStatus = document.getElementById('req-filter-status');
  const listEl = document.getElementById('req-list');

  REQUEST_TYPES.forEach((rt) => {
    const opt = `<option value="${rt.key}">${escapeHtml(lang === 'ar' ? rt.ar : rt.en)}</option>`;
    typeSel.insertAdjacentHTML('beforeend', opt);
    filterType.insertAdjacentHTML('beforeend', opt);
  });
  REQUEST_STATUSES.forEach((st) => {
    filterStatus.insertAdjacentHTML('beforeend', `<option value="${st.key}">${escapeHtml(lang === 'ar' ? st.ar : st.en)}</option>`);
  });

  if (!isSupabaseConfigured()) {
    listEl.innerHTML = `<div class="crm-empty">${escapeHtml(t('common.notConnectedTitle', lang))}</div>`;
    return;
  }

  const supabase = getSupabaseClient();

  try {
    const { data: leadsData } = await supabase
      .from('crm_leads')
      .select('id, name, phone')
      .is('deleted_at', null)
      .order('created_at', { ascending: false })
      .limit(200);
    (leadsData || []).forEach((l) => {
      leadSel.insertAdjacentHTML('beforeend', `<option value="${escapeHtml(l.id)}">${escapeHtml(l.name)} (${escapeHtml(l.phone)})</option>`);
    });
  } catch { /* ignore */ }

  let loadedLimit = 25;

  async function load() {
    listEl.innerHTML = `<div class="crm-loading">${escapeHtml(t('common.loading', lang))}</div>`;
    try {
      let q = supabase
        .from('crm_lead_requests')
        .select('*, lead:crm_leads(id, name, phone), assignee:crm_staff!crm_lead_requests_assigned_to_fkey(id, full_name)')
        .order('created_at', { ascending: false })
        .range(0, loadedLimit - 1);

      if (filterType.value) q = q.eq('request_type', filterType.value);
      if (filterStatus.value) q = q.eq('status', filterStatus.value);

      const { data, error } = await q;
      if (error) throw error;
      const rows = data || [];

      if (!rows.length) {
        listEl.innerHTML = `<div class="crm-empty">${escapeHtml(t('common.noData', lang))}</div>`;
        return;
      }

      listEl.innerHTML = `
        <div class="crm-table-wrap">
          <table class="crm-table">
            <thead>
              <tr>
                <th>${lang === 'ar' ? 'العميل' : 'Lead'}</th>
                <th>${lang === 'ar' ? 'الطلب' : 'Title'}</th>
                <th>${lang === 'ar' ? 'النوع' : 'Type'}</th>
                <th>${lang === 'ar' ? 'القيمة (EGP)' : 'Amount'}</th>
                <th>${lang === 'ar' ? 'مرجع CARAK' : 'CARAK Ref'}</th>
                <th>${lang === 'ar' ? 'الحالة' : 'Status'}</th>
                <th>${lang === 'ar' ? 'التاريخ' : 'Created'}</th>
              </tr>
            </thead>
            <tbody>
              ${rows.map((r) => `
                <tr>
                  <td><a href="./customer.html?id=${escapeHtml(r.lead_id)}"><strong>${escapeHtml(r.lead?.name || '—')}</strong></a><br/><small class="text-muted">${escapeHtml(r.lead?.phone || '')}</small></td>
                  <td>${escapeHtml(r.title)}</td>
                  <td>${escapeHtml(labelOf(REQUEST_TYPES, r.request_type, lang))}</td>
                  <td>${escapeHtml(formatCurrencyEGP(r.estimated_amount_egp, lang))}</td>
                  <td>${escapeHtml(r.external_order_ref || '—')}</td>
                  <td>
                    <select class="crm-select req-status-sel" data-id="${escapeHtml(r.id)}">
                      ${REQUEST_STATUSES.map((st) => `<option value="${st.key}" ${r.status === st.key ? 'selected' : ''}>${escapeHtml(lang === 'ar' ? st.ar : st.en)}</option>`).join('')}
                    </select>
                  </td>
                  <td>${escapeHtml(formatDateTime(r.created_at, lang))}</td>
                </tr>
              `).join('')}
            </tbody>
          </table>
        </div>
        ${rows.length >= loadedLimit ? `<div style="margin-top:10px;display:flex;gap:8px;align-items:center;flex-wrap:wrap">
          <span class="text-muted" style="font-size:12.5px">${lang === 'ar' ? `بيظهر ${rows.length} طلب` : `Showing ${rows.length}`}</span>
          <button type="button" class="btn btn-sm btn-outline" id="req-more">${lang === 'ar' ? 'عرض المزيد' : 'Show more'}</button>
        </div>` : ''}
      `;
      document.getElementById('req-more')?.addEventListener('click', async (e) => {
        e.target.disabled = true;
        loadedLimit += 25;
        await load();
      });

      listEl.querySelectorAll('.req-status-sel').forEach((sel) => {
        sel.addEventListener('change', async (e) => {
          try {
            const { error: updErr } = await supabase
              .from('crm_lead_requests')
              .update({ status: e.target.value })
              .eq('id', sel.dataset.id);
            if (updErr) throw updErr;
            showToast(lang === 'ar' ? 'تم تحديث حالة الطلب' : 'Request status updated', 'success');
          } catch (err) { showToast(err.message, 'error'); }
        });
      });
    } catch (err) {
      listEl.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
    }
  }

  document.getElementById('req-form').addEventListener('submit', async (e) => {
    e.preventDefault();
    const fd = new FormData(e.target);
    await withSubmitLock('req-create', e.target.querySelector('button[type="submit"]'), async () => {
      try {
        const { error } = await supabase.from('crm_lead_requests').insert({
          lead_id: fd.get('lead_id'),
          request_type: fd.get('request_type'),
          title: fd.get('title'),
          description: fd.get('description') || null,
          estimated_amount_egp: Number(fd.get('estimated_amount_egp') || 0),
          platform_commission_pct: 10.0,
          external_order_ref: fd.get('external_order_ref') || null,
          assigned_to: currentStaff?.id || null,
        });
        if (error) throw error;
        showToast(lang === 'ar' ? 'تم تسجيل الطلب وربطه بالعميل' : 'Request created', 'success');
        e.target.reset();
        await load();
      } catch (err) { showToast(err.message, 'error'); }
    });
  });

  filterType.addEventListener('change', load);
  filterStatus.addEventListener('change', load);
  await load();
}
