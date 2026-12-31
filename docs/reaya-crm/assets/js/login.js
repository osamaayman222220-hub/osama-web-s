/**
 * CRM رعاية - Sign-in page.
 * Signs in against the Reaya Supabase project, then refuses anyone whose
 * profiles.role is not 'admin' (the same check the admin dashboard uses).
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { profileIsAdmin } from './auth.js';

const form = document.getElementById('login-form');
const emailEl = document.getElementById('login-email');
const passwordEl = document.getElementById('login-password');
const errorEl = document.getElementById('login-error');
const submitBtn = document.getElementById('login-submit');

function showError(message) {
  if (!errorEl) return;
  errorEl.hidden = false;
  errorEl.textContent = message;
}

function clearError() {
  if (!errorEl) return;
  errorEl.hidden = true;
  errorEl.textContent = '';
}

function safeNext() {
  const params = new URLSearchParams(window.location.search);
  const raw = params.get('redirect') || './providers.html';
  if (!raw || /^https?:/i.test(raw) || raw.startsWith('//')) return './providers.html';
  return raw;
}

if (!isSupabaseConfigured()) {
  showError('إعدادات قاعدة البيانات غير موجودة في الصفحة.');
  if (submitBtn) submitBtn.disabled = true;
}

form?.addEventListener('submit', async (event) => {
  event.preventDefault();
  clearError();

  const email = (emailEl?.value || '').trim();
  const password = passwordEl?.value || '';
  if (!email || !password) {
    showError('اكتب البريد الإلكتروني وكلمة المرور.');
    return;
  }

  submitBtn.disabled = true;
  submitBtn.textContent = 'جاري الدخول...';

  try {
    const supabase = getSupabaseClient();
    const { data, error } = await supabase.auth.signInWithPassword({ email, password });
    if (error) throw error;

    const { data: profile, error: profileError } = await supabase
      .from('profiles')
      .select('id, full_name, role, is_active')
      .eq('id', data.user.id)
      .maybeSingle();

    if (profileError) throw profileError;

    if (!profileIsAdmin(profile)) {
      await supabase.auth.signOut().catch(() => {});
      showError('الحساب ده مش حساب مدير. دخول الـ CRM متاح لمدير النظام بس.');
      submitBtn.disabled = false;
      submitBtn.textContent = 'دخول';
      return;
    }

    window.location.replace(safeNext());
  } catch (err) {
    const message = String(err?.message || err);
    showError(
      /invalid login credentials/i.test(message)
        ? 'البريد الإلكتروني أو كلمة المرور غير صحيحة.'
        : `تعذر تسجيل الدخول: ${message}`
    );
    submitBtn.disabled = false;
    submitBtn.textContent = 'دخول';
  }
});
