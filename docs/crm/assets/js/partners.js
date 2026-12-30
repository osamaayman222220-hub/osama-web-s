/**
 * CARAK CRM - Partners (workshops, parts traders, tow trucks)
 *
 * Partners are the supply side: they are not customers. The 49 workshops and parts
 * traders that were imported as leads were copied here, each row still pointing at
 * its original lead row through source_lead_id.
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { escapeHtml, showToast } from './app.js';

export const PARTNER_TYPES = [
  { key: 'workshop', ar: 'ورشة', en: 'Workshop' },
  { key: 'parts_trader', ar: 'تاجر قطع غيار', en: 'Parts trader' },
  { key: 'tow_truck', ar: 'ونش إنقاذ', en: 'Tow truck' },
  { key: 'other', ar: 'شريك آخر', en: 'Other partner' },
];

export const PARTNER_STATUSES = [
  { key: 'prospect', ar: 'مرشح', en: 'Prospect', color: '#64748b' },
  { key: 'contacted', ar: 'تم التواصل', en: 'Contacted', color: '#f59e0b' },
  { key: 'active', ar: 'شريك نشط', en: 'Active', color: '#16a34a' },
  { key: 'paused', ar: 'متوقف مؤقتًا', en: 'Paused', color: '#94a3b8' },
  { key: 'rejected', ar: 'غير مناسب', en: 'Rejected', color: '#dc2626' },
];

export const DEFAULT_GOVERNORATE = 'الشرقية';

const labelOf = (list, key, lang) => {
  const item = list.find((x) => x.key === key);
  return item ? (lang === 'ar' ? item.ar : item.en) : (key || '—');
};

/** Same shape the rest of the CRM uses: 2010xxxxxxxx for an Egyptian mobile. */
function normPhone(value) {
  let d = String(value || '').replace(/[^\d]/g, '');
  if (d.startsWith('00')) d = d.slice(2);
  if (d.length === 11 && d.startsWith('01')) d = `2${d}`;
  else if (d.length === 10 && d.startsWith('1')) d = `20${d}`;
  return d || null;
}

export const partnersService = {
  async list({ search = '', type = '', status = '', governorate = DEFAULT_GOVERNORATE, limit = 200 } = {}) {
    const supabase = getSupabaseClient();
    let q = supabase.from('crm_partners').select('*').is('deleted_at', null);
    if (search.trim()) {
      const s = search.trim();
      q = q.or(`name.ilike.%${s}%,phone.ilike.%${s}%,area.ilike.%${s}%,email.ilike.%${s}%`);
    }
    if (type) q = q.eq('type', type);
    if (status) q = q.eq('status', status);
    if (governorate) q = q.eq('governorate', governorate);
    const { data, error } = await q.order('created_at', { ascending: false }).limit(limit);
    if (error) throw error;
    return data || [];
  },

  async create(payload) {
    const supabase = getSupabaseClient();
    const body = { ...payload, normalized_phone: normPhone(payload.phone) };
    const { data, error } = await supabase.from('crm_partners').insert(body).select().single();
    if (error) throw error;
    return data;
  },

  async update(id, payload, expectedUpdatedAt = null) {
    const supabase = getSupabaseClient();
    const body = payload.phone !== undefined ? { ...payload, normalized_phone: normPhone(payload.phone) } : payload;
    let q = supabase.from('crm_partners').update(body).eq('id', id);
    // Concurrency guard: only save when nobody else changed the row since it was opened.
    if (expectedUpdatedAt) q = q.eq('updated_at', expectedUpdatedAt);
    const { data, error } = await q.select();
    if (error) throw error;
    if (!data || !data.length) {
      throw new Error('حد تاني عدّل بيانات الشريك دي بعد ما فتحتها. اعمل تحديث للصفحة وشوف آخر نسخة قبل ما تحفظ تاني.');
    }
    return data[0];
  },
};

export async function mountPartnersPage(ctx) {
  const { lang } = ctx;
  if (!isSupabaseConfigured()) {
    document.getElementById('partners-list').innerHTML = '<div class="crm-empty">قاعدة البيانات غير متصلة</div>';
    return;
  }

  const supabase = getSupabaseClient();
  const typeSel = document.getElementById('partner-type');
  const statusSel = document.getElementById('partner-status');
  const editType = document.getElementById('edit-type');
  const editStatus = document.getElementById('edit-status');
  PARTNER_TYPES.forEach((t) => {
    typeSel.insertAdjacentHTML('beforeend', `<option value="${t.key}">${escapeHtml(lang === 'ar' ? t.ar : t.en)}</option>`);
    editType.insertAdjacentHTML('beforeend', `<option value="${t.key}">${escapeHtml(lang === 'ar' ? t.ar : t.en)}</option>`);
  });
  PARTNER_STATUSES.forEach((s) => {
    statusSel.insertAdjacentHTML('beforeend', `<option value="${s.key}">${escapeHtml(lang === 'ar' ? s.ar : s.en)}</option>`);
    editStatus.insertAdjacentHTML('beforeend', `<option value="${s.key}">${escapeHtml(lang === 'ar' ? s.ar : s.en)}</option>`);
  });
  const filterType = document.getElementById('p-type');
  const filterStatus = document.getElementById('p-status');
  PARTNER_TYPES.forEach((t) => filterType.insertAdjacentHTML('beforeend', `<option value="${t.key}">${escapeHtml(lang === 'ar' ? t.ar : t.en)}</option>`));
  PARTNER_STATUSES.forEach((s) => filterStatus.insertAdjacentHTML('beforeend', `<option value="${s.key}">${escapeHtml(lang === 'ar' ? s.ar : s.en)}</option>`));

  const listEl = document.getElementById('partners-list');
  const byId = new Map();
  const modal = document.getElementById('partner-edit-modal');
  const editForm = document.getElementById('partner-edit-form');

  async function load() {
    listEl.innerHTML = '<div class="crm-loading">جاري التحميل...</div>';
    try {
      const rows = await partnersService.list({
        search: document.getElementById('p-search').value,
        type: filterType.value,
        status: filterStatus.value,
        governorate: document.getElementById('p-gov').value.trim(),
      });
      byId.clear();
      rows.forEach((r) => byId.set(r.id, r));

      document.getElementById('kpi-partners').textContent = String(rows.length);
      document.getElementById('kpi-active').textContent = String(rows.filter((r) => r.status === 'active').length);
      document.getElementById('kpi-contacted').textContent = String(rows.filter((r) => r.status === 'contacted').length);

      if (!rows.length) {
        listEl.innerHTML = '<div class="crm-empty">مفيش شركاء مطابقين للفلتر.</div>';
        return;
      }

      listEl.innerHTML = `<div class="crm-table-wrap"><table class="crm-table">
        <thead><tr>
          <th>الشريك</th><th>النوع</th><th>الهاتف</th><th>المنطقة</th>
          <th>الحالة</th><th>العمولة</th><th>إجراءات</th>
        </tr></thead>
        <tbody>${rows.map((p) => {
          const st = PARTNER_STATUSES.find((s) => s.key === p.status) || { color: '#64748b' };
          return `<tr>
            <td><a href="./partner.html?id=${escapeHtml(p.id)}"><strong>${escapeHtml(p.name)}</strong></a>${p.email ? `<br/><small class="text-muted" dir="ltr">${escapeHtml(p.email)}</small>` : ''}</td>
            <td>${escapeHtml(labelOf(PARTNER_TYPES, p.type, lang))}</td>
            <td dir="ltr">${escapeHtml(p.phone || '—')}</td>
            <td>${escapeHtml(p.area || '—')}</td>
            <td><span class="crm-pill" style="background:${st.color};color:#fff">${escapeHtml(labelOf(PARTNER_STATUSES, p.status, lang))}</span></td>
            <td>${escapeHtml(String(p.commission_pct))}%</td>
            <td>
              <button type="button" class="btn btn-sm btn-outline p-edit" data-id="${escapeHtml(p.id)}">تعديل</button>
              ${p.phone ? `<button type="button" class="btn btn-sm btn-outline p-wa" data-id="${escapeHtml(p.id)}" title="رسالة واتساب">💬</button>` : ''}
              <a class="btn btn-sm btn-outline" href="./orders.html?partner=${escapeHtml(p.id)}">الطلبات</a>
            </td>
          </tr>`;
        }).join('')}</tbody></table></div>`;

      listEl.querySelectorAll('.p-edit').forEach((btn) => btn.addEventListener('click', () => openEdit(btn.dataset.id)));
      listEl.querySelectorAll('.p-wa').forEach((btn) => btn.addEventListener('click', () => openPartnerMessage(btn.dataset.id)));
    } catch (err) {
      listEl.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
    }
  }

  function openEdit(id) {
    const p = byId.get(id);
    if (!p) return;
    editForm.querySelector('[name=id]').value = p.id;
    editForm.querySelector('[name=name]').value = p.name || '';
    editForm.querySelector('[name=type]').value = p.type || 'workshop';
    editForm.querySelector('[name=phone]').value = p.phone || '';
    editForm.querySelector('[name=email]').value = p.email || '';
    editForm.querySelector('[name=governorate]').value = p.governorate || DEFAULT_GOVERNORATE;
    editForm.querySelector('[name=area]').value = p.area || '';
    editForm.querySelector('[name=status]').value = p.status || 'prospect';
    editForm.querySelector('[name=commission_pct]').value = p.commission_pct ?? 10;
    editForm.querySelector('[name=notes]').value = p.notes || '';
    editForm.dataset.updatedAt = p.updated_at || '';
    modal.style.display = 'flex';
  }

  document.getElementById('partner-edit-cancel')?.addEventListener('click', () => { modal.style.display = 'none'; });

  editForm?.addEventListener('submit', async (e) => {
    e.preventDefault();
    const fd = new FormData(editForm);
    const id = fd.get('id');
    try {
      await partnersService.update(id, {
        name: String(fd.get('name') || '').trim(),
        type: fd.get('type'),
        phone: String(fd.get('phone') || '').trim() || null,
        email: String(fd.get('email') || '').trim() || null,
        governorate: String(fd.get('governorate') || '').trim() || DEFAULT_GOVERNORATE,
        area: String(fd.get('area') || '').trim() || null,
        status: fd.get('status'),
        commission_pct: Number(fd.get('commission_pct') || 10),
        notes: String(fd.get('notes') || '').trim() || null,
      }, editForm.dataset.updatedAt || null);
      modal.style.display = 'none';
      showToast('تم تحديث بيانات الشريك', 'success');
      await load();
    } catch (err) {
      showToast(err.message, 'error');
    }
  });

  document.getElementById('partner-form')?.addEventListener('submit', async (e) => {
    e.preventDefault();
    const fd = new FormData(e.target);
    const btn = e.target.querySelector('button[type="submit"]');
    btn.disabled = true;
    try {
      // Phone is the key: the same workshop entered twice splits its orders and money.
      const phoneRaw = String(fd.get('phone') || '').trim();
      const digits = normPhone(phoneRaw);
      if (digits && digits.length >= 8) {
        const supabase = getSupabaseClient();
        const { data: dup } = await supabase
          .from('crm_partners')
          .select('id, name, status, area, phone')
          .is('deleted_at', null)
          .or(`normalized_phone.eq.${digits},phone.eq.${phoneRaw},phone.ilike.%${phoneRaw.replace(/\s/g, '')}%`)
          .limit(1);
        if (dup && dup.length) {
          const d = dup[0];
          showToast(`الشريك ده موجود بالفعل: ${d.name}${d.area ? ` — ${d.area}` : ''} (${d.status}). افتحه من القائمة بدل ما تضيفه تاني.`, 'error');
          btn.disabled = false;
          return;
        }
      }
      await partnersService.create({
        name: String(fd.get('name') || '').trim(),
        type: fd.get('type'),
        phone: String(fd.get('phone') || '').trim() || null,
        email: String(fd.get('email') || '').trim() || null,
        governorate: String(fd.get('governorate') || '').trim() || DEFAULT_GOVERNORATE,
        area: String(fd.get('area') || '').trim() || null,
        status: fd.get('status'),
        commission_pct: Number(fd.get('commission_pct') || 10),
        notes: String(fd.get('notes') || '').trim() || null,
        created_by: ctx.currentStaff?.id || null,
      });
      e.target.reset();
      document.getElementById('partner-gov').value = DEFAULT_GOVERNORATE;
      document.getElementById('partner-commission').value = '10';
      showToast('تم إضافة الشريك', 'success');
      await load();
    } catch (err) {
      showToast(err.message, 'error');
    } finally {
      btn.disabled = false;
    }
  });

  ['p-search', 'p-gov'].forEach((id) => {
    document.getElementById(id)?.addEventListener('input', () => {
      clearTimeout(window.__pTimer);
      window.__pTimer = setTimeout(load, 350);
    });
  });
  [filterType, filterStatus].forEach((el) => el?.addEventListener('change', load));

  // Partner onboarding message (prepared here, never sent by the system).
  async function openPartnerMessage(id) {
    const p = byId.get(id);
    if (!p) return;
    const { openCommModal } = await import('./comm.js?v=2');
    openCommModal({
      lead: { id: p.id, name: p.name, phone: p.phone, email: p.email, type: 'partner_onboarding' },
      lang,
      staffId: ctx.currentStaff?.id,
      onLogged: () => load(),
      logTo: 'partner',
    });
  }

  await load();
}
