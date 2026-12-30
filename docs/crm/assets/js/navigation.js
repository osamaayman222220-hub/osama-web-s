/**
 * CARAK CRM - Unified Sidebar & Header Navigation for Standalone HTML Pages
 */

import { getLang, setLang, t } from './i18n.js?v=2';
import { openThemeCustomizer } from './theme-customizer.js';
import { signOut } from './auth.js?v=2';
import { hasRolePermission } from './permissions.js';
import { openNotificationsPanel } from './notifications.js?v=3';
import { wireGlobalSearch } from './search.js?v=2';

export const NAV_ITEMS = [
  { key: 'dashboard', href: './dashboard.html', navKey: 'dashboard', icon: '📊' },
  { key: 'leads', href: './leads.html', navKey: 'leads', icon: '👥' },
  { key: 'add-lead', href: './add-lead.html', navKey: 'addLead', icon: '➕', perm: 'leads.create' },
  { key: 'import-excel', href: './import-excel.html', navKey: 'importExcel', icon: '📥', perm: 'leads.create' },
  { key: 'pipeline', href: './pipeline.html', navKey: 'pipeline', icon: '🔀', perm: 'pipeline.move_stage' },
  { key: 'requests', href: './requests.html', navKey: 'requests', icon: '📦', perm: 'requests.view' },
  { key: 'activities', href: './activities.html', navKey: 'activities', icon: '📞', perm: 'activities.view' },
  { key: 'tasks', href: './tasks.html', navKey: 'tasks', icon: '✅', perm: 'tasks.manage' },
  { key: 'owner', href: './owner.html', navKey: 'owner', icon: '👑', roles: ['super_admin', 'admin'] },
  { key: 'partners', href: './partners.html', navKey: 'partners', icon: '🤝', perm: 'partners.view' },
  { key: 'orders', href: './orders.html', navKey: 'orders', icon: '🧾', perm: 'orders.view' },
  { key: 'staff', href: './staff.html', navKey: 'staff', icon: '🛡️', perm: 'staff.view' },
  { key: 'targets', href: './targets.html', navKey: 'targets', icon: '🎯', perm: 'targets.view' },
  { key: 'approvals', href: './approvals.html', navKey: 'approvals', icon: '✅', perm: 'approvals.view' },
  { key: 'permissions', href: './permissions.html', navKey: 'permissions', icon: '🔐', roles: ['super_admin', 'admin'] },
  { key: 'trash', href: './trash.html', navKey: 'trash', icon: '🗑️', roles: ['super_admin'] },
  { key: 'backup', href: './backup.html', navKey: 'backup', icon: '💾', roles: ['super_admin'] },
  { key: 'audit', href: './audit-logs.html', navKey: 'audit', icon: '📋', perm: 'audit.view' },
  { key: 'reports', href: './reports.html', navKey: 'reports', icon: '📈', perm: 'reports.view' },
  { key: 'settings', href: './settings.html', navKey: 'settings', icon: '⚙️', roles: ['super_admin', 'admin'] },
];

function isNavItemVisible(item, currentStaff) {
  if (!currentStaff) return true;
  if (item.roles && !item.roles.includes(currentStaff.role)) return false;
  if (item.perm && !hasRolePermission(currentStaff, item.perm)) return false;
  return true;
}

export function renderNavigation(activePageKey, pageTitleKey, currentStaff = null) {
  const lang = getLang();
  const sidebar = document.getElementById('crm-sidebar');
  const topbar = document.getElementById('crm-topbar');
  const visibleItems = NAV_ITEMS.filter((item) => isNavItemVisible(item, currentStaff));

  if (sidebar) {
    sidebar.innerHTML = `
      <div class="crm-brand">
        <div class="crm-logo">C</div>
        <div>
          <h1>${t('brand', lang)}</h1>
          <small>${t('subtitle', lang)}</small>
        </div>
      </div>
      <nav class="crm-nav">
        ${visibleItems.map((item) => `
          <a class="crm-nav-item ${activePageKey === item.key ? 'active' : ''}" href="${item.href}">
            <span>${item.icon}</span>
            <span>${t(`nav.${item.navKey}`, lang)}</span>
          </a>
        `).join('')}
      </nav>
      <div class="crm-sidebar-footer">
        <div class="crm-staff-badge">
          <span class="dot"></span>
          <span id="current-staff-name">—</span>
        </div>
        <button type="button" class="btn btn-sm btn-ghost" id="btn-lang-toggle">
          ${lang === 'ar' ? 'English (LTR)' : 'العربية (RTL)'}
        </button>
        <button type="button" class="btn btn-sm btn-outline" id="btn-logout" style="color:#fff;border-color:rgba(255,255,255,0.2)">
          ${lang === 'ar' ? 'تسجيل الخروج' : 'Sign Out'}
        </button>
      </div>
    `;
  }

  if (topbar) {
    topbar.innerHTML = `
      <div class="crm-topbar-start">
        <button type="button" class="btn btn-ghost crm-menu-btn" id="btn-menu-toggle" aria-label="Menu">☰</button>
        <h2 id="page-title">${t(`nav.${pageTitleKey || activePageKey}`, lang)}</h2>
      </div>
      <div class="crm-topbar-end">
        <div style="position:relative">
          <input type="search" id="crm-search-input" class="crm-input" autocomplete="off"
            placeholder="${lang === 'ar' ? 'ابحث في كل حاجة: عميل، شريك، طلب، ملاحظة، مهمة…' : 'Search everything…'}"
            style="width:min(300px,44vw);font-size:13px;padding:7px 10px" />
        </div>
        <span class="crm-pill">${t('common.commissionNotice', lang)}</span>
        <button type="button" class="btn btn-sm btn-outline" id="btn-open-theme">
          🎨 ${lang === 'ar' ? 'تخصيص الألوان' : 'Customize Theme'}
        </button>
        <button type="button" class="btn btn-sm btn-ghost" id="btn-notifications" title="${lang === 'ar' ? 'التنبيهات' : 'Notifications'}">
          🔔 <span class="badge" id="notif-count">0</span>
        </button>
      </div>
    `;
  }

  document.getElementById('btn-notifications')?.addEventListener('click', () => {
    openNotificationsPanel(lang);
  });

  wireGlobalSearch(lang);

  document.getElementById('btn-open-theme')?.addEventListener('click', () => {
    openThemeCustomizer(lang);
  });

  document.getElementById('btn-lang-toggle')?.addEventListener('click', () => {
    setLang(lang === 'ar' ? 'en' : 'ar');
    window.location.reload();
  });

  document.getElementById('btn-logout')?.addEventListener('click', async () => {
    try {
      await signOut();
    } finally {
      window.location.href = './login.html';
    }
  });

  document.getElementById('btn-menu-toggle')?.addEventListener('click', (e) => {
    e.stopPropagation();
    document.getElementById('crm-sidebar')?.classList.toggle('open');
  });

  // Close mobile sidebar when clicking outside it
  document.addEventListener('click', (e) => {
    if (sidebar && sidebar.classList.contains('open') && !sidebar.contains(e.target)) {
      sidebar.classList.remove('open');
    }
  });
}
