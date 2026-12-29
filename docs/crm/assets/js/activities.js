/**
 * CARAK CRM - Activities & Follow-ups Service & Page Controller (activities.html)
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { ACTIVITY_TYPES } from './config.js';
import { labelOf, t } from './i18n.js?v=2';
import { escapeHtml, formatDateTime, showToast, withSubmitLock } from './app.js';

export const activitiesService = {
  async list(limit = 25, from = 0) {
    const supabase = getSupabaseClient();
    const { data, error } = await supabase
      .from('crm_activities')
      .select('*, lead:crm_leads(id, name, phone), staff:crm_staff!crm_activities_staff_id_fkey(id, full_name)')
      .order('activity_date', { ascending: false })
      .range(from, from + limit - 1);
    if (error) throw error;
    return data || [];
  },

  async create(payload) {
    const supabase = getSupabaseClient();
    const { data, error } = await supabase.from('crm_activities').insert(payload).select().single();
    if (error) throw error;
    if (payload.next_follow_up_at && payload.lead_id) {
      await supabase.from('crm_leads').update({ follow_up_date: payload.next_follow_up_at }).eq('id', payload.lead_id);
    }
    return data;
  },

  async getDueFollowups() {
    const supabase = getSupabaseClient();
    const { data, error } = await supabase.from('crm_v_due_followups').select('*').order('follow_up_date', { ascending: true });
    if (error) throw error;
    return data || [];
  },
};

export async function mountActivitiesPage(ctx) {
  const { lang, currentStaff } = ctx;
  const typeSel = document.getElementById('act-type');
  const leadSel = document.getElementById('act-lead');
  const listEl = document.getElementById('act-list');
  const dueEl = document.getElementById('act-due');

  ACTIVITY_TYPES.forEach((a) => typeSel.insertAdjacentHTML('beforeend', `<option value="${a.key}">${escapeHtml(lang === 'ar' ? a.ar : a.en)}</option>`));

  if (!isSupabaseConfigured()) {
    listEl.innerHTML = `<div class="crm-empty">${escapeHtml(t('common.notConnectedTitle', lang))}</div>`;
    dueEl.innerHTML = `<div class="crm-empty">${escapeHtml(t('common.notConnectedTitle', lang))}</div>`;
    return;
  }

  // Activities load a page at a time; «عرض المزيد» asks for the next one instead
  // of the list stopping at a fixed cap.
  const PAGE_SIZE = 25;
  let loadedCount = PAGE_SIZE;

  async function loadActivityRows() {
    const rows = await activitiesService.list(loadedCount, 0);
    listEl.innerHTML = rows.length
      ? `<div class="crm-table-wrap"><table class="crm-table"><thead><tr><th>${lang === 'ar' ? 'العميل' : 'Lead'}</th><th>${lang === 'ar' ? 'النوع' : 'Type'}</th><th>${lang === 'ar' ? 'النتيجة' : 'Outcome'}</th><th>${lang === 'ar' ? 'الموظف' : 'Staff'}</th><th>${lang === 'ar' ? 'التاريخ' : 'Date'}</th></tr></thead><tbody>${rows.map((a) => `<tr><td><a href="./customer.html?id=${escapeHtml(a.lead_id)}">${escapeHtml(a.lead?.name || '—')}</a></td><td>${escapeHtml(labelOf(ACTIVITY_TYPES, a.activity_type, lang))}</td><td>${escapeHtml(a.outcome || '—')}</td><td>${escapeHtml(a.staff?.full_name || '—')}</td><td>${escapeHtml(formatDateTime(a.activity_date, lang))}</td></tr>`).join('')}</tbody></table></div>
         <div style="margin-top:10px;display:flex;gap:8px;align-items:center;flex-wrap:wrap">
           <span class="text-muted" style="font-size:12.5px">${lang === 'ar' ? `بيظهر ${rows.length} نشاط` : `Showing ${rows.length}`}</span>
           ${rows.length >= loadedCount ? `<button type="button" class="btn btn-sm btn-outline" id="act-more">${lang === 'ar' ? 'عرض المزيد' : 'Show more'}</button>` : ''}
         </div>`
      : `<div class="crm-empty">${escapeHtml(t('common.noData', lang))}</div>`;
    document.getElementById('act-more')?.addEventListener('click', async (e) => {
      e.target.disabled = true;
      loadedCount += PAGE_SIZE;
      await loadActivityRows();
    });
  }

  try {
    const supabase = getSupabaseClient();
    const [due, leadsRes] = await Promise.all([
      activitiesService.getDueFollowups(),
      activitiesService.getDueFollowups(),
      supabase.from('crm_leads').select('id, name, phone').order('created_at', { ascending: false }).limit(500),
    ]);

    (leadsRes.data || []).forEach((l) => leadSel.insertAdjacentHTML('beforeend', `<option value="${escapeHtml(l.id)}">${escapeHtml(l.name)} (${escapeHtml(l.phone)})</option>`));

    dueEl.innerHTML = due.length
      ? `<div class="crm-table-wrap"><table class="crm-table"><thead><tr><th>${lang === 'ar' ? 'العميل' : 'Lead'}</th><th>${lang === 'ar' ? 'الهاتف' : 'Phone'}</th><th>${lang === 'ar' ? 'الموعد' : 'Due'}</th></tr></thead><tbody>${due.map((f) => `<tr><td><a href="./customer.html?id=${escapeHtml(f.lead_id)}">${escapeHtml(f.name)}</a></td><td>${escapeHtml(f.phone)}</td><td>${escapeHtml(formatDateTime(f.follow_up_date, lang))}</td></tr>`).join('')}</tbody></table></div>`
      : `<div class="crm-empty">${escapeHtml(t('common.noData', lang))}</div>`;

    await loadActivityRows();

    document.getElementById('act-form').addEventListener('submit', async (e) => {
      e.preventDefault();
      const fd = new FormData(e.target);
      await withSubmitLock('act-save', e.target.querySelector('button[type="submit"]'), async () => {
        try {
          await activitiesService.create({
            lead_id: fd.get('lead_id'),
            staff_id: currentStaff?.id || null,
            activity_type: fd.get('activity_type'),
            outcome: fd.get('outcome'),
            notes: fd.get('notes') || null,
            next_follow_up_at: fd.get('next_follow_up_at') ? new Date(fd.get('next_follow_up_at')).toISOString() : null,
          });
          showToast(lang === 'ar' ? 'تم تسجيل النشاط' : 'Activity logged', 'success');
          window.location.reload();
        } catch (err) { showToast(err.message, 'error'); }
      });
    });
  } catch (err) {
    listEl.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
  }
}
