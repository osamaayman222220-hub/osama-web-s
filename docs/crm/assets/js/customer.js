/**
 * CARAK CRM - Customer 360 page (customer.html?id=...)
 * Everything that happened with one customer, from first contact to now,
 * in one timeline: activities, stage changes, requests, tasks, approvals.
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { PIPELINE_STAGES, LEAD_TYPES, LEAD_SOURCES, ACTIVITY_TYPES, REQUEST_TYPES, TASK_STATUSES, TASK_PRIORITIES, APPROVAL_TYPES } from './config.js';
import { labelOf, t } from './i18n.js?v=2';
import { escapeHtml, formatCurrencyEGP, formatDateTime, showToast, withSubmitLock } from './app.js';
import { isMissingDbFeature } from './feature-gate.js';
import { hasRolePermission } from './permissions.js';
import { openCommModal } from './comm.js?v=2';

const KIND_META = {
  created: { icon: '🌱', ar: 'بداية', en: 'Start', color: 'var(--info)' },
  activity: { icon: '📞', ar: 'نشاط', en: 'Activity', color: 'var(--info)' },
  stage: { icon: '🔀', ar: 'مرحلة', en: 'Stage', color: 'var(--primary)' },
  request: { icon: '📦', ar: 'طلب', en: 'Request', color: 'var(--secondary)' },
  task: { icon: '✅', ar: 'مهمة', en: 'Task', color: 'var(--muted)' },
  approval: { icon: '🛡️', ar: 'موافقة', en: 'Approval', color: 'var(--warning)' },
  audit: { icon: '📋', ar: 'سجل', en: 'Audit', color: 'var(--muted)' },
};


const STATUS_WORDS = [
  { key: 'open', ar: 'مفتوح' }, { key: 'in_progress', ar: 'قيد التنفيذ' }, { key: 'quoted', ar: 'تم التسعير' },
  { key: 'converted_to_order', ar: 'تحول لطلب' }, { key: 'closed', ar: 'مغلق' }, { key: 'cancelled', ar: 'ملغي' },
  { key: 'pending', ar: 'قيد الانتظار' }, { key: 'approved', ar: 'معتمد' }, { key: 'refused', ar: 'مرفوض' },
  { key: 'completed', ar: 'مكتملة' },
];

function localizeToken(token, lang) {
  if (lang !== 'ar' || !token) return token;
  const t = String(token).trim();
  for (const cat of [ACTIVITY_TYPES, REQUEST_TYPES, APPROVAL_TYPES, TASK_STATUSES, TASK_PRIORITIES, STATUS_WORDS, PIPELINE_STAGES]) {
    const hit = cat.find((c) => c.key === t);
    if (hit) return hit.ar;
  }
  return t;
}

function localizeBody(body, lang) {
  if (!body) return '';
  return String(body).split(' • ').map((part) => localizeToken(part, lang)).join(' · ');
}

function daysSince(iso) {
  if (!iso) return null;
  const ms = Date.now() - new Date(iso).getTime();
  return Math.max(0, Math.floor(ms / 86400000));
}

export async function mountCustomerPage(ctx) {
  const { lang, currentStaff } = ctx;
  const params = new URLSearchParams(window.location.search);
  const leadId = params.get('id');
  const root = document.getElementById('customer-root');

  if (!leadId) {
    root.innerHTML = `<div class="crm-alert crm-alert-warning">${lang === 'ar' ? 'لم يتم تحديد العميل.' : 'No customer selected.'}</div>`;
    return;
  }
  if (!isSupabaseConfigured()) {
    root.innerHTML = `<div class="crm-empty">${escapeHtml(t('common.notConnectedTitle', lang))}</div>`;
    return;
  }

  const supabase = getSupabaseClient();
  let lead = null;

  try {
    const { data, error } = await supabase
      .from('crm_leads')
      .select('*, assignee:crm_staff!crm_leads_assigned_to_fkey(id, full_name, role, phone)')
      .eq('id', leadId)
      .single();
    if (error) throw error;
    lead = data;
  } catch (err) {
    root.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
    return;
  }

  const canAssign = hasRolePermission(currentStaff, 'leads.assign');
  const canEdit = hasRolePermission(currentStaff, 'leads.edit');
  let staffList = [];
  if (canAssign) {
    try {
      const { data } = await supabase.from('crm_staff').select('id, full_name, staff_code').eq('is_active', true).order('full_name');
      staffList = data || [];
    } catch { /* falls back to the plain name */ }
  }

  // Tasks and requests load in parallel; neither is fatal for the page.
  const [tasksRes, requestsRes] = await Promise.all([
    supabase.from('crm_tasks').select('*, assignee:crm_staff!crm_tasks_assigned_to_fkey(id, full_name)')
      .eq('lead_id', leadId).order('due_date', { ascending: true }),
    supabase.from('crm_lead_requests').select('*').eq('lead_id', leadId).order('created_at', { ascending: false }),
  ]);
  const tasks = tasksRes.data || [];
  const requests = requestsRes.data || [];
  const openTasks = tasks.filter((x) => ['pending', 'in_progress'].includes(x.status));

  const stage = PIPELINE_STAGES.find((s) => s.key === lead.stage);
  const totalRequests = requests.reduce((sum, r) => sum + Number(r.estimated_amount_egp || 0), 0);
  const age = daysSince(lead.created_at);

  root.innerHTML = `
    <div class="crm-card mb-16" style="border-right:5px solid ${stage?.color || 'var(--muted)'}">
      <div class="flex-gap" style="justify-content:space-between;align-items:flex-start;gap:14px;flex-wrap:wrap">
        <div style="flex:1;min-width:230px">
          <h2 style="margin:0 0 6px;font-size:22px">${escapeHtml(lead.name)}
            ${lead.is_key_account ? `<span class="crm-pill" style="background:#f59e0b;color:#111;font-size:12px;vertical-align:middle">⭐ ${lang === 'ar' ? 'كبير عملاء' : 'Key account'}</span>` : ''}
          </h2>
          <div class="flex-gap" style="gap:8px;flex-wrap:wrap">
            <span class="crm-pill" style="background:${stage?.color || 'var(--muted)'};color:#fff">${escapeHtml(labelOf(PIPELINE_STAGES, lead.stage, lang))}</span>
            <span class="crm-pill">${escapeHtml(labelOf(LEAD_TYPES, lead.type, lang))}</span>
            <span class="crm-pill">${escapeHtml(labelOf(LEAD_SOURCES, lead.source, lang))}</span>
          </div>
          <p style="margin:10px 0 0">
            <a href="tel:${escapeHtml(lead.phone)}" dir="ltr" style="font-weight:700">${escapeHtml(lead.phone)}</a>
            ${lead.area ? ` · ${escapeHtml(lead.area)}` : ''}
            ${lead.car_model ? ` · ${escapeHtml(lead.car_model)}${lead.car_model_year ? ` ${escapeHtml(lead.car_model_year)}` : ''}` : ''}
          </p>
          <div class="flex-gap" style="margin:8px 0 0;gap:8px;align-items:center;flex-wrap:wrap">
            <span class="text-muted">${lang === 'ar' ? 'المسؤول:' : 'Owner:'}</span>
            ${canAssign
              ? `<select class="crm-select" id="customer-owner" style="max-width:200px;padding:6px 10px">
                   <option value="">${lang === 'ar' ? 'بدون مسؤول' : 'Unassigned'}</option>
                   ${staffList.map((st) => `<option value="${escapeHtml(st.id)}" ${String(lead.assigned_to) === String(st.id) ? 'selected' : ''}>${escapeHtml(st.staff_code ? st.staff_code + ' · ' + st.full_name : st.full_name)}</option>`).join('')}
                 </select>`
              : `<strong>${lead.assignee ? `<a href="./staff-work.html?id=${escapeHtml(lead.assignee.id)}">${escapeHtml(lead.assignee.full_name)}</a>` : (lang === 'ar' ? 'غير مسند' : 'Unassigned')}</strong>`}
            ${lead.assignee ? `<a class="btn btn-sm btn-ghost" href="./staff-work.html?id=${escapeHtml(lead.assignee.id)}">${lang === 'ar' ? 'صفحة عمل الموظف' : 'Employee page'}</a>` : ''}
            ${canEdit ? `<button type="button" class="btn btn-sm btn-outline" id="customer-key-toggle">${lead.is_key_account ? `☆ ${lang === 'ar' ? 'إلغاء كبير العملاء' : 'Clear key account'}` : `⭐ ${lang === 'ar' ? 'تعليم كعميل كبير' : 'Mark as key account'}`}</button>` : ''}
          </div>
          ${lead.follow_up_date ? `<p class="text-muted" style="margin:6px 0 0">${lang === 'ar' ? 'متابعة:' : 'Follow-up:'} ${escapeHtml(formatDateTime(lead.follow_up_date, lang))}</p>` : ''}
        </div>
        <div class="flex-gap" style="gap:8px;flex-wrap:wrap">
          <a class="btn btn-sm btn-outline" href="./lead-details.html?id=${escapeHtml(lead.id)}">${lang === 'ar' ? 'تعديل البيانات' : 'Edit record'}</a>
          <a class="btn btn-sm btn-outline" href="./leads.html">${lang === 'ar' ? 'كل العملاء' : 'All customers'}</a>
        </div>
      </div>
    </div>

    <div class="crm-grid crm-grid-4 mb-16">
      <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'عمر العميل' : 'Customer age'}</div><div class="crm-kpi-value">${age === null ? '—' : `${age} ${lang === 'ar' ? 'يوم' : 'd'}`}</div></div>
      <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'قيمة الطلبات' : 'Requests value'}</div><div class="crm-kpi-value" style="font-size:18px">${escapeHtml(formatCurrencyEGP(totalRequests, lang))}</div></div>
      <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'طلبات مفتوحة' : 'Open requests'}</div><div class="crm-kpi-value">${requests.filter((r) => !['closed', 'cancelled', 'converted_to_order'].includes(r.status)).length}</div></div>
      <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'مهام مفتوحة' : 'Open tasks'}</div><div class="crm-kpi-value">${openTasks.length}</div></div>
    </div>

    <div class="crm-grid crm-grid-2 mb-16">
      <div class="crm-card">
        <h3 class="crm-card-title">${lang === 'ar' ? 'مهام مفتوحة' : 'Open tasks'}</h3>
        <div id="customer-tasks">${openTasks.length
          ? `<div class="crm-table-wrap"><table class="crm-table"><thead><tr>
               <th>${lang === 'ar' ? 'المهمة' : 'Task'}</th><th>${lang === 'ar' ? 'الاستحقاق' : 'Due'}</th><th>${lang === 'ar' ? 'الحالة' : 'Status'}</th>
             </tr></thead><tbody>${openTasks.map((x) => `<tr>
               <td>${escapeHtml(x.title)}</td>
               <td>${escapeHtml(formatDateTime(x.due_date, lang))}</td>
               <td>${escapeHtml(labelOf(TASK_STATUSES, x.status, lang))}</td>
             </tr>`).join('')}</tbody></table></div>`
          : `<div class="crm-empty">${lang === 'ar' ? 'مفيش مهام مفتوحة' : 'No open tasks'}</div>`}</div>
      </div>
      <div class="crm-card">
        <h3 class="crm-card-title">${lang === 'ar' ? 'تواصل مع العميل' : 'Contact the customer'}</h3>
        <p class="text-muted" style="margin:-4px 0 10px;font-size:13px">${lang === 'ar'
          ? 'بتفتح واتساب أو تطبيق الإيميل برسالة جاهزة تقدر تعدّلها الأول، والتواصل بيتسجل تلقائيًا.'
          : 'Opens WhatsApp or your mail app with a ready message you can edit first; the contact is logged for you.'}</p>
        <div class="flex-gap" style="gap:8px;flex-wrap:wrap">
          <button type="button" class="btn btn-primary" id="cust-wa">💬 ${lang === 'ar' ? 'واتساب' : 'WhatsApp'}</button>
          <button type="button" class="btn btn-secondary" id="cust-mail">✉️ ${lang === 'ar' ? 'إيميل' : 'Email'}</button>
        </div>
        <p class="text-muted" style="margin:8px 0 0;font-size:12px" dir="ltr">${lead.phone ? '💬 ' + escapeHtml(lead.phone) : (lang === 'ar' ? 'مفيش رقم مسجل' : 'No phone')} &nbsp;·&nbsp; ${lead.email ? '✉️ ' + escapeHtml(lead.email) : (lang === 'ar' ? 'مفيش إيميل مسجل' : 'No email')}</p>
      </div>

      <div class="crm-card">
        <h3 class="crm-card-title">${lang === 'ar' ? 'تسجيل نشاط' : 'Log an activity'}</h3>
        <form id="customer-activity-form" class="crm-form-grid">
          <div class="crm-field"><label>${lang === 'ar' ? 'النوع' : 'Type'}</label>
            <select class="crm-select" name="activity_type">${ACTIVITY_TYPES.map((a) => `<option value="${a.key}">${escapeHtml(lang === 'ar' ? a.ar : a.en)}</option>`).join('')}</select>
          </div>
          <div class="crm-field"><label>${lang === 'ar' ? 'النتيجة' : 'Outcome'}</label><input class="crm-input" name="outcome" required /></div>
          <div class="crm-field"><label>${lang === 'ar' ? 'المتابعة القادمة' : 'Next follow-up'}</label><input type="datetime-local" class="crm-input" name="next_follow_up_at" /></div>
          <div class="crm-field" style="justify-content:flex-end"><button class="btn btn-primary" type="submit">${lang === 'ar' ? 'حفظ' : 'Save'}</button></div>
        </form>
      </div>
    </div>

    <div class="crm-card mb-16">
      <div class="flex-gap" style="justify-content:space-between;align-items:center;flex-wrap:wrap;gap:8px">
        <h3 class="crm-card-title" style="margin:0">${lang === 'ar' ? 'طلباته وعروض الأسعار' : 'Orders and quotes'}</h3>
        <a class="btn btn-sm btn-outline" href="./orders.html">${lang === 'ar' ? 'صفحة الطلبات' : 'Orders page'}</a>
      </div>
      <div id="customer-orders" style="margin-top:12px"><div class="crm-loading">${escapeHtml(t('common.loading', lang))}</div></div>
      <div id="customer-quotes" style="margin-top:12px"></div>
    </div>

    <div class="crm-card">
      <div class="flex-gap" style="justify-content:space-between;align-items:center;flex-wrap:wrap;gap:8px">
        <h3 class="crm-card-title" style="margin:0">${lang === 'ar' ? 'كل ما حدث مع العميل' : 'Everything that happened'}</h3>
        <button type="button" class="btn btn-sm btn-outline" id="timeline-order">${lang === 'ar' ? 'الأحدث أولًا' : 'Newest first'}</button>
      </div>
      <div id="customer-timeline" style="margin-top:14px"><div class="crm-loading">${escapeHtml(t('common.loading', lang))}</div></div>
    </div>`;

  // ---- their orders and quotes -------------------------------------------
  (async () => {
    const ordersEl = document.getElementById('customer-orders');
    const quotesEl = document.getElementById('customer-quotes');
    const supabase = getSupabaseClient();
    const money = (n) => formatCurrencyEGP(Number(n || 0), lang);
    const payLabel = (k) => ({ unpaid: 'لم يُدفع', partial: 'مدفوع جزء', paid: 'مدفوع', waived: 'معفي' }[k] || k || '');
    try {
      const [oRes, qRes] = await Promise.all([
        supabase.from('crm_orders').select('id, order_no, title, amount_charged, amount_paid, payment_status, order_date, partner:crm_partners(name)').eq('lead_id', leadId).is('deleted_at', null).order('order_date', { ascending: false }).limit(50),
        supabase.from('crm_quotes').select('id, quote_no, title, amount, status, valid_until').eq('lead_id', leadId).is('deleted_at', null).order('created_at', { ascending: false }).limit(50),
      ]);
      const orders = oRes.data || [];
      const quotes = qRes.data || [];
      ordersEl.innerHTML = orders.length
        ? `<div class="crm-table-wrap"><table class="crm-table"><thead><tr>
            <th>${lang === 'ar' ? 'الطلب' : 'Order'}</th><th>${lang === 'ar' ? 'المبلغ' : 'Amount'}</th>
            <th>${lang === 'ar' ? 'المدفوع' : 'Paid'}</th><th>${lang === 'ar' ? 'الحالة' : 'Status'}</th>
            <th>${lang === 'ar' ? 'الشريك' : 'Partner'}</th><th>${lang === 'ar' ? 'التاريخ' : 'Date'}</th></tr></thead>
            <tbody>${orders.map((o) => `<tr>
              <td><strong>${escapeHtml(o.order_no || '')}</strong><br/><small>${escapeHtml(o.title || '')}</small></td>
              <td>${escapeHtml(money(o.amount_charged))}</td><td>${escapeHtml(money(o.amount_paid))}</td>
              <td>${escapeHtml(payLabel(o.payment_status))}</td><td>${escapeHtml(o.partner?.name || '—')}</td>
              <td>${escapeHtml(o.order_date || '')}</td></tr>`).join('')}</tbody></table></div>`
        : `<p class="text-muted" style="margin:0">${lang === 'ar' ? 'مفيش طلبات للعميل ده لسه.' : 'No orders yet.'}</p>`;
      quotesEl.innerHTML = quotes.length
        ? `<div class="crm-table-wrap"><table class="crm-table"><thead><tr>
            <th>${lang === 'ar' ? 'العرض' : 'Quote'}</th><th>${lang === 'ar' ? 'المبلغ' : 'Amount'}</th>
            <th>${lang === 'ar' ? 'صالح لحد' : 'Valid until'}</th><th>${lang === 'ar' ? 'الحالة' : 'Status'}</th></tr></thead>
            <tbody>${quotes.map((q) => `<tr>
              <td><strong>${escapeHtml(q.quote_no || '')}</strong><br/><small>${escapeHtml(q.title || '')}</small></td>
              <td>${escapeHtml(money(q.amount))}</td><td>${escapeHtml(q.valid_until || '—')}</td>
              <td>${escapeHtml({ draft: 'مسودة', sent: 'متبعت', accepted: 'اتقبل', declined: 'مرفوض', expired: 'انتهت صلاحيته' }[q.status] || q.status || '')}</td></tr>`).join('')}</tbody></table></div>`
        : `<p class="text-muted" style="margin:0">${lang === 'ar' ? 'مفيش عروض أسعار للعميل ده.' : 'No quotes yet.'}</p>`;
    } catch (err) {
      ordersEl.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
    }
  })();

  // ---- timeline -----------------------------------------------------------
  let newestFirst = true;
  let events = [];

  function renderTimeline() {
    const el = document.getElementById('customer-timeline');
    if (!events.length) {
      el.innerHTML = `<div class="crm-empty">${lang === 'ar' ? 'لسه مفيش أحداث مسجلة للعميل ده' : 'No events recorded yet'}</div>`;
      return;
    }
    const list = newestFirst ? [...events].reverse() : events;
    el.innerHTML = `<ol class="cust-timeline">${list.map((e) => {
      const meta = KIND_META[e.kind] || KIND_META.audit;
      return `<li class="cust-event">
        <span class="cust-dot" style="background:${meta.color}">${meta.icon}</span>
        <div class="cust-body">
          <div class="flex-gap" style="gap:8px;flex-wrap:wrap;align-items:baseline">
            <strong>${escapeHtml(localizeToken(e.title, lang))}</strong>
            <span class="crm-pill" style="font-size:11px">${escapeHtml(lang === 'ar' ? meta.ar : meta.en)}</span>
            ${e.amount_egp ? `<span class="crm-pill" style="font-size:11px">${escapeHtml(formatCurrencyEGP(e.amount_egp, lang))}</span>` : ''}
          </div>
          ${e.body ? `<div class="text-muted" style="margin-top:2px">${escapeHtml(localizeBody(e.body, lang))}</div>` : ''}
          <small class="text-muted">${escapeHtml(formatDateTime(e.event_at, lang))}${e.actor_name ? ` · ${escapeHtml(e.actor_name)}` : ''}</small>
        </div>
      </li>`;
    }).join('')}</ol>`;
  }

  async function loadTimeline() {
    try {
      const { data, error } = await supabase.rpc('crm_customer_timeline', { p_lead_id: leadId });
      if (error) throw error;
      events = (data || []).map((r) => ({ ...r }));
    } catch (err) {
      if (!isMissingDbFeature(err)) {
        document.getElementById('customer-timeline').innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
        return;
      }
      // Fallback: assemble the same timeline from the tables that already exist,
      // so the page is useful before the database upgrade is applied.
      const [acts, hist] = await Promise.all([
        supabase.from('crm_activities').select('*, staff:crm_staff!crm_activities_staff_id_fkey(id, full_name)')
          .eq('lead_id', leadId).order('activity_date', { ascending: true }),
        supabase.from('crm_stage_history').select('*, actor:crm_staff!crm_stage_history_changed_by_fkey(id, full_name)')
          .eq('lead_id', leadId).order('changed_at', { ascending: true }),
      ]);
      const built = [];
      built.push({
        event_at: lead.created_at, kind: 'created',
        title: lang === 'ar' ? 'تسجيل العميل في النظام' : 'Customer created',
        body: lead.notes || '', actor_name: '', amount_egp: null,
      });
      (hist.data || []).forEach((h) => built.push({
        event_at: h.changed_at, kind: 'stage',
        title: `${lang === 'ar' ? 'المرحلة' : 'Stage'}: ${labelOf(PIPELINE_STAGES, h.from_stage, lang)} ← ${labelOf(PIPELINE_STAGES, h.to_stage, lang)}`,
        body: '', actor_name: h.actor?.full_name || '', amount_egp: null,
      }));
      (acts.data || []).forEach((a) => built.push({
        event_at: a.activity_date, kind: 'activity',
        title: labelOf(ACTIVITY_TYPES, a.activity_type, lang),
        body: a.outcome || '', actor_name: a.staff?.full_name || '', amount_egp: null,
      }));
      requests.forEach((r) => built.push({
        event_at: r.created_at, kind: 'request',
        title: r.title || '', body: `${labelOf(REQUEST_TYPES, r.request_type, lang)} · ${r.status}`,
        actor_name: '', amount_egp: r.estimated_amount_egp,
      }));
      tasks.forEach((x) => built.push({
        event_at: x.created_at, kind: 'task',
        title: x.title || '', body: labelOf(TASK_STATUSES, x.status, lang),
        actor_name: x.assignee?.full_name || '', amount_egp: null,
      }));
      events = built.filter((e) => e.event_at).sort((a, b) => new Date(a.event_at) - new Date(b.event_at));
    }
    renderTimeline();
  }

  document.getElementById('timeline-order')?.addEventListener('click', (e) => {
    newestFirst = !newestFirst;
    e.target.textContent = newestFirst
      ? (lang === 'ar' ? 'الأحدث أولًا' : 'Newest first')
      : (lang === 'ar' ? 'الأقدم أولًا' : 'Oldest first');
    renderTimeline();
  });

  document.getElementById('customer-activity-form')?.addEventListener('submit', async (e) => {
    e.preventDefault();
    const fd = new FormData(e.target);
    await withSubmitLock('cust-act', e.target.querySelector('button[type="submit"]'), async () => {
      try {
        const { error } = await supabase.from('crm_activities').insert({
          lead_id: leadId,
          staff_id: currentStaff?.id || null,
          activity_type: fd.get('activity_type'),
          outcome: fd.get('outcome'),
          next_follow_up_at: fd.get('next_follow_up_at') ? new Date(fd.get('next_follow_up_at')).toISOString() : null,
        });
        if (error) throw error;
        if (fd.get('next_follow_up_at')) {
          await supabase.from('crm_leads')
            .update({ follow_up_date: new Date(fd.get('next_follow_up_at')).toISOString() })
            .eq('id', leadId);
        }
        showToast(lang === 'ar' ? 'تم تسجيل النشاط' : 'Activity logged', 'success');
        e.target.reset();
        await loadTimeline();
      } catch (err) { showToast(err.message, 'error'); }
    });
  });

  const openComm = () => openCommModal({ lead, lang, staffId: currentStaff?.id, onLogged: () => loadTimeline() });
  document.getElementById('cust-wa')?.addEventListener('click', openComm);
  document.getElementById('cust-mail')?.addEventListener('click', openComm);

  document.getElementById('customer-owner')?.addEventListener('change', async (e) => {
    try {
      const { error } = await supabase.from('crm_leads').update({ assigned_to: e.target.value || null }).eq('id', leadId);
      if (error) throw error;
      showToast(lang === 'ar' ? 'تم تغيير المسؤول' : 'Owner changed', 'success');
      window.location.reload();
    } catch (err) { showToast(err.message, 'error'); }
  });

  document.getElementById('customer-key-toggle')?.addEventListener('click', async () => {
    const next = !lead.is_key_account;
    try {
      const { error } = await supabase.from('crm_leads').update({ is_key_account: next }).eq('id', leadId);
      if (error) throw error;
      showToast(next
        ? (lang === 'ar' ? 'تم تعليمه كعميل كبير' : 'Marked as a key account')
        : (lang === 'ar' ? 'تم إلغاء تعليم العميل الكبير' : 'Key account cleared'), 'success');
      window.location.reload();
    } catch (err) { showToast(err.message, 'error'); }
  });

  await loadTimeline();
}
