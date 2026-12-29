// ============================================================================
// CARAK – كارك | Shared Storefront Header, Footer, Locale & Cart Helpers
// ============================================================================

(function () {
  function getLocale() {
    return localStorage.getItem("carak_locale") || "ar";
  }

  function applyLocale(locale) {
    localStorage.setItem("carak_locale", locale);
    document.documentElement.lang = locale;
    document.documentElement.dir = locale === "ar" ? "rtl" : "ltr";
  }

  function getLocalCart() {
    try {
      return JSON.parse(localStorage.getItem("carak_cart") || "[]");
    } catch {
      return [];
    }
  }

  function setLocalCart(items) {
    localStorage.setItem("carak_cart", JSON.stringify(items));
    updateHeaderBadges();
  }

  function getActiveCar() {
    try {
      return JSON.parse(localStorage.getItem("carak_active_car") || "null");
    } catch {
      return null;
    }
  }

  function updateHeaderBadges() {
    const cart = getLocalCart();
    const count = cart.reduce((s, i) => s + Number(i.quantity || 0), 0);
    const badge = document.getElementById("header-cart-count");
    if (badge) badge.textContent = String(count);

    const activeCar = getActiveCar();
    const carLabel = document.getElementById("header-car-label");
    if (carLabel) {
      const tr = window.CARAK_I18N[getLocale()];
      carLabel.textContent = activeCar ? `${activeCar.label || tr.myCar} (${activeCar.year})` : tr.selectCar;
    }
  }

  async function renderLayout() {
    const locale = getLocale();
    applyLocale(locale);
    const tr = window.CARAK_I18N[locale];
    const isAdminPage = window.location.pathname.includes("/admin/");
    const prefix = isAdminPage ? "../" : "";

    const user = await window.getCurrentUser();
    const settings = await window.getSiteSettings();
    const phone = settings?.phone || "";
    const email = settings?.email || "";
    const address = locale === "ar" ? (settings?.address_ar || "مصر") : (settings?.address_en || "Egypt");
    const policy =
      locale === "ar"
        ? settings?.return_policy_ar || "يمكنك استبدال أو استرجاع قطع الغيار خلال 14 يوماً من تاريخ الاستلام."
        : settings?.return_policy_en || "Parts can be returned within 14 days in original condition.";

    const headerEl = document.getElementById("site-header");
    if (headerEl) {
      headerEl.className = "site-header";
      headerEl.innerHTML = `
        <div class="top-bar">
          <div class="container top-bar-inner">
            <div><span dir="ltr">${window.escHtml(phone)}</span> • ${locale === "ar" ? "شحن لجميع محافظات مصر" : "Delivery across Egypt"}</div>
            <div class="top-bar-actions">
              <a href="${prefix}account.html#cars" class="my-car-pill">🚗 <span id="header-car-label">${tr.selectCar}</span></a>
              <button type="button" id="toggle-lang-btn" class="lang-btn">${locale === "ar" ? "EN" : "عربي"}</button>
            </div>
          </div>
        </div>
        <div class="container main-header">
          <button type="button" id="mobile-menu-btn" class="mobile-menu-btn" aria-label="Menu">☰</button>
          <a href="${prefix}index.html" class="logo">
            <div class="logo-mark">C</div>
            <div>
              <div class="logo-text">CARAK <span>– كارك</span></div>
              <div class="logo-sub">${locale === "ar" ? "قطع غيار وخدمات السيارات" : "Auto Parts & Services"}</div>
            </div>
          </a>
          <form id="header-search-form" class="header-search">
            <input type="text" id="header-search-input" placeholder="${tr.searchPlaceholder}">
            <button type="submit">${tr.searchBtn}</button>
          </form>
          <div class="header-actions">
            <a href="${prefix}${user ? "account.html" : "login.html"}" class="icon-pill">👤 <span>${user ? tr.account : tr.login}</span></a>
            ${user ? `<a href="${prefix}favorites.html" class="icon-pill">❤️ <span>${locale === "ar" ? "المفضلة" : "Wishlist"}</span></a>` : ""}
            <a href="${prefix}cart.html" class="icon-pill cart-pill">🛒 <span>${tr.cart}</span> <span id="header-cart-count" class="badge">0</span></a>
          </div>
        </div>
        <nav id="main-nav" class="main-nav">
          <div class="container main-nav-inner">
            <div class="nav-links">
              <a href="${prefix}index.html">${tr.home}</a>
              <a href="${prefix}services.html">${locale === "ar" ? "الخدمات" : "Services"}</a>
              <a href="${prefix}products.html">${tr.products}</a>
              <a href="${prefix}membership.html" style="color:#fbbf24;">${locale === "ar" ? "الاشتراكات" : "Membership"}</a>
              <a href="${prefix}orders.html">${tr.orders}</a>
              <a href="${prefix}contact.html">${tr.contact}</a>
            </div>
            <div style="display:flex;gap:14px;align-items:center;">
              <a href="${prefix}provider-portal.html" style="font-size:12px;color:#38bdf8;">🏪 ${tr.providerPortal}</a>
              <a href="${prefix}admin/dashboard.html" style="font-size:12px;color:#cbd5e1;">⚙️ ${tr.admin}</a>
            </div>
          </div>
        </nav>
      `;

      document.getElementById("toggle-lang-btn")?.addEventListener("click", () => {
        applyLocale(getLocale() === "ar" ? "en" : "ar");
        window.location.reload();
      });

      document.getElementById("mobile-menu-btn")?.addEventListener("click", () => {
        document.getElementById("main-nav")?.classList.toggle("open");
      });

      document.getElementById("header-search-form")?.addEventListener("submit", (e) => {
        e.preventDefault();
        const q = document.getElementById("header-search-input").value.trim();
        window.location.href = `${prefix}products.html${q ? `?q=${encodeURIComponent(q)}` : ""}`;
      });
    }

    const footerEl = document.getElementById("site-footer");
    if (footerEl) {
      footerEl.className = "site-footer";
      footerEl.innerHTML = `
        <div class="footer-trust">
          <div class="container footer-trust-grid">
            <div><strong>🛡️ ${locale === "ar" ? "قطع غيار أصلية ومضمونة" : "100% Genuine Parts"}</strong><div style="font-size:12px;color:#94a3b8;">${locale === "ar" ? "ضمان حقيقي واستبدال خلال 14 يوم" : "14-day return policy"}</div></div>
            <div><strong>🚚 ${locale === "ar" ? "شحن سريع لجميع المحافظات" : "Nationwide Delivery"}</strong><div style="font-size:12px;color:#94a3b8;">${locale === "ar" ? "القاهرة، الجيزة، الإسكندرية وكافة المحافظات" : "All Egypt Governorates"}</div></div>
            <div><strong>💳 ${locale === "ar" ? "طرق دفع مرنة" : "Flexible Payments"}</strong><div style="font-size:12px;color:#94a3b8;">${locale === "ar" ? "عند الاستلام • Vodafone Cash • InstaPay" : "COD • Vodafone Cash • InstaPay"}</div></div>
          </div>
        </div>
        <div class="container footer-main">
          <div>
            <div class="logo-text" style="color:#fff;margin-bottom:8px;">CARAK <span>– كارك</span></div>
            <p style="font-size:13px;color:#94a3b8;">${tr.tagline}</p>
          </div>
          <div>
            <h4 style="color:#fff;margin-top:0;">${locale === "ar" ? "روابط سريعة" : "Quick Links"}</h4>
            <div style="display:flex;flex-direction:column;gap:6px;font-size:13px;">
              <a href="${prefix}products.html">${tr.products}</a>
              <a href="${prefix}services.html">${tr.services}</a>
              <a href="${prefix}roadside.html">${tr.roadside}</a>
              <a href="${prefix}garage.html">${tr.garage}</a>
              <a href="${prefix}provider-portal.html">${tr.providerPortal}</a>
              <a href="${prefix}subscriptions.html">${locale === "ar" ? "باقات الشركاء" : "Partner Plans"}</a>
              <a href="${prefix}track-order.html">${locale === "ar" ? "تتبع الطلب" : "Track Order"}</a>
              <a href="${prefix}about.html">${locale === "ar" ? "من نحن" : "About Us"}</a>
              <a href="${prefix}faq.html">${locale === "ar" ? "الأسئلة الشائعة والشروط" : "FAQ & Terms"}</a>
              <a href="${prefix}contact.html">${tr.contact}</a>
            </div>
          </div>
          <div>
            <h4 style="color:#fff;margin-top:0;">${locale === "ar" ? "سياسة الاستبدال" : "Return Policy"}</h4>
            <p style="font-size:12px;color:#94a3b8;">${window.escHtml(policy)}</p>
          </div>
          <div>
            <h4 style="color:#fff;margin-top:0;">${locale === "ar" ? "تواصل معنا" : "Contact"}</h4>
            <div style="font-size:13px;display:flex;flex-direction:column;gap:6px;">
              <span dir="ltr">📞 ${window.escHtml(phone)}</span>
              <span>✉️ ${window.escHtml(email)}</span>
              <span>📍 ${window.escHtml(address)}</span>
            </div>
          </div>
        </div>
        <div class="footer-bottom">© ${new Date().getFullYear()} CARAK – كارك. ${locale === "ar" ? "جميع الحقوق محفوظة." : "All rights reserved."}</div>
      `;
    }

    updateHeaderBadges();

    // Show DB setup notice if Supabase client is not configured
    const setupNotice = document.getElementById("db-setup-notice");
    if (setupNotice && !window.carakDb) {
      setupNotice.style.display = "block";
    }

    // Render active advertisements for matching page slots
    const db = window.carakDb;
    if (db && !isAdminPage) {
      const slots = [
        { id: "ad-slot-home", placement: "home" },
        { id: "ad-slot-shop", placement: "shop_top" },
        { id: "ad-slot-categories", placement: "categories" },
        { id: "ad-slot-services", placement: "services" },
      ].filter((s) => document.getElementById(s.id));

      if (slots.length) {
        const nowIso = new Date().toISOString();
        const { data: ads } = await db
          .from("advertisements")
          .select("*")
          .eq("is_active", true)
          .in("placement", slots.map((s) => s.placement))
          .order("sort_order");

        slots.forEach((slot) => {
          const el = document.getElementById(slot.id);
          const matched = (ads || []).filter(
            (a) => a.placement === slot.placement && a.approval_status === "approved" && (!a.start_at || a.start_at <= nowIso) && (!a.end_at || a.end_at > nowIso)
          );
          if (!matched.length) return;
          const ad = matched[0];
          el.innerHTML = `
            <a href="${prefix}${window.escHtml(ad.link_url || "products.html")}" class="card" style="display:flex;align-items:center;gap:16px;padding:12px;border:1px solid #bfdbfe;background:#eff6ff;margin-bottom:16px;flex-wrap:wrap;" onclick="window.carakTrackAd('${ad.id}')">
              <img src="${window.escHtml(ad.image_url)}" alt="${window.escHtml(ad.title_ar)}" style="width:140px;height:76px;object-fit:cover;border-radius:10px;">
              <div style="flex:1;min-width:180px;">
                <span class="status-pill" style="background:#2563eb;font-size:10px;">إعلان</span>
                <strong style="display:block;font-size:15px;margin-top:4px;">${window.escHtml(ad.title_ar)}</strong>
                ${ad.description_ar ? `<span style="font-size:12px;color:#475569;">${window.escHtml(ad.description_ar)}</span>` : ""}
              </div>
            </a>`;
          db.rpc("track_ad_event", { p_ad_id: ad.id, p_event: "view" });
        });
        window.carakTrackAd = (adId) => db.rpc("track_ad_event", { p_ad_id: adId, p_event: "click" });
      }

      // Dynamic Announcement Ticker
      const tickerEl = document.getElementById("announcement-ticker");
      if (tickerEl && settings?.ticker_enabled !== false) {
        const { data: msgs } = await db.from("announcement_messages").select("*").eq("is_active", true).order("sort_order");
        if (msgs && msgs.length) {
          tickerEl.style.display = "block";
          tickerEl.innerHTML = `<div class="container" style="display:flex;gap:24px;overflow-x:auto;white-space:nowrap;font-size:13px;font-weight:700;">
            ${msgs.map((m) => `<a href="${prefix}${window.escHtml(m.link_url || "products.html")}" style="color:#fbbf24;">📢 ${window.escHtml(locale === "ar" ? m.message_ar : (m.message_en || m.message_ar))}</a>`).join(" <span style='color:#475569;'>|</span> ")}
          </div>`;
        }
      }
    }

    // Floating CARAK SOS Emergency Button on storefront pages
    if (!isAdminPage && !document.getElementById("carak-sos-fab")) {
      const sosBtn = document.createElement("a");
      sosBtn.id = "carak-sos-fab";
      sosBtn.href = `${prefix}roadside.html`;
      sosBtn.innerHTML = `🚨 <span>${locale === "ar" ? "اطلب طوارئ الطريق" : "Roadside SOS"}</span>`;
      sosBtn.style.cssText = "position:fixed;bottom:20px;left:20px;z-index:999;background:#dc2626;color:#fff;padding:12px 18px;border-radius:99px;font-weight:800;font-size:13px;box-shadow:0 8px 24px rgba(220,38,38,0.45);display:inline-flex;align-items:center;gap:6px;text-decoration:none;";
      document.body.appendChild(sosBtn);
    }

    // Dynamically load CARAK AI & Voice widget on all storefront pages
    if (!isAdminPage && !document.getElementById("carak-ai-script")) {
      const s = document.createElement("script");
      s.id = "carak-ai-script";
      s.src = `${prefix}js/carak-ai.js`;
      document.body.appendChild(s);
    }
  }

  window.carakLayout = {
    getLocale,
    getLocalCart,
    setLocalCart,
    getActiveCar,
    updateHeaderBadges,
    renderLayout,
  };

  document.addEventListener("DOMContentLoaded", renderLayout);
})();
