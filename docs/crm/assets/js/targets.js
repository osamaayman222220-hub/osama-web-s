/**
 * CARAK CRM - Staff Targets & Performance (targets.html)
 * The manager sets a target per staff member per period; everyone sees
 * actual against target from the same screen.
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { TARGET_PERIODS, STAFF_ROLES } from './config.js';
import { labelOf, t } from './i18n.js?v=2';
import { escapeHtml, formatCurrencyEGP, showToast, withSubmitLock } from './app.js';
import { hasRolePermission } from './permissions.js';
import { isMissingDbFeature, dbUpgradeNoticeHtml } from './feature-gate.js';

function monthBounds(monthValue) {
  const base = monthValue ? new Date(`${monthValue}-01T00:00:00`) : new Date();
  const start = new Date(base.getFullYear(), base.getMonth(), 1);
  const end = new Date(base.getFullYear(), base.getMonth() + 1, 0);
  const iso = (d) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
  return { start: iso(start), end: iso(end) };
}

function pct(actual, target) {
  if (!target || target <= 0) return null;
  return Math.round((Number(actual || 0) / Number(target)) * 100);
}

function barHtml(percent) {
  if (percent === null) return '<span class="text-muted">—</span>';
  const width = Math.max(0, Math.min(100, percent));
  const color = percent >= 100 ? 'var(--success)' : percent >= 60 ? 'var(--warning)' : 'var(--danger)';
  return `<div class="crm-progress-wrap" style="min-width:110px">
      <div class="crm-progress-fill" style="width:${width}%;background:${color}"></div>
    </div>
    <small class="text-muted">${percent}%</small>`;
}

export async function mountTargetsPage(ctx) {
  const { lang, currentStaff } = ctx;
  const canManage = hasRolePermission(currentStaff, 'targets.manage');
  const formCard = document.getElementById('target-form-card');
  const listEl = document.getElementById('targets-list');
  const kpiEl = document.getElementById('targets-kpis');
  const monthInput = document.getElementById('targets-month');

  const now = new Date();
  const defaultMonth = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`;
  monthInput.value = defaultMonth;

  TARGET_PERIODS.forEach((p) => {
    document.getElementById('target-period').insertAdjacentHTML(
      'beforeend',
      `<option value="${p.key}">${escapeHtml(lang === 'ar' ? p.ar : p.en)}</option>`
    );
  });

  if (!isSupabaseConfigured()) {
    listEl.innerHTML = `<div class="crm-empty">${escapeHtml(t('common.notConnectedTitle', lang))}</div>`;
    return;
  }

  if (!canManage && formCard) formCard.hidden = true;

  const supabase = getSupabaseClient();
  let staffList = [];

  async function loadStaff() {
    const { data, error } = await supabase
      .from('crm_staff')
      .select('id, full_name, role, is_active')
      .eq('is_active', true)
      .order('full_name');
    if (error) throw error;
    staffList = data || [];
    const sel = document.getElementById('target-staff');
    sel.innerHTML = '';
    staffList.forEach((s) => {
      sel.insertAdjacentHTML(
        'beforeend',
        `<option value="${escapeHtml(s.id)}">${escapeHtml(s.full_name)}</option>`
      );
    });
  }

  async function load() {
    listEl.innerHTML = `<div class="crm-loading">${escapeHtml(t('common.loading', lang))}</div>`;
    const { start, end } = monthBounds(monthInput.value);
    try {
      const { data, error } = await supabase
        .from('crm_v_targets_progress')
        .select('*')
        .gte('period_end', start)
        .lte('period_start', end)
        .order('period_start', { ascending: false });
      if (error) throw error;
      const rows = data || [];

      const withTargets = new Map(rows.map((r) => [String(r.staff_id), r]));
      const percents = rows.map((r) => Number(r.achievement_pct || 0));
      const avg = percents.length ? Math.round(percents.reduce((a, b) => a + b, 0) / percents.length) : 0;
      const onTrack = rows.filter((r) => Number(r.achievement_pct || 0) >= 100).length;
      const behind = rows.length - onTrack;

      kpiEl.innerHTML = `
        <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'موظفين لهم هدف' : 'Staff with a target'}</div><div class="crm-kpi-value">${rows.length}</div></div>
        <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'متوسط الإنجاز' : 'Average achievement'}</div><div class="crm-kpi-value">${avg}%</div></div>
        <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'وصلوا الهدف' : 'On target'}</div><div class="crm-kpi-value text-success">${onTrack}</div></div>
        <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${lang === 'ar' ? 'متأخرين' : 'Behind'}</div><div class="crm-kpi-value text-danger">${behind}</div></div>`;

      if (!rows.length) {
        listEl.innerHTML = `<div class="crm-empty">${lang === 'ar'
          ? 'مفيش أهداف متسجلة للشهر ده. حدّد هدف لكل موظف من الفورم فوق.'
          : 'No targets for this month yet. Set one per staff member above.'}</div>`;
        return;
      }

      listEl.innerHTML = `
        <div class="crm-table-wrap"><table class="crm-table">
          <thead><tr>
            <th>${lang === 'ar' ? 'الموظف' : 'Staff'}</th>
            <th>${lang === 'ar' ? 'التواصل' : 'Contacts'}</th>
            <th>${lang === 'ar' ? 'عملاء جدد' : 'New leads'}</th>
            <th>${lang === 'ar' ? 'تحويلات' : 'Conversions'}</th>
            <th>${lang === 'ar' ? 'إيراد' : 'Revenue'}</th>
            <th>${lang === 'ar' ? 'الإنجاز' : 'Achievement'}</th>
            <th></th>
          </tr></thead>
          <tbody>
            ${rows.map((r) => {
              const a = Number(r.achievement_pct || 0);
              const chip = a >= 100
                ? `<span class="crm-pill" style="background:var(--success);color:#fff">${lang === 'ar' ? 'في المسار' : 'On track'}</span>`
                : `<span class="crm-pill" style="background:var(--warning);color:#111">${lang === 'ar' ? 'متأخر' : 'Behind'}</span>`;
              return `<tr>
                <td><strong>${escapeHtml(r.staff_name)}</strong><br/><small class="text-muted">${escapeHtml(labelOf(STAFF_ROLES, r.staff_role, lang))} · ${r.period_start} → ${r.period_end}</small></td>
                <td>${r.actual_contacts} / ${r.target_contacts}</td>
                <td>${r.actual_new_leads} / ${r.target_new_leads}</td>
                <td>${r.actual_conversions} / ${r.target_conversions}</td>
                <td>${escapeHtml(formatCurrencyEGP(r.actual_revenue_egp, lang))}<br/><small class="text-muted">${lang === 'ar' ? 'الهدف' : 'Target'} ${escapeHtml(formatCurrencyEGP(r.target_revenue_egp, lang))}</small></td>
                <td>${barHtml(a)} ${chip}</td>
                <td>${canManage ? `<button type="button" class="btn btn-sm btn-outline tgt-edit" data-staff="${escapeHtml(r.staff_id)}" data-start="${r.period_start}" data-end="${r.period_end}">${lang === 'ar' ? 'تعديل' : 'Edit'}</button>` : ''}</td>
              </tr>`;
            }).join('')}
          </tbody>
        </table></div>`;

      listEl.querySelectorAll('.tgt-edit').forEach((btn) => {
        btn.addEventListener('click', () => {
          const row = rows.find((r) => String(r.staff_id) === btn.dataset.staff && r.period_start === btn.dataset.start);
          if (!row) return;
          document.getElementById('target-staff').value = row.staff_id;
          document.getElementById('target-contacts').value = row.target_contacts;
          document.getElementById('target-new-leads').value = row.target_new_leads;
          document.getElementById('target-conversions').value = row.target_conversions;
          document.getElementById('target-revenue').value = row.target_revenue_egp;
          document.getElementById('target-note').value = '';
          monthInput.value = String(row.period_start).slice(0, 7);
          window.scrollTo({ top: 0, behavior: 'smooth' });
        });
      });
    } catch (err) {
      if (isMissingDbFeature(err)) {
        kpiEl.innerHTML = '';
        listEl.innerHTML = dbUpgradeNoticeHtml(lang);
        return;
      }
      listEl.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
    }
  }

  try {
    await loadStaff();
  } catch (err) {
    listEl.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
    return;
  }

  document.getElementById('targets-month').addEventListener('change', load);

  document.getElementById('target-form')?.addEventListener('submit', async (e) => {
    e.preventDefault();
    const fd = new FormData(e.target);
    const { start, end } = monthBounds(monthInput.value);
    await withSubmitLock('target-save', e.target.querySelector('button[type="submit"]'), async () => {
      try {
        const { error } = await supabase.from('crm_staff_targets').upsert(
          {
            staff_id: fd.get('staff_id'),
            period_start: start,
            period_end: end,
            target_contacts: Number(fd.get('target_contacts') || 0),
            target_new_leads: Number(fd.get('target_new_leads') || 0),
            target_conversions: Number(fd.get('target_conversions') || 0),
            target_revenue_egp: Number(fd.get('target_revenue_egp') || 0),
            note: fd.get('note') || null,
            created_by: currentStaff?.id || null,
          },
          { onConflict: 'staff_id,period_start,period_end' }
        );
        if (error) throw error;
        showToast(lang === 'ar' ? 'تم حفظ الهدف' : 'Target saved', 'success');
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
