/**
 * CARAK CRM - one partner's statement: orders, revenue, commission due,
 * what is settled and what is still open, over a chosen period.
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { escapeHtml, formatCurrencyEGP, showToast } from './app.js';
import { PARTNER_TYPES, PARTNER_STATUSES } from './partners.js';

const labelOf = (list, key, lang) => {
  const item = (list || []).find((x) => x.key === key);
  return item ? (lang === 'ar' ? item.ar : item.en) : (key || '—');
};

export async function mountPartnerPage(ctx) {
  const { lang } = ctx;
  const ar = lang !== 'en';
  const root = document.getElementById('partner-statement-root');
  const id = new URLSearchParams(window.location.search).get('id');
  if (!isSupabaseConfigured()) {
    root.innerHTML = `<div class="crm-empty">${ar ? 'قاعدة البيانات غير متصلة' : 'Not connected'}</div>`;
    return;
  }
  if (!id) {
    root.innerHTML = `<div class="crm-empty">${ar ? 'مفيش شريك محدد.' : 'No partner selected.'} <a href="./partners.html">${ar ? 'ارجع للقائمة' : 'Back'}</a></div>`;
    return;
  }
  const supabase = getSupabaseClient();
  const money = (n) => formatCurrencyEGP(Number(n || 0), lang);

  const monthStart = new Date();
  monthStart.setDate(1);
  const defaults = { from: monthStart.toISOString().slice(0, 10), to: new Date().toISOString().slice(0, 10) };

  root.innerHTML = `
    <div class="crm-card mb-16"><div class="crm-loading">${ar ? 'جاري التحميل...' : 'Loading...'}</div></div>`;

  const { data: partner, error } = await supabase
    .from('crm_partners')
    .select('*')
    .eq('id', id)
    .maybeSingle();
  if (error || !partner) {
    root.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(error?.message || (ar ? 'الشريك مش موجود' : 'Partner not found'))}</div>`;
    return;
  }

  root.innerHTML = `
    <div class="crm-card mb-16">
      <div class="flex-gap" style="justify-content:space-between;align-items:flex-start;gap:12px;flex-wrap:wrap">
        <div>
          <h2 style="margin:0 0 6px;font-size:21px">${escapeHtml(partner.name)}</h2>
          <div class="flex-gap" style="gap:8px;flex-wrap:wrap">
            <span class="crm-pill">${escapeHtml(labelOf(PARTNER_TYPES, partner.type, lang))}</span>
            <span class="crm-pill">${escapeHtml(labelOf(PARTNER_STATUSES, partner.status, lang))}</span>
            <span class="crm-pill">${escapeHtml(partner.governorate || '')}${partner.area ? ` — ${escapeHtml(partner.area)}` : ''}</span>
            <span class="crm-pill">${escapeHtml(String(partner.commission_pct))}%</span>
          </div>
          <p style="margin:8px 0 0">${partner.phone ? `<a href="tel:${escapeHtml(partner.phone)}" dir="ltr">${escapeHtml(partner.phone)}</a>` : ''}</p>
        </div>
        <a class="btn btn-sm btn-outline" href="./partners.html">${ar ? 'كل الشركاء' : 'All partners'}</a>
      </div>
      <div class="crm-form-grid mt-16">
        <div class="crm-field"><label>${ar ? 'من تاريخ' : 'From'}</label><input type="date" class="crm-input" id="st-from" value="${defaults.from}" /></div>
        <div class="crm-field"><label>${ar ? 'لحد تاريخ' : 'To'}</label><input type="date" class="crm-input" id="st-to" value="${defaults.to}" /></div>
      </div>
    </div>

    <div class="crm-grid crm-kpi-grid mb-16">
      <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${ar ? 'طلبات' : 'Orders'}</div><div class="crm-kpi-value" id="st-orders">0</div></div>
      <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${ar ? 'قيمة الشغل' : 'Revenue'}</div><div class="crm-kpi-value" id="st-revenue">0</div></div>
      <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${ar ? 'عمولة مستحقة له' : 'Commission due'}</div><div class="crm-kpi-value text-success" id="st-commission">0</div></div>
      <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${ar ? 'اتسدد منها' : 'Settled'}</div><div class="crm-kpi-value" id="st-settled">0</div></div>
      <div class="crm-card crm-kpi-card"><div class="crm-kpi-label">${ar ? 'لسه مستحق' : 'Still due'}</div><div class="crm-kpi-value text-danger" id="st-open">0</div></div>
    </div>

    <div class="crm-card">
      <h3 class="crm-card-title">${ar ? 'الطلبات في الفترة' : 'Orders in the period'}</h3>
      <div id="st-orders-list"><div class="crm-loading">${ar ? 'جاري التحميل...' : 'Loading...'}</div></div>
    </div>`;

  const rowsById = new Map();

  async function load() {
    const from = document.getElementById('st-from').value || defaults.from;
    const to = document.getElementById('st-to').value || defaults.to;
    const el = document.getElementById('st-orders-list');
    el.innerHTML = `<div class="crm-loading">${ar ? 'جاري التحميل...' : 'Loading...'}</div>`;
    try {
      const { data, error: oErr } = await supabase
        .from('crm_orders')
        .select('id, order_no, title, amount_charged, amount_paid, payment_status, commission_pct, commission_amount, commission_settled, order_date, lead:crm_leads(id, name)')
        .eq('partner_id', id)
        .is('deleted_at', null)
        .gte('order_date', from)
        .lte('order_date', to)
        .order('order_date', { ascending: false });
      if (oErr) throw oErr;
      const rows = data || [];
      rowsById.clear();
      rows.forEach((r) => rowsById.set(r.id, r));
      const sum = (k) => rows.reduce((s, r) => s + Number(r[k] || 0), 0);
      const settled = rows.filter((r) => r.commission_settled).reduce((s, r) => s + Number(r.commission_amount || 0), 0);
      document.getElementById('st-orders').textContent = String(rows.length);
      document.getElementById('st-revenue').textContent = money(sum('amount_charged'));
      document.getElementById('st-commission').textContent = money(sum('commission_amount'));
      document.getElementById('st-settled').textContent = money(settled);
      document.getElementById('st-open').textContent = money(Math.max(sum('commission_amount') - settled, 0));
      if (!rows.length) {
        el.innerHTML = `<div class="crm-empty">${ar ? 'مفيش طلبات للشريك ده في الفترة دي.' : 'No orders for this partner in this period.'}</div>`;
        return;
      }
      const payLabel = (k) => ({ unpaid: 'لم يُدفع', partial: 'مدفوع جزء', paid: 'مدفوع', waived: 'معفي' }[k] || k || '');
      el.innerHTML = `<div class="crm-table-wrap"><table class="crm-table">
        <thead><tr><th>${ar ? 'الطلب' : 'Order'}</th><th>${ar ? 'العميل' : 'Customer'}</th>
        <th>${ar ? 'قيمة' : 'Amount'}</th><th>${ar ? 'عمولة' : 'Commission'}</th>
        <th>${ar ? 'دفع العميل' : 'Customer paid'}</th><th>${ar ? 'العمولة' : 'Commission'}</th>
        <th>${ar ? 'التاريخ' : 'Date'}</th></tr></thead>
        <tbody>${rows.map((r) => `<tr>
          <td><strong>${escapeHtml(r.order_no || '')}</strong><br/><small>${escapeHtml(r.title || '')}</small></td>
          <td>${r.lead ? `<a href="./customer.html?id=${escapeHtml(r.lead.id)}">${escapeHtml(r.lead.name)}</a>` : '—'}</td>
          <td>${escapeHtml(money(r.amount_charged))}</td>
          <td>${escapeHtml(money(r.commission_amount))}<br/><small class="text-muted">${escapeHtml(String(r.commission_pct))}%</small></td>
          <td>${escapeHtml(payLabel(r.payment_status))}${Number(r.amount_paid) ? `<br/><small class="text-muted">${escapeHtml(money(r.amount_paid))}</small>` : ''}</td>
          <td>${r.commission_settled
            ? `<span class="crm-pill" style="background:#16a34a;color:#fff">${ar ? 'اتسددت' : 'Settled'}</span>
               <button type="button" class="btn btn-sm btn-outline st-toggle" data-id="${escapeHtml(r.id)}" data-next="0">${ar ? 'تراجع' : 'Undo'}</button>`
            : `<button type="button" class="btn btn-sm btn-outline st-toggle" data-id="${escapeHtml(r.id)}" data-next="1">${ar ? 'سددت العمولة' : 'Mark settled'}</button>`}</td>
          <td>${escapeHtml(r.order_date || '')}</td>
        </tr>`).join('')}</tbody></table></div>`;
      el.querySelectorAll('.st-toggle').forEach((b) => b.addEventListener('click', () => toggleSettled(b.dataset.id, b.dataset.next === '1')));
    } catch (err) {
      el.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
    }
  }

  async function toggleSettled(orderId, next) {
    try {
      const { error: uErr } = await supabase.from('crm_orders')
        .update({ commission_settled: next, commission_settled_at: next ? new Date().toISOString() : null })
        .eq('id', orderId);
      if (uErr) throw uErr;
      showToast(next ? (ar ? 'تم تسجيل سداد العمولة' : 'Commission settled') : (ar ? 'رجعت العمولة لمستحقة' : 'Reopened'), 'success');
      await load();
    } catch (err) {
      showToast(err.message, 'error');
    }
  }

  document.getElementById('st-from')?.addEventListener('change', load);
  document.getElementById('st-to')?.addEventListener('change', load);
  await load();
}
