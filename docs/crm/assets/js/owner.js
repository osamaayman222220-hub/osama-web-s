/**
 * CARAK CRM - Owner board
 *
 * One read-only screen for the owner: what is happening, what came in, what is
 * owed, who did what, and what needs his attention today. Six queries, no joins
 * that can hang, so it opens fast on a phone.
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { escapeHtml, formatCurrencyEGP } from './app.js';
import { PIPELINE_STAGES } from './config.js';

const DAY = 24 * 60 * 60 * 1000;
const STALLED_DAYS = 14;
const PARTNER_COLD_DAYS = 21;

const stageLabel = (key, lang) => {
  const s = PIPELINE_STAGES.find((x) => x.key === key);
  return s ? (lang === 'ar' ? s.ar : s.en) : key;
};

export async function mountOwnerPage(ctx) {
  const { lang } = ctx;
  const ar = lang !== 'en';
  if (!isSupabaseConfigured()) return;
  const supabase = getSupabaseClient();
  const money = (n) => formatCurrencyEGP(Number(n || 0), lang);
  const now = new Date();
  const todayStr = now.toISOString().slice(0, 10);
  const monthStart = new Date(now.getFullYear(), now.getMonth(), 1).toISOString().slice(0, 10);
  const lastMonthStart = new Date(now.getFullYear(), now.getMonth() - 1, 1).toISOString().slice(0, 10);
  const lastMonthEnd = new Date(now.getFullYear(), now.getMonth(), 0).toISOString().slice(0, 10);
  const weekAgo = new Date(Date.now() - 7 * DAY).toISOString();
  const stalledBefore = new Date(Date.now() - STALLED_DAYS * DAY).toISOString();
  const partnerColdBefore = new Date(Date.now() - PARTNER_COLD_DAYS * DAY).toISOString();

  try {
    const [leadsRes, partnersRes, ordersRes, approvalsRes, actsRes, unlocksRes, tasksRes] = await Promise.all([
      supabase.from('crm_leads').select('id, name, stage, type, assigned_to, created_at, updated_at, follow_up_date')
        .eq('record_kind', 'customer').is('deleted_at', null),
      supabase.from('crm_partners').select('id, name, status, updated_at').is('deleted_at', null),
      supabase.from('crm_orders').select('id, partner_id, amount_charged, commission_amount, amount_paid, payment_status, order_date, updated_at')
        .is('deleted_at', null),
      supabase.from('crm_approval_requests').select('id').eq('status', 'pending'),
      supabase.from('crm_activities').select('id, staff_id, activity_date').gte('activity_date', weekAgo),
      supabase.from('crm_v_code_unlocks_today').select('*').order('unlocked_at', { ascending: false }).limit(50),
      supabase.from('crm_tasks').select('id, assigned_to, status, due_date').is('deleted_at', null),
    ]);

    const leads = leadsRes.data || [];
    const partners = partnersRes.data || [];
    const orders = ordersRes.data || [];
    const pendingApprovals = approvalsRes.data || [];
    const acts = actsRes.data || [];
    const unlocks = unlocksRes.data || [];
    const tasks = tasksRes.data || [];

    /* ---- headline counts ---- */
    const newToday = leads.filter((l) => (l.created_at || '').slice(0, 10) === todayStr).length;
    const dueFollowups = leads.filter((l) => l.follow_up_date && l.follow_up_date.slice(0, 10) <= todayStr && !['converted', 'lost'].includes(l.stage)).length;
    document.getElementById('k-partners').textContent = String(partners.length);
    document.getElementById('k-customers').textContent = String(leads.length);
    document.getElementById('k-new-today').textContent = String(newToday);
    document.getElementById('k-followups').textContent = String(dueFollowups);

    /* ---- money ---- */
    const sum = (rows, f) => rows.reduce((s, r) => s + Number(f(r) || 0), 0);
    const thisMonth = orders.filter((o) => (o.order_date || '') >= monthStart);
    const lastMonth = orders.filter((o) => (o.order_date || '') >= lastMonthStart && (o.order_date || '') <= lastMonthEnd);
    const outstanding = sum(orders.filter((o) => ['unpaid', 'partial'].includes(o.payment_status)),
      (o) => Math.max(Number(o.amount_charged || 0) - Number(o.amount_paid || 0), 0));
    const commission = sum(thisMonth, (o) => o.commission_amount);
    const commissionCollected = sum(thisMonth.filter((o) => o.payment_status === 'paid'), (o) => o.commission_amount);
    const byPartner = new Map();
    orders.filter((o) => ['unpaid', 'partial'].includes(o.payment_status)).forEach((o) => {
      const k = o.partner_id || 'none';
      byPartner.set(k, (byPartner.get(k) || 0) + Math.max(Number(o.amount_charged || 0) - Number(o.amount_paid || 0), 0));
    });
    const partnerName = (id) => (partners.find((p) => p.id === id) || {}).name || (ar ? 'بدون شريك' : 'No partner');

    document.getElementById('owner-money').innerHTML = `
      <div class="crm-grid crm-grid-4">
        <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${ar ? 'قيمة طلبات الشهر' : 'Revenue this month'}</div><div class="crm-kpi-value">${escapeHtml(money(sum(thisMonth, (o) => o.amount_charged)))}</div></div>
        <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${ar ? 'الشهر اللي فات' : 'Last month'}</div><div class="crm-kpi-value">${escapeHtml(money(sum(lastMonth, (o) => o.amount_charged)))}</div></div>
        <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${ar ? 'عمولتك المستحقة' : 'Commission earned'}</div><div class="crm-kpi-value text-success">${escapeHtml(money(commission))}</div></div>
        <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${ar ? 'عمولة اتحصلت' : 'Commission collected'}</div><div class="crm-kpi-value">${escapeHtml(money(commissionCollected))}</div></div>
      </div>
      <div class="crm-grid crm-grid-2 mt-16">
        <div class="crm-card"><h4 style="margin:0 0 8px;font-size:15px">${ar ? 'لسه متحصل' : 'Outstanding'}</h4>
          <div class="crm-kpi-value text-danger">${escapeHtml(money(outstanding))}</div>
          <p class="text-muted" style="font-size:12.5px;margin:6px 0 0">${ar ? 'مبالغ على طلبات لسه ما اتدفعتش بالكامل.' : 'Money on orders not fully paid.'}</p></div>
        <div class="crm-card"><h4 style="margin:0 0 8px;font-size:15px">${ar ? 'مستحق لكل شريك' : 'Owed by partner'}</h4>
          ${byPartner.size
            ? `<ul style="margin:0;padding-inline-start:18px;font-size:13.5px">${[...byPartner.entries()].sort((a, b) => b[1] - a[1]).slice(0, 6).map(([id, v]) => `<li>${escapeHtml(partnerName(id))} — <strong>${escapeHtml(money(v))}</strong></li>`).join('')}</ul>`
            : `<p class="text-muted" style="font-size:13px;margin:0">${ar ? 'مفيش مبالغ مستحقة.' : 'Nothing outstanding.'}</p>`}
        </div>
      </div>`;

    /* ---- stages ---- */
    const stageCounts = {};
    leads.forEach((l) => { stageCounts[l.stage] = (stageCounts[l.stage] || 0) + 1; });
    document.getElementById('owner-stages').innerHTML = `<div class="crm-table-wrap"><table class="crm-table"><tbody>
      ${PIPELINE_STAGES.map((s) => `<tr><td>${escapeHtml(stageLabel(s.key, lang))}</td><td style="text-align:left"><strong>${stageCounts[s.key] || 0}</strong></td></tr>`).join('')}
    </tbody></table></div>`;

    /* ---- team ---- */
    const todayActs = {};
    const weekActs = {};
    acts.forEach((a) => {
      const k = a.staff_id || 'none';
      weekActs[k] = (weekActs[k] || 0) + 1;
      if ((a.activity_date || '').slice(0, 10) === todayStr) todayActs[k] = (todayActs[k] || 0) + 1;
    });
    const { data: staff } = await supabase.from('crm_staff').select('id, full_name, role, is_active').eq('is_active', true).order('full_name');
    // this month's order targets and what each person actually recorded
    const monthStart = new Date(); monthStart.setDate(1);
    const monthStartStr = monthStart.toISOString().slice(0, 10);
    const [{ data: targets }, { data: monthOrders }] = await Promise.all([
      supabase.from('crm_staff_targets').select('staff_id, target_orders, target_revenue_egp, period_start, period_end').lte('period_start', monthStartStr),
      supabase.from('crm_orders').select('recorded_by, amount_charged, commission_amount, order_date').is('deleted_at', null).gte('order_date', monthStartStr),
    ]);
    const targetByStaff = {};
    (targets || []).forEach((t2) => {
      const cur = targetByStaff[t2.staff_id];
      if (!cur || (t2.period_start || '') > (cur.period_start || '')) targetByStaff[t2.staff_id] = t2;
    });
    const actualByStaff = {};
    (monthOrders || []).forEach((o) => {
      const k = o.recorded_by || 'none';
      const cur = actualByStaff[k] || { orders: 0, revenue: 0, commission: 0 };
      cur.orders += 1;
      cur.revenue += Number(o.amount_charged || 0);
      cur.commission += Number(o.commission_amount || 0);
      actualByStaff[k] = cur;
    });
    const openTasks = {};
    tasks.filter((t) => t.status !== 'done' && t.status !== 'completed').forEach((t) => { openTasks[t.assigned_to] = (openTasks[t.assigned_to] || 0) + 1; });
    const unlockedToday = new Set(unlocks.map((u) => u.staff_id));

    document.getElementById('owner-team').innerHTML = `<div class="crm-table-wrap"><table class="crm-table">
      <thead><tr><th>${ar ? 'الموظف' : 'Staff'}</th><th>${ar ? 'النهاردة' : 'Today'}</th><th>${ar ? 'الأسبوع' : 'This week'}</th><th>${ar ? 'مهام مفتوحة' : 'Open tasks'}</th>
      <th>${ar ? 'طلبات الشهر' : 'Orders this month'}</th><th>${ar ? 'هدف الطلبات' : 'Order target'}</th>
      <th>${ar ? 'إيراد الشهر' : 'Revenue this month'}</th><th>${ar ? 'هدف الإيراد' : 'Revenue target'}</th>
      <th>${ar ? 'دخل النهاردة' : 'Unlocked today'}</th></tr></thead>
      <tbody>${(staff || []).map((s) => {
        const t = todayActs[s.id] || 0;
        const act = actualByStaff[s.id] || { orders: 0, revenue: 0 };
        const tgt = targetByStaff[s.id] || {};
        const orderPct = tgt.target_orders ? Math.round((act.orders / tgt.target_orders) * 100) : null;
        const revPct = tgt.target_revenue_egp ? Math.round((act.revenue / tgt.target_revenue_egp) * 100) : null;
        return `<tr>
          <td>${escapeHtml(s.full_name)}</td>
          <td class="${t === 0 ? 'text-danger' : ''}">${t}</td>
          <td>${weekActs[s.id] || 0}</td>
          <td>${openTasks[s.id] || 0}</td>
          <td>${act.orders}${orderPct !== null ? ` <small class="text-muted">(${orderPct}%)</small>` : ''}</td>
          <td>${tgt.target_orders ?? '—'}</td>
          <td>${money(act.revenue)}${revPct !== null ? ` <small class="text-muted">(${revPct}%)</small>` : ''}</td>
          <td>${tgt.target_revenue_egp ? money(tgt.target_revenue_egp) : '—'}</td>
          <td>${unlockedToday.has(s.id) ? '✅' : '—'}</td>
        </tr>`;
      }).join('')}</tbody></table></div>`;

    /* ---- attention ---- */
    const stalled = leads.filter((l) => !['converted', 'lost'].includes(l.stage) && (l.updated_at || '') < stalledBefore);
    const coldPartners = partners.filter((p) => p.status !== 'rejected' && (p.updated_at || '') < partnerColdBefore);
    const overdueTasks = tasks.filter((t) => t.status !== 'done' && t.status !== 'completed' && t.due_date && new Date(t.due_date) < now);
    const items = [];
    if (pendingApprovals.length) items.push({ icon: '✅', text: `${pendingApprovals.length} ${ar ? 'طلب موافقة مستني قرارك' : 'approvals waiting'}`, href: './approvals.html' });
    if (stalled.length) items.push({ icon: '😴', text: `${stalled.length} ${ar ? `عميل بقاله ${STALLED_DAYS} يوم من غير حركة` : `customers with no movement for ${STALLED_DAYS} days`}`, href: './leads.html' });
    if (overdueTasks.length) items.push({ icon: '⏰', text: `${overdueTasks.length} ${ar ? 'مهمة متأخرة' : 'overdue tasks'}`, href: './tasks.html' });
    if (outstanding > 0) items.push({ icon: '💸', text: `${money(outstanding)} ${ar ? 'لسه متحصلة على طلبات' : 'outstanding on orders'}`, href: './orders.html' });
    if (coldPartners.length) items.push({ icon: '🤝', text: `${coldPartners.length} ${ar ? `شريك من غير تواصل ${PARTNER_COLD_DAYS} يوم` : `partners with no contact for ${PARTNER_COLD_DAYS} days`}`, href: './partners.html' });

    document.getElementById('owner-attention').innerHTML = items.length
      ? `<div class="crm-card" style="border-right:5px solid #dc2626">
           <h3 class="crm-card-title">${ar ? 'محتاج انتباهك' : 'Needs your attention'}</h3>
           <ul style="margin:0;padding-inline-start:18px;font-size:14px;line-height:1.9">
             ${items.map((i) => `<li>${i.icon} <a href="${i.href}">${escapeHtml(i.text)}</a></li>`).join('')}
           </ul>
         </div>`
      : `<div class="crm-card"><h3 class="crm-card-title">${ar ? 'محتاج انتباهك' : 'Needs your attention'}</h3>
           <p class="text-muted" style="margin:0">${ar ? 'مفيش حاجة مستنية منك دلوقتي.' : 'Nothing waiting right now.'}</p></div>`;

    /* ---- unlocks today ---- */
    document.getElementById('owner-unlocks').innerHTML = unlocks.length
      ? `<div class="crm-table-wrap"><table class="crm-table"><tbody>${unlocks.slice(0, 10).map((u) => `<tr>
          <td>${escapeHtml(u.full_name || '')}</td><td dir="ltr">${escapeHtml(u.staff_code || '')}</td>
          <td>${escapeHtml(new Date(u.unlocked_at).toLocaleTimeString(ar ? 'ar-EG' : 'en-GB', { hour: '2-digit', minute: '2-digit' }))}</td>
        </tr>`).join('')}</tbody></table></div>`
      : `<div class="crm-empty">${ar ? 'محدش فتح شاشة عميل النهاردة.' : 'Nobody unlocked customer screens today.'}</div>`;
  } catch (err) {
    document.getElementById('owner-attention').innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
  }
}
