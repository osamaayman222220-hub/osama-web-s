/**
 * CARAK CRM - one search box across customers, partners, orders, quotes, notes and tasks.
 * Each hit is labelled with what it is and opens the page that owns it.
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { escapeHtml } from './app.js';

const esc = (v) => String(v ?? '').replace(/%/g, '');

async function searchCustomers(supabase, q) {
  const { data } = await supabase.from('crm_leads')
    .select('id, name, phone, stage, area')
    .eq('record_kind', 'customer').is('deleted_at', null)
    .or(`name.ilike.%${esc(q)}%,phone.ilike.%${esc(q)}%,area.ilike.%${esc(q)}%,email.ilike.%${esc(q)}%`)
    .limit(8);
  return (data || []).map((r) => ({
    kind: 'customer', label: 'عميل', icon: '👤', title: r.name,
    subtitle: [r.phone, r.area].filter(Boolean).join(' — '),
    href: `./customer.html?id=${r.id}`,
  }));
}

async function searchPartners(supabase, q) {
  const { data } = await supabase.from('crm_partners')
    .select('id, name, phone, area, type, status')
    .is('deleted_at', null)
    .or(`name.ilike.%${esc(q)}%,phone.ilike.%${esc(q)}%,area.ilike.%${esc(q)}%,email.ilike.%${esc(q)}%`)
    .limit(8);
  return (data || []).map((r) => ({
    kind: 'partner', label: 'شريك', icon: '🤝', title: r.name,
    subtitle: [r.phone, r.area].filter(Boolean).join(' — '),
    href: `./partner.html?id=${r.id}`,
  }));
}

async function searchOrders(supabase, q) {
  const { data } = await supabase.from('crm_orders')
    .select('id, order_no, title, amount_charged, order_date, lead:crm_leads(id, name)')
    .is('deleted_at', null)
    .or(`order_no.ilike.%${esc(q)}%,title.ilike.%${esc(q)}%,notes.ilike.%${esc(q)}%,description.ilike.%${esc(q)}%`)
    .limit(8);
  return (data || []).map((r) => ({
    kind: 'order', label: 'طلب', icon: '🧾', title: `${r.order_no || ''} — ${r.title || ''}`,
    subtitle: [r.lead?.name, r.order_date, r.amount_charged ? `${Number(r.amount_charged).toLocaleString('ar-EG')} ج.م` : ''].filter(Boolean).join(' — '),
    href: `./orders.html?order=${encodeURIComponent(r.order_no || '')}`,
  }));
}

async function searchQuotes(supabase, q) {
  const { data } = await supabase.from('crm_quotes')
    .select('id, quote_no, title, amount, status, lead:crm_leads(id, name)')
    .is('deleted_at', null)
    .or(`quote_no.ilike.%${esc(q)}%,title.ilike.%${esc(q)}%,notes.ilike.%${esc(q)}%`)
    .limit(8);
  return (data || []).map((r) => ({
    kind: 'quote', label: 'عرض سعر', icon: '📄', title: `${r.quote_no || ''} — ${r.title || ''}`,
    subtitle: [r.lead?.name, r.amount ? `${Number(r.amount).toLocaleString('ar-EG')} ج.م` : ''].filter(Boolean).join(' — '),
    href: `./orders.html?quote=${encodeURIComponent(r.quote_no || '')}`,
  }));
}

async function searchActivities(supabase, q) {
  const { data } = await supabase.from('crm_activities')
    .select('id, outcome, notes, activity_date, lead_id, partner_id')
    .or(`outcome.ilike.%${esc(q)}%,notes.ilike.%${esc(q)}%`)
    .limit(8);
  return (data || []).map((r) => ({
    kind: 'note', label: 'ملاحظة', icon: '📝', title: r.outcome || r.notes || '',
    subtitle: r.activity_date || '',
    href: r.lead_id ? `./customer.html?id=${r.lead_id}` : (r.partner_id ? `./partner.html?id=${r.partner_id}` : './activities.html'),
  }));
}

async function searchTasks(supabase, q) {
  const { data } = await supabase.from('crm_tasks')
    .select('id, title, due_date, status, assigned_to')
    .or(`title.ilike.%${esc(q)}%,description.ilike.%${esc(q)}%`)
    .limit(8);
  return (data || []).map((r) => ({
    kind: 'task', label: 'مهمة', icon: '✅', title: r.title || '',
    subtitle: [r.due_date, r.status].filter(Boolean).join(' — '),
    href: './tasks.html',
  }));
}

export async function runSearch(term) {
  const q = String(term || '').trim();
  if (q.length < 2 || !isSupabaseConfigured()) return [];
  const supabase = getSupabaseClient();
  const groups = await Promise.all([
    searchCustomers(supabase, q).catch(() => []),
    searchPartners(supabase, q).catch(() => []),
    searchOrders(supabase, q).catch(() => []),
    searchQuotes(supabase, q).catch(() => []),
    searchActivities(supabase, q).catch(() => []),
    searchTasks(supabase, q).catch(() => []),
  ]);
  return groups.flat();
}

function panel() {
  let el = document.getElementById('crm-search-panel');
  if (el) return el;
  el = document.createElement('div');
  el.id = 'crm-search-panel';
  el.style.cssText = [
    'position:fixed', 'top:64px', 'inset-inline-start:12px', 'z-index:9600',
    'width:min(460px,calc(100vw - 24px))', 'max-height:70vh', 'overflow:auto',
    'background:#fff', 'border:1px solid #e2e8f0', 'border-radius:14px',
    'box-shadow:0 16px 40px rgba(15,23,42,.18)', 'padding:10px',
  ].join(';');
  document.body.appendChild(el);
  return el;
}

function close() {
  document.getElementById('crm-search-panel')?.remove();
}

export function wireGlobalSearch(lang = 'ar') {
  const input = document.getElementById('crm-search-input');
  if (!input) return;
  const ar = lang !== 'en';
  let timer = null;
  const render = (rows, term) => {
    const el = panel();
    el.setAttribute('dir', ar ? 'rtl' : 'ltr');
    if (!term || term.trim().length < 2) {
      el.innerHTML = `<p class="text-muted" style="margin:6px;font-size:13px">${ar ? 'اكتب حرفين على الأقل — بيدور في العملاء والشركاء والطلبات والعروض والملاحظات والمهام.' : 'Type at least two letters.'}</p>`;
      return;
    }
    if (!rows.length) {
      el.innerHTML = `<p class="text-muted" style="margin:6px;font-size:13px">${ar ? 'مفيش نتائج لـ «' + escapeHtml(term) + '».' : 'No results.'}</p>`;
      return;
    }
    el.innerHTML = rows.map((r) => `<a class="search-hit" href="${r.href}" style="display:block;text-decoration:none;color:inherit;background:#f8fafc;border:1px solid #e2e8f0;border-radius:10px;padding:9px 11px;margin-bottom:8px">
        <div style="display:flex;gap:8px;align-items:center">
          <span>${r.icon}</span>
          <span class="crm-pill" style="font-size:11px;background:#e2e8f0;color:#0f172a">${escapeHtml(r.label)}</span>
          <strong style="font-size:13.5px">${escapeHtml(r.title || '')}</strong>
        </div>
        <small class="text-muted" style="display:block;margin-top:3px">${escapeHtml(r.subtitle || '')}</small>
      </a>`).join('');
  };
  input.addEventListener('input', () => {
    clearTimeout(timer);
    const term = input.value;
    timer = setTimeout(async () => {
      try {
        const rows = await runSearch(term);
        render(rows, term);
      } catch {
        render([], term);
      }
    }, 320);
  });
  input.addEventListener('keydown', (e) => { if (e.key === 'Escape') close(); });
  document.addEventListener('click', (e) => {
    if (!e.target.closest('#crm-search-panel') && e.target !== input) close();
  });
}
