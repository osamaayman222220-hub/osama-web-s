// CareNest: one unified contact dock on every page.
(function () {
  'use strict';

  function initContactDock() {
    if (!document.body) return;

    const cfg = (window.CARENEST_CONFIG && window.CARENEST_CONFIG.social) || {};
    const whatsapp = (typeof cfg.whatsapp === 'string' && cfg.whatsapp.trim())
      ? (cfg.whatsapp.trim().startsWith('http')
          ? cfg.whatsapp.trim()
          : 'https://wa.me/' + cfg.whatsapp.replace(/\\D/g, '').replace(/^0/, '2') + '?text=' + encodeURIComponent('مرحباً، أريد الاستفسار عن خدمات رعاية'))
      : 'https://wa.me/201040371639?text=' + encodeURIComponent('مرحباً، أريد الاستفسار عن خدمات رعاية');
    const facebook = (typeof cfg.facebook === 'string' && cfg.facebook.trim().startsWith('http'))
      ? cfg.facebook.trim() : 'https://www.facebook.com/share/1CcDC3kHQy/';
    const instagram = (typeof cfg.instagram === 'string' && cfg.instagram.trim().startsWith('http'))
      ? cfg.instagram.trim() : 'https://www.instagram.com/re3aya.eg?exln=bXB3OWpmMnpkNXpl';

    // Remove legacy floating buttons and duplicate docks before initializing one working dock.
    document.querySelectorAll('.reaya-social-icons, a.floating-whatsapp').forEach(el => el.remove());
    document.querySelectorAll('#reaya-contact-dock').forEach((el, index) => {
      if (index > 0) el.remove();
    });

    let dock = document.getElementById('reaya-contact-dock');
    if (!dock) {
      dock = document.createElement('div');
      dock.id = 'reaya-contact-dock';
      dock.className = 'reaya-contact-dock';
      dock.dir = 'rtl';
      dock.innerHTML = `
        <div class="reaya-contact-menu" id="reaya-contact-menu" aria-hidden="true">
          <a class="reaya-contact-item reaya-whatsapp" href="${whatsapp}" target="_blank" rel="noopener noreferrer" aria-label="واتساب" title="واتساب"><i class="fa-brands fa-whatsapp"></i></a>
          <a class="reaya-contact-item reaya-facebook" href="${facebook}" target="_blank" rel="noopener noreferrer" aria-label="فيسبوك" title="فيسبوك"><i class="fa-brands fa-facebook-f"></i></a>
          <a class="reaya-contact-item reaya-instagram" href="${instagram}" target="_blank" rel="noopener noreferrer" aria-label="إنستجرام" title="إنستجرام"><i class="fa-brands fa-instagram"></i></a>
        </div>
        <button type="button" class="reaya-contact-toggle" id="reaya-contact-toggle" aria-label="فتح وسائل التواصل" aria-expanded="false" aria-controls="reaya-contact-menu"><i class="fa-solid fa-comments"></i></button>`;
      document.body.appendChild(dock);
    }

    // Ensure the same left-bottom placement on every page, including the homepage.
    if (!document.getElementById('reaya-contact-dock-style')) {
      const style = document.createElement('style');
      style.id = 'reaya-contact-dock-style';
      style.textContent = `
        #reaya-contact-dock.reaya-contact-dock {
          position: fixed !important; left: 18px !important; right: auto !important;
          bottom: 18px !important; z-index: 2147483647 !important;
          display: flex !important; flex-direction: column; align-items: flex-start;
          gap: 12px; direction: ltr; padding: 0; margin: 0;
        }
        #reaya-contact-dock .reaya-contact-toggle {
          width: 58px !important; height: 58px !important; border: 0 !important;
          border-radius: 50% !important; background: #2878B5 !important;
          color: #fff !important; display: flex !important; align-items: center;
          justify-content: center; font-size: 25px !important; cursor: pointer;
          box-shadow: 0 5px 18px rgba(0,0,0,.24);
        }
        #reaya-contact-dock .reaya-contact-menu {
          position: relative; z-index: 2; display: flex; flex-direction: column; align-items: flex-start; gap: 10px;
          opacity: 0; visibility: hidden; pointer-events: none;
          transform: translateY(10px); transition: .2s ease;
        }
        #reaya-contact-dock.is-open .reaya-contact-menu {
          opacity: 1; visibility: visible; pointer-events: auto; transform: translateY(0);
        }
        #reaya-contact-dock .reaya-contact-item {
          width: 50px !important; height: 50px !important;
          min-width: 50px !important; min-height: 50px !important;
          padding: 0 !important; border-radius: 50% !important;
          color: #fff !important; display: flex; align-items: center;
          justify-content: center; text-decoration: none !important;
          box-shadow: 0 3px 12px rgba(0,0,0,.2);
        }
        #reaya-contact-dock .reaya-contact-item span { display: none !important; }
        #reaya-contact-dock .reaya-contact-item i { width: auto; text-align: center; font-size: 23px; }
        #reaya-contact-dock .reaya-whatsapp { background: #25D366; }
        #reaya-contact-dock .reaya-facebook { background: #1877F2; }
        #reaya-contact-dock .reaya-instagram { background: linear-gradient(45deg,#FEDA75,#FA7E1E,#D62976,#962FBF,#4F5BD5); }
        @media (max-width:600px) {
          #reaya-contact-dock .reaya-contact-toggle { width: 52px !important; height: 52px !important; }
        }`;
      document.head.appendChild(style);
    }

    const toggle = dock.querySelector('#reaya-contact-toggle');
    const menu = dock.querySelector('#reaya-contact-menu');
    if (!toggle || !menu || dock.dataset.ready === 'true' || dock.dataset.eventsReady === 'true') return;
    dock.dataset.eventsReady = 'true';

    const close = () => {
      dock.classList.remove('is-open');
      toggle.setAttribute('aria-expanded', 'false');
      menu.setAttribute('aria-hidden', 'true');
      toggle.innerHTML = '<i class="fa-solid fa-comments" aria-hidden="true"></i>';
      toggle.setAttribute('aria-label', 'فتح وسائل التواصل');
    };

    // Delegated click handling survives DOM refreshes and clicks on the icon itself.
    dock.addEventListener('click', event => {
      const button = event.target.closest('#reaya-contact-toggle');
      if (!button) return;
      event.preventDefault();
      event.stopPropagation();
      const open = !dock.classList.contains('is-open');
      dock.classList.toggle('is-open', open);
      button.setAttribute('aria-expanded', String(open));
      menu.setAttribute('aria-hidden', String(!open));
      button.innerHTML = open
        ? '<i class="fa-solid fa-xmark" aria-hidden="true"></i>'
        : '<i class="fa-solid fa-comments" aria-hidden="true"></i>';
      button.setAttribute('aria-label', open ? 'إغلاق وسائل التواصل' : 'فتح وسائل التواصل');
    });

    document.addEventListener('click', event => {
      if (!dock.contains(event.target)) close();
    });
    document.addEventListener('keydown', event => {
      if (event.key === 'Escape') close();
    });
  }

  function ensureFontAwesome() {
    if (document.querySelector('link[href*="font-awesome"], link[href*="fontawesome"]')) return;
    const link = document.createElement('link');
    link.rel = 'stylesheet';
    // Local copy shipped in assets/fontawesome - no CDN dependency.
    const inPages = /\/pages\//.test(window.location.pathname);
    link.href = (inPages ? '../' : '') + 'assets/fontawesome/css/fa-local.css';
    document.head.appendChild(link);
  }

  function start() { ensureFontAwesome(); initContactDock(); }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start);
  else start();
})();