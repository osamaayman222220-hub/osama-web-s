/**
 * REAYA CRM - Sidebar & topbar shell
 */

import { CRM_CONFIG } from './config.js';

export const NAV_ITEMS = [
  { key: 'providers', href: './providers.html', label: 'المحافظات والمقدمون', icon: '🗺️' },
];

export function renderNavigation(activePageKey, pageTitle) {
  const sidebar = document.getElementById('crm-sidebar');
  const topbar = document.getElementById('crm-topbar');

  if (sidebar) {
    sidebar.innerHTML = `
      <div class="crm-brand">
        <div class="crm-logo"><svg width="22" height="22" viewBox="0 0 24 24" fill="none" aria-hidden="true"><path d="M12 3v18M3 12h18" stroke="#fff" stroke-width="3.2" stroke-linecap="round"/></svg></div>
        <div>
          <h1>CRM رعاية</h1>
          <small>دليل مقدمي الخدمة حسب المحافظة</small>
        </div>
      </div>
      <nav class="crm-nav">
        ${NAV_ITEMS.map((item) => `
          <a class="crm-nav-item ${activePageKey === item.key ? 'active' : ''}" href="${item.href}">
            <span>${item.icon}</span>
            <span>${item.label}</span>
          </a>
        `).join('')}
        <a class="crm-nav-item" href="${CRM_CONFIG.adminDashboardPath}">
          <span><svg width="18" height="18" viewBox="0 0 24 24" fill="none" aria-hidden="true"><path d="M14.5 6.5a4 4 0 0 0 5 5L21 13l-8 8-2-2 8-8 .5-1.5Z" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round"/><path d="m6 14-3 3 3 3 3-3" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round"/></svg></span><span>لوحة إدارة المنصة</span>
        </a>
        <a class="crm-nav-item" href="${CRM_CONFIG.publicSitePath}">
          <span><svg width="18" height="18" viewBox="0 0 24 24" fill="none" aria-hidden="true"><circle cx="12" cy="12" r="9" stroke="currentColor" stroke-width="1.7"/><path d="M3 12h18M12 3c2.5 2.5 2.5 15 0 18M12 3c-2.5 2.5-2.5 15 0 18" stroke="currentColor" stroke-width="1.7"/></svg></span><span>الموقع</span>
        </a>
      </nav>
      <div class="crm-sidebar-footer">
        <div class="crm-staff-badge">
          <span class="dot"></span>
          <span id="current-admin-name">—</span>
        </div>
        <button type="button" class="btn btn-sm btn-outline" id="btn-logout"
          style="color:#fff;border-color:rgba(255,255,255,0.2)">تسجيل الخروج</button>
      </div>
    `;
  }

  if (topbar) {
    topbar.innerHTML = `
      <div class="crm-topbar-start">
        <button type="button" class="btn btn-ghost crm-menu-btn" id="btn-menu-toggle" aria-label="القائمة">☰</button>
        <h2>${pageTitle || ''}</h2>
      </div>
      <div class="crm-topbar-end">
        <span class="crm-pill" id="last-updated">—</span>
        <button type="button" class="btn btn-sm btn-outline" id="btn-refresh">🔄 تحديث البيانات</button>
      </div>
    `;
  }

  document.getElementById('btn-menu-toggle')?.addEventListener('click', (e) => {
    e.stopPropagation();
    document.getElementById('crm-sidebar')?.classList.toggle('open');
  });

  document.addEventListener('click', (e) => {
    const sidebarEl = document.getElementById('crm-sidebar');
    if (sidebarEl && sidebarEl.classList.contains('open') && !sidebarEl.contains(e.target)) {
      sidebarEl.classList.remove('open');
    }
  });
}
