/**
 * CARAK CRM - Orders (a real job: customer, partner, amount, commission, payment)
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { escapeHtml, formatCurrencyEGP, showToast } from './app.js';

export const PAYMENT_STATUSES = [
  { key: 'unpaid', ar: 'لم يُدفع', en: 'Unpaid', color: '#dc2626' },
  { key: 'partial', ar: 'مدفوع جزء', en: 'Part paid', color: '#f59e0b' },
  { key: 'paid', ar: 'مدفوع', en: 'Paid', color: '#16a34a' },
  { key: 'waived', ar: 'معفي', en: 'Waived', color: '#64748b' },
];

export const DEFAULT_GOVERNORATE = 'الشرقية';

const labelOf = (list, key, lang) => {
  const item = list.find((x) => x.key === key);
  return item ? (lang === 'ar' ? item.ar : item.en) : (key || '—');
};

export const ordersService = {
  async list({ search = '', payment = '', partnerId = '', limit = 100 } = {}) {
    const supabase = getSupabaseClient();
    let q = supabase
      .from('crm_orders')
      .select('*, lead:crm_leads(id, name, phone), partner:crm_partners(id, name, type)')
      .is('deleted_at', null);
    if (search.trim()) {
      const s = search.trim();
      q = q.or(`title.ilike.%${s}%,order_no.ilike.%${s}%,notes.ilike.%${s}%,description.ilike.%${s}%`);
    }
    if (payment) q = q.eq('payment_status', payment);
    if (partnerId) q = q.eq('partner_id', partnerId);
    const { data, error } = await q.order('order_date', { ascending: false }).limit(limit);
    if (error) throw error;
    return data || [];
  },

  async create(payload) {
    const supabase = getSupabaseClient();
    const { data, error } = await supabase.from('crm_orders').insert(payload).select().single();
    if (error) throw error;
    return data;
  },

  async setPayment(id, paymentStatus, amountPaid, expectedUpdatedAt = null) {
    const supabase = getSupabaseClient();
    let q = supabase.from('crm_orders')
      .update({
        payment_status: paymentStatus,
        amount_paid: amountPaid,
        paid_at: paymentStatus === 'paid' ? new Date().toISOString() : null,
      })
      .eq('id', id);
    if (expectedUpdatedAt) q = q.eq('updated_at', expectedUpdatedAt);
    const { data, error } = await q.select();
    if (error) throw error;
    if (!data || !data.length) {
      throw new Error('حد تاني عدّل الطلب ده بعد ما فتحته. اعمل تحديث وشوف آخر نسخة.');
    }
    return data[0];
  },
};

export async function mountOrdersPage(ctx) {
  const { lang } = ctx;
  const listEl = document.getElementById('orders-list');
  if (!isSupabaseConfigured()) {
    listEl.innerHTML = '<div class="crm-empty">قاعدة البيانات غير متصلة</div>';
    return;
  }
  const supabase = getSupabaseClient();

  const leadSel = document.getElementById('order-lead');
  const partnerSel = document.getElementById('order-partner');
  const paySel = document.getElementById('order-pay');
  const filterPay = document.getElementById('o-pay');
  const filterPartner = document.getElementById('o-partner');

  PAYMENT_STATUSES.forEach((p) => {
    paySel.insertAdjacentHTML('beforeend', `<option value="${p.key}">${escapeHtml(lang === 'ar' ? p.ar : p.en)}</option>`);
    filterPay.insertAdjacentHTML('beforeend', `<option value="${p.key}">${escapeHtml(lang === 'ar' ? p.ar : p.en)}</option>`);
  });

  // customers and partners for the pickers
  const [{ data: leads }, { data: partners }] = await Promise.all([
    supabase.from('crm_leads').select('id, name, phone').eq('record_kind', 'customer').is('deleted_at', null).order('name').limit(500),
    supabase.from('crm_partners').select('id, name, type, commission_pct').is('deleted_at', null).order('name').limit(500),
  ]);
  (leads || []).forEach((l) => leadSel.insertAdjacentHTML('beforeend', `<option value="${escapeHtml(l.id)}">${escapeHtml(l.name)}${l.phone ? ` — ${escapeHtml(l.phone)}` : ''}</option>`));
  (partners || []).forEach((p) => {
    partnerSel.insertAdjacentHTML('beforeend', `<option value="${escapeHtml(p.id)}" data-commission="${escapeHtml(String(p.commission_pct))}">${escapeHtml(p.name)}</option>`);
    filterPartner.insertAdjacentHTML('beforeend', `<option value="${escapeHtml(p.id)}">${escapeHtml(p.name)}</option>`);
  });

  // the partner's own commission becomes the default on the form
  partnerSel.addEventListener('change', () => {
    const opt = partnerSel.selectedOptions[0];
    if (opt && opt.dataset.commission) document.getElementById('order-commission').value = opt.dataset.commission;
  });

  const today = new Date().toISOString().slice(0, 10);
  document.getElementById('order-date').value = today;

  const money = (n) => formatCurrencyEGP(Number(n || 0), lang);
  const rowsById = new Map();

  async function load() {
    listEl.innerHTML = '<div class="crm-loading">جاري التحميل...</div>';
    try {
      const rows = await ordersService.list({
        search: document.getElementById('o-search').value,
        payment: filterPay.value,
        partnerId: filterPartner.value,
      });
      rowsById.clear();
      rows.forEach((r) => rowsById.set(r.id, r));

      const revenue = rows.reduce((s, r) => s + Number(r.amount_charged || 0), 0);
      const commission = rows.reduce((s, r) => s + Number(r.commission_amount || 0), 0);
      const outstanding = rows.reduce((s, r) => s + Math.max(Number(r.amount_charged || 0) - Number(r.amount_paid || 0), 0), 0);
      document.getElementById('kpi-orders').textContent = String(rows.length);
      document.getElementById('kpi-revenue').textContent = money(revenue);
      document.getElementById('kpi-commission').textContent = money(commission);
      document.getElementById('kpi-outstanding').textContent = money(outstanding);

      if (!rows.length) {
        listEl.innerHTML = '<div class="crm-empty">مفيش طلبات مسجلة بالفلتر ده. سجّل أول شغلانة من الفورم فوق.</div>';
        return;
      }

      listEl.innerHTML = `<div class="crm-table-wrap"><table class="crm-table">
        <thead><tr>
          <th>الطلب</th><th>العميل</th><th>الشريك</th><th>المبلغ</th><th>العمولة</th>
          <th>الدفع</th><th>التاريخ</th><th>إجراء</th>
        </tr></thead>
        <tbody>${rows.map((r) => {
          const st = PAYMENT_STATUSES.find((p) => p.key === r.payment_status) || { color: '#64748b' };
          return `<tr>
            <td><strong>${escapeHtml(r.order_no || '')}</strong><br/><small>${escapeHtml(r.title)}</small></td>
            <td>${r.lead ? `<a href="./customer.html?id=${escapeHtml(r.lead.id)}">${escapeHtml(r.lead.name)}</a>` : '—'}</td>
            <td>${escapeHtml(r.partner?.name || '—')}</td>
            <td>${escapeHtml(money(r.amount_charged))}</td>
            <td>${escapeHtml(money(r.commission_amount))}<br/><small class="text-muted">${escapeHtml(String(r.commission_pct))}%</small></td>
            <td><span class="crm-pill" style="background:${st.color};color:#fff">${escapeHtml(labelOf(PAYMENT_STATUSES, r.payment_status, lang))}</span>
              ${Number(r.amount_paid) > 0 ? `<br/><small class="text-muted">${escapeHtml(money(r.amount_paid))}</small>` : ''}</td>
            <td>${escapeHtml(r.order_date || '')}</td>
            <td><button type="button" class="btn btn-sm btn-outline o-pay-btn" data-id="${escapeHtml(r.id)}">تحديث الدفع</button></td>
          </tr>`;
        }).join('')}</tbody></table></div>`;

      listEl.querySelectorAll('.o-pay-btn').forEach((btn) => btn.addEventListener('click', () => openPayment(btn.dataset.id)));
    } catch (err) {
      listEl.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
    }
  }

  async function openPayment(id) {
    const r = rowsById.get(id);
    if (!r) return;
    const paidNow = window.prompt(
      `الطلب ${r.order_no}\nالمبلغ ${r.amount_charged} ج.م — المدفوع ${r.amount_paid} ج.م\n\nاكتب المبلغ المدفوع إجمالًا (أو اتركه كما هو):`,
      String(r.amount_paid ?? 0)
    );
    if (paidNow === null) return;
    const paid = Number(paidNow);
    if (!Number.isFinite(paid) || paid < 0) { showToast('مبلغ غير صالح', 'error'); return; }
    let status = 'partial';
    if (paid <= 0) status = 'unpaid';
    else if (paid >= Number(r.amount_charged)) status = 'paid';
    try {
      await ordersService.setPayment(id, status, paid, r.updated_at);
      showToast('تم تحديث حالة الدفع', 'success');
      await load();
    } catch (err) {
      showToast(err.message, 'error');
    }
  }

  document.getElementById('order-form')?.addEventListener('submit', async (e) => {
    e.preventDefault();
    const fd = new FormData(e.target);
    const btn = e.target.querySelector('button[type="submit"]');
    btn.disabled = true;
    try {
      await ordersService.create({
        lead_id: fd.get('lead_id') || null,
        partner_id: fd.get('partner_id') || null,
        title: String(fd.get('title') || '').trim(),
        amount_charged: Number(fd.get('amount_charged') || 0),
        commission_pct: Number(fd.get('commission_pct') || 10),
        payment_status: fd.get('payment_status') || 'unpaid',
        amount_paid: Number(fd.get('amount_paid') || 0),
        order_date: fd.get('order_date') || today,
        governorate: String(fd.get('governorate') || '').trim() || DEFAULT_GOVERNORATE,
        notes: String(fd.get('notes') || '').trim() || null,
        recorded_by: ctx.currentStaff?.id || null,
      });
      e.target.reset();
      document.getElementById('order-date').value = today;
      document.getElementById('order-gov').value = DEFAULT_GOVERNORATE;
      document.getElementById('order-commission').value = '10';
      showToast('تم تسجيل الطلب', 'success');
      await load();
    } catch (err) {
      showToast(err.message, 'error');
    } finally {
      btn.disabled = false;
    }
  });

  document.getElementById('o-search')?.addEventListener('input', () => {
    clearTimeout(window.__oTimer);
    window.__oTimer = setTimeout(load, 350);
  });
  [filterPay, filterPartner].forEach((el) => el?.addEventListener('change', load));

  await load();
}
