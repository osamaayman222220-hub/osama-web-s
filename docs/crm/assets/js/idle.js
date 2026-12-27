/**
 * CARAK CRM - Idle session guard
 *
 * Signs the user out silently after a period with no mouse, keyboard, touch or
 * scroll activity: no warning, no countdown, nothing to click. Before ending the
 * session it stashes whatever was typed in a form into sessionStorage, keyed to
 * the page and the user, and the page puts it back the next time that same user
 * signs in there within a short window.
 *
 * The duration is read from crm_settings.idle_timeout_seconds so it can be
 * changed from the settings page.
 */

import { getSupabaseClient } from './supabase.js';
import { signOut } from './auth.js?v=2';

export const IDLE_SETTING_KEY = 'idle_timeout_seconds';
export const DEFAULT_IDLE_SECONDS = 60;
const MIN_SECONDS = 30;
const MAX_SECONDS = 3600;
const DRAFT_PREFIX = 'crm_draft';
const DRAFT_TTL_MS = 30 * 60 * 1000;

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

/* ---------- unsaved form drafts ---------- */

function draftKey(pageKey, userId) {
  return `${DRAFT_PREFIX}:${pageKey}:${userId}`;
}

function fieldKey(el, index) {
  const form = el.closest('form');
  const formId = form?.id || form?.getAttribute('name') || `form${index}`;
  const own = el.id || el.getAttribute('name') || `field${index}`;
  return `${formId}::${own}`;
}

function isDraftable(el) {
  if (!el || el.disabled || el.readOnly) return false;
  // The employee-code gate is not a draft: never stash the code.
  if (el.closest && el.closest('#code-gate')) return false;
  if (el.tagName === 'TEXTAREA') return true;
  if (el.tagName === 'SELECT') return true;
  if (el.tagName !== 'INPUT') return false;
  const type = (el.type || 'text').toLowerCase();
  return !['password', 'hidden', 'submit', 'button', 'reset', 'file', 'image', 'checkbox', 'radio'].includes(type);
}

/** Stores the current form input of the page for this user. */
export function captureDraft(pageKey, userId) {
  if (!pageKey || !userId) return 0;
  const fields = {};
  let count = 0;
  document.querySelectorAll('form input, form textarea, form select').forEach((el, index) => {
    if (!isDraftable(el)) return;
    const value = String(el.value ?? '');
    if (!value.trim()) return;
    fields[fieldKey(el, index)] = value;
    count += 1;
  });
  try {
    if (count) {
      sessionStorage.setItem(draftKey(pageKey, userId), JSON.stringify({ savedAt: Date.now(), fields }));
    } else {
      sessionStorage.removeItem(draftKey(pageKey, userId));
    }
  } catch { /* storage full or blocked: nothing else to do */ }
  return count;
}

/**
 * Puts a stored draft back into the page. Only empty fields are filled, so a
 * page that already loaded its own values is never overwritten.
 */
export function restoreDraft(pageKey, userId) {
  if (!pageKey || !userId) return 0;
  let raw = null;
  try { raw = sessionStorage.getItem(draftKey(pageKey, userId)); } catch { return 0; }
  if (!raw) return 0;
  let parsed = null;
  try { parsed = JSON.parse(raw); } catch { return 0; }
  if (!parsed || !parsed.fields) return 0;
  if (!parsed.savedAt || Date.now() - parsed.savedAt > DRAFT_TTL_MS) {
    try { sessionStorage.removeItem(draftKey(pageKey, userId)); } catch { /* ignore */ }
    return 0;
  }
  let restored = 0;
  document.querySelectorAll('form input, form textarea, form select').forEach((el, index) => {
    if (!isDraftable(el)) return;
    const key = fieldKey(el, index);
    if (!(key in parsed.fields)) return;
    if (String(el.value ?? '').trim()) return;
    el.value = parsed.fields[key];
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
    restored += 1;
  });
  return restored;
}

/**
 * Starts the idle guard. Returns a stop() function, or null when there is no
 * session to guard (e.g. the settings page opened before signing in).
 */
export async function startIdleLogout({ pageKey = 'crm' } = {}) {
  const supabase = getSupabaseClient();
  let session = null;
  try {
    const { data } = await supabase.auth.getSession();
    session = data?.session || null;
  } catch { /* treated as no session */ }
  if (!session) return null;

  const userId = session.user?.id || null;
  const seconds = await getIdleTimeoutSeconds();
  let last = Date.now();
  let firing = false;

  const onActivity = () => { last = Date.now(); };

  const events = ['mousemove', 'mousedown', 'pointerdown', 'keydown', 'wheel', 'touchstart', 'touchmove', 'scroll'];
  events.forEach((name) => {
    window.addEventListener(name, onActivity, { passive: true, capture: true });
  });

  const finish = async () => {
    if (firing) return;
    firing = true;
    clearInterval(timer);
    events.forEach((name) => window.removeEventListener(name, onActivity, { capture: true }));
    try { captureDraft(pageKey, userId); } catch { /* keep going */ }
    try {
      Object.keys(sessionStorage)
        .filter((k) => k.startsWith('crm_code_unlock'))
        .forEach((k) => sessionStorage.removeItem(k));
    } catch { /* nothing to clear */ }
    try { await signOut(); } catch { /* sign out anyway */ }
    window.location.replace('./login.html');
  };

  const timer = setInterval(() => {
    if (firing) return;
    if (Date.now() - last >= seconds * 1000) finish();
  }, 500);

  return () => {
    clearInterval(timer);
    events.forEach((name) => window.removeEventListener(name, onActivity, { capture: true }));
  };
}
