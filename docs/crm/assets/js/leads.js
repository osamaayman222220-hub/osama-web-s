/**
 * CARAK CRM - Leads Service & Page Controllers (leads.html, add-lead.html, lead-details.html)
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { CRM_CONFIG, PIPELINE_STAGES, LEAD_TYPES, LEAD_SOURCES, ACTIVITY_TYPES, REQUEST_TYPES } from './config.js';
import { normalizePhone, validateLeadPayload } from './validation.js';
import { labelOf, t } from './i18n.js?v=2';
import { escapeHtml, formatCurrencyEGP, formatDateTime, showToast, withSubmitLock } from './app.js';
import { openExcelImporterModal } from './excel-importer.js';
import { hasRolePermission } from './permissions.js';
import { openCommModal, commButtonsHtml } from './comm.js?v=2';
import { exportToExcel } from './exporter.js';

export const leadsService = {
  async list({
    search = '', stage = '', type = '', source = '', area = '',
    assignedTo = '', dateFrom = '', dateTo = '', keyOnly = false,
    sortBy = 'created_at', sortAsc = false,
    page = 1, pageSize = CRM_CONFIG.defaultPageSize,
  } = {}) {
    const supabase = getSupabaseClient();
    const from = (page - 1) * pageSize;
    const to = from + pageSize - 1;

    let query = supabase
      .from('crm_leads')
      .select('*, assignee:crm_staff!crm_leads_assigned_to_fkey(id, full_name, role)', { count: 'exact' })
      .is('deleted_at', null)
      .eq('record_kind', 'customer');

    if (search.trim()) {
      const q = search.trim();
      const norm = normalizePhone(q);
      const orParts = [`name.ilike.%${q}%`, `phone.ilike.%${q}%`, `area.ilike.%${q}%`, `car_model.ilike.%${q}%`];
      if (norm.length >= 4) orParts.push(`normalized_phone.ilike.%${norm}%`);
      query = query.or(orParts.join(','));
    }

    if (stage) query = query.eq('stage', stage);
    if (type) query = query.eq('type', type);
    if (source) query = query.eq('source', source);
    if (area) query = query.ilike('area', `%${area}%`);
    if (assignedTo) query = query.eq('assigned_to', assignedTo);
    if (keyOnly) query = query.eq('is_key_account', true);
    if (dateFrom) query = query.gte('created_at', dateFrom);
    if (dateTo) query = query.lte('created_at', `${dateTo}T23:59:59.999Z`);

    query = query.order(sortBy, { ascending: sortAsc }).range(from, to);
    const { data, error, count } = await query;
    if (error) throw error;
    return { data: data || [], count: count || 0 };
  },

  async getById(id) {
    const supabase = getSupabaseClient();
    const { data, error } = await supabase
      .from('crm_leads')
      .select('*, assignee:crm_staff!crm_leads_assigned_to_fkey(id, full_name, role, email)')
      .eq('id', id)
      .single();
    if (error) throw error;
    return data;
  },

  async findDuplicateByPhone(rawPhone, excludeId = null) {
    const normalized = normalizePhone(rawPhone);
    if (!normalized) return null;
    const supabase = getSupabaseClient();
    let query = supabase.from('crm_leads').select('id, name, phone, stage').eq('normalized_phone', normalized);
    if (excludeId) query = query.neq('id', excludeId);
    const { data, error } = await query.maybeSingle();
    if (error) throw error;
    return data;
  },

  async create(payload) {
    validateLeadPayload(payload);
    const normalized_phone = normalizePhone(payload.phone);
    const existing = await this.findDuplicateByPhone(payload.phone);
    if (existing) {
      throw new Error(`رقم الهاتف مسجل بالفعل للعميل: ${existing.name} (${existing.phone})`);
    }
    const supabase = getSupabaseClient();
    const { data, error } = await supabase
      .from('crm_leads')
      .insert({
        ...payload,
        normalized_phone,
        consent_at: payload.consent_given ? (payload.consent_at || new Date().toISOString()) : null,
      })
      .select()
      .single();
    if (error) throw error;
    return data;
  },

  async update(id, updates, expectedUpdatedAt = null) {
    if (updates.phone !== undefined) {
      updates.normalized_phone = normalizePhone(updates.phone);
      const existing = await this.findDuplicateByPhone(updates.phone, id);
      if (existing) throw new Error(`رقم الهاتف مسجل بالفعل للعميل: ${existing.name}`);
    }
    if (updates.stage === 'lost' && !String(updates.reason || '').trim()) {
      throw new Error('يجب إدخال سبب خسارة العميل قبل نقله إلى مرحلة Lost.');
    }
    const supabase = getSupabaseClient();

    // «تم التحويل» is money-bearing: without approval power the move becomes a
    // request for the manager instead of a change. The database enforces the
    // same rule in trg_crm_leads_stage_gate.
    if (updates.stage === 'converted') {
      const { data: canDecide } = await supabase.rpc('crm_has_permission', { p_permission: 'approvals.decide' });
      if (!canDecide) {
        const { data: pending } = await supabase
          .from('crm_approval_requests')
          .select('id')
          .eq('lead_id', id)
          .eq('request_type', 'lead_convert')
          .eq('status', 'pending')
          .maybeSingle();
        if (!pending) {
          const { error: reqErr } = await supabase.rpc('crm_request_approval', {
            p_request_type: 'lead_convert',
            p_lead_id: id,
            p_title: 'تحويل العميل إلى «تم التحويل»',
            p_details: null,
            p_payload: { stage: 'converted' },
            p_amount_egp: null,
          });
          if (reqErr) throw reqErr;
        }
        throw new Error('طلب التحويل اتبعت للمدير للموافقة. العميل مش هيتحول غير بعد الموافقة.');
      }
    }
    const { data, error } = await supabase.from('crm_leads').update(updates).eq('id', id).select().single();
    if (error) throw error;
    return data;
  },

  async getStageHistory(leadId) {
    const supabase = getSupabaseClient();
    const { data, error } = await supabase
      .from('crm_stage_history')
      .select('*, actor:crm_staff!crm_stage_history_changed_by_fkey(id, full_name, role)')
      .eq('lead_id', leadId)
      .order('changed_at', { ascending: false });
    if (error) throw error;
    return data || [];
  },

  async listActivities(leadId) {
    const supabase = getSupabaseClient();
    const { data, error } = await supabase
      .from('crm_activities')
      .select('*, staff:crm_staff!crm_activities_staff_id_fkey(id, full_name)')
      .eq('lead_id', leadId)
      .order('activity_date', { ascending: false });
    if (error) throw error;
    return data || [];
  },

  async createActivity(payload) {
    const supabase = getSupabaseClient();
    const { data, error } = await supabase.from('crm_activities').insert(payload).select().single();
    if (error) throw error;
    if (payload.next_follow_up_at && payload.lead_id) {
      await supabase.from('crm_leads').update({ follow_up_date: payload.next_follow_up_at }).eq('id', payload.lead_id);
    }
    return data;
  },

  async listRequests(leadId) {
    const supabase = getSupabaseClient();
    const { data, error } = await supabase
      .from('crm_lead_requests')
      .select('*')
      .eq('lead_id', leadId)
      .order('created_at', { ascending: false });
    if (error) throw error;
    return data || [];
  },

  async createRequest(payload) {
    const supabase = getSupabaseClient();
    const { data, error } = await supabase
      .from('crm_lead_requests')
      .insert({ ...payload, platform_commission_pct: 10.0 })
      .select()
      .single();
    if (error) throw error;
    return data;
  },
};

export async function mountLeadsPage(ctx) {
  const { lang, currentStaff } = ctx;
  const stageSel = document.getElementById('leads-stage');
  const typeSel = document.getElementById('leads-type');
  const sourceSel = document.getElementById('leads-source');
  const container = document.getElementById('leads-table-container');

  PIPELINE_STAGES.forEach((s) => stageSel.insertAdjacentHTML('beforeend', `<option value="${s.key}">${escapeHtml(lang === 'ar' ? s.ar : s.en)}</option>`));
  LEAD_TYPES.forEach((lt) => typeSel.insertAdjacentHTML('beforeend', `<option value="${lt.key}">${escapeHtml(lang === 'ar' ? lt.ar : lt.en)}</option>`));
  LEAD_SOURCES.forEach((sr) => sourceSel.insertAdjacentHTML('beforeend', `<option value="${sr.key}">${escapeHtml(lang === 'ar' ? sr.ar : sr.en)}</option>`));

  const query = { search: '', stage: '', type: '', source: '', area: '', dateFrom: '', dateTo: '', assignedTo: '', keyOnly: false, sortBy: 'created_at', sortAsc: false, page: 1, pageSize: 20 };

  const canAssign = hasRolePermission(currentStaff, 'leads.assign');
  const canEdit = hasRolePermission(currentStaff, 'leads.edit');
  let staffList = [];
  try {
    const supabase0 = getSupabaseClient();
    const { data } = await supabase0.from('crm_staff').select('id, full_name, staff_code').eq('is_active', true).order('full_name');
    staffList = data || [];
  } catch { /* the owner column still shows names without the picker */ }

  const ownerFilter = document.getElementById('leads-owner');
  staffList.forEach((st) => ownerFilter?.insertAdjacentHTML('beforeend', `<option value="${escapeHtml(st.id)}">${escapeHtml(st.full_name)}</option>`));
  ownerFilter?.addEventListener('change', (e) => { query.assignedTo = e.target.value; query.page = 1; load(); });

  const canSetSegment = hasRolePermission(currentStaff, 'settings.manage');
  let segmentOwnerId = '';

  async function loadSegmentOwner() {
    const bar = document.getElementById('key-segment-bar');
    if (!bar) return;
    if (!query.keyOnly) { bar.hidden = true; bar.innerHTML = ''; return; }
    bar.hidden = false;
    let ownerName = lang === 'ar' ? 'غير محدد' : 'Not set';
    try {
      const { data } = await getSupabaseClient()
        .from('crm_settings').select('setting_value').eq('setting_key', 'key_accounts_owner').maybeSingle();
      segmentOwnerId = data?.setting_value?.staff_id || '';
      const st = staffList.find((x) => String(x.id) === String(segmentOwnerId));
      if (st) ownerName = st.full_name;
    } catch { /* keep the placeholder */ }

    bar.innerHTML = `
      <div class="crm-alert crm-alert-warning" style="margin:0 0 12px;display:flex;gap:10px;align-items:center;flex-wrap:wrap">
        <span>⭐ ${lang === 'ar' ? 'مسؤول كبار العملاء:' : 'Key accounts owner:'} <strong>${escapeHtml(ownerName)}</strong></span>
        ${canSetSegment ? `
          <select id="key-segment-select" class="crm-select" style="max-width:200px;padding:6px 10px">
            <option value="">${lang === 'ar' ? 'بدون مسؤول للشريحة' : 'No segment owner'}</option>
            ${staffList.map((st) => `<option value="${escapeHtml(st.id)}" ${String(segmentOwnerId) === String(st.id) ? 'selected' : ''}>${escapeHtml(st.full_name)}</option>`).join('')}
          </select>` : ''}
      </div>`;

    document.getElementById('key-segment-select')?.addEventListener('change', async (e) => {
      const value = e.target.value || null;
      const payload = { setting_key: 'key_accounts_owner', setting_value: { staff_id: value }, description: 'الموظف المسؤول عن شريحة كبار العملاء' };
      try {
        const { error } = await getSupabaseClient().from('crm_settings').upsert(payload, { onConflict: 'setting_key' });
        if (error) throw error;
        showToast(lang === 'ar' ? 'تم تحديد مسؤول كبار العملاء' : 'Segment owner saved', 'success');
        await loadSegmentOwner();
      } catch (err) { showToast(err.message, 'error'); }
    });
  }

  const keyBtn = document.getElementById('btn-key-only');
  keyBtn?.addEventListener('click', () => {
    query.keyOnly = !query.keyOnly;
    keyBtn.setAttribute('aria-pressed', String(query.keyOnly));
    keyBtn.classList.toggle('btn-primary', query.keyOnly);
    keyBtn.classList.toggle('btn-outline', !query.keyOnly);
    query.page = 1;
    load();
  });

  async function load() {
    if (!isSupabaseConfigured()) {
      container.innerHTML = `<div class="crm-empty">${escapeHtml(t('common.notConnectedTitle', lang))}</div>`;
      return;
    }
    container.innerHTML = `<div class="crm-loading">${escapeHtml(t('common.loading', lang))}</div>`;
    await loadSegmentOwner();
    try {
      const { data, count } = await leadsService.list(query);
      const totalPages = Math.max(1, Math.ceil(count / query.pageSize));
      if (!data.length) {
        container.innerHTML = `<div class="crm-empty">${escapeHtml(t('common.noData', lang))}</div>`;
        return;
      }
      container.innerHTML = `
        <div class="crm-table-wrap"><table class="crm-table">
          <thead><tr>
            <th>${lang === 'ar' ? 'الاسم' : 'Name'}</th><th>${lang === 'ar' ? 'الهاتف' : 'Phone'}</th>
            <th>${lang === 'ar' ? 'النوع' : 'Type'}</th><th>${lang === 'ar' ? 'المصدر' : 'Source'}</th>
            <th>${lang === 'ar' ? 'المرحلة' : 'Stage'}</th><th>${lang === 'ar' ? 'المسؤول' : 'Assigned'}</th>
            <th>${lang === 'ar' ? 'القيمة' : 'Value'}</th><th>${lang === 'ar' ? 'المتابعة' : 'Follow-up'}</th>
            <th>${escapeHtml(t('common.actions', lang))}</th>
          </tr></thead>
          <tbody>
            ${data.map((l) => `<tr>
              <td><a href="./customer.html?id=${escapeHtml(l.id)}"><strong>${escapeHtml(l.name)}</strong></a>${l.is_key_account ? ` <span class="crm-pill" style="background:#f59e0b;color:#111">⭐ ${lang === 'ar' ? 'كبير عملاء' : 'Key'}</span>` : ''}</td>
              <td>${escapeHtml(l.phone)}</td>
              <td>${escapeHtml(labelOf(LEAD_TYPES, l.type, lang))}</td>
              <td>${escapeHtml(labelOf(LEAD_SOURCES, l.source, lang))}</td>
              <td><span class="crm-pill">${escapeHtml(labelOf(PIPELINE_STAGES, l.stage, lang))}</span></td>
              <td>${canAssign
                ? `<select class="crm-select lead-owner" data-id="${escapeHtml(l.id)}" style="min-width:130px">
                     <option value="">${lang === 'ar' ? 'بدون مسؤول' : 'Unassigned'}</option>
                     ${staffList.map((st) => `<option value="${escapeHtml(st.id)}" ${String(l.assigned_to) === String(st.id) ? 'selected' : ''}>${escapeHtml(st.staff_code ? st.staff_code + ' · ' + st.full_name : st.full_name)}</option>`).join('')}
                   </select>`
                : escapeHtml(l.assignee?.full_name || '—')}</td>
              <td>${escapeHtml(formatCurrencyEGP(l.estimated_value_egp, lang))}</td>
              <td>${escapeHtml(formatDateTime(l.follow_up_date, lang))}</td>
              <td><div class="flex-gap">
                <a class="btn btn-sm btn-outline" href="./customer.html?id=${escapeHtml(l.id)}">${escapeHtml(t('common.view', lang))}</a>
                ${canEdit ? `<button type="button" class="btn btn-sm btn-outline lead-key" data-id="${escapeHtml(l.id)}" data-on="${l.is_key_account ? '1' : '0'}" title="${lang === 'ar' ? 'كبير عملاء' : 'Key account'}">${l.is_key_account ? '⭐' : '☆'}</button>` : ''}
                ${commButtonsHtml(l, lang)}
              </div></td>
            </tr>`).join('')}
          </tbody>
        </table></div>
        <div class="crm-pagination">
          <span>${t('common.page', lang)} ${query.page} ${t('common.of', lang)} ${totalPages} (${count})</span>
          <div class="flex-gap">
            <button type="button" class="btn btn-sm btn-outline" id="pg-prev" ${query.page <= 1 ? 'disabled' : ''}>${t('common.prev', lang)}</button>
            <button type="button" class="btn btn-sm btn-outline" id="pg-next" ${query.page >= totalPages ? 'disabled' : ''}>${t('common.next', lang)}</button>
          </div>
        </div>`;
      container.querySelectorAll('.comm-open').forEach((btn) => {
        btn.addEventListener('click', () => {
          const lead = data.find((x) => String(x.id) === btn.dataset.id);
          if (!lead) return;
          openCommModal({ lead, lang, staffId: currentStaff?.id, onLogged: () => load() });
        });
      });

      container.querySelectorAll('.lead-owner').forEach((sel) => {
        sel.addEventListener('change', async (e) => {
          try {
            const { error } = await getSupabaseClient().from('crm_leads')
              .update({ assigned_to: e.target.value || null }).eq('id', sel.dataset.id);
            if (error) throw error;
            showToast(lang === 'ar' ? 'تم تغيير المسؤول' : 'Owner changed', 'success');
            await load();
          } catch (err) { showToast(err.message, 'error'); await load(); }
        });
      });

      container.querySelectorAll('.lead-key').forEach((btn) => {
        btn.addEventListener('click', async () => {
          const next = btn.dataset.on !== '1';
          try {
            const { error } = await getSupabaseClient().from('crm_leads')
              .update({ is_key_account: next }).eq('id', btn.dataset.id);
            if (error) throw error;
            showToast(next
              ? (lang === 'ar' ? 'تم تعليمه كعميل كبير' : 'Marked as a key account')
              : (lang === 'ar' ? 'تم إلغاء تعليم العميل الكبير' : 'Key account cleared'), 'success');
            await load();
          } catch (err) { showToast(err.message, 'error'); }
        });
      });

      document.getElementById('pg-prev')?.addEventListener('click', () => { if (query.page > 1) { query.page -= 1; load(); } });
      document.getElementById('pg-next')?.addEventListener('click', () => { if (query.page < totalPages) { query.page += 1; load(); } });
    } catch (err) {
      container.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
    }
  }

  let timer;
  document.getElementById('leads-search').addEventListener('input', (e) => {
    clearTimeout(timer);
    timer = setTimeout(() => { query.search = e.target.value; query.page = 1; load(); }, 300);
  });
  ['stage', 'type', 'source'].forEach((f) => {
    document.getElementById(`leads-${f}`).addEventListener('change', (e) => { query[f] = e.target.value; query.page = 1; load(); });
  });
  document.getElementById('leads-sort').addEventListener('change', (e) => {
    const [col, dir] = e.target.value.split(':');
    query.sortBy = col; query.sortAsc = dir === 'asc'; load();
  });

  document.getElementById('leads-area')?.addEventListener('input', (e) => {
    clearTimeout(timer);
    timer = setTimeout(() => { query.area = e.target.value; query.page = 1; load(); }, 300);
  });
  document.getElementById('leads-from')?.addEventListener('change', (e) => { query.dateFrom = e.target.value; query.page = 1; load(); });
  document.getElementById('leads-to')?.addEventListener('change', (e) => { query.dateTo = e.target.value; query.page = 1; load(); });

  document.getElementById('btn-import-leads')?.addEventListener('click', () => {
    openExcelImporterModal({ mode: 'leads', lang, currentStaff, onComplete: load });
  });

  document.getElementById('btn-export-leads')?.addEventListener('click', async () => {
    if (!isSupabaseConfigured()) {
      showToast(t('common.notConnectedTitle', lang), 'warning');
      return;
    }
    try {
      const { data } = await leadsService.list({ ...query, page: 1, pageSize: 5000 });
      const headers = ['الاسم / Name', 'الهاتف / Phone', 'النوع / Type', 'المصدر / Source', 'المنطقة / Area', 'المرحلة / Stage', 'أعلى مرحلة / Peak', 'المسؤول / Assignee', 'القيمة / EGP'];
      const rows = data.map((l) => [l.name, l.phone, l.type, l.source, l.area || '', l.stage, l.highest_stage, l.assignee?.full_name || '', l.estimated_value_egp || 0]);
      const supabase = getSupabaseClient();
      await supabase.rpc('crm_log_export', { p_report_name: 'leads_filtered', p_row_count: rows.length, p_filters: query });
      exportToExcel(`carak_leads_${new Date().toISOString().slice(0, 10)}`, headers, rows, 'Leads');
      showToast(lang === 'ar' ? `تم تصدير ${rows.length} عميل` : `Exported ${rows.length} leads`, 'success');
    } catch (err) {
      showToast(err.message, 'error');
    }
  });

  await load();
}

export async function mountAddLeadPage(ctx) {
  const { lang } = ctx;
  const typeSel = document.getElementById('add-type');
  const sourceSel = document.getElementById('add-source');
  const stageSel = document.getElementById('add-stage');
  const assignSel = document.getElementById('add-assigned');

  LEAD_TYPES.forEach((lt) => typeSel.insertAdjacentHTML('beforeend', `<option value="${lt.key}">${escapeHtml(lang === 'ar' ? lt.ar : lt.en)}</option>`));
  LEAD_SOURCES.forEach((sr) => sourceSel.insertAdjacentHTML('beforeend', `<option value="${sr.key}">${escapeHtml(lang === 'ar' ? sr.ar : sr.en)}</option>`));
  PIPELINE_STAGES.filter((s) => s.key !== 'lost').forEach((s) => stageSel.insertAdjacentHTML('beforeend', `<option value="${s.key}">${escapeHtml(lang === 'ar' ? s.ar : s.en)}</option>`));

  if (assignSel && isSupabaseConfigured()) {
    try {
      const supabase = getSupabaseClient();
      const { data } = await supabase.from('crm_staff').select('id, full_name').eq('is_active', true);
      (data || []).forEach((s) => assignSel.insertAdjacentHTML('beforeend', `<option value="${escapeHtml(s.id)}">${escapeHtml(s.full_name)}</option>`));
    } catch { /* ignore when not signed in */ }
  }

  document.getElementById('add-phone').addEventListener('input', (e) => {
    const norm = normalizePhone(e.target.value);
    document.getElementById('phone-norm-preview').textContent = norm ? `${lang === 'ar' ? 'الصيغة الموحدة:' : 'Normalized:'} ${norm}` : '';
  });

  document.getElementById('add-lead-form').addEventListener('submit', async (e) => {
    e.preventDefault();
    const btn = e.target.querySelector('button[type="submit"]');
    await withSubmitLock('add-lead', btn, async () => {
      try {
        const fd = new FormData(e.target);
        const created = await leadsService.create({
          name: fd.get('name'),
          phone: fd.get('phone'),
          email: fd.get('email') || null,
          type: fd.get('type'),
          source: fd.get('source'),
          area: fd.get('area') || null,
          car_model: fd.get('car_model') || null,
          car_model_year: fd.get('car_model_year') ? Number(fd.get('car_model_year')) : null,
          need: fd.get('need') || null,
          assigned_to: fd.get('assigned_to') || null,
          stage: fd.get('stage') || 'new_lead',
          estimated_value_egp: Number(fd.get('estimated_value_egp') || 0),
          follow_up_date: fd.get('follow_up_date') ? new Date(fd.get('follow_up_date')).toISOString() : null,
          notes: fd.get('notes') || null,
          consent_given: fd.get('consent_given') === 'true',
        });
        showToast(lang === 'ar' ? 'تمت إضافة العميل بنجاح' : 'Lead created', 'success');
        window.location.href = `./lead-details.html?id=${created.id}`;
      } catch (err) {
        showToast(err.message, 'error');
      }
    });
  });
}

export async function mountLeadDetailsPage(ctx) {
  const { lang, currentStaff } = ctx;
  const params = new URLSearchParams(window.location.search);
  const leadId = params.get('id');
  const root = document.getElementById('lead-details-root');

  if (!leadId) {
    root.innerHTML = `<div class="crm-alert crm-alert-warning">${lang === 'ar' ? 'لم يتم تحديد معرف العميل.' : 'No lead ID provided.'}</div>`;
    return;
  }
  if (!isSupabaseConfigured()) {
    root.innerHTML = `<div class="crm-empty">${escapeHtml(t('common.notConnectedTitle', lang))}</div>`;
    return;
  }

  try {
    const supabase = getSupabaseClient();
    const [lead, history, activities, requests, staffRes] = await Promise.all([
      leadsService.getById(leadId),
      leadsService.getStageHistory(leadId),
      leadsService.listActivities(leadId),
      leadsService.listRequests(leadId),
      supabase.from('crm_staff').select('id, full_name').eq('is_active', true),
    ]);
    const staffList = staffRes.data || [];
    window.__leadUpdatedAt = lead.updated_at || null;

    root.innerHTML = `
      <div class="crm-grid crm-grid-2 mb-16">
        <div class="crm-card">
          <h3 class="crm-card-title">${escapeHtml(lead.name)}</h3>
          <p><strong>${lang === 'ar' ? 'الهاتف:' : 'Phone:'}</strong> ${escapeHtml(lead.phone)} (${escapeHtml(lead.normalized_phone)})</p>
          <p><strong>${lang === 'ar' ? 'النوع / المصدر:' : 'Type / Source:'}</strong> ${escapeHtml(labelOf(LEAD_TYPES, lead.type, lang))} / ${escapeHtml(labelOf(LEAD_SOURCES, lead.source, lang))}</p>
          <p><strong>${lang === 'ar' ? 'السيارة:' : 'Car:'}</strong> ${escapeHtml(lead.car_model || '—')} (${escapeHtml(lead.car_model_year || '—')})</p>
          <p><strong>${lang === 'ar' ? 'المنطقة:' : 'Area:'}</strong> ${escapeHtml(lead.area || '—')}</p>
          <p><strong>${lang === 'ar' ? 'أعلى مرحلة:' : 'Highest Stage:'}</strong> <span class="crm-pill">${escapeHtml(labelOf(PIPELINE_STAGES, lead.highest_stage, lang))}</span></p>
          <p><strong>${lang === 'ar' ? 'القيمة:' : 'Value:'}</strong> ${escapeHtml(formatCurrencyEGP(lead.estimated_value_egp, lang))}</p>
          <button type="button" id="btn-soft-delete-lead" class="btn btn-sm btn-danger mt-16">🗑️ ${lang === 'ar' ? 'نقل إلى سلة المحذوفات' : 'Move to Trash'}</button>
        </div>
        <div class="crm-card">
          <h3 class="crm-card-title">${lang === 'ar' ? 'تحديث المرحلة والمسؤول والمتابعة' : 'Update Stage, Assignee & Follow-up'}</h3>
          <form id="lead-upd-form" class="crm-form-grid">
            <div class="crm-field"><label>${lang === 'ar' ? 'المرحلة' : 'Stage'}</label>
              <select class="crm-select" name="stage">
                ${PIPELINE_STAGES.map((s) => `<option value="${s.key}" ${lead.stage === s.key ? 'selected' : ''}>${escapeHtml(lang === 'ar' ? s.ar : s.en)}</option>`).join('')}
              </select>
            </div>
            <div class="crm-field"><label>${lang === 'ar' ? 'الموظف المسؤول' : 'Assigned To'}</label>
              <select class="crm-select" name="assigned_to">
                <option value="">—</option>
                ${staffList.map((s) => `<option value="${escapeHtml(s.id)}" ${lead.assigned_to === s.id ? 'selected' : ''}>${escapeHtml(s.full_name)}</option>`).join('')}
              </select>
            </div>
            <div class="crm-field"><label>${lang === 'ar' ? 'سبب الخسارة / القرار' : 'Reason / Decision'}</label>
              <input type="text" class="crm-input" name="reason" value="${escapeHtml(lead.reason || '')}" />
            </div>
            <div class="crm-field"><label>${lang === 'ar' ? 'موعد المتابعة' : 'Follow-up'}</label>
              <input type="datetime-local" class="crm-input" name="follow_up_date" value="${lead.follow_up_date ? lead.follow_up_date.slice(0, 16) : ''}" />
            </div>
            <div class="crm-field" style="justify-content:flex-end"><button type="submit" class="btn btn-primary">${t('common.save', lang)}</button></div>
          </form>
        </div>
      </div>

      <div class="crm-grid crm-grid-2 mb-16">
        <div class="crm-card">
          <h3 class="crm-card-title">${lang === 'ar' ? 'تسجيل نشاط جديد' : 'Log Activity'}</h3>
          <form id="lead-act-form" class="crm-form-grid mb-16">
            <div class="crm-field"><label>${lang === 'ar' ? 'النوع' : 'Type'}</label>
              <select class="crm-select" name="activity_type">${ACTIVITY_TYPES.map((a) => `<option value="${a.key}">${escapeHtml(lang === 'ar' ? a.ar : a.en)}</option>`).join('')}</select>
            </div>
            <div class="crm-field"><label>${lang === 'ar' ? 'النتيجة' : 'Outcome'}</label><input type="text" class="crm-input" name="outcome" required /></div>
            <div class="crm-field"><label>${lang === 'ar' ? 'المتابعة القادمة' : 'Next Follow-up'}</label><input type="datetime-local" class="crm-input" name="next_follow_up_at" /></div>
            <div class="crm-field" style="justify-content:flex-end"><button type="submit" class="btn btn-primary">${lang === 'ar' ? 'إضافة نشاط' : 'Add Activity'}</button></div>
          </form>
          <div class="crm-table-wrap"><table class="crm-table">
            <thead><tr><th>${lang === 'ar' ? 'النوع' : 'Type'}</th><th>${lang === 'ar' ? 'النتيجة' : 'Outcome'}</th><th>${lang === 'ar' ? 'التاريخ' : 'Date'}</th></tr></thead>
            <tbody>${activities.map((a) => `<tr><td>${escapeHtml(labelOf(ACTIVITY_TYPES, a.activity_type, lang))}</td><td>${escapeHtml(a.outcome || '—')}</td><td>${escapeHtml(formatDateTime(a.activity_date, lang))}</td></tr>`).join('') || `<tr><td colspan="3">${t('common.noData', lang)}</td></tr>`}</tbody>
          </table></div>
        </div>

        <div class="crm-card">
          <h3 class="crm-card-title">${lang === 'ar' ? 'إضافة طلب عميل (Lead Request)' : 'Add Lead Request'}</h3>
          <form id="lead-req-form" class="crm-form-grid mb-16">
            <div class="crm-field"><label>${lang === 'ar' ? 'نوع الطلب' : 'Type'}</label>
              <select class="crm-select" name="request_type">${REQUEST_TYPES.map((rt) => `<option value="${rt.key}">${escapeHtml(lang === 'ar' ? rt.ar : rt.en)}</option>`).join('')}</select>
            </div>
            <div class="crm-field"><label>${lang === 'ar' ? 'العنوان' : 'Title'}</label><input type="text" class="crm-input" name="title" required /></div>
            <div class="crm-field"><label>${lang === 'ar' ? 'القيمة (EGP)' : 'Amount (EGP)'}</label><input type="number" min="0" class="crm-input" name="estimated_amount_egp" value="0" /></div>
            <div class="crm-field"><label>${lang === 'ar' ? 'مرجع طلب CARAK' : 'CARAK Order Ref'}</label><input type="text" class="crm-input" name="external_order_ref" /></div>
            <div class="crm-field"><button type="submit" class="btn btn-secondary">${lang === 'ar' ? 'إضافة طلب' : 'Add Request'}</button></div>
          </form>
          <div class="crm-table-wrap"><table class="crm-table">
            <thead><tr><th>${lang === 'ar' ? 'الطلب' : 'Title'}</th><th>${lang === 'ar' ? 'النوع' : 'Type'}</th><th>${lang === 'ar' ? 'القيمة' : 'Amount'}</th></tr></thead>
            <tbody>${requests.map((r) => `<tr><td>${escapeHtml(r.title)}</td><td>${escapeHtml(labelOf(REQUEST_TYPES, r.request_type, lang))}</td><td>${escapeHtml(formatCurrencyEGP(r.estimated_amount_egp, lang))}</td></tr>`).join('') || `<tr><td colspan="3">${t('common.noData', lang)}</td></tr>`}</tbody>
          </table></div>
        </div>
      </div>

      <div class="crm-card">
        <h3 class="crm-card-title">${lang === 'ar' ? 'سجل تغيرات المراحل (Immutable)' : 'Stage History'}</h3>
        <div class="crm-table-wrap"><table class="crm-table">
          <thead><tr><th>${lang === 'ar' ? 'من' : 'From'}</th><th>${lang === 'ar' ? 'إلى' : 'To'}</th><th>${lang === 'ar' ? 'بواسطة' : 'By'}</th><th>${lang === 'ar' ? 'التاريخ' : 'Date'}</th></tr></thead>
          <tbody>${history.map((h) => `<tr><td>${escapeHtml(labelOf(PIPELINE_STAGES, h.from_stage, lang))}</td><td>${escapeHtml(labelOf(PIPELINE_STAGES, h.to_stage, lang))}</td><td>${escapeHtml(h.actor?.full_name || 'System')}</td><td>${escapeHtml(formatDateTime(h.changed_at, lang))}</td></tr>`).join('')}</tbody>
        </table></div>
      </div>
    `;

    document.getElementById('btn-soft-delete-lead')?.addEventListener('click', async () => {
      const reason = window.prompt(lang === 'ar' ? 'سبب نقل العميل إلى سلة المحذوفات (اختياري):' : 'Reason for moving to Trash (optional):');
      if (reason === null) return;
      try {
        const { error } = await supabase.rpc('crm_soft_delete_lead', { p_lead_id: leadId, p_reason: reason || null });
        if (error) throw error;
        showToast(lang === 'ar' ? 'تم نقل العميل إلى سلة المحذوفات' : 'Moved to Trash', 'success');
        window.location.href = './leads.html';
      } catch (err) { showToast(err.message, 'error'); }
    });

    document.getElementById('lead-upd-form').addEventListener('submit', async (e) => {
      e.preventDefault();
      const fd = new FormData(e.target);
      await withSubmitLock('upd-lead', e.target.querySelector('button'), async () => {
        try {
          await leadsService.update(leadId, {
            stage: fd.get('stage'),
            assigned_to: fd.get('assigned_to') || null,
            reason: fd.get('reason') || null,
            follow_up_date: fd.get('follow_up_date') ? new Date(fd.get('follow_up_date')).toISOString() : null,
          }, window.__leadUpdatedAt || null);
          showToast(lang === 'ar' ? 'تم التحديث بنجاح' : 'Updated', 'success');
          window.location.reload();
        } catch (err) { showToast(err.message, 'error'); }
      });
    });

    document.getElementById('lead-act-form').addEventListener('submit', async (e) => {
      e.preventDefault();
      const fd = new FormData(e.target);
      await withSubmitLock('act-lead', e.target.querySelector('button'), async () => {
        try {
          await leadsService.createActivity({
            lead_id: leadId,
            staff_id: currentStaff?.id || null,
            activity_type: fd.get('activity_type'),
            outcome: fd.get('outcome'),
            next_follow_up_at: fd.get('next_follow_up_at') ? new Date(fd.get('next_follow_up_at')).toISOString() : null,
          });
          showToast(lang === 'ar' ? 'تم تسجيل النشاط' : 'Activity logged', 'success');
          window.location.reload();
        } catch (err) { showToast(err.message, 'error'); }
      });
    });

    document.getElementById('lead-req-form').addEventListener('submit', async (e) => {
      e.preventDefault();
      const fd = new FormData(e.target);
      await withSubmitLock('req-lead', e.target.querySelector('button'), async () => {
        try {
          await leadsService.createRequest({
            lead_id: leadId,
            request_type: fd.get('request_type'),
            title: fd.get('title'),
            estimated_amount_egp: Number(fd.get('estimated_amount_egp') || 0),
            external_order_ref: fd.get('external_order_ref') || null,
            assigned_to: currentStaff?.id || null,
          });
          showToast(lang === 'ar' ? 'تمت إضافة الطلب' : 'Request added', 'success');
          window.location.reload();
        } catch (err) { showToast(err.message, 'error'); }
      });
    });
  } catch (err) {
    root.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
  }
}
