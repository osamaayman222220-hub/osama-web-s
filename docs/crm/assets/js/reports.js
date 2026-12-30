/**
 * CARAK CRM - Dashboard KPIs & Reports Service (dashboard.html & reports.html)
 */

import { getSupabaseClient, isSupabaseConfigured, withTimeout } from './supabase.js';
import { PIPELINE_STAGES, LEAD_TYPES, LEAD_SOURCES } from './config.js';
import { exportToCSV, exportToExcel } from './exporter.js';
import { t } from './i18n.js?v=2';
import { escapeHtml, showToast } from './app.js';

export const reportsService = {
  async getMetrics({ dateFrom = '', dateTo = '', assignedTo = '', area = '', type = '', source = '', stage = '' } = {}) {
    const supabase = getSupabaseClient();
    let q = supabase.from('crm_leads').select('*').is('deleted_at', null);
    if (dateFrom) q = q.gte('created_at', dateFrom);
    if (dateTo) q = q.lte('created_at', `${dateTo}T23:59:59.999Z`);
    if (assignedTo) q = q.eq('assigned_to', assignedTo);
    if (area) q = q.ilike('area', `%${area}%`);
    if (type) q = q.eq('type', type);
    if (source) q = q.eq('source', source);
    if (stage) q = q.eq('stage', stage);

    const [leadsRes, overdueRes, followupsRes, perfRes] = await withTimeout(
      Promise.all([
        q,
        supabase.from('crm_v_overdue_tasks').select('*'),
        supabase.from('crm_v_due_followups').select('*'),
        supabase.from('crm_v_staff_performance').select('*'),
      ]),
      10000
    );

    if (leadsRes.error) throw leadsRes.error;
    if (overdueRes.error) throw overdueRes.error;
    if (followupsRes.error) throw followupsRes.error;
    if (perfRes.error) throw perfRes.error;
    const leads = leadsRes.data || [];
    const todayStr = new Date().toISOString().slice(0, 10);
    const monthStr = new Date().toISOString().slice(0, 7);
    const converted = leads.filter((l) => l.stage === 'converted').length;
    const lost = leads.filter((l) => l.stage === 'lost').length;

    const byStage = {};
    const bySource = {};
    const byType = {};
    const byArea = {};
    leads.forEach((l) => {
      byStage[l.stage] = (byStage[l.stage] || 0) + 1;
      bySource[l.source] = (bySource[l.source] || 0) + 1;
      byType[l.type] = (byType[l.type] || 0) + 1;
      const ar = (l.area || 'غير محدد').trim();
      byArea[ar] = (byArea[ar] || 0) + 1;
    });

    return {
      total: leads.length,
      newToday: leads.filter((l) => (l.created_at || '').slice(0, 10) === todayStr).length,
      newMonth: leads.filter((l) => (l.created_at || '').slice(0, 7) === monthStr).length,
      converted,
      lost,
      conversionRate: leads.length ? Number(((converted / leads.length) * 100).toFixed(2)) : 0,
      byStage,
      bySource,
      byType,
      byArea,
      overdueTasks: overdueRes.data || [],
      dueFollowups: followupsRes.data || [],
      staffPerformance: perfRes.data || [],
      leads,
    };
  },

  async exportReport(reportType, format, filters = {}) {
    const supabase = getSupabaseClient();
    const m = await this.getMetrics(filters);
    let headers = [];
    let rows = [];

    if (reportType === 'leads') {
      headers = ['Name', 'Phone', 'Type', 'Source', 'Area', 'Stage', 'Highest Stage', 'Value (EGP)'];
      rows = m.leads.map((l) => [l.name, l.phone, l.type, l.source, l.area || '', l.stage, l.highest_stage, l.estimated_value_egp || 0]);
    } else if (reportType === 'sales') {
      headers = ['Stage', 'Count'];
      rows = Object.entries(m.byStage);
    } else if (reportType === 'staff') {
      headers = ['Staff', 'Role', 'Leads', 'Converted', 'Lost', 'Conversion %'];
      rows = m.staffPerformance.map((s) => [s.full_name, s.role, s.assigned_leads, s.converted_leads, s.lost_leads, s.conversion_rate_pct]);
    } else if (reportType === 'sources') {
      headers = ['Source', 'Count'];
      rows = Object.entries(m.bySource);
    } else if (reportType === 'lost') {
      headers = ['Name', 'Phone', 'Highest Stage', 'Reason'];
      rows = m.leads.filter((l) => l.stage === 'lost').map((l) => [l.name, l.phone, l.highest_stage, l.reason || '']);
    } else if (reportType === 'orders') {
      const supabase2 = getSupabaseClient();
      const { data } = await supabase2.from('crm_orders')
        .select('order_no, title, amount_charged, commission_pct, commission_amount, amount_paid, payment_status, order_date, governorate, lead:crm_leads(name), partner:crm_partners(name), staff:crm_staff!crm_orders_recorded_by_fkey(full_name)')
        .is('deleted_at', null).order('order_date', { ascending: false }).limit(5000);
      headers = ['Order', 'Job', 'Customer', 'Partner', 'Amount', 'Commission %', 'Commission', 'Paid', 'Payment', 'Date', 'Recorded by'];
      rows = (data || []).map((o) => [o.order_no, o.title, o.lead?.name || '', o.partner?.name || '', o.amount_charged, o.commission_pct, o.commission_amount, o.amount_paid, o.payment_status, o.order_date, o.staff?.full_name || '']);
    } else if (reportType === 'quotes') {
      const supabase2 = getSupabaseClient();
      const { data } = await supabase2.from('crm_quotes')
        .select('quote_no, title, amount, valid_until, status, sent_via, sent_at, decided_at, lead:crm_leads(name), partner:crm_partners(name)')
        .is('deleted_at', null).order('created_at', { ascending: false }).limit(5000);
      headers = ['Quote', 'Title', 'Customer', 'Partner', 'Amount', 'Valid until', 'Status', 'Sent via', 'Sent at', 'Decided at'];
      rows = (data || []).map((q) => [q.quote_no, q.title, q.lead?.name || '', q.partner?.name || '', q.amount, q.valid_until, q.status, q.sent_via, q.sent_at, q.decided_at]);
    } else if (reportType === 'partners') {
      const supabase2 = getSupabaseClient();
      const { data } = await supabase2.from('crm_partners')
        .select('name, type, phone, email, governorate, area, status, commission_pct, notes, created_at')
        .is('deleted_at', null).order('name').limit(5000);
      headers = ['Partner', 'Type', 'Phone', 'Email', 'Governorate', 'Area', 'Status', 'Commission %', 'Notes', 'Added'];
      rows = (data || []).map((p2) => [p2.name, p2.type, p2.phone, p2.email, p2.governorate, p2.area, p2.status, p2.commission_pct, p2.notes, p2.created_at]);
    } else if (reportType === 'followups') {
      headers = ['Lead', 'Phone', 'Follow-up Date'];
      rows = m.dueFollowups.map((f) => [f.name, f.phone, f.follow_up_date]);
    } else {
      headers = ['Metric', 'Value'];
      rows = [['Total', m.total], ['Converted', m.converted], ['Lost', m.lost], ['Rate %', m.conversionRate]];
    }

    const { error: logErr } = await supabase.rpc('crm_log_export', {
      p_report_name: reportType,
      p_row_count: rows.length,
      p_filters: filters,
    });
    if (logErr) throw logErr;

    const fname = `carak_crm_${reportType}_${new Date().toISOString().slice(0, 10)}`;
    if (format === 'excel') exportToExcel(fname, headers, rows);
    else exportToCSV(fname, headers, rows);
    return rows.length;
  },
};

export async function mountDashboardPage(ctx) {
  const { lang } = ctx;
  const typeSel = document.getElementById('dash-type');
  const body = document.getElementById('dash-body');
  LEAD_TYPES.forEach((lt) => typeSel.insertAdjacentHTML('beforeend', `<option value="${lt.key}">${escapeHtml(lang === 'ar' ? lt.ar : lt.en)}</option>`));

  async function load(filters = {}) {
    if (!isSupabaseConfigured()) {
      body.innerHTML = `<div class="crm-card"><div class="crm-empty">${escapeHtml(t('common.notConnectedTitle', lang))}</div></div>`;
      return;
    }
    body.innerHTML = `<div class="crm-loading">${escapeHtml(t('common.loading', lang))}</div>`;
    try {
      const m = await reportsService.getMetrics(filters);
      body.innerHTML = `
        <div class="crm-grid crm-grid-4 mb-16">
          <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'إجمالي العملاء' : 'Total Leads'}</div><div class="crm-kpi-value">${m.total}</div></div>
          <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'الجدد اليوم' : 'New Today'}</div><div class="crm-kpi-value">${m.newToday}</div></div>
          <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'الجدد هذا الشهر' : 'New This Month'}</div><div class="crm-kpi-value">${m.newMonth}</div></div>
          <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'معدل التحويل' : 'Conversion Rate'}</div><div class="crm-kpi-value">${m.conversionRate}%</div></div>
          <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'المحولون' : 'Converted'}</div><div class="crm-kpi-value text-success">${m.converted}</div></div>
          <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'المفقودون' : 'Lost'}</div><div class="crm-kpi-value text-danger">${m.lost}</div></div>
          <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'مهام متأخرة' : 'Overdue Tasks'}</div><div class="crm-kpi-value text-warning">${m.overdueTasks.length}</div></div>
          <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'متابعات مستحقة' : 'Due Follow-ups'}</div><div class="crm-kpi-value">${m.dueFollowups.length}</div></div>
        </div>
        <div class="crm-grid crm-grid-2 mb-16">
          <div class="crm-card"><h3 class="crm-card-title">${lang === 'ar' ? 'حسب المرحلة' : 'By Stage'}</h3>
            ${PIPELINE_STAGES.map((s) => `<div class="crm-bar-row"><span style="min-width:130px">${escapeHtml(lang === 'ar' ? s.ar : s.en)}</span><div class="crm-bar-track"><div class="crm-bar-fill" style="width:${m.total ? ((m.byStage[s.key] || 0) / m.total) * 100 : 0}%"></div></div><strong>${m.byStage[s.key] || 0}</strong></div>`).join('')}
          </div>
          <div class="crm-card"><h3 class="crm-card-title">${lang === 'ar' ? 'حسب المصدر' : 'By Source'}</h3>
            ${LEAD_SOURCES.map((sr) => `<div class="crm-bar-row"><span style="min-width:130px">${escapeHtml(lang === 'ar' ? sr.ar : sr.en)}</span><div class="crm-bar-track"><div class="crm-bar-fill" style="width:${m.total ? ((m.bySource[sr.key] || 0) / m.total) * 100 : 0}%"></div></div><strong>${m.bySource[sr.key] || 0}</strong></div>`).join('')}
          </div>
        </div>
        <div class="crm-grid crm-grid-2">
          <div class="crm-card"><h3 class="crm-card-title">${lang === 'ar' ? 'العملاء حسب المحافظة / المنطقة' : 'Leads by Governorate / Area'}</h3>
            ${Object.entries(m.byArea).slice(0, 8).map(([area, cnt]) => `<div class="crm-bar-row"><span style="min-width:130px">${escapeHtml(area)}</span><div class="crm-bar-track"><div class="crm-bar-fill" style="width:${m.total ? (cnt / m.total) * 100 : 0}%"></div></div><strong>${cnt}</strong></div>`).join('') || `<div class="crm-empty">${t('common.noData', lang)}</div>`}
          </div>
          <div class="crm-card"><h3 class="crm-card-title">${lang === 'ar' ? 'أداء فريق المبيعات' : 'Sales Team Performance'}</h3>
            ${m.staffPerformance.length ? `<div class="crm-table-wrap"><table class="crm-table"><thead><tr><th>${lang === 'ar' ? 'الموظف' : 'Staff'}</th><th>${lang === 'ar' ? 'العملاء' : 'Leads'}</th><th>${lang === 'ar' ? 'محول' : 'Converted'}</th><th>%</th></tr></thead><tbody>${m.staffPerformance.map((sp) => `<tr><td>${escapeHtml(sp.full_name)}</td><td>${sp.assigned_leads}</td><td>${sp.converted_leads}</td><td>${sp.conversion_rate_pct}%</td></tr>`).join('')}</tbody></table></div>` : `<div class="crm-empty">${t('common.noData', lang)}</div>`}
          </div>
        </div>`;
    } catch (err) {
      body.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
    }
  }

  document.getElementById('dash-filters').addEventListener('submit', (e) => {
    e.preventDefault();
    load(Object.fromEntries(new FormData(e.target).entries()));
  });

  await load();
}

/** Money: this month vs last, per partner. Read-only. */
export async function renderMoneyReport(lang = 'ar') {
  const el = document.getElementById('money-report');
  if (!el || !isSupabaseConfigured()) return;
  const ar = lang !== 'en';
  const supabase = getSupabaseClient();
  try {
    const [monthsRes, partnersRes] = await Promise.all([
      supabase.from('crm_v_money_summary').select('*').order('month', { ascending: false }).limit(6),
      supabase.from('crm_v_partner_volume').select('*').order('revenue', { ascending: false }).limit(10),
    ]);
    const months = monthsRes.data || [];
    const partners = partnersRes.data || [];
    const fmt = (n) => Number(n || 0).toLocaleString(ar ? 'ar-EG' : 'en-EG', { maximumFractionDigits: 2 });
    if (!months.length) {
      el.innerHTML = `<p class="text-muted" style="margin:0">${ar ? 'مفيش طلبات مسجلة لسه — سجّل شغلانة من صفحة «الطلبات والفلوس» وهتلاقي الأرقام هنا.' : 'No orders yet.'}</p>`;
      return;
    }
    el.innerHTML = `
      <div class="crm-table-wrap"><table class="crm-table">
        <thead><tr><th>${ar ? 'الشهر' : 'Month'}</th><th>${ar ? 'طلبات' : 'Orders'}</th><th>${ar ? 'قيمة' : 'Revenue'}</th>
        <th>${ar ? 'عمولة' : 'Commission'}</th><th>${ar ? 'محصل' : 'Collected'}</th><th>${ar ? 'لسه' : 'Outstanding'}</th></tr></thead>
        <tbody>${months.map((m) => `<tr>
          <td>${escapeHtml(String(m.month || ''))}</td><td>${m.orders}</td>
          <td>${fmt(m.revenue)}</td><td>${fmt(m.commission_earned)}</td>
          <td>${fmt(m.collected)}</td><td class="text-danger">${fmt(m.outstanding)}</td>
        </tr>`).join('')}</tbody></table></div>
      <h4 style="margin:14px 0 6px;font-size:15px">${ar ? 'حجم الشغل لكل شريك' : 'Volume per partner'}</h4>
      <div class="crm-table-wrap"><table class="crm-table">
        <thead><tr><th>${ar ? 'الشريك' : 'Partner'}</th><th>${ar ? 'طلبات' : 'Orders'}</th><th>${ar ? 'قيمة' : 'Revenue'}</th>
        <th>${ar ? 'عمولة' : 'Commission'}</th><th>${ar ? 'مستحق' : 'Outstanding'}</th></tr></thead>
        <tbody>${partners.filter((p) => p.orders > 0).map((p) => `<tr>
          <td>${escapeHtml(p.name)}</td><td>${p.orders}</td>
          <td>${fmt(p.revenue)}</td><td>${fmt(p.commission_earned)}</td><td>${fmt(p.outstanding)}</td>
        </tr>`).join('') || `<tr><td colspan="5" class="text-muted">${ar ? 'مفيش طلبات مربوطة بشركاء لسه.' : 'No orders linked to partners yet.'}</td></tr>`}</tbody></table></div>`;
  } catch (err) {
    el.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
  }
}

/** Monthly settlement: per partner, what CARAK earned and what it still owes them. */
export async function renderPartnerSettlement(lang = 'ar') {
  const el = document.getElementById('partner-settlement');
  if (!el || !isSupabaseConfigured()) return;
  const ar = lang !== 'en';
  const supabase = getSupabaseClient();
  const monthEl = document.getElementById('settle-month');
  if (monthEl && !monthEl.value) monthEl.value = new Date().toISOString().slice(0, 7);
  const month = (monthEl && monthEl.value) || new Date().toISOString().slice(0, 7);
  const from = `${month}-01`;
  const [y, m] = month.split('-').map(Number);
  const to = new Date(Date.UTC(y, m, 0)).toISOString().slice(0, 10);
  const fmt = (n) => Number(n || 0).toLocaleString(ar ? 'ar-EG' : 'en-EG', { maximumFractionDigits: 2 });
  try {
    const { data, error } = await supabase
      .from('crm_orders')
      .select('partner_id, amount_charged, commission_amount, amount_paid, partner:crm_partners(name)')
      .is('deleted_at', null)
      .gte('order_date', from)
      .lte('order_date', to);
    if (error) throw error;
    const rows = data || [];
    const byPartner = new Map();
    let totals = { orders: 0, revenue: 0, commission: 0, collected: 0 };
    rows.forEach((r) => {
      const key = r.partner_id || 'none';
      const cur = byPartner.get(key) || { name: r.partner?.name || (ar ? 'بدون شريك' : 'No partner'), orders: 0, revenue: 0, commission: 0, collected: 0 };
      cur.orders += 1;
      cur.revenue += Number(r.amount_charged || 0);
      cur.commission += Number(r.commission_amount || 0);
      cur.collected += Number(r.amount_paid || 0);
      byPartner.set(key, cur);
      totals.orders += 1;
      totals.revenue += Number(r.amount_charged || 0);
      totals.commission += Number(r.commission_amount || 0);
      totals.collected += Number(r.amount_paid || 0);
    });
    const list = Array.from(byPartner.values()).sort((a, b) => b.revenue - a.revenue);
    if (!list.length) {
      el.innerHTML = `<p class="text-muted" style="margin:0">${ar ? 'مفيش شغل مسجل في الشهر ده.' : 'Nothing recorded this month.'}</p>`;
      return;
    }
    el.innerHTML = `<div class="crm-table-wrap"><table class="crm-table">
      <thead><tr><th>${ar ? 'الشريك' : 'Partner'}</th><th>${ar ? 'طلبات' : 'Orders'}</th><th>${ar ? 'قيمة' : 'Revenue'}</th>
      <th>${ar ? 'عمولة مستحقة له' : 'Commission due'}</th><th>${ar ? 'محصل من العميل' : 'Collected'}</th><th>${ar ? 'لسه على العميل' : 'Customer owes'}</th></tr></thead>
      <tbody>${list.map((p) => `<tr>
        <td>${escapeHtml(p.name)}</td><td>${p.orders}</td><td>${fmt(p.revenue)}</td>
        <td>${fmt(p.commission)}</td><td>${fmt(p.collected)}</td>
        <td class="text-danger">${fmt(Math.max(p.revenue - p.collected, 0))}</td>
      </tr>`).join('')}
      <tr style="font-weight:700"><td>${ar ? 'الإجمالي' : 'Total'}</td><td>${totals.orders}</td><td>${fmt(totals.revenue)}</td>
        <td>${fmt(totals.commission)}</td><td>${fmt(totals.collected)}</td>
        <td class="text-danger">${fmt(Math.max(totals.revenue - totals.collected, 0))}</td></tr>
      </tbody></table></div>
      <p class="text-muted" style="font-size:12px;margin:8px 0 0">${ar ? 'العمولة بتتحسب على كل طلب. الشهر ده بيسيب لك تسوية واحدة لكل شريك.' : 'Commission is per order; this is the monthly settlement per partner.'}</p>`;
  } catch (err) {
    el.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
  }
}

export async function mountReportsPage(ctx) {
  const { lang } = ctx;
  const staffSel = document.getElementById('rep-staff');
  const typeSel = document.getElementById('rep-type');
  const sourceSel = document.getElementById('rep-source');
  const stageSel = document.getElementById('rep-stage');

  LEAD_TYPES.forEach((lt) => typeSel?.insertAdjacentHTML('beforeend', `<option value="${lt.key}">${escapeHtml(lang === 'ar' ? lt.ar : lt.en)}</option>`));
  LEAD_SOURCES.forEach((sr) => sourceSel?.insertAdjacentHTML('beforeend', `<option value="${sr.key}">${escapeHtml(lang === 'ar' ? sr.ar : sr.en)}</option>`));
  PIPELINE_STAGES.forEach((st) => stageSel?.insertAdjacentHTML('beforeend', `<option value="${st.key}">${escapeHtml(lang === 'ar' ? st.ar : st.en)}</option>`));

  if (staffSel && isSupabaseConfigured()) {
    try {
      const supabase = getSupabaseClient();
      const { data } = await supabase.from('crm_staff').select('id, full_name').order('full_name');
      (data || []).forEach((s) => staffSel.insertAdjacentHTML('beforeend', `<option value="${escapeHtml(s.id)}">${escapeHtml(s.full_name)}</option>`));
    } catch { /* ignore */ }
  }

  renderMoneyReport(lang);
  renderPartnerSettlement(lang);
  document.getElementById('settle-month')?.addEventListener('change', () => renderPartnerSettlement(lang));

  document.querySelectorAll('.exp-btn').forEach((btn) => {
    btn.addEventListener('click', async () => {
      if (!isSupabaseConfigured()) {
        showToast(t('common.notConnectedTitle', lang), 'warning');
        return;
      }
      try {
        const filters = {
          dateFrom: document.getElementById('rep-from').value,
          dateTo: document.getElementById('rep-to').value,
          assignedTo: staffSel?.value || '',
          area: document.getElementById('rep-area')?.value || '',
          type: typeSel?.value || '',
          source: sourceSel?.value || '',
          stage: stageSel?.value || '',
        };
        const count = await reportsService.exportReport(btn.dataset.type, btn.dataset.fmt, filters);
        showToast(lang === 'ar' ? `تم تصدير ${count} سجل` : `Exported ${count} rows`, 'success');
      } catch (err) {
        showToast(err.message, 'error');
      }
    });
  });
}
