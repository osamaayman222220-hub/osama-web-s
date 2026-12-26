/**
 * CARAK CRM - Theme Customizer (CSS Variables, Light/Dark, Contrast Check, Persistence)
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { escapeHtml, showToast } from './app.js';

const STORAGE_KEY = 'carak_crm_theme_v1';

export const DEFAULT_LIGHT_THEME = {
  mode: 'light',
  primary: '#ea580c',
  secondary: '#1e293b',
  btnBg: '#ea580c',
  bg: '#f1f5f9',
  surface: '#ffffff',
  text: '#0f172a',
  linkColor: '#ea580c',
  sidebarBg: '#0f172a',
  notifBg: '#ea580c',
};

export const DEFAULT_DARK_THEME = {
  mode: 'dark',
  primary: '#f97316',
  secondary: '#334155',
  btnBg: '#f97316',
  bg: '#0b1120',
  surface: '#1e293b',
  text: '#f8fafc',
  linkColor: '#fb923c',
  sidebarBg: '#020617',
  notifBg: '#f97316',
};

const COLOR_FIELDS = [
  { key: 'primary', ar: 'اللون الأساسي (Primary)', en: 'Primary Color' },
  { key: 'secondary', ar: 'اللون الثانوي (Secondary)', en: 'Secondary Color' },
  { key: 'btnBg', ar: 'لون الأزرار (Buttons)', en: 'Buttons Color' },
  { key: 'bg', ar: 'لون الخلفية (Background)', en: 'Background Color' },
  { key: 'surface', ar: 'لون البطاقات (Cards)', en: 'Cards Color' },
  { key: 'text', ar: 'لون النصوص (Text)', en: 'Text Color' },
  { key: 'linkColor', ar: 'لون الروابط (Links)', en: 'Links Color' },
  { key: 'sidebarBg', ar: 'لون القائمة الجانبية (Sidebar)', en: 'Sidebar Color' },
  { key: 'notifBg', ar: 'لون التنبيهات (Notifications)', en: 'Notifications Color' },
];

export function isValidHex(hex) {
  return /^#[0-9a-fA-F]{6}$/.test(String(hex || '').trim());
}

function hexToRgb(hex) {
  const clean = hex.replace('#', '');
  return [
    parseInt(clean.slice(0, 2), 16),
    parseInt(clean.slice(2, 4), 16),
    parseInt(clean.slice(4, 6), 16),
  ];
}

function luminance(hex) {
  const [r, g, b] = hexToRgb(hex).map((v) => {
    const c = v / 255;
    return c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
  });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

export function getContrastRatio(hex1, hex2) {
  if (!isValidHex(hex1) || !isValidHex(hex2)) return 21;
  const l1 = luminance(hex1);
  const l2 = luminance(hex2);
  const lighter = Math.max(l1, l2);
  const darker = Math.min(l1, l2);
  return Number(((lighter + 0.05) / (darker + 0.05)).toFixed(2));
}

export function applyTheme(theme) {
  const t = { ...DEFAULT_LIGHT_THEME, ...theme };
  const root = document.documentElement;
  root.setAttribute('data-theme', t.mode === 'dark' ? 'dark' : 'light');
  root.style.setProperty('--primary', t.primary);
  root.style.setProperty('--primary-hover', t.primary);
  root.style.setProperty('--secondary', t.secondary);
  root.style.setProperty('--btn-bg', t.btnBg);
  root.style.setProperty('--bg', t.bg);
  root.style.setProperty('--surface', t.surface);
  root.style.setProperty('--text', t.text);
  root.style.setProperty('--link-color', t.linkColor);
  root.style.setProperty('--sidebar-bg', t.sidebarBg);
  root.style.setProperty('--notif-bg', t.notifBg);
}

export function getSavedTheme() {
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (!raw) return { ...DEFAULT_LIGHT_THEME };
    return { ...DEFAULT_LIGHT_THEME, ...JSON.parse(raw) };
  } catch {
    return { ...DEFAULT_LIGHT_THEME };
  }
}

export async function loadAndApplySavedTheme() {
  const local = getSavedTheme();
  applyTheme(local);
  if (isSupabaseConfigured()) {
    try {
      const supabase = getSupabaseClient();
      const { data } = await supabase
        .from('crm_settings')
        .select('setting_value')
        .eq('setting_key', 'theme_config')
        .maybeSingle();
      if (data?.setting_value && typeof data.setting_value === 'object') {
        const merged = { ...DEFAULT_LIGHT_THEME, ...data.setting_value };
        localStorage.setItem(STORAGE_KEY, JSON.stringify(merged));
        applyTheme(merged);
      }
    } catch {
      // Non-blocking fallback to localStorage
    }
  }
}

export async function saveTheme(theme) {
  localStorage.setItem(STORAGE_KEY, JSON.stringify(theme));
  applyTheme(theme);
  if (isSupabaseConfigured()) {
    try {
      const supabase = getSupabaseClient();
      await supabase.from('crm_settings').upsert(
        {
          setting_key: 'theme_config',
          setting_value: theme,
          description: 'CARAK CRM Custom Theme Colors',
        },
        { onConflict: 'setting_key' }
      );
    } catch {
      // Saved locally even if DB permissions restrict global theme update
    }
  }
}

export function openThemeCustomizer(lang = 'ar') {
  document.getElementById('crm-theme-drawer-backdrop')?.remove();
  let draft = getSavedTheme();

  const backdrop = document.createElement('div');
  backdrop.id = 'crm-theme-drawer-backdrop';
  backdrop.className = 'crm-drawer-backdrop';

  const renderDrawer = () => {
    const ratio = getContrastRatio(draft.text, draft.surface);
    const contrastWarn =
      ratio < 4.5
        ? `<div class="crm-alert crm-alert-warning" style="margin:0">${lang === 'ar' ? `تحذير: تباين النص مع البطاقة منخفض (${ratio}:1)` : `Low text/card contrast (${ratio}:1)`}</div>`
        : `<small class="text-success">${lang === 'ar' ? `تباين الألوان ممتاز (${ratio}:1)` : `Contrast OK (${ratio}:1)`}</small>`;

    backdrop.innerHTML = `
      <div class="crm-drawer" role="dialog" aria-label="Theme Customizer">
        <div class="crm-drawer-header">
          <strong>${lang === 'ar' ? '🎨 تخصيص ألوان CRM' : '🎨 Customize CRM Theme'}</strong>
          <button type="button" class="btn btn-sm btn-ghost" id="tc-close">✕</button>
        </div>

        <div class="flex-gap">
          <button type="button" class="btn btn-sm ${draft.mode === 'light' ? 'btn-primary' : 'btn-outline'}" id="tc-mode-light">☀️ ${lang === 'ar' ? 'وضع فاتح' : 'Light'}</button>
          <button type="button" class="btn btn-sm ${draft.mode === 'dark' ? 'btn-primary' : 'btn-outline'}" id="tc-mode-dark">🌙 ${lang === 'ar' ? 'وضع داكن' : 'Dark'}</button>
        </div>

        ${contrastWarn}

        ${COLOR_FIELDS.map(
          (f) => `
          <div class="crm-color-row">
            <label for="tc-col-${f.key}">${escapeHtml(lang === 'ar' ? f.ar : f.en)}</label>
            <input type="color" id="tc-col-${f.key}" data-key="${f.key}" value="${escapeHtml(draft[f.key])}" />
            <input type="text" class="crm-input tc-hex" data-key="${f.key}" value="${escapeHtml(draft[f.key])}" maxlength="7" />
          </div>
        `
        ).join('')}

        <div class="flex-gap mt-16">
          <button type="button" class="btn btn-primary" id="tc-save">${lang === 'ar' ? 'حفظ الألوان' : 'Save Colors'}</button>
          <button type="button" class="btn btn-outline" id="tc-reset">${lang === 'ar' ? 'استعادة الافتراضي' : 'Restore Defaults'}</button>
        </div>
      </div>
    `;

    backdrop.querySelector('#tc-close').addEventListener('click', () => {
      applyTheme(getSavedTheme());
      backdrop.remove();
    });

    backdrop.querySelector('#tc-mode-light').addEventListener('click', () => {
      draft = { ...DEFAULT_LIGHT_THEME };
      applyTheme(draft);
      renderDrawer();
    });

    backdrop.querySelector('#tc-mode-dark').addEventListener('click', () => {
      draft = { ...DEFAULT_DARK_THEME };
      applyTheme(draft);
      renderDrawer();
    });

    backdrop.querySelectorAll('input[type="color"]').forEach((inp) => {
      inp.addEventListener('input', (e) => {
        const key = inp.dataset.key;
        draft[key] = e.target.value;
        const hexInp = backdrop.querySelector(`.tc-hex[data-key="${key}"]`);
        if (hexInp) hexInp.value = e.target.value;
        applyTheme(draft);
      });
    });

    backdrop.querySelectorAll('.tc-hex').forEach((inp) => {
      inp.addEventListener('input', (e) => {
        const val = e.target.value.trim();
        if (isValidHex(val)) {
          const key = inp.dataset.key;
          draft[key] = val;
          const colInp = backdrop.querySelector(`#tc-col-${key}`);
          if (colInp) colInp.value = val;
          applyTheme(draft);
        }
      });
    });

    backdrop.querySelector('#tc-save').addEventListener('click', async () => {
      await saveTheme(draft);
      showToast(lang === 'ar' ? 'تم حفظ ألوان النظام بنجاح' : 'Theme saved', 'success');
      backdrop.remove();
    });

    backdrop.querySelector('#tc-reset').addEventListener('click', async () => {
      draft = { ...DEFAULT_LIGHT_THEME };
      await saveTheme(draft);
      showToast(lang === 'ar' ? 'تمت استعادة الألوان الافتراضية' : 'Default theme restored', 'info');
      renderDrawer();
    });
  };

  backdrop.addEventListener('click', (e) => {
    if (e.target === backdrop) {
      applyTheme(getSavedTheme());
      backdrop.remove();
    }
  });

  document.body.appendChild(backdrop);
  renderDrawer();
}
