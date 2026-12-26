/**
 * CARAK CRM - Idle session guard
 *
 * Signs the user out after a period with no mouse, keyboard, touch or scroll
 * activity. A short warning with a countdown appears first, so a long page or a
 * half-filled form is never dropped without notice. The duration is read from
 * crm_settings.idle_timeout_seconds so it can be changed from the settings page.
 */

import { getSupabaseClient } from './supabase.js';
import { signOut } from './auth.js';

export const IDLE_SETTING_KEY = 'idle_timeout_seconds';
export const DEFAULT_IDLE_SECONDS = 60;
export const WARN_SECONDS = 15;
const MIN_SECONDS = 30;
const MAX_SECONDS = 3600;

function clampSeconds(value) {
  const n = Number(value);
  if (!Number.isFinite(n)) return DEFAULT_IDLE_SECONDS;
  return Math.min(MAX_SECONDS, Math.max(MIN_SECONDS, Math.round(n)));
}

/** Reads the configured idle timeout, falling back to one minute. */
export async function getIdleTimeoutSeconds() {
  try {
    const supabase = getSupabaseClient();
    const { data } = await supabase
      .from('crm_settings')
      .select('setting_value')
      .eq('setting_key', IDLE_SETTING_KEY)
      .maybeSingle();
    const raw = data?.setting_value;
    const value = typeof raw === 'number'
      ? raw
      : Number(raw && (raw.seconds ?? raw.value ?? raw));
    if (Number.isFinite(value)) return clampSeconds(value);
  } catch { /* fall back to the default */ }
  return DEFAULT_IDLE_SECONDS;
}

/** Saves the idle timeout (seconds) into crm_settings. */
export async function saveIdleTimeoutSeconds(seconds, staffId) {
  const supabase = getSupabaseClient();
  const payload = {
    setting_key: IDLE_SETTING_KEY,
    setting_value: { seconds: clampSeconds(seconds) },
    description: 'مدة الخروج التلقائي عند عدم النشاط (بالثواني)',
    updated_by: staffId || null,
  };
  const { error } = await supabase.from('crm_settings').upsert(payload, { onConflict: 'setting_key' });
  if (error) throw error;
  return clampSeconds(seconds);
}

function buildWarning(lang) {
  const ar = lang !== 'en';
  const el = document.createElement('div');
  el.id = 'idle-warning';
  el.setAttribute('role', 'alertdialog');
  el.setAttribute('dir', ar ? 'rtl' : 'ltr');
  el.style.cssText = [
    'position:fixed', 'inset:auto 12px 12px 12px', 'z-index:9999',
    'background:#0f172a', 'color:#fff', 'border-radius:14px',
    'padding:14px 16px', 'box-shadow:0 12px 32px rgba(0,0,0,.35)',
    'font-family:inherit', 'display:none', 'max-width:520px', 'margin:0 auto',
  ].join(';');
  el.innerHTML = `
    <div style="font-size:14px;line-height:1.7;margin-bottom:10px">
      ${ar ? 'هيتم تسجيل خروجك خلال' : 'Signing you out in'}
      <strong id="idle-count">15</strong>
      ${ar ? 'ثانية بسبب عدم النشاط.' : 'seconds because of inactivity.'}
    </div>
    <div style="display:flex;gap:8px;flex-wrap:wrap">
      <button type="button" id="idle-stay" style="flex:1;min-width:130px;background:#22c55e;color:#fff;border:0;border-radius:10px;padding:10px 14px;font-size:14px;font-weight:600;cursor:pointer">
        ${ar ? 'أكمل الجلسة' : 'Stay signed in'}
      </button>
      <button type="button" id="idle-out" style="background:transparent;color:#cbd5e1;border:1px solid #475569;border-radius:10px;padding:10px 14px;font-size:13px;cursor:pointer">
        ${ar ? 'تسجيل الخروج الآن' : 'Sign out now'}
      </button>
    </div>`;
  document.body.appendChild(el);
  return el;
}

/**
 * Starts the idle guard. Returns a stop() function, or null when there is no
 * session to guard (e.g. the settings page opened before signing in).
 */
export async function startIdleLogout({ lang = 'ar' } = {}) {
  const supabase = getSupabaseClient();
  let session = null;
  try {
    const { data } = await supabase.auth.getSession();
    session = data?.session || null;
  } catch { /* treated as no session */ }
  if (!session) return null;

  const seconds = await getIdleTimeoutSeconds();
  const warning = buildWarning(lang);
  const countEl = warning.querySelector('#idle-count');
  let last = Date.now();
  let firing = false;
  let warned = false;

  const showWarning = () => {
    if (warned) return;
    warned = true;
    warning.style.display = 'block';
  };
  const hideWarning = () => {
    if (!warned) return;
    warned = false;
    warning.style.display = 'none';
  };

  const onActivity = () => {
    last = Date.now();
    hideWarning();
  };

  const events = ['mousemove', 'mousedown', 'pointerdown', 'keydown', 'wheel', 'touchstart', 'touchmove', 'scroll'];
  events.forEach((name) => {
    window.addEventListener(name, onActivity, { passive: true, capture: true });
  });

  const finish = async (reason) => {
    if (firing) return;
    firing = true;
    clearInterval(timer);
    events.forEach((name) => window.removeEventListener(name, onActivity, { capture: true }));
    hideWarning();
    try { await signOut(); } catch { /* sign out anyway */ }
    const target = reason === 'manual' ? './login.html?reason=signedout' : './login.html?reason=idle';
    window.location.replace(target);
  };

  warning.querySelector('#idle-stay')?.addEventListener('click', (e) => {
    e.stopPropagation();
    onActivity();
  });
  warning.querySelector('#idle-out')?.addEventListener('click', (e) => {
    e.stopPropagation();
    finish('manual');
  });

  const timer = setInterval(() => {
    if (firing) return;
    const remaining = seconds - (Date.now() - last) / 1000;
    if (remaining <= 0) {
      finish('idle');
      return;
    }
    if (remaining <= WARN_SECONDS) {
      showWarning();
      if (countEl) countEl.textContent = String(Math.ceil(remaining));
    }
  }, 500);

  return () => {
    clearInterval(timer);
    events.forEach((name) => window.removeEventListener(name, onActivity, { capture: true }));
    warning.remove();
  };
}
