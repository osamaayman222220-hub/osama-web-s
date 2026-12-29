/**
 * CARAK CRM - one employee's work page (staff-work.html?id=...)
 * Read-only: what they are working on now, what they have done, what is left,
 * and their target progress. Every number comes from the live tables.
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { PIPELINE_STAGES, ACTIVITY_TYPES, TASK_STATUSES, TASK_PRIORITIES, STAFF_ROLES, APPROVAL_TYPES } from './config.js';
import { labelOf, t } from './i18n.js?v=2';
import { escapeHtml, formatCurrencyEGP, formatDateTime, showToast } from './app.js';

const STALE_DAYS = 14;
const CLOSED_WINDOW_DAYS = 30;

function daysAgo(iso) {
  if (!iso) return null;
  return Math.floor((Date.now() - new Date(iso).getTime()) / 86400000);
}

export async function mountStaffWorkPage(ctx) {
  const { lang } = ctx;
  const params = new URLSearchParams(window.location.search);
  const staffId = params.get('id');
  const root = document.getElementById('staff-work-root');

  if (!staffId) {
    root.innerHTML = `<div class="crm-alert crm-alert-warning">${lang === 'ar' ? 'لم يتم تحديد الموظف.' : 'No staff member selected.'}</div>`;
    return;
  }
  if (!isSupabaseConfigured()) {
    root.innerHTML = `<div class="crm-empty">${escapeHtml(t('common.notConnectedTitle', lang))}</div>`;
    return;
  }

  const supabase = getSupabaseClient();
  const since = new Date(Date.now() - CLOSED_WINDOW_DAYS * 86400000).toISOString();

  try {
    const [staffRes, leadsRes, actsRes, histRes, tasksRes, apvRes, tgtRes] = await Promise.all([
      supabase.from('crm_staff').select('id, full_name, role, email, phone, staff_code, is_active, manager:manager_id(full_name)').eq('id', staffId).maybeSingle(),
      supabase.from('crm_leads').select('id, name, phone, stage, follow_up_date, assigned_to, deleted_at').eq('assigned_to', staffId).is('deleted_at', null),
      supabase.from('crm_activities').select('id, lead_id, activity_type, outcome, activity_date, lead:crm_leads(name)')
        .eq('staff_id', staffId).order('activity_date', { ascending: false }).limit(120),
      supabase.from('crm_stage_history').select('id, lead_id, from_stage, to_stage, changed_at, lead:crm_leads(name)')
        .eq('changed_by', staffId).order('changed_at', { ascending: false }).limit(120),
      supabase.from('crm_tasks').select('id, title, status, priority, due_date, lead_id').eq('assigned_to', staffId).in('status', ['pending', 'in_progress']).is('deleted_at', null).order('due_date'),
      supabase.from('crm_approval_requests').select('id, title, request_type, status, created_at').eq('requested_by', staffId).eq('status', 'pending').order('created_at', { ascending: false }),
      supabase.from('crm_v_targets_progress').select('*').eq('staff_id', staffId).order('period_start', { ascending: false }).limit(1),
    ]);

    const staff = staffRes.data;
    if (!staff) {
      root.innerHTML = `<div class="crm-alert crm-alert-warning">${lang === 'ar' ? 'الموظف غير موجود.' : 'Staff member not found.'}</div>`;
      return;
    }

    const leads = leadsRes.data || [];
    const acts = actsRes.data || [];
    const hist = histRes.data || [];
    const tasks = tasksRes.data || [];
    const apvs = apvRes.data || [];
    const target = (tgtRes.data || [])[0] || null;

    const lastTouch = new Map();
    acts.forEach((a) => {
      if (a.lead_id && !lastTouch.has(a.lead_id)) lastTouch.set(a.lead_id, a.activity_date);
    });

    const openLeads = leads.filter((l) => !['converted', 'lost'].includes(l.stage));
    const closedLeads = leads.filter((l) => l.stage === 'converted');
    const convertedInWindow = hist.filter((h) => h.to_stage === 'converted' && new Date(h.changed_at) >= new Date(since));
    const staleLeads = openLeads.filter((l) => {
      const d = daysAgo(lastTouch.get(l.id) || l.follow_up_date);
      return d === null || d >= STALE_DAYS;
    });
    const overdueTasks = tasks.filter((x) => new Date(x.due_date) < new Date());

    const stageChip = (stage) => {
      const s = PIPELINE_STAGES.find((x) => x.key === stage);
      return `<span class="crm-pill" style="background:${s?.color || 'var(--muted)'};color:#fff;font-size:11px">${escapeHtml(labelOf(PIPELINE_STAGES, stage, lang))}</span>`;
    };

    const achievement = target ? Math.round(Number(target.achievement_pct || 0)) : null;
    const barColor = achievement === null ? 'var(--muted)' : achievement >= 100 ? 'var(--success)' : achievement >= 60 ? 'var(--warning)' : 'var(--danger)';

    root.innerHTML = `
      <div class="crm-card mb-16">
        <div class="flex-gap" style="justify-content:space-between;align-items:flex-start;gap:12px;flex-wrap:wrap">
          <div>
            <h2 style="margin:0 0 4px;font-size:21px">${escapeHtml(staff.full_name)}
              ${staff.staff_code ? `<span class="crm-pill" style="font-size:11px;vertical-align:middle">${escapeHtml(staff.staff_code)}</span>` : ''}
            </h2>
            <div class="text-muted" style="font-size:13px">
              ${escapeHtml(labelOf(STAFF_ROLES, staff.role, lang))}
              ${staff.manager?.full_name ? ` · ${lang === 'ar' ? 'المدير:' : 'Manager:'} ${escapeHtml(staff.manager.full_name)}` : ''}
              ${staff.is_active ? '' : ` · <span class="text-danger">${lang === 'ar' ? 'معطل' : 'Disabled'}</span>`}
            </div>
          </div>
          <a class="btn btn-sm btn-outline" href="./staff.html">${lang === 'ar' ? 'كل الموظفين' : 'All staff'}</a>
        </div>
      </div>

      <div class="crm-grid crm-grid-4 mb-16">
        <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'عملاء شغال عليهم' : 'Working on'}</div><div class="crm-kpi-value">${openLeads.length}</div></div>
        <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? `صفقات مقفولة (${CLOSED_WINDOW_DAYS} يوم)` : 'Closed (30d)'}</div><div class="crm-kpi-value text-success">${convertedInWindow.length}</div></div>
        <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'مهام مفتوحة' : 'Open tasks'}</div><div class="crm-kpi-value">${tasks.length}</div></div>
        <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? `بدون تواصل ${STALE_DAYS} يوم` : `No touch ${STALE_DAYS}d`}</div><div class="crm-kpi-value text-danger">${staleLeads.length}</div></div>
      </div>

      <div class="crm-card mb-16">
        <h3 class="crm-card-title">${lang === 'ar' ? 'التقدم مقابل الهدف' : 'Progress against target'}</h3>
        ${target ? `
          <div class="flex-gap" style="justify-content:space-between;margin-bottom:8px;flex-wrap:wrap;gap:8px">
            <span class="text-muted">${target.period_start} → ${target.period_end}</span>
            <strong>${achievement}%</strong>
          </div>
          <div class="crm-progress-wrap"><div class="crm-progress-fill" style="width:${Math.min(100, achievement)}%;background:${barColor}"></div></div>
          <div class="crm-grid crm-grid-4" style="margin-top:12px">
            <div><small class="text-muted">${lang === 'ar' ? 'التواصل' : 'Contacts'}</small><div><strong>${target.actual_contacts}</strong> / ${target.target_contacts}</div></div>
            <div><small class="text-muted">${lang === 'ar' ? 'عملاء جدد' : 'New leads'}</small><div><strong>${target.actual_new_leads}</strong> / ${target.target_new_leads}</div></div>
            <div><small class="text-muted">${lang === 'ar' ? 'تحويلات' : 'Conversions'}</small><div><strong>${target.actual_conversions}</strong> / ${target.target_conversions}</div></div>
            <div><small class="text-muted">${lang === 'ar' ? 'الإيراد' : 'Revenue'}</small><div><strong>${escapeHtml(formatCurrencyEGP(target.actual_revenue_egp, lang))}</strong><br/><small class="text-muted">${lang === 'ar' ? 'الهدف' : 'Target'} ${escapeHtml(formatCurrencyEGP(target.target_revenue_egp, lang))}</small></div></div>
          </div>`
        : `<div class="crm-empty">${lang === 'ar' ? 'مفيش هدف متسجل للشهر الحالي' : 'No target for the current period'}</div>`}
      </div>

      <div class="crm-grid crm-grid-2 mb-16">
        <div class="crm-card">
          <h3 class="crm-card-title">${lang === 'ar' ? 'شغال على إيه دلوقتي' : 'Working on now'}</h3>
          ${openLeads.length ? `<ul class="sw-list">${openLeads.slice(0, 12).map((l) => {
            const touch = lastTouch.get(l.id);
            return `<li>
              <div class="flex-gap" style="justify-content:space-between;gap:8px;flex-wrap:wrap">
                <a href="./customer.html?id=${escapeHtml(l.id)}"><strong>${escapeHtml(l.name)}</strong></a>
                ${stageChip(l.stage)}
              </div>
              <small class="text-muted">${escapeHtml(l.phone)} · ${lang === 'ar' ? 'آخر تواصل:' : 'Last touch:'} ${touch ? escapeHtml(formatDateTime(touch, lang)) : (lang === 'ar' ? 'مفيش' : 'none')}
              ${l.follow_up_date ? ` · ${lang === 'ar' ? 'متابعة:' : 'Follow-up:'} ${escapeHtml(formatDateTime(l.follow_up_date, lang))}` : ''}</small>
            </li>`;
          }).join('')}</ul>` : `<div class="crm-empty">${lang === 'ar' ? 'مفيش عملاء مفتوحة' : 'No open leads'}</div>`}
        </div>

        <div class="crm-card">
          <h3 class="crm-card-title">${lang === 'ar' ? 'عمل إيه' : 'What they have done'}</h3>
          ${acts.length || hist.length ? `<ul class="sw-list">
            ${acts.slice(0, 6).map((a) => `<li><strong>${escapeHtml(labelOf(ACTIVITY_TYPES, a.activity_type, lang))}</strong>
              <div class="text-muted">${escapeHtml(a.outcome || '')}</div>
              <small class="text-muted">${escapeHtml(a.lead?.name || '')} · ${escapeHtml(formatDateTime(a.activity_date, lang))}</small></li>`).join('')}
            ${hist.slice(0, 5).map((h) => `<li><strong>${escapeHtml(labelOf(PIPELINE_STAGES, h.from_stage, lang))} ← ${escapeHtml(labelOf(PIPELINE_STAGES, h.to_stage, lang))}</strong>
              <div class="text-muted">${escapeHtml(h.lead?.name || '')}</div>
              <small class="text-muted">${escapeHtml(formatDateTime(h.changed_at, lang))}</small></li>`).join('')}
          </ul>` : `<div class="crm-empty">${lang === 'ar' ? 'مفيش نشاط مسجل' : 'No activity recorded'}</div>`}
          ${closedLeads.length ? `<p class="text-muted" style="margin-top:10px">${lang === 'ar' ? 'إجمالي العملاء المحولين:' : 'Total converted:'} <strong>${closedLeads.length}</strong></p>` : ''}
        </div>
      </div>

      <div class="crm-grid crm-grid-2 mb-16">
        <div class="crm-card">
          <h3 class="crm-card-title">${lang === 'ar' ? 'فاضل إيه' : 'What is left'}</h3>
          ${tasks.length ? `<ul class="sw-list">${tasks.map((x) => `<li>
            <div class="flex-gap" style="justify-content:space-between;gap:8px;flex-wrap:wrap">
              <strong>${escapeHtml(x.title)}</strong>
              <span class="crm-pill" style="font-size:11px">${escapeHtml(labelOf(TASK_PRIORITIES, x.priority, lang))}</span>
            </div>
            <small class="text-muted">${escapeHtml(formatDateTime(x.due_date, lang))} · ${escapeHtml(labelOf(TASK_STATUSES, x.status, lang))}
            ${new Date(x.due_date) < new Date() ? ` · <span class="text-danger">${lang === 'ar' ? 'متأخرة' : 'overdue'}</span>` : ''}</small>
          </li>`).join('')}</ul>` : `<div class="crm-empty">${lang === 'ar' ? 'مفيش مهام مفتوحة' : 'No open tasks'}</div>`}
          ${overdueTasks.length ? `<p class="text-danger" style="margin-top:10px">${lang === 'ar' ? `منها ${overdueTasks.length} متأخرة` : `${overdueTasks.length} overdue`}</p>` : ''}
        </div>

        <div class="crm-card">
          <h3 class="crm-card-title">${lang === 'ar' ? 'طلبات بانتظار المدير' : 'Waiting for approval'}</h3>
          ${apvs.length ? `<ul class="sw-list">${apvs.map((a) => `<li>
            <strong>${escapeHtml(a.title)}</strong>
            <div class="text-muted">${escapeHtml(labelOf(APPROVAL_TYPES, a.request_type, lang))}</div>
            <small class="text-muted">${escapeHtml(formatDateTime(a.created_at, lang))}</small>
          </li>`).join('')}</ul>` : `<div class="crm-empty">${lang === 'ar' ? 'مفيش طلبات معلقة' : 'Nothing pending'}</div>`}
          ${staleLeads.length ? `<p class="text-muted" style="margin-top:12px">${lang === 'ar'
            ? `${staleLeads.length} عميل من غير تواصل من ${STALE_DAYS} يوم — محتاجين متابعة`
            : `${staleLeads.length} customers with no touch in ${STALE_DAYS} days`}</p>
            <ul class="sw-list">${staleLeads.slice(0, 5).map((l) => `<li><a href="./customer.html?id=${escapeHtml(l.id)}">${escapeHtml(l.name)}</a>
              <small class="text-muted"> · ${lastTouch.get(l.id) ? escapeHtml(formatDateTime(lastTouch.get(l.id), lang)) : (lang === 'ar' ? 'من غير تواصل' : 'never touched')}</small></li>`).join('')}</ul>` : ''}
        </div>
      </div>`;
  } catch (err) {
    root.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
    showToast(err.message, 'error');
  }
}
