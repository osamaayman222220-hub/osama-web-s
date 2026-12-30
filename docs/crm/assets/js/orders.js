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

/** Prev/next pager used under both tables. */
function pagerHtml(prefix, page, pageSize, count) {
  const pages = Math.max(1, Math.ceil(count / pageSize));
  return `<div class="crm-pager" style="display:flex;gap:10px;align-items:center;justify-content:center;margin-top:12px;flex-wrap:wrap">
    <button type="button" class="btn btn-sm btn-outline" data-pager="${prefix}" data-dir="-1" ${page <= 0 ? 'disabled' : ''}>السابق</button>
    <small class="text-muted">صفحة ${page + 1} من ${pages} — ${count} سجل</small>
    <button type="button" class="btn btn-sm btn-outline" data-pager="${prefix}" data-dir="1" ${page >= pages - 1 ? 'disabled' : ''}>التالي</button>
  </div>`;
}

/** The customer-facing receipt text, the same on screen, in print and in WhatsApp. */
function receiptLines(order) {
  const total = Number(order.amount_charged || 0);
  const paid = Number(order.amount_paid || 0);
  return [
    `إيصال كارك — ${order.order_no || ''}`,
    `العميل: ${order.lead?.name || '—'}`,
    `الشغلانة: ${order.title || ''}`,
    `المبلغ: ${total.toLocaleString('ar-EG')} ج.م`,
    `المدفوع: ${paid.toLocaleString('ar-EG')} ج.م`,
    `المتبقي: ${Math.max(total - paid, 0).toLocaleString('ar-EG')} ج.م`,
    order.partner?.name ? `تم التنفيذ عن طريق: ${order.partner.name}` : '',
    `التاريخ: ${order.order_date || ''}`,
    'شكرًا لتعاملك مع كارك.',
  ].filter(Boolean).join('\n');
}

const labelOf = (list, key, lang) => {
  const item = list.find((x) => x.key === key);
  return item ? (lang === 'ar' ? item.ar : item.en) : (key || '—');
};

export const ordersService = {
  _query({ search = '', payment = '', partnerId = '', from = '', to = '' } = {}) {
    const supabase = getSupabaseClient();
    let q = supabase
      .from('crm_orders')
      .select('*, lead:crm_leads(id, name, phone), partner:crm_partners(id, name, type)', { count: 'exact' })
      .is('deleted_at', null);
    if (search.trim()) {
      const s = search.trim();
      q = q.or(`title.ilike.%${s}%,order_no.ilike.%${s}%,notes.ilike.%${s}%,description.ilike.%${s}%`);
    }
    if (payment) q = q.eq('payment_status', payment);
    if (partnerId) q = q.eq('partner_id', partnerId);
    if (from) q = q.gte('order_date', from);
    if (to) q = q.lte('order_date', to);
    return q;
  },

  /** One page of orders, newest first, plus the total that matches the filter. */
  async list({ page = 0, pageSize = 25, ...filters } = {}) {
    const start = page * pageSize;
    const { data, error, count } = await this._query(filters)
      .order('order_date', { ascending: false })
      .order('created_at', { ascending: false })
      .range(start, start + pageSize - 1);
    if (error) throw error;
    return { rows: data || [], count: count || 0 };
  },

  /** Money over everything that matches the filter, not just the visible page. */
  async totals(filters = {}) {
    const { data, error } = await this._query(filters).order('order_date', { ascending: false }).limit(2000);
    if (error) throw error;
    const rows = data || [];
    return {
      count: rows.length,
      revenue: rows.reduce((s, r) => s + Number(r.amount_charged || 0), 0),
      commission: rows.reduce((s, r) => s + Number(r.commission_amount || 0), 0),
      outstanding: rows.reduce((s, r) => s + Math.max(Number(r.amount_charged || 0) - Number(r.amount_paid || 0), 0), 0),
    };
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


const QUOTE_STATUSES = [
  { key: 'draft', ar: 'مسودة', en: 'Draft', color: '#64748b' },
  { key: 'sent', ar: 'متبعت', en: 'Sent', color: '#f59e0b' },
  { key: 'accepted', ar: 'اتقبل', en: 'Accepted', color: '#16a34a' },
  { key: 'declined', ar: 'مرفوض', en: 'Declined', color: '#dc2626' },
  { key: 'expired', ar: 'انتهت صلاحيته', en: 'Expired', color: '#64748b' },
];

const SENT_VIA = [
  { key: 'whatsapp', ar: 'واتساب', en: 'WhatsApp' },
  { key: 'email', ar: 'إيميل', en: 'Email' },
  { key: 'phone', ar: 'تليفون', en: 'Phone' },
  { key: 'in_person', ar: 'مقابلة', en: 'In person' },
  { key: 'other', ar: 'طريقة تانية', en: 'Other' },
];

export const quotesService = {
  async list({ page = 0, pageSize = 25, from = '', to = '', status = '' } = {}) {
    const supabase = getSupabaseClient();
    let q = supabase
      .from('crm_quotes')
      .select('*, lead:crm_leads(id, name), partner:crm_partners(id, name)', { count: 'exact' })
      .is('deleted_at', null);
    if (from) q = q.gte('created_at', `${from}T00:00:00`);
    if (to) q = q.lte('created_at', `${to}T23:59:59`);
    if (status) q = q.eq('status', status);
    const start = page * pageSize;
    const { data, error, count } = await q
      .order('created_at', { ascending: false })
      .range(start, start + pageSize - 1);
    if (error) throw error;
    return { rows: data || [], count: count || 0 };
  },
  async create(payload) {
    const supabase = getSupabaseClient();
    const { data, error } = await supabase.from('crm_quotes').insert(payload).select().single();
    if (error) throw error;
    return data;
  },
  async setStatus(id, status, expectedUpdatedAt = null) {
    const supabase = getSupabaseClient();
    let q = supabase.from('crm_quotes')
      .update({ status, decided_at: ['accepted', 'declined'].includes(status) ? new Date().toISOString() : null })
      .eq('id', id);
    if (expectedUpdatedAt) q = q.eq('updated_at', expectedUpdatedAt);
    const { data, error } = await q.select();
    if (error) throw error;
    if (!data || !data.length) throw new Error('حد تاني عدّل العرض ده. اعمل تحديث وشوف آخر نسخة.');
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

  /* ---------- quotes ---------- */
  const quoteLead = document.getElementById('quote-lead');
  const quoteVia = document.getElementById('quote-via');
  const quotesList = document.getElementById('quotes-list');
  (leads || []).forEach((l) => quoteLead.insertAdjacentHTML('beforeend', `<option value="${escapeHtml(l.id)}">${escapeHtml(l.name)}</option>`));
  SENT_VIA.forEach((v) => quoteVia.insertAdjacentHTML('beforeend', `<option value="${v.key}">${escapeHtml(lang === 'ar' ? v.ar : v.en)}</option>`));
  const validEl = document.getElementById('quote-valid');
  if (validEl) validEl.value = new Date(Date.now() + 7 * 86400000).toISOString().slice(0, 10);

  const quoteById = new Map();
  let quotePage = 0;
  const QUOTE_PAGE = 25;
  async function loadQuotes() {
    quotesList.innerHTML = '<div class="crm-loading">جاري التحميل...</div>';
    try {
      const { rows, count } = await quotesService.list({
        page: quotePage,
        pageSize: QUOTE_PAGE,
        from: document.getElementById('q-from')?.value || '',
        to: document.getElementById('q-to')?.value || '',
      });
      quoteById.clear();
      rows.forEach((q) => quoteById.set(q.id, q));
      if (!rows.length) {
        quotesList.innerHTML = '<div class="crm-empty">مفيش عروض أسعار في الفترة دي.</div>';
        return;
      }
      quotesList.innerHTML = `<div class="crm-table-wrap"><table class="crm-table">
        <thead><tr><th>العرض</th><th>العميل</th><th>المبلغ</th><th>صالح لحد</th><th>الحالة</th><th>إجراء</th></tr></thead>
        <tbody>${rows.map((q) => {
          const st = QUOTE_STATUSES.find((x) => x.key === q.status) || { color: '#64748b' };
          return `<tr>
            <td><strong>${escapeHtml(q.quote_no || '')}</strong><br/><small>${escapeHtml(q.title)}</small></td>
            <td>${escapeHtml(q.lead?.name || '—')}</td>
            <td>${escapeHtml(money(q.amount))}</td>
            <td>${escapeHtml(q.valid_until || '—')}</td>
            <td><span class="crm-pill" style="background:${st.color};color:#fff">${escapeHtml(labelOf(QUOTE_STATUSES, q.status, lang))}</span></td>
            <td>${q.status === 'sent' ? `
              <button type="button" class="btn btn-sm btn-outline q-acc" data-id="${escapeHtml(q.id)}">اتقبل</button>
              <button type="button" class="btn btn-sm btn-outline q-dec" data-id="${escapeHtml(q.id)}">مرفوض</button>`
              : (q.status === 'accepted' ? `<button type="button" class="btn btn-sm btn-primary q-order" data-id="${escapeHtml(q.id)}">اعمل طلب</button>` : '—')}</td>
          </tr>`;
        }).join('')}</tbody></table></div>${pagerHtml('q', quotePage, QUOTE_PAGE, count)}`;
      quotesList.querySelectorAll('.q-acc').forEach((b) => b.addEventListener('click', () => setQuote(b.dataset.id, 'accepted')));
      quotesList.querySelectorAll('.q-dec').forEach((b) => b.addEventListener('click', () => setQuote(b.dataset.id, 'declined')));
      quotesList.querySelectorAll('.q-order').forEach((b) => b.addEventListener('click', () => quoteToOrder(b.dataset.id)));
      quotesList.querySelectorAll('[data-pager]').forEach((b) => b.addEventListener('click', () => {
        quotePage = Math.max(0, quotePage + Number(b.dataset.dir));
        loadQuotes();
      }));
    } catch (err) {
      quotesList.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
    }
  }

  async function setQuote(id, status) {
    const q = quoteById.get(id);
    try {
      await quotesService.setStatus(id, status, q?.updated_at || null);
      showToast(status === 'accepted' ? 'تم تسجيل قبول العرض' : 'تم تسجيل رفض العرض', 'success');
      await loadQuotes();
    } catch (err) { showToast(err.message, 'error'); }
  }

  document.getElementById('quote-form')?.addEventListener('submit', async (e) => {
    e.preventDefault();
    const fd = new FormData(e.target);
    const btn = e.target.querySelector('button[type="submit"]');
    btn.disabled = true;
    try {
      await quotesService.create({
        lead_id: fd.get('lead_id'),
        title: String(fd.get('title') || '').trim(),
        amount: Number(fd.get('amount') || 0),
        valid_until: fd.get('valid_until') || null,
        sent_via: fd.get('sent_via') || 'whatsapp',
        status: 'sent',
        sent_at: new Date().toISOString(),
        created_by: ctx.currentStaff?.id || null,
      });
      e.target.reset();
      if (validEl) validEl.value = new Date(Date.now() + 7 * 86400000).toISOString().slice(0, 10);
      showToast('تم حفظ عرض السعر', 'success');
      await loadQuotes();
    } catch (err) {
      showToast(err.message, 'error');
    } finally { btn.disabled = false; }
  });

  const money = (n) => formatCurrencyEGP(Number(n || 0), lang);
  const rowsById = new Map();

  let orderPage = 0;
  const ORDER_PAGE = 25;
  function orderFilters() {
    return {
      search: document.getElementById('o-search').value,
      payment: filterPay.value,
      partnerId: filterPartner.value,
      from: document.getElementById('o-from')?.value || '',
      to: document.getElementById('o-to')?.value || '',
    };
  }

  async function load() {
    listEl.innerHTML = '<div class="crm-loading">جاري التحميل...</div>';
    try {
      const filters = orderFilters();
      const [{ rows, count }, totals] = await Promise.all([
        ordersService.list({ page: orderPage, pageSize: ORDER_PAGE, ...filters }),
        ordersService.totals(filters),
      ]);
      rowsById.clear();
      rows.forEach((r) => rowsById.set(r.id, r));

      document.getElementById('kpi-orders').textContent = String(totals.count);
      document.getElementById('kpi-revenue').textContent = money(totals.revenue);
      document.getElementById('kpi-commission').textContent = money(totals.commission);
      document.getElementById('kpi-outstanding').textContent = money(totals.outstanding);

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
            <td><button type="button" class="btn btn-sm btn-outline o-pay-btn" data-id="${escapeHtml(r.id)}">تحديث الدفع</button>
              <button type="button" class="btn btn-sm btn-outline o-rcpt" data-id="${escapeHtml(r.id)}">إيصال</button></td>
          </tr>`;
        }).join('')}</tbody></table></div>${pagerHtml('o', orderPage, ORDER_PAGE, count)}`;

      listEl.querySelectorAll('.o-pay-btn').forEach((btn) => btn.addEventListener('click', () => openPayment(btn.dataset.id)));
      listEl.querySelectorAll('.o-rcpt').forEach((btn) => btn.addEventListener('click', () => openReceipt(btn.dataset.id)));
      listEl.querySelectorAll('[data-pager]').forEach((btn) => btn.addEventListener('click', () => {
        orderPage = Math.max(0, orderPage + Number(btn.dataset.dir));
        load();
      }));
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

  function waLink(phone, text) {
    const digits = String(phone || '').replace(/[^\d]/g, '');
    if (!digits) return '';
    const intl = digits.startsWith('00') ? digits.slice(2) : (digits.startsWith('0') ? `20${digits.slice(1)}` : digits);
    return `https://wa.me/${intl}?text=${encodeURIComponent(text)}`;
  }

  function printReceipt(r) {
    const total = Number(r.amount_charged || 0);
    const paid = Number(r.amount_paid || 0);
    const left = Math.max(total - paid, 0);
    const w = window.open('', '_blank', 'width=420,height=680');
    if (!w) { showToast('المتصفح منع فتح نافذة الطباعة', 'error'); return; }
    w.document.write(`<!doctype html><html dir="rtl" lang="ar"><head><meta charset="utf-8"><title>${escapeHtml(r.order_no || 'إيصال')}</title>
      <style>body{font-family:system-ui,Segoe UI,Arial;padding:20px;color:#0f172a}h1{font-size:20px;margin:0 0 2px}
      .muted{color:#64748b;font-size:12px}table{width:100%;border-collapse:collapse;margin-top:16px;font-size:14px}
      td{padding:8px 0;border-bottom:1px solid #e2e8f0}td:last-child{text-align:left;font-weight:600}
      .total td{border:0;padding-top:12px;font-size:15px}</style></head><body>
      <h1>كارك</h1>
      <div class="muted">إيصال ${escapeHtml(r.order_no || '')} — ${escapeHtml(r.order_date || '')}</div>
      <table>
        <tr><td>العميل</td><td>${escapeHtml(r.lead?.name || '—')}</td></tr>
        <tr><td>الشغلانة</td><td>${escapeHtml(r.title || '')}</td></tr>
        ${r.partner?.name ? `<tr><td>تم التنفيذ عن طريق</td><td>${escapeHtml(r.partner.name)}</td></tr>` : ''}
        <tr><td>المبلغ</td><td>${total.toLocaleString('ar-EG')} ج.م</td></tr>
        <tr><td>المدفوع</td><td>${paid.toLocaleString('ar-EG')} ج.م</td></tr>
        <tr class="total"><td>المتبقي</td><td>${left.toLocaleString('ar-EG')} ج.م</td></tr>
      </table>
      <p class="muted">شكرًا لتعاملك مع كارك.</p>
      <script>window.onload = function () { window.print(); };<\/script>
      </body></html>`);
    w.document.close();
  }

  function openReceipt(id) {
    const r = rowsById.get(id);
    if (!r) return;
    document.getElementById('rcpt-modal')?.remove();
    const text = receiptLines(r);
    const total = Number(r.amount_charged || 0);
    const paid = Number(r.amount_paid || 0);
    const left = Math.max(total - paid, 0);
    const wa = waLink(r.lead?.phone, text);
    const modal = document.createElement('div');
    modal.id = 'rcpt-modal';
    modal.className = 'crm-modal-backdrop';
    modal.setAttribute('dir', 'rtl');
    modal.innerHTML = `<div class="crm-modal" style="max-width:460px;width:calc(100% - 24px)">
      <div class="crm-modal-header">
        <h3 style="margin:0;font-size:17px">إيصال ${escapeHtml(r.order_no || '')}</h3>
        <button type="button" class="btn btn-sm btn-ghost" id="rcpt-close">✕</button>
      </div>
      <div style="padding:4px 2px 0">
        <div class="crm-card" style="padding:14px">
          <div style="display:flex;justify-content:space-between;font-size:13px"><span class="text-muted">العميل</span><strong>${escapeHtml(r.lead?.name || '—')}</strong></div>
          <div style="display:flex;justify-content:space-between;font-size:13px;margin-top:6px"><span class="text-muted">الشغلانة</span><span>${escapeHtml(r.title || '')}</span></div>
          ${r.partner?.name ? `<div style="display:flex;justify-content:space-between;font-size:13px;margin-top:6px"><span class="text-muted">عن طريق</span><span>${escapeHtml(r.partner.name)}</span></div>` : ''}
          <div style="display:flex;justify-content:space-between;font-size:13px;margin-top:6px"><span class="text-muted">المبلغ</span><span>${escapeHtml(money(total))}</span></div>
          <div style="display:flex;justify-content:space-between;font-size:13px;margin-top:6px"><span class="text-muted">المدفوع</span><span>${escapeHtml(money(paid))}</span></div>
          <div style="display:flex;justify-content:space-between;font-size:14px;margin-top:6px"><strong>المتبقي</strong><strong>${escapeHtml(money(left))}</strong></div>
          <div style="display:flex;justify-content:space-between;font-size:13px;margin-top:6px"><span class="text-muted">التاريخ</span><span>${escapeHtml(r.order_date || '')}</span></div>
        </div>
        <div style="display:flex;gap:8px;flex-wrap:wrap;margin-top:12px">
          <button type="button" class="btn btn-sm btn-outline" id="rcpt-print">طباعة / PDF</button>
          <button type="button" class="btn btn-sm btn-outline" id="rcpt-copy">نسخ النص</button>
          ${wa ? `<a class="btn btn-sm btn-primary" href="${wa}" target="_blank" rel="noopener">واتساب</a>` : ''}
        </div>
        <p class="text-muted" style="font-size:12px;margin-top:10px">النص اللي هيتبعت: </p>
        <pre id="rcpt-text" style="white-space:pre-wrap;background:#f8fafc;border:1px solid #e2e8f0;border-radius:10px;padding:10px;font-size:12.5px;margin:0">${escapeHtml(text)}</pre>
      </div>
    </div>`;
    document.body.appendChild(modal);
    const close = () => modal.remove();
    modal.querySelector('#rcpt-close').addEventListener('click', close);
    modal.addEventListener('click', (ev) => { if (ev.target === modal) close(); });
    modal.querySelector('#rcpt-print').addEventListener('click', () => printReceipt(r));
    modal.querySelector('#rcpt-copy').addEventListener('click', async () => {
      try {
        await navigator.clipboard.writeText(text);
        showToast('اتنسخ النص', 'success');
      } catch {
        showToast('النسخ مش متاح — علّم على النص وانسخه', 'error');
      }
    });
  }

  async function quoteToOrder(id) {
    const q = quoteById.get(id);
    if (!q) return;
    if (!window.confirm(`تحويل العرض ${q.quote_no || ''} إلى طلب بمبلغ ${q.amount} ج.م؟`)) return;
    try {
      let pct = 10;
      if (q.partner_id) {
        const { data } = await supabase.from('crm_partners').select('commission_pct').eq('id', q.partner_id).maybeSingle();
        if (data && data.commission_pct != null) pct = Number(data.commission_pct);
      }
      await ordersService.create({
        lead_id: q.lead_id || null,
        partner_id: q.partner_id || null,
        quote_id: q.id,
        title: q.title,
        amount_charged: Number(q.amount || 0),
        commission_pct: pct,
        payment_status: 'unpaid',
        amount_paid: 0,
        order_date: new Date().toISOString().slice(0, 10),
        governorate: DEFAULT_GOVERNORATE,
        recorded_by: ctx.currentStaff?.id || null,
        notes: `من عرض السعر ${q.quote_no || ''}`,
      });
      showToast('اتعمل طلب من عرض السعر', 'success');
      orderPage = 0;
      await Promise.all([load(), loadQuotes()]);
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

  // a search hit opens the order or the quote it names
  const deep = new URLSearchParams(window.location.search);
  const deepOrder = deep.get('order');
  const deepQuote = deep.get('quote');
  if (deepOrder) document.getElementById('o-search').value = deepOrder;
  if (deepQuote && document.getElementById('q-from')) {
    const box = document.getElementById('o-search');
    if (!box.value) box.value = deepQuote;
  }

  document.getElementById('o-search')?.addEventListener('input', () => {
    clearTimeout(window.__oTimer);
    window.__oTimer = setTimeout(() => { orderPage = 0; load(); }, 350);
  });
  [filterPay, filterPartner].forEach((el) => el?.addEventListener('change', () => { orderPage = 0; load(); }));
  ['o-from', 'o-to'].forEach((id) => document.getElementById(id)?.addEventListener('change', () => { orderPage = 0; load(); }));
  ['q-from', 'q-to'].forEach((id) => document.getElementById(id)?.addEventListener('change', () => { quotePage = 0; loadQuotes(); }));

  await Promise.all([load(), loadQuotes()]);
}
