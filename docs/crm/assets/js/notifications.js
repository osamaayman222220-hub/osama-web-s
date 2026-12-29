/**
 * CARAK CRM - Notifications Service
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';

function escapeHtml(value) {
  return String(value ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

export const notificationsService = {
  async listUnread() {
    if (!isSupabaseConfigured()) return [];
    const supabase = getSupabaseClient();
    const { data, error } = await supabase
      .from('crm_notifications')
      .select('*')
      .eq('is_read', false)
      .order('created_at', { ascending: false })
      .limit(20);
    if (error) throw error;
    return data || [];
  },

  async markRead(id) {
    const supabase = getSupabaseClient();
    const { error } = await supabase
      .from('crm_notifications')
      .update({ is_read: true, read_at: new Date().toISOString() })
      .eq('id', id);
    if (error) throw error;
  },
};

/** Approval requests still waiting for a decision (managers only, RLS decides). */
export async function listPendingApprovals() {
  if (!isSupabaseConfigured()) return [];
  try {
    const supabase = getSupabaseClient();
    const { data, error } = await supabase
      .from('crm_approval_requests')
      .select('id, title, request_type, requested_by_name, lead_id, created_at')
      .eq('status', 'pending')
      .order('created_at', { ascending: false })
      .limit(20);
    if (error) return [];
    return data || [];
  } catch { return []; }
}

export async function refreshNotificationBadge() {
  const badge = document.getElementById('notif-count');
  if (!badge) return;
  try {
    const [list, pending] = await Promise.all([notificationsService.listUnread(), listPendingApprovals()]);
    const total = list.length + pending.length;
    badge.textContent = String(total);
    badge.hidden = total === 0;
  } catch {
    badge.textContent = '0';
  }
}

function closeNotifPanel() {
  document.getElementById('notif-panel')?.remove();
}

/** Small panel under the bell: pending approvals first, then unread alerts. */
export async function openNotificationsPanel(lang = 'ar') {
  const existing = document.getElementById('notif-panel');
  if (existing) { existing.remove(); return; }
  const ar = lang !== 'en';
  const panel = document.createElement('div');
  panel.id = 'notif-panel';
  panel.setAttribute('dir', ar ? 'rtl' : 'ltr');
  panel.style.cssText = [
    'position:fixed', 'top:64px', 'inset-inline-end:12px', 'z-index:9500',
    'width:min(360px,calc(100vw - 24px))', 'max-height:70vh', 'overflow:auto',
    'background:#fff', 'border:1px solid #e2e8f0', 'border-radius:14px',
    'box-shadow:0 16px 40px rgba(15,23,42,.18)', 'padding:12px',
  ].join(';');
  panel.innerHTML = `<div class="crm-loading" style="padding:8px">${ar ? 'جاري التحميل...' : 'Loading...'}</div>`;
  document.body.appendChild(panel);

  const [pending, unread] = await Promise.all([listPendingApprovals(), notificationsService.listUnread().catch(() => [])]);
  const rowStyle = 'display:block;width:100%;text-align:inherit;background:#f8fafc;border:1px solid #e2e8f0;border-radius:10px;padding:9px 11px;margin-bottom:8px;font-size:13px;cursor:pointer';
  const pendingHtml = pending.length
    ? pending.map((r) => `<button type="button" class="notif-row" data-href="./approvals.html" style="${rowStyle}">
         <strong>${escapeHtml(r.title)}</strong><br/>
         <small class="text-muted">${escapeHtml(r.requested_by_name || '')}</small>
       </button>`).join('')
    : `<p class="text-muted" style="font-size:13px;margin:0 0 8px">${ar ? 'مفيش طلبات مستنية قرارك.' : 'No approvals waiting.'}</p>`;
  const unreadHtml = unread.length
    ? unread.map((n) => `<button type="button" class="notif-row" data-read="${escapeHtml(n.id)}" data-href="${n.link_url ? escapeHtml(n.link_url) : (n.related_lead_id ? `./customer.html?id=${escapeHtml(n.related_lead_id)}` : './activities.html')}" style="${rowStyle}">
         <strong>${escapeHtml(n.title || '')}</strong><br/>
         <small class="text-muted">${escapeHtml(n.message || '')}</small>
       </button>`).join('')
    : `<p class="text-muted" style="font-size:13px;margin:0">${ar ? 'مفيش تنبيهات جديدة.' : 'No new alerts.'}</p>`;

  panel.innerHTML = `
    <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:10px">
      <strong style="font-size:14px">${ar ? 'التنبيهات' : 'Notifications'}</strong>
      <button type="button" id="notif-close" style="background:none;border:0;font-size:16px;cursor:pointer;color:#64748b">✕</button>
    </div>
    <div style="font-size:12px;color:#64748b;margin:0 0 6px">${ar ? 'طلبات موافقة بانتظارك' : 'Approvals waiting for you'} (${pending.length})</div>
    ${pendingHtml}
    <div style="font-size:12px;color:#64748b;margin:10px 0 6px">${ar ? 'تنبيهات غير مقروءة' : 'Unread alerts'} (${unread.length})</div>
    ${unreadHtml}`;

  panel.querySelector('#notif-close')?.addEventListener('click', closeNotifPanel);
  panel.querySelectorAll('.notif-row').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const readId = btn.dataset.read;
      if (readId) { try { await notificationsService.markRead(readId); } catch { /* ignore */ } }
      const href = btn.dataset.href;
      closeNotifPanel();
      if (href) window.location.href = href;
    });
  });
}
