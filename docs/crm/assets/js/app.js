/**
 * CARAK CRM - Shared App Bootstrap & UI Utilities
 */

import { isSupabaseConfigured, withTimeout } from './supabase.js';
import { getCurrentStaffProfile, getCurrentUser, signOut } from './auth.js?v=2';
import { getLang, setLang, t } from './i18n.js?v=2';
import { renderNavigation } from './navigation.js?v=5';
import { refreshNotificationBadge } from './notifications.js?v=3';
import { loadAndApplySavedTheme } from './theme-customizer.js';
import { restoreDraft, startIdleLogout } from './idle.js?v=3';

export function escapeHtml(value) {
  if (value === null || value === undefined) return '';
  return String(value)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

export function formatCurrencyEGP(amount, lang = getLang()) {
  const num = Number(amount || 0);
  const formatted = num.toLocaleString(lang === 'ar' ? 'ar-EG' : 'en-EG', {
    minimumFractionDigits: 0,
    maximumFractionDigits: 2,
  });
  return lang === 'ar' ? `${formatted} ج.م` : `${formatted} EGP`;
}

export function formatDateTime(isoString, lang = getLang()) {
  if (!isoString) return '—';
  const d = new Date(isoString);
  if (Number.isNaN(d.getTime())) return '—';
  return d.toLocaleString(lang === 'ar' ? 'ar-EG' : 'en-GB', {
    year: 'numeric',
    month: 'short',
    day: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  });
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
  }, 4000);
}

const activeLocks = new Set();

export async function withSubmitLock(lockKey, buttonEl, asyncFn) {
  if (activeLocks.has(lockKey)) return;
  activeLocks.add(lockKey);
  const prevDisabled = buttonEl ? buttonEl.disabled : false;
  if (buttonEl) buttonEl.disabled = true;
  try {
    return await asyncFn();
  } finally {
    activeLocks.delete(lockKey);
    if (buttonEl) buttonEl.disabled = prevDisabled;
  }
}

export function renderConnectionBanner() {
  const banner = document.getElementById('connection-banner');
  if (!banner) return;
  const lang = getLang();
  if (!isSupabaseConfigured()) {
    banner.hidden = false;
    banner.innerHTML = `<strong>${escapeHtml(t('common.notConnectedTitle', lang))}:</strong> ${escapeHtml(t('common.notConnectedBody', lang))} <a href="./settings.html">${escapeHtml(t('nav.settings', lang))}</a>`;
  } else {
    banner.hidden = true;
  }
}

export async function initCrmPage(activePageKey, pageTitleKey) {
  const lang = setLang(getLang());

  try {
    await withTimeout(loadAndApplySavedTheme(), 4000).catch(() => {});

    // Auth Guard: when Supabase is configured, require an active session on internal pages
    // (settings.html remains accessible so admins can update URL/Anon Key if needed).
    if (isSupabaseConfigured() && activePageKey !== 'settings' && activePageKey !== 'login') {
      const user = await withTimeout(getCurrentUser(), 8000);
      if (!user) {
        window.location.href = './login.html';
        return { lang, currentStaff: null, redirected: true };
      }
    }
  } catch (err) {
    const banner = document.getElementById('connection-banner');
    if (banner) {
      banner.hidden = false;
      banner.className = 'crm-alert crm-alert-danger';
      banner.textContent = err.message || 'خطأ في تهيئة الاتصال بـ Supabase';
    }
  }

  renderNavigation(activePageKey, pageTitleKey);
  renderConnectionBanner();

  let currentStaff = null;
  if (isSupabaseConfigured()) {
    try {
      currentStaff = await withTimeout(getCurrentStaffProfile(), 8000);
      if (activePageKey !== 'settings' && activePageKey !== 'login' && (!currentStaff || !currentStaff.is_active)) {
        await signOut().catch(() => {});
        window.location.href = './login.html?disabled=1';
        return { lang, currentStaff: null, redirected: true };
      }
      renderNavigation(activePageKey, pageTitleKey, currentStaff);
      const nameEl = document.getElementById('current-staff-name');
      if (nameEl) {
        nameEl.textContent = currentStaff
          ? `${currentStaff.full_name} (${currentStaff.role})`
          : (lang === 'ar' ? 'غير مسجل الدخول' : 'Not Signed In');
      }
      await withTimeout(refreshNotificationBadge(), 5000).catch(() => {});
    } catch (err) {
      const banner = document.getElementById('connection-banner');
      if (banner) {
        banner.hidden = false;
        banner.className = 'crm-alert crm-alert-warning';
        banner.textContent = `${lang === 'ar' ? 'تعذر تحميل ملف الموظف:' : 'Staff profile error:'} ${err.message}`;
      }
    }
  }
  // Idle session guard: every internal page signs the user out silently after the
  // period configured in crm_settings (one minute by default). The login page is
  // skipped. Anything typed in a form is stashed first and put back the next time
  // the same user signs in on this page within half an hour.
  if (isSupabaseConfigured() && activePageKey !== 'login') {
    startIdleLogout({ pageKey: activePageKey }).catch(() => {});
    const userId = currentStaff?.user_id || null;
    if (userId) {
      setTimeout(() => {
        try {
          if (restoreDraft(activePageKey, userId) > 0) {
            showToast(lang === 'ar' ? 'رجّعنا اللي كتبته قبل الخروج التلقائي' : 'Your unsaved input was restored', 'success');
          }
        } catch { /* nothing to restore */ }
      }, 700);
    }
  }

  return { lang, currentStaff, redirected: false };
}
