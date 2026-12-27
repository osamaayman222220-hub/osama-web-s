/**
 * CARAK CRM - Employee code gate
 *
 * Customer pages and customer lists ask for the signed-in employee's own code
 * once per session. The check happens in the database (crm_unlock_with_code), which
 * also records who unlocked, when and on which page, and writes the audit entry.
 *
 * The unlock lives in sessionStorage, so closing the tab clears it, and the idle
 * logout clears it explicitly (see clearCodeUnlock).
 */

import { getSupabaseClient } from './supabase.js';
import { getCurrentUser } from './auth.js?v=2';
import { signOut } from './auth.js?v=2';

const UNLOCK_PREFIX = 'crm_code_unlock';

function escapeHtml(value) {
  return String(value ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function unlockKey(userId) {
  return `${UNLOCK_PREFIX}:${userId}`;
}

export function isCodeUnlocked(userId) {
  if (!userId) return false;
  try { return sessionStorage.getItem(unlockKey(userId)) === '1'; } catch { return false; }
}

export function clearCodeUnlock(userId) {
  try {
    if (userId) sessionStorage.removeItem(unlockKey(userId));
    else Object.keys(sessionStorage).filter((k) => k.startsWith(UNLOCK_PREFIX)).forEach((k) => sessionStorage.removeItem(k));
  } catch { /* nothing to clear */ }
}

function buildGate(lang) {
  const ar = lang !== 'en';
  const overlay = document.createElement('div');
  overlay.id = 'code-gate';
  overlay.setAttribute('dir', ar ? 'rtl' : 'ltr');
  overlay.style.cssText = [
    'position:fixed', 'inset:0', 'z-index:9800', 'background:rgba(15,23,42,.72)',
    'display:flex', 'align-items:center', 'justify-content:center', 'padding:16px',
    'backdrop-filter:blur(2px)',
  ].join(';');
  overlay.innerHTML = `
    <div style="background:#fff;border-radius:16px;padding:20px;width:min(420px,100%);box-shadow:0 20px 50px rgba(0,0,0,.35)">
      <h3 style="margin:0 0 6px;font-size:18px;color:#0f172a">${ar ? 'كود الموظف' : 'Employee code'}</h3>
      <p style="margin:0 0 14px;font-size:13px;color:#5b6b7f;line-height:1.7">
        ${ar
          ? 'اكتب كودك الوظيفي (زي EMP-004) قبل ما تفتح بيانات العملاء. الكود بيتطلب مرة واحدة في كل جلسة.'
          : 'Enter your employee code (e.g. EMP-004) before opening customer data. It is asked once per session.'}
      </p>
      <form id="code-gate-form" autocomplete="off">
        <input id="code-gate-input" type="text" inputmode="text" autocapitalize="characters" spellcheck="false"
               placeholder="EMP-000" dir="ltr"
               style="width:100%;box-sizing:border-box;border:1px solid #cbd5e1;border-radius:10px;padding:12px;font-size:18px;text-align:center;letter-spacing:2px;font-family:inherit" />
        <div id="code-gate-error" style="color:#dc2626;font-size:13px;margin-top:8px;min-height:18px"></div>
        <button type="submit" id="code-gate-submit"
                style="width:100%;margin-top:6px;background:#ea580c;color:#fff;border:0;border-radius:10px;padding:12px;font-size:15px;font-weight:600;cursor:pointer">
          ${ar ? 'فتح' : 'Unlock'}
        </button>
      </form>
      <div style="text-align:center;margin-top:10px">
        <a href="#" id="code-gate-out" style="font-size:12.5px;color:#64748b">${ar ? 'تسجيل الخروج' : 'Sign out'}</a>
      </div>
    </div>`;
  document.body.appendChild(overlay);
  return overlay;
}

/**
 * Resolves once the employee code has been accepted for this session.
 * pageKey is recorded with the unlock (customer, leads, pipeline, ...).
 */
export async function requireCodeUnlock({ lang = 'ar', pageKey = 'customer' } = {}) {
  const user = await getCurrentUser();
  if (!user) return false;
  if (isCodeUnlocked(user.id)) return true;

  const ar = lang !== 'en';
  const overlay = buildGate(lang);
  const input = overlay.querySelector('#code-gate-input');
  const errBox = overlay.querySelector('#code-gate-error');
  const form = overlay.querySelector('#code-gate-form');
  input.focus();

  return new Promise((resolve) => {
    let busy = false;
    form.addEventListener('submit', async (e) => {
      e.preventDefault();
      if (busy) return;
      const code = String(input.value || '').trim();
      if (!code) {
        errBox.textContent = ar ? 'اكتب الكود الأول.' : 'Type the code first.';
        return;
      }
      busy = true;
      errBox.textContent = '';
      try {
        const supabase = getSupabaseClient();
        const { data, error } = await supabase.rpc('crm_unlock_with_code', { p_code: code, p_page: pageKey });
        if (error) throw error;
        if (data && data.ok) {
          try { sessionStorage.setItem(unlockKey(user.id), '1'); } catch { /* ignore */ }
          overlay.remove();
          resolve(true);
          return;
        }
        const reason = data?.reason;
        if (reason === 'no_code') {
          // Nobody can type a code that was never set: let them through and say so.
          errBox.textContent = ar
            ? 'مفيش كود مسجل لحسابك. اطلب من المدير يحدد الكود من إدارة الموظفين.'
            : 'No code is set on your account. Ask your manager to set one.';
          return;
        }
        errBox.textContent = ar ? 'الكود غلط. جرّب تاني.' : 'Wrong code. Try again.';
        input.select();
      } catch (err) {
        errBox.textContent = err.message || (ar ? 'تعذر التحقق.' : 'Could not verify.');
      } finally {
        busy = false;
      }
    });

    overlay.querySelector('#code-gate-out').addEventListener('click', async (e) => {
      e.preventDefault();
      clearCodeUnlock(user.id);
      try { await signOut(); } catch { /* ignore */ }
      window.location.replace('./login.html');
    });
  });
}

/** Today's unlocks, for the admin screen. */
export async function listTodayUnlocks() {
  try {
    const supabase = getSupabaseClient();
    const { data, error } = await supabase
      .from('crm_v_code_unlocks_today')
      .select('*')
      .order('unlocked_at', { ascending: false })
      .limit(200);
    if (error) throw error;
    return data || [];
  } catch {
    return [];
  }
}

export function renderUnlockList(el, rows, lang = 'ar') {
  const ar = lang !== 'en';
  if (!el) return;
  if (!rows.length) {
    el.innerHTML = `<div class="crm-empty">${ar ? 'محدش فتح شاشة عميل النهاردة.' : 'Nobody unlocked customer screens today.'}</div>`;
    return;
  }
  const time = (iso) => new Date(iso).toLocaleTimeString(ar ? 'ar-EG' : 'en-GB', { hour: '2-digit', minute: '2-digit' });
  el.innerHTML = `<div class="crm-table-wrap"><table class="crm-table">
    <thead><tr><th>${ar ? 'الموظف' : 'Employee'}</th><th>${ar ? 'الكود' : 'Code'}</th><th>${ar ? 'الصفحة' : 'Page'}</th><th>${ar ? 'الوقت' : 'Time'}</th></tr></thead>
    <tbody>${rows.map((r) => `<tr>
      <td>${escapeHtml(r.full_name || '')}</td>
      <td dir="ltr">${escapeHtml(r.staff_code || '')}</td>
      <td>${escapeHtml(r.page_key || '')}</td>
      <td>${escapeHtml(time(r.unlocked_at))}</td>
    </tr>`).join('')}</tbody></table></div>`;
}
