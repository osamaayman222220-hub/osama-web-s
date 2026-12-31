/**
 * REAYA CRM - Shared bootstrap & UI utilities
 */

import { isSupabaseConfigured } from './supabase.js';
import { getAdminProfile, goToLogin, signOut } from './auth.js';
import { renderNavigation } from './navigation.js';
import { CRM_CONFIG } from './config.js';

export function escapeHtml(value) {
  if (value === null || value === undefined) return '';
  return String(value)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

export function formatEGP(amount) {
  const num = Number(amount);
  if (!Number.isFinite(num) || num <= 0) return '—';
  return `${num.toLocaleString('en-US', { maximumFractionDigits: 2 })} ${CRM_CONFIG.currencySymbolAr}`;
}

export function formatDate(isoString) {
  if (!isoString) return '—';
  const d = new Date(isoString);
  if (Number.isNaN(d.getTime())) return '—';
  return d.toLocaleDateString('ar-EG-u-nu-latn', { year: 'numeric', month: 'short', day: 'numeric' });
}

export function formatNumber(n) {
  const num = Number(n || 0);
  return num.toLocaleString('en-US');
}

/** Egyptian mobile numbers: keep the digits the record holds, add a usable tel: target. */
export function phoneInfo(raw) {
  const shown = String(raw || '').trim();
  const digits = shown.replace(/[^\d+]/g, '');
  if (!digits) return { shown: '', tel: '' };
  let tel = digits;
  if (tel.startsWith('+20')) tel = tel;
  else if (tel.startsWith('0020')) tel = `+${tel.slice(2)}`;
  else if (tel.startsWith('0')) tel = `+20${tel.slice(1)}`;
  else if (tel.length === 10 && tel.startsWith('1')) tel = `+20${tel}`;
  return { shown, tel };
}

export function showToast(message, type = 'info') {
  let container = document.getElementById('crm-toast-container');
  if (!container) {
    container = document.createElement('div');
    container.id = 'crm-toast-container';
    container.className = 'crm-toast-container';
    document.body.appendChild(container);
  }
  const toast = document.createElement('div');
  toast.className = `crm-toast crm-toast-${type}`;
  toast.textContent = message;
  container.appendChild(toast);
  setTimeout(() => {
    toast.classList.add('crm-toast-hide');
    setTimeout(() => toast.remove(), 300);
  }, 4200);
}

function showBlockedScreen(reason) {
  const main = document.querySelector('.crm-content');
  if (!main) return;
  main.innerHTML = `
    <div class="crm-card" style="max-width:560px;margin:40px auto;text-align:center">
      <div style="font-size:34px;margin-bottom:8px">🔒</div>
      <h2 style="font-size:18px;margin-bottom:8px">الصفحة دي لمدير النظام بس</h2>
      <p class="text-muted" style="margin:0 0 16px">
        ${reason === 'no_session'
          ? 'مفيش جلسة دخول حالياً. سجّل الدخول بحساب المدير من صفحة تسجيل الدخول.'
          : 'الحساب اللي داخل مش حساب مدير. سجّل الدخول بحساب المدير عشان تشوف دليل مقدمي الخدمة.'}
      </p>
      <div class="flex-gap" style="justify-content:center">
        <a class="btn btn-primary" href="${CRM_CONFIG.loginPath}">تسجيل الدخول</a>
        <a class="btn btn-outline" href="${CRM_CONFIG.publicSitePath}">الموقع</a>
      </div>
    </div>`;
}

/**
 * Builds the CRM shell, then enforces the admin guard.
 * Returns { admin, profile, blocked }.
 */
export async function initCrmPage(activePageKey, pageTitleKey) {
  renderNavigation(activePageKey, pageTitleKey);

  const banner = document.getElementById('connection-banner');
  if (!isSupabaseConfigured()) {
    if (banner) {
      banner.hidden = false;
      banner.className = 'crm-alert crm-alert-danger';
      banner.textContent = 'إعدادات Supabase غير موجودة. تأكد إن الملف docs/js/config.js محمّل قبل سكربتات الـ CRM.';
    }
    showBlockedScreen('no_session');
    return { admin: null, profile: null, blocked: true };
  }

  let result;
  try {
    result = await getAdminProfile();
  } catch (err) {
    if (banner) {
      banner.hidden = false;
      banner.className = 'crm-alert crm-alert-danger';
      banner.textContent = `تعذر التحقق من حساب المدير: ${err.message}`;
    }
    showBlockedScreen('no_session');
    return { admin: null, profile: null, blocked: true, error: err };
  }

  if (!result.profile || result.reason) {
    if (result.reason === 'no_session') {
      goToLogin();
      return { admin: null, profile: null, blocked: true };
    }
    showBlockedScreen(result.reason);
    return { admin: result.user, profile: result.profile, blocked: true };
  }

  const nameEl = document.getElementById('current-admin-name');
  if (nameEl) nameEl.textContent = result.profile.full_name || result.profile.email || 'مدير النظام';

  document.getElementById('btn-logout')?.addEventListener('click', async () => {
    await signOut();
    window.location.href = CRM_CONFIG.loginPath;
  });

  return { admin: result.user, profile: result.profile, blocked: false };
}
