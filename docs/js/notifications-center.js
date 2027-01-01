/**
 * REAYA Notifications Center (نظام الإشعارات المتكامل)
 * يعمل تلقائياً على لوحات التحكم: المريض، الممرض، الأخصائي، والأدمن.
 */
(function() {
  'use strict';

  function initNotificationsCenter() {
    // لا تضف جرساً ثانياً إذا كانت الصفحة تحتوي بالفعل على نظام إشعارات خاص بها.
    // نُبقي الجرس الأصلي لأنه مرتبط بقائمة الإشعارات وسلوك الحجز والمحادثات.
    if (document.getElementById('notif-bell-btn')) return;

    // العثور على مكان ملائم في رأس اللوحة
    const header = document.querySelector('.dashboard-header, header, .header-user, .admin-header') || document.body;
    if (!header || document.getElementById('carenest-notif-bell-container')) return;

    // حاوية الجرس
    const container = document.createElement('div');
    container.id = 'carenest-notif-bell-container';
    container.style.cssText = 'position:relative; display:inline-flex; align-items:center; margin-inline-start:12px; z-index:150;';

    container.innerHTML = `
      <button type="button" id="carenest-notif-btn" aria-label="الإشعارات" style="background:#f1f5f9; border:1px solid #cbd5e1; border-radius:50%; width:38px; height:38px; display:flex; align-items:center; justify-content:center; cursor:pointer; font-size:1.15rem; position:relative; transition:all 0.2s ease;">
        🔔
        <span id="carenest-notif-badge" style="display:none; position:absolute; top:-4px; right:-4px; background:#dc2626; color:white; font-size:0.65rem; font-weight:800; border-radius:10px; padding:1px 6px; border:2px solid white;">0</span>
      </button>

      <div id="carenest-notif-dropdown" style="display:none; position:absolute; top:46px; left:0; width:320px; max-width:90vw; background:white; border-radius:10px; border:1px solid #e2e8f0; box-shadow:0 10px 25px -5px rgba(0,0,0,0.1), 0 8px 10px -6px rgba(0,0,0,0.1); overflow:hidden; z-index:200;">
        <div style="display:flex; justify-content:space-between; align-items:center; padding:12px 14px; background:#f8fafc; border-bottom:1px solid #e2e8f0;">
          <strong style="font-size:0.9rem; color:#1e293b;">🔔 التنبيهات والإشعارات</strong>
          <button type="button" id="carenest-mark-read-btn" style="background:none; border:none; color:#027441; font-size:0.75rem; font-weight:700; cursor:pointer;">تحديد الكل كمقروء</button>
        </div>
        <div id="carenest-notif-list" style="max-height:300px; overflow-y:auto; padding:4px 0;">
          <div style="text-align:center; padding:18px; color:#94a3b8; font-size:0.82rem;">جاري تحميل الإشعارات...</div>
        </div>
      </div>
    `;

    // إدراج الحاوية في الرأس
    const targetEl = document.querySelector('.header-actions, .user-menu, .header-user') || header;
    if (targetEl.firstChild) {
      targetEl.insertBefore(container, targetEl.firstChild);
    } else {
      targetEl.appendChild(container);
    }

    const btn = document.getElementById('carenest-notif-btn');
    const dropdown = document.getElementById('carenest-notif-dropdown');
    const markReadBtn = document.getElementById('carenest-mark-read-btn');

    btn.addEventListener('click', (e) => {
      e.stopPropagation();
      const isVisible = dropdown.style.display === 'block';
      dropdown.style.display = isVisible ? 'none' : 'block';
      if (!isVisible) loadNotificationsList();
    });

    document.addEventListener('click', (e) => {
      if (!container.contains(e.target)) {
        dropdown.style.display = 'none';
      }
    });

    if (markReadBtn) {
      markReadBtn.addEventListener('click', async (e) => {
        e.stopPropagation();
        if (window.DB && typeof window.DB.markAllNotificationsRead === 'function') {
          await window.DB.markAllNotificationsRead();
          const badge = document.getElementById('carenest-notif-badge');
          if (badge) badge.style.display = 'none';
          loadNotificationsList();
        }
      });
    }

    // فحص أولي للإشعارات
    loadNotificationsList();
  }

  async function loadNotificationsList() {
    if (!window.DB || typeof window.DB.getNotifications !== 'function') return;

    try {
      const listEl = document.getElementById('carenest-notif-list');
      const badge = document.getElementById('carenest-notif-badge');

      const items = await window.DB.getNotifications(15);
      const unreadCount = items.filter(n => !n.is_read).length;

      if (badge) {
        if (unreadCount > 0) {
          badge.textContent = unreadCount > 9 ? '9+' : unreadCount;
          badge.style.display = 'inline-block';
        } else {
          badge.style.display = 'none';
        }
      }

      if (!listEl) return;

      if (!items || items.length === 0) {
        listEl.innerHTML = '<div style="text-align:center; padding:22px 14px; color:#94a3b8; font-size:0.82rem;">لا توجد إشعارات جديدة حالياً</div>';
        return;
      }

      const typeIcons = {
        success: '✅',
        warning: '⚠️',
        error: '❌',
        info: 'ℹ️'
      };

      listEl.innerHTML = items.map(n => {
        const icon = typeIcons[n.type] || '📩';
        const dStr = n.created_at ? new Date(n.created_at).toLocaleDateString('ar-EG', { month:'short', day:'numeric', hour:'2-digit', minute:'2-digit' }) : '';
        const bg = n.is_read ? 'white' : '#f0f9ff';

        return `
          <div style="padding:10px 14px; border-bottom:1px solid #f1f5f9; background:${bg}; display:flex; gap:10px; align-items:flex-start;">
            <span style="font-size:1.1rem; flex-shrink:0;">${icon}</span>
            <div style="flex-grow:1;">
              <div style="display:flex; justify-content:space-between; align-items:center;">
                <strong style="font-size:0.82rem; color:#0f172a;">${escapeNotif(n.title)}</strong>
                <span style="font-size:0.68rem; color:#94a3b8;">${dStr}</span>
              </div>
              <p style="font-size:0.78rem; color:#475569; margin:3px 0 0 0; line-height:1.4;">${escapeNotif(n.message)}</p>
              ${linkFor(n) ? `<a href="${linkFor(n)}" style="font-size:0.72rem; color:#027441; text-decoration:none; font-weight:700; margin-top:4px; display:inline-block;">عرض التفاصيل &larr;</a>` : ''}
            </div>
          </div>
        `;
      }).join('');
    } catch (err) {
      console.warn('loadNotificationsList error:', err);
    }
  }


  // إشعار «طلب زيارة جديد» شايل معرّف الطلب نفسه، مش رابط. الصفحة دي بتحوّله
  // للوحة الكادر الصح (ممرض أو أخصائي علاج طبيعي) وتفتح الكارت عليه.
  function linkFor(n) {
    if (!n || !n.link) return '';
    if (n.type === 'booking_request') {
      var inPages = location.pathname.indexOf('/pages/') >= 0;
      var base = inPages ? 'offer.html' : 'pages/offer.html';
      return base + '?request=' + encodeURIComponent(n.link);
    }
    return n.link;
  }

  function escapeNotif(str) {
    if (!str) return '';
    return String(str)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;');
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', initNotificationsCenter);
  } else {
    initNotificationsCenter();
  }

  window.CareNestNotifications = {
    refresh: loadNotificationsList
  };
})();
