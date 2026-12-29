/**
 * CARAK CRM - Manager Approval Queue (approvals.html)
 * Staff send a request for anything that matters (closing a deal, a discount,
 * a refund, deleting a customer). The manager approves or refuses, and both
 * outcomes land in crm_audit_logs through the database function.
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { APPROVAL_TYPES } from './config.js';
import { labelOf, t } from './i18n.js?v=2';
import { escapeHtml, formatCurrencyEGP, formatDateTime, showToast, withSubmitLock } from './app.js';
import { hasRolePermission } from './permissions.js';
import { isMissingDbFeature, dbUpgradeNoticeHtml } from './feature-gate.js';

const STATUS_LABELS = {
  pending: { ar: 'بانتظار القرار', en: 'Pending', color: 'var(--warning)' },
  approved: { ar: 'تم الاعتماد', en: 'Approved', color: 'var(--success)' },
  refused: { ar: 'مرفوض', en: 'Refused', color: 'var(--danger)' },
  cancelled: { ar: 'ملغي', en: 'Cancelled', color: 'var(--muted)' },
};

export async function mountApprovalsPage(ctx) {
  const { lang, currentStaff } = ctx;
  const canDecide = hasRolePermission(currentStaff, 'approvals.decide');
  const canRequest = hasRolePermission(currentStaff, 'approvals.request');
  const listEl = document.getElementById('approvals-list');
  const kpiEl = document.getElementById('approvals-kpis');
  const formCard = document.getElementById('approval-form-card');
  const statusFilter = document.getElementById('apv-status');

  APPROVAL_TYPES.forEach((a) => {
    document.getElementById('apv-type').insertAdjacentHTML(
      'beforeend',
      `<option value="${a.key}">${escapeHtml(lang === 'ar' ? a.ar : a.en)}</option>`
    );
  });

  if (!isSupabaseConfigured()) {
    listEl.innerHTML = `<div class="crm-empty">${escapeHtml(t('common.notConnectedTitle', lang))}</div>`;
    return;
  }
  if (!canRequest && formCard) formCard.hidden = true;

  const supabase = getSupabaseClient();

  try {
    const { data: leads } = await supabase
      .from('crm_leads')
      .select('id, name, phone, stage')
      .is('deleted_at', null)
      .order('created_at', { ascending: false })
      .limit(200);
    const leadSel = document.getElementById('apv-lead');
    (leads || []).forEach((l) => {
      leadSel.insertAdjacentHTML(
        'beforeend',
        `<option value="${escapeHtml(l.id)}">${escapeHtml(l.name)} (${escapeHtml(l.phone)})</option>`
      );
    });
  } catch { /* the queue still works without the lead picker */ }

  let loadedLimit = 25;

  async function load() {
    listEl.innerHTML = `<div class="crm-loading">${escapeHtml(t('common.loading', lang))}</div>`;
    try {
      let q = supabase
        .from('crm_approval_requests')
        .select('*, lead:crm_leads(id, name, phone)')
        .order('created_at', { ascending: false })
        .range(0, loadedLimit - 1);
      if (statusFilter.value) q = q.eq('status', statusFilter.value);

      const { data, error } = await q;
      if (error) throw error;
      const rows = data || [];

      // Counters describe the whole queue, not the filtered page.
      const [pc, ac, rc] = await Promise.all([
        supabase.from('crm_approval_requests').select('id', { count: 'exact', head: true }).eq('status', 'pending'),
        supabase.from('crm_approval_requests').select('id', { count: 'exact', head: true }).eq('status', 'approved'),
        supabase.from('crm_approval_requests').select('id', { count: 'exact', head: true }).eq('status', 'refused'),
      ]);
      const pending = pc.count || 0;
      const approved = ac.count || 0;
      const refused = rc.count || 0;
      kpiEl.innerHTML = `
        <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'بانتظار قرارك' : 'Waiting for you'}</div><div class="crm-kpi-value">${pending}</div></div>
        <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'معتمدة' : 'Approved'}</div><div class="crm-kpi-value text-success">${approved}</div></div>
        <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'مرفوضة' : 'Refused'}</div><div class="crm-kpi-value text-danger">${refused}</div></div>`;

      if (!rows.length) {
        listEl.innerHTML = `<div class="crm-empty">${lang === 'ar'
          ? 'مفيش طلبات هنا. أي طلب من موظف (تحويل عميل، خصم، رد مبلغ، حذف) هيظهر لك هنا قبل ما يتنفذ.'
          : 'No requests here yet.'}</div>`;
        return;
      }

      listEl.innerHTML = rows.map((r) => {
        const st = STATUS_LABELS[r.status] || { ar: r.status, en: r.status, color: 'var(--muted)' };
        const typeLabel = labelOf(APPROVAL_TYPES, r.request_type, lang);
        const decided = r.status !== 'pending';
        return `
          <div class="crm-card mb-12" style="border-right:4px solid ${st.color}">
            <div class="flex-gap" style="justify-content:space-between;align-items:flex-start;gap:12px;flex-wrap:wrap">
              <div style="flex:1;min-width:220px">
                <div class="flex-gap" style="gap:8px;flex-wrap:wrap;align-items:center">
                  <span class="crm-pill" style="background:${st.color};color:#fff">${escapeHtml(lang === 'ar' ? st.ar : st.en)}</span>
                  <span class="crm-pill">${escapeHtml(typeLabel)}</span>
                  ${r.amount_egp ? `<span class="crm-pill">${escapeHtml(formatCurrencyEGP(r.amount_egp, lang))}</span>` : ''}
                </div>
                <h4 style="margin:10px 0 4px;font-size:16px">${escapeHtml(r.title)}</h4>
                ${r.details ? `<p class="text-muted" style="margin:0 0 6px">${escapeHtml(r.details)}</p>` : ''}
                <small class="text-muted">
                  ${r.lead ? `<a href="./customer.html?id=${escapeHtml(r.lead.id)}">${escapeHtml(r.lead.name)}</a> · ` : ''}
                  ${lang === 'ar' ? 'طلب من' : 'Requested by'} ${escapeHtml(r.requested_by_name || '—')} · ${escapeHtml(formatDateTime(r.created_at, lang))}
                </small>
                ${decided ? `<div style="margin-top:8px"><small class="text-muted">
                    ${lang === 'ar' ? 'القرار:' : 'Decision:'} ${escapeHtml(r.decided_by_name || '—')}
                    ${r.decided_at ? ` · ${escapeHtml(formatDateTime(r.decided_at, lang))}` : ''}
                    ${r.decision_note ? `<br/>${escapeHtml(r.decision_note)}` : ''}
                  </small></div>` : ''}
              </div>
              <div class="flex-gap" style="gap:8px">
                ${(!decided && canDecide) ? `
                  <button type="button" class="btn btn-sm btn-primary apv-approve" data-id="${escapeHtml(r.id)}">${lang === 'ar' ? 'اعتماد' : 'Approve'}</button>
                  <button type="button" class="btn btn-sm btn-danger apv-refuse" data-id="${escapeHtml(r.id)}">${lang === 'ar' ? 'رفض' : 'Refuse'}</button>` : ''}
                ${(!decided && !canDecide && String(r.requested_by) === String(currentStaff?.id)) ? `
                  <button type="button" class="btn btn-sm btn-outline apv-cancel" data-id="${escapeHtml(r.id)}">${lang === 'ar' ? 'إلغاء الطلب' : 'Cancel'}</button>` : ''}
              </div>
            </div>
          </div>`;
      }).join('');

      if (rows.length >= loadedLimit) {
        listEl.insertAdjacentHTML('beforeend', `<div style="margin-top:6px;display:flex;gap:8px;align-items:center;flex-wrap:wrap">
          <span class="text-muted" style="font-size:12.5px">${lang === 'ar' ? `بيظهر ${rows.length} طلب` : `Showing ${rows.length}`}</span>
          <button type="button" class="btn btn-sm btn-outline" id="apv-more">${lang === 'ar' ? 'عرض المزيد' : 'Show more'}</button>
        </div>`);
        document.getElementById('apv-more')?.addEventListener('click', async (e) => {
          e.target.disabled = true;
          loadedLimit += 25;
          await load();
        });
      }

      async function decide(id, decision) {
        let note = null;
        if (decision === 'refused') {
          note = window.prompt(lang === 'ar' ? 'سبب الرفض (هيتسجل في سجل العمليات):' : 'Reason for refusing:');
          if (note === null) return;
        }
        try {
          const { error } = await supabase.rpc('crm_decide_approval', {
            p_id: id,
            p_decision: decision,
            p_note: note,
          });
          if (error) throw error;
          showToast(lang === 'ar'
            ? (decision === 'approved' ? 'تم الاعتماد والتنفيذ' : 'تم الرفض وتسجيله')
            : 'Decision saved', 'success');
          await load();
        } catch (err) {
          showToast(err.message, 'error');
        }
      }

      listEl.querySelectorAll('.apv-approve').forEach((b) => b.addEventListener('click', () => decide(b.dataset.id, 'approved')));
      listEl.querySelectorAll('.apv-refuse').forEach((b) => b.addEventListener('click', () => decide(b.dataset.id, 'refused')));
      listEl.querySelectorAll('.apv-cancel').forEach((b) => b.addEventListener('click', async () => {
        try {
          const { error } = await supabase.rpc('crm_cancel_approval', { p_id: b.dataset.id });
          if (error) throw error;
          showToast(lang === 'ar' ? 'تم إلغاء الطلب' : 'Request cancelled', 'success');
          await load();
        } catch (err) { showToast(err.message, 'error'); }
      }));
    } catch (err) {
      if (isMissingDbFeature(err)) {
        kpiEl.innerHTML = '';
        listEl.innerHTML = dbUpgradeNoticeHtml(lang);
        return;
      }
      listEl.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
    }
  }

  document.getElementById('apv-filter-form')?.addEventListener('submit', (e) => {
    e.preventDefault();
    load();
  });
  statusFilter?.addEventListener('change', load);

  document.getElementById('approval-form')?.addEventListener('submit', async (e) => {
    e.preventDefault();
    const fd = new FormData(e.target);
    await withSubmitLock('apv-create', e.target.querySelector('button[type="submit"]'), async () => {
      try {
        const { error } = await supabase.rpc('crm_request_approval', {
          p_request_type: fd.get('request_type'),
          p_lead_id: fd.get('lead_id') || null,
          p_title: fd.get('title'),
          p_details: fd.get('details') || null,
          p_payload: fd.get('payload') ? JSON.parse(String(fd.get('payload'))) : {},
          p_amount_egp: fd.get('amount_egp') ? Number(fd.get('amount_egp')) : null,
        });
        if (error) throw error;
        showToast(lang === 'ar' ? 'تم إرسال الطلب للمدير' : 'Request sent to the manager', 'success');
        e.target.reset();
        await load();
      } catch (err) {
        if (isMissingDbFeature(err)) {
          showToast(lang === 'ar' ? 'محتاج تطبيق تحديث قاعدة البيانات الأول' : 'Apply the database upgrade first', 'warning');
          return;
        }
        showToast(err.message, 'error');
      }
    });
  });

  await load();
}
