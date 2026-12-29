/**
 * CARAK CRM - Tasks & Alerts Service & Page Controller (tasks.html)
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { TASK_STATUSES, TASK_PRIORITIES } from './config.js';
import { labelOf, t } from './i18n.js?v=2';
import { escapeHtml, formatDateTime, showToast, withSubmitLock } from './app.js';

export const tasksService = {
  async list() {
    const supabase = getSupabaseClient();
    const { data, error } = await supabase
      .from('crm_tasks')
      .select('*, assignee:crm_staff!crm_tasks_assigned_to_fkey(id, full_name), lead:crm_leads(id, name)')
      .order('due_date', { ascending: true });
    if (error) throw error;
    return data || [];
  },

  async create(payload) {
    const supabase = getSupabaseClient();
    const { data, error } = await supabase.from('crm_tasks').insert(payload).select().single();
    if (error) throw error;
    return data;
  },

  async updateStatus(id, status) {
    const supabase = getSupabaseClient();
    const { data, error } = await supabase.from('crm_tasks').update({ status }).eq('id', id).select().single();
    if (error) throw error;
    return data;
  },
};

export async function mountTasksPage(ctx) {
  const { lang } = ctx;
  const priSel = document.getElementById('task-priority');
  const staffSel = document.getElementById('task-assignee');
  const leadSel = document.getElementById('task-lead');
  const listEl = document.getElementById('tasks-list');

  TASK_PRIORITIES.forEach((p) => priSel.insertAdjacentHTML('beforeend', `<option value="${p.key}" ${p.key === 'medium' ? 'selected' : ''}>${escapeHtml(lang === 'ar' ? p.ar : p.en)}</option>`));

  if (!isSupabaseConfigured()) {
    listEl.innerHTML = `<div class="crm-empty">${escapeHtml(t('common.notConnectedTitle', lang))}</div>`;
    return;
  }

  try {
    const supabase = getSupabaseClient();
    const [tasks, staffRes, leadsRes] = await Promise.all([
      tasksService.list(),
      supabase.from('crm_staff').select('id, full_name').eq('is_active', true),
      supabase.from('crm_leads').select('id, name').limit(100),
    ]);

    (staffRes.data || []).forEach((s) => staffSel.insertAdjacentHTML('beforeend', `<option value="${escapeHtml(s.id)}">${escapeHtml(s.full_name)}</option>`));
    (leadsRes.data || []).forEach((l) => leadSel.insertAdjacentHTML('beforeend', `<option value="${escapeHtml(l.id)}">${escapeHtml(l.name)}</option>`));

    const now = new Date();
    const todayStr = now.toISOString().slice(0, 10);
    const todayCount = tasks.filter((x) => (x.due_date || '').slice(0, 10) === todayStr).length;
    const overdueCount = tasks.filter((x) => ['pending', 'in_progress'].includes(x.status) && new Date(x.due_date) < now).length;
    document.getElementById('kpi-total-tasks').textContent = String(tasks.length);
    const todayEl = document.getElementById('kpi-today-tasks');
    if (todayEl) todayEl.textContent = String(todayCount);
    document.getElementById('kpi-overdue-tasks').textContent = String(overdueCount);

    listEl.innerHTML = tasks.length
      ? `<div class="crm-table-wrap"><table class="crm-table"><thead><tr><th>${lang === 'ar' ? 'المهمة' : 'Task'}</th><th>${lang === 'ar' ? 'المسؤول' : 'Assignee'}</th><th>${lang === 'ar' ? 'الاستحقاق' : 'Due'}</th><th>${lang === 'ar' ? 'الأولوية' : 'Priority'}</th><th>${lang === 'ar' ? 'الحالة' : 'Status'}</th></tr></thead><tbody>
        ${tasks.map((tk) => `<tr>
          <td><strong>${escapeHtml(tk.title)}</strong></td>
          <td>${escapeHtml(tk.assignee?.full_name || '—')}</td>
          <td>${escapeHtml(formatDateTime(tk.due_date, lang))}</td>
          <td>${escapeHtml(labelOf(TASK_PRIORITIES, tk.priority, lang))}</td>
          <td><select class="crm-select task-st" data-id="${escapeHtml(tk.id)}">${TASK_STATUSES.map((st) => `<option value="${st.key}" ${tk.status === st.key ? 'selected' : ''}>${escapeHtml(lang === 'ar' ? st.ar : st.en)}</option>`).join('')}</select></td>
        </tr>`).join('')}
      </tbody></table></div>`
      : `<div class="crm-empty">${escapeHtml(t('common.noData', lang))}</div>`;

    listEl.querySelectorAll('.task-st').forEach((sel) => {
      sel.addEventListener('change', async (e) => {
        try {
          await tasksService.updateStatus(sel.dataset.id, e.target.value);
          showToast(lang === 'ar' ? 'تم تحديث المهمة' : 'Task updated', 'success');
        } catch (err) { showToast(err.message, 'error'); }
      });
    });

    document.getElementById('task-form').addEventListener('submit', async (e) => {
      e.preventDefault();
      const fd = new FormData(e.target);
      await withSubmitLock('task-add', e.target.querySelector('button[type="submit"]'), async () => {
        try {
          await tasksService.create({
            title: fd.get('title'),
            assigned_to: fd.get('assigned_to'),
            lead_id: fd.get('lead_id') || null,
            due_date: new Date(fd.get('due_date')).toISOString(),
            priority: fd.get('priority'),
          });
          showToast(lang === 'ar' ? 'تمت إضافة المهمة' : 'Task created', 'success');
          window.location.reload();
        } catch (err) { showToast(err.message, 'error'); }
      });
    });
  } catch (err) {
    listEl.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
  }
}
