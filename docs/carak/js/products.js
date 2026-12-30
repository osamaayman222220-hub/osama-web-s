// ============================================================================
// CARAK – كارك | Home, Storefront, Smart Search, Categories & Product Details
// ============================================================================

(function () {
  function renderProductCard(p, locale) {
    const tr = window.CARAK_I18N[locale];
    const name = locale === "ar" ? p.name_ar : p.name_en;
    const img =
      p.product_images?.find((i) => i.is_primary)?.url ||
      p.product_images?.[0]?.url ||
      "https://images.unsplash.com/photo-1486262715619-67b85e0b08d3?auto=format&fit=crop&w=600&q=80";
    const outOfStock = Number(p.stock_qty) <= 0;

    return `
      <div class="product-card">
        <div class="product-img-wrap">
          <a href="product-details.html?slug=${encodeURIComponent(p.slug)}">
            <img loading="lazy" decoding="async" src="${window.escHtml(img)}" alt="${window.escHtml(name)}">
          </a>
          <div class="product-badges">
            ${p.is_demo ? `<span class="badge-discount" style="background:#f59e0b;color:#0b172a;">DEMO • منتج تجريبي</span>` : ""}
            ${p.discount_percent > 0 ? `<span class="badge-discount">-${p.discount_percent}%</span>` : ""}
            <span class="badge-cond">${p.condition === "new" ? tr.newCond : tr.usedCond}</span>
          </div>
          <button type="button" class="fav-btn" onclick="window.toggleFavorite('${p.id}', this)" aria-label="Favorite">♡</button>
        </div>
        <div class="product-body">
          <div>
            <div class="product-meta">
              <span>${p.provider_profiles ? `<a href="store.html?id=${encodeURIComponent(p.provider_profiles.id)}" style="color:#0284c7;font-weight:700;">🏪 ${window.escHtml(p.provider_profiles.business_name)}</a>` : window.escHtml(p.brands?.name || "تاجر معتمد")}</span>
              <span class="product-part">#${window.escHtml(p.part_number)}</span>
            </div>
            <a href="product-details.html?slug=${encodeURIComponent(p.slug)}" class="product-title">${window.escHtml(name)}</a>
            <div style="font-size:12px;color:#f59e0b;">★ ${Number(p.rating_avg || 0).toFixed(1)} <span style="color:#94a3b8;">(${p.rating_count || 0})</span></div>
          </div>
          <div>
            <div style="font-size:12px;font-weight:700;color:${p.is_demo ? "#d97706" : outOfStock ? "#dc2626" : "#059669"};margin-bottom:6px;">
              ${p.is_demo ? "⚠️ DEMO – منتج تجريبي (ليس مخزوناً مؤكداً)" : outOfStock ? tr.outOfStock : `${tr.inStock} (${p.stock_qty})`}
            </div>
            <div class="product-price-row">
              <div>
                <div class="price-now">${Number(p.price_egp).toLocaleString()} <span style="font-size:12px;">${tr.currency}</span></div>
                ${p.compare_at_price_egp > p.price_egp ? `<div class="price-old">${Number(p.compare_at_price_egp).toLocaleString()} ${tr.currency}</div>` : ""}
              </div>
              <button type="button" class="btn btn-navy btn-sm" ${outOfStock ? "disabled" : ""} onclick='window.addProductToCart(${JSON.stringify({
                id: p.id,
                name_ar: p.name_ar,
                name_en: p.name_en,
                part_number: p.part_number,
                price_egp: p.price_egp,
                slug: p.slug,
                img,
              })})'>${tr.addToCart}</button>
            </div>
          </div>
        </div>
      </div>
    `;
  }

  window.renderCarakProductCard = renderProductCard;

  window.addProductToCart = async (item, qty = 1) => {
    const cart = window.carakLayout.getLocalCart();
    const existing = cart.find((c) => c.product_id === item.id);
    if (existing) existing.quantity += qty;
    else cart.push({ product_id: item.id, quantity: qty, product: item });
    window.carakLayout.setLocalCart(cart);

    const db = window.carakDb;
    const user = await window.getCurrentUser();
    if (db && user) {
      const nextQty = cart.find((c) => c.product_id === item.id).quantity;
      await db.from("cart_items").upsert({ user_id: user.id, product_id: item.id, quantity: nextQty }, { onConflict: "user_id,product_id" });
    }
    alert(window.carakLayout.getLocale() === "ar" ? "تمت الإضافة إلى السلة ✓" : "Added to cart ✓");
  };

  window.toggleFavorite = async (productId, btn) => {
    const db = window.carakDb;
    const user = await window.getCurrentUser();
    btn.classList.toggle("active");
    if (db && user) {
      if (btn.classList.contains("active")) {
        await db.from("favorites").upsert({ user_id: user.id, product_id: productId }, { onConflict: "user_id,product_id" });
      } else {
        await db.from("favorites").delete().eq("user_id", user.id).eq("product_id", productId);
      }
    }
  };

  document.addEventListener("DOMContentLoaded", async () => {
    const db = window.carakDb;
    const locale = window.carakLayout.getLocale();
    const tr = window.CARAK_I18N[locale];

    // Show DB setup notice if not configured
    const setupBanner = document.getElementById("db-setup-notice");
    if (setupBanner && !db) {
      setupBanner.style.display = "block";
    }

    // 1. HOME PAGE
    if (document.getElementById("home-page")) {
      const showStaticFallbacks = () => {
        const sc = document.getElementById("static-categories");
        const ss = document.getElementById("static-services");
        const sr = document.getElementById("static-reviews");
        if (sc) sc.style.display = "grid";
        if (ss) ss.style.display = "grid";
        if (sr) sr.style.display = "grid";
      };

      if (!db) {
        showStaticFallbacks();
        ["sec-deals", "sec-best", "sec-new", "sec-featured"].forEach((id) => {
          const el = document.getElementById(id);
          if (el) el.style.display = "none";
        });
        return;
      }

      const [settingsRes, bannersRes, catsRes, dealsRes, bestRes, newRes, featRes, srvRes, revRes, storesRes, cbRes, cmRes, bRes] =
        await Promise.all([
          window.getSiteSettings(),
          db.from("banners").select("*").eq("is_active", true).order("sort_order"),
          db.from("categories").select("*").eq("is_active", true).order("sort_order"),
          db.from("products").select("*, product_images(*), brands(*), provider_profiles!inner(id, business_name, verification_status)").eq("is_published", true).eq("approval_status", "approved").eq("is_demo", false).eq("provider_profiles.verification_status", "approved").gt("discount_percent", 0).limit(8),
          db.from("products").select("*, product_images(*), brands(*), provider_profiles!inner(id, business_name, verification_status)").eq("is_published", true).eq("approval_status", "approved").eq("is_demo", false).eq("provider_profiles.verification_status", "approved").eq("is_best_seller", true).limit(8),
          db.from("products").select("*, product_images(*), brands(*), provider_profiles!inner(id, business_name, verification_status)").eq("is_published", true).eq("approval_status", "approved").eq("is_demo", false).eq("provider_profiles.verification_status", "approved").order("created_at", { ascending: false }).limit(8),
          db.from("products").select("*, product_images(*), brands(*), provider_profiles!inner(id, business_name, verification_status)").eq("is_published", true).eq("approval_status", "approved").eq("is_demo", false).eq("provider_profiles.verification_status", "approved").eq("is_featured", true).limit(8),
          db.from("services").select("*").eq("is_active", true).limit(6),
          db.from("reviews").select("*, profiles(full_name)").eq("is_approved", true).order("created_at", { ascending: false }).limit(3),
          db.from("provider_profiles").select("*").eq("provider_type", "merchant").eq("verification_status", "approved").eq("is_active", true).limit(6),
          db.from("car_brands").select("*").order("name_ar"),
          db.from("car_models").select("*").order("name_ar"),
          db.from("brands").select("*").order("name"),
        ]);

      // Verified Marketplace Stores
      const storesGrid = document.getElementById("home-stores");
      const secStores = document.getElementById("sec-stores");
      if (storesGrid && secStores) {
        if (!storesRes.data?.length) {
          secStores.style.display = "none";
        } else {
          storesGrid.innerHTML = storesRes.data.map((st) => `
            <a href="store.html?id=${encodeURIComponent(st.id)}" class="card" style="display:flex;flex-direction:column;gap:8px;">
              <div style="display:flex;justify-content:space-between;align-items:center;">
                <strong>🏪 ${window.escHtml(st.business_name)}</strong>
                <span class="status-pill" style="background:#059669;">معتمد</span>
              </div>
              <div style="font-size:12px;color:#64748b;">📍 ${window.escHtml(st.governorate)} - ${window.escHtml(st.city)}</div>
            </a>`).join("");
        }
      }

      // Admin-controlled Hero Video or Banner override
      const heroVideoUrl = settingsRes?.hero_video_url;
      const heroSection = document.getElementById("hero3d");
      if (heroVideoUrl && heroSection) {
        const videoEl = document.createElement("video");
        videoEl.src = heroVideoUrl;
        videoEl.autoplay = true;
        videoEl.muted = true;
        videoEl.loop = true;
        videoEl.playsInline = true;
        videoEl.className = "hero3d-canvas";
        videoEl.style.objectFit = "cover";
        heroSection.prepend(videoEl);
        const canvasEl = document.getElementById("hero-canvas");
        if (canvasEl) canvasEl.style.display = "none";
      } else if (bannersRes.data?.length && document.getElementById("hero-admin-banner") && settingsRes?.hero_use_banner) {
        const b = bannersRes.data[0];
        const wrap = document.getElementById("hero-admin-banner");
        const img = document.getElementById("hero-banner-img");
        if (wrap && img && b.image_url) {
          img.src = b.image_url;
          wrap.style.display = "block";
        }
      }

      // Smart Search Dropdowns
      const cbSel = document.getElementById("ss-car-brand");
      const cmSel = document.getElementById("ss-car-model");
      const pbSel = document.getElementById("ss-part-brand");
      if (cbSel) {
        cbSel.innerHTML = `<option value="">${locale === "ar" ? "ماركة السيارة" : "Car Brand"}</option>` +
          (cbRes.data || []).map((c) => `<option value="${c.id}">${window.escHtml(locale === "ar" ? c.name_ar : c.name_en)}</option>`).join("");
        cbSel.addEventListener("change", () => {
          const filtered = (cmRes.data || []).filter((m) => m.car_brand_id === cbSel.value);
          cmSel.innerHTML = `<option value="">${locale === "ar" ? "موديل السيارة" : "Car Model"}</option>` +
            filtered.map((m) => `<option value="${m.id}">${window.escHtml(locale === "ar" ? m.name_ar : m.name_en)}</option>`).join("");
        });
      }
      if (pbSel) {
        pbSel.innerHTML = `<option value="">${locale === "ar" ? "الشركة المصنعة" : "Manufacturer"}</option>` +
          (bRes.data || []).map((b) => `<option value="${b.id}">${window.escHtml(b.name)}</option>`).join("");
      }

      document.getElementById("smart-search-form")?.addEventListener("submit", (e) => {
        e.preventDefault();
        const params = new URLSearchParams();
        const q = document.getElementById("ss-query").value.trim();
        const part = document.getElementById("ss-part").value.trim();
        if (q) params.set("q", q);
        if (part) params.set("part", part);
        if (cbSel.value) params.set("carBrand", cbSel.value);
        if (cmSel.value) params.set("carModel", cmSel.value);
        if (pbSel.value) params.set("brand", pbSel.value);
        window.location.href = `products.html?${params.toString()}`;
      });

      // Categories
      const catsGrid = document.getElementById("home-categories");
      if (catsGrid && catsRes.data?.length) {
        catsGrid.innerHTML = catsRes.data
          .map(
            (c) => `
          <a href="products.html?category=${encodeURIComponent(c.slug)}" class="category-card">
            <div class="category-icon">${c.image_url ? `<img loading="lazy" decoding="async" src="${window.escHtml(c.image_url)}" style="width:100%;height:100%;object-fit:cover;">` : "⚙️"}</div>
            <strong>${window.escHtml(locale === "ar" ? c.name_ar : c.name_en)}</strong>
          </a>`
          )
          .join("");
      } else {
        const sc = document.getElementById("static-categories");
        if (sc) sc.style.display = "grid";
      }

      // Product Sections
      const fillGrid = (id, sectionId, list) => {
        const el = document.getElementById(id);
        const sec = document.getElementById(sectionId);
        if (!el || !sec) return;
        if (!list || list.length === 0) {
          sec.style.display = "none";
          return;
        }
        el.innerHTML = list.map((p) => renderProductCard(p, locale)).join("");
      };
      fillGrid("home-deals", "sec-deals", dealsRes.data);
      fillGrid("home-best", "sec-best", bestRes.data);
      fillGrid("home-new", "sec-new", newRes.data);
      fillGrid("home-featured", "sec-featured", featRes.data);

      // Services
      const srvGrid = document.getElementById("home-services");
      if (srvGrid && srvRes.data?.length) {
        srvGrid.innerHTML = srvRes.data
          .map(
            (s) => `
          <div class="service-card-dark">
            <div>
              <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:8px;">
                <h3 style="margin:0;font-size:18px;">${window.escHtml(locale === "ar" ? s.name_ar : s.name_en)}</h3>
                <span class="badge-discount">${s.price_egp > 0 ? `${Number(s.price_egp).toLocaleString()} ${tr.currency}` : (locale === "ar" ? "حسب الحالة" : "Quote")}</span>
              </div>
              <p style="font-size:13px;color:#cbd5e1;margin:0;">${window.escHtml(locale === "ar" ? s.description_ar : s.description_en)}</p>
            </div>
            <div style="display:flex;justify-content:space-between;align-items:center;border-top:1px solid #1b3158;padding-top:12px;">
              <span style="font-size:12px;color:#94a3b8;">⏱️ ${s.duration_minutes} ${locale === "ar" ? "دقيقة" : "mins"}</span>
              <a href="services.html?book=${encodeURIComponent(s.slug)}" class="btn btn-sm" style="background:#fff;color:#0b172a;">${tr.bookService}</a>
            </div>
          </div>`
          )
          .join("");
      } else {
        const ss = document.getElementById("static-services");
        if (ss) ss.style.display = "grid";
      }

      // Reviews
      const revGrid = document.getElementById("home-reviews");
      if (revGrid && revRes.data?.length) {
        revGrid.innerHTML = revRes.data
          .map(
            (r) => `
          <div class="review-card">
            <div class="review-stars">${"★".repeat(r.rating)}${"☆".repeat(5 - r.rating)}</div>
            <p class="review-text">«${window.escHtml(r.comment)}»</p>
            <div class="review-author">
              <div class="review-avatar">${window.escHtml((r.profiles?.full_name || "ع")[0])}</div>
              <div><strong>${window.escHtml(r.profiles?.full_name || "عميل موثق")}</strong></div>
            </div>
          </div>`
          )
          .join("");
      } else {
        const sr = document.getElementById("static-reviews");
        if (sr) sr.style.display = "grid";
      }
    }

    // 2. PRODUCTS STOREFRONT PAGE
    const shopGrid = document.getElementById("shop-products-grid");
    if (shopGrid && db) {
      const sp = new URLSearchParams(window.location.search);
      const [pRes, cRes, cbRes, cmRes, bRes] = await Promise.all([
        db.from("products").select("*, product_images(*), categories(*), brands(*), provider_profiles!inner(id, business_name, verification_status), product_compatibility(*)").eq("is_published", true).eq("approval_status", "approved").eq("is_demo", false).eq("provider_profiles.verification_status", "approved"),
        db.from("categories").select("*").eq("is_active", true).order("sort_order"),
        db.from("car_brands").select("*").order("name_ar"),
        db.from("car_models").select("*").order("name_ar"),
        db.from("brands").select("*").order("name"),
      ]);

      const allProducts = pRes.data || [];
      const catSel = document.getElementById("f-category");
      const cbSel = document.getElementById("f-car-brand");
      const cmSel = document.getElementById("f-car-model");
      const bSel = document.getElementById("f-brand");

      if (catSel) {
        catSel.innerHTML = `<option value="">كل الأقسام</option>` + (cRes.data || []).map((c) => `<option value="${c.slug}">${window.escHtml(c.name_ar)}</option>`).join("");
        catSel.value = sp.get("category") || "";
      }
      if (cbSel) {
        cbSel.innerHTML = `<option value="">كل الماركات</option>` + (cbRes.data || []).map((c) => `<option value="${c.id}">${window.escHtml(c.name_ar)}</option>`).join("");
        cbSel.value = sp.get("carBrand") || "";
      }
      if (bSel) {
        bSel.innerHTML = `<option value="">الكل</option>` + (bRes.data || []).map((b) => `<option value="${b.id}">${window.escHtml(b.name)}</option>`).join("");
        bSel.value = sp.get("brand") || "";
      }

      document.getElementById("f-q").value = sp.get("q") || "";
      document.getElementById("f-part").value = sp.get("part") || "";
      document.getElementById("f-deals").checked = sp.get("deals") === "true";

      const applyFilters = () => {
        const q = document.getElementById("f-q").value.trim().toLowerCase();
        const part = document.getElementById("f-part").value.trim().toLowerCase();
        const cat = catSel.value;
        const cb = cbSel.value;
        const cm = cmSel.value;
        const yr = Number(document.getElementById("f-year")?.value || 0);
        const eng = (document.getElementById("f-engine")?.value || "").trim().toLowerCase();
        const br = bSel.value;
        const minP = Number(document.getElementById("f-min-price")?.value || 0);
        const maxP = Number(document.getElementById("f-max-price")?.value || 0);
        const cond = document.getElementById("f-condition").value;
        const sort = document.getElementById("f-sort")?.value || "newest";
        const deals = document.getElementById("f-deals").checked;
        const myCarOnly = document.getElementById("f-my-car")?.checked;
        const activeCar = window.carakLayout.getActiveCar();

        let filtered = allProducts.filter((p) => {
          if (q && !p.name_ar.toLowerCase().includes(q) && !p.name_en.toLowerCase().includes(q) && !p.part_number.toLowerCase().includes(q)) return false;
          if (part && !p.part_number.toLowerCase().includes(part)) return false;
          if (cat && p.categories?.slug !== cat) return false;
          if (br && p.brand_id !== br) return false;
          if (cond && p.condition !== cond) return false;
          if (minP > 0 && Number(p.price_egp) < minP) return false;
          if (maxP > 0 && Number(p.price_egp) > maxP) return false;
          if (deals && Number(p.discount_percent) <= 0) return false;

          const effCb = myCarOnly && activeCar ? activeCar.car_brand_id : cb;
          const effCm = myCarOnly && activeCar ? activeCar.car_model_id : cm;
          const effYr = myCarOnly && activeCar ? Number(activeCar.year || 0) : yr;
          const effEng = myCarOnly && activeCar ? String(activeCar.engine_type || "").toLowerCase() : eng;

          if (effCb || effYr || effEng) {
            const match = (p.product_compatibility || []).some((c) => {
              if (effCb && c.car_brand_id !== effCb) return false;
              if (effCm && c.car_model_id && c.car_model_id !== effCm) return false;
              if (effYr && c.year_from && effYr < Number(c.year_from)) return false;
              if (effYr && c.year_to && effYr > Number(c.year_to)) return false;
              if (effEng && c.engine_type && !c.engine_type.toLowerCase().includes(effEng)) return false;
              return true;
            });
            if (!match) return false;
          }
          return true;
        });

        if (sort === "price_asc") filtered.sort((a, b) => Number(a.price_egp) - Number(b.price_egp));
        else if (sort === "price_desc") filtered.sort((a, b) => Number(b.price_egp) - Number(a.price_egp));
        else if (sort === "best") filtered.sort((a, b) => (b.is_best_seller ? 1 : 0) - (a.is_best_seller ? 1 : 0));

        document.getElementById("shop-count").textContent = `عرض ${filtered.length} قطعة غيار`;
        if (pRes.error) {
          shopGrid.innerHTML = `<div class="card" style="grid-column:1/-1;text-align:center;">
            <p style="margin:0 0 10px;font-weight:800;">المتجر مش قادر يحمّل القطع دلوقتي.</p>
            <p style="margin:0 0 12px;color:#64748b;font-size:13px;">جرّب تحديث الصفحة بعد شوية. لو المشكلة فضلت، كلّمنا من صفحة «اتصل بنا».</p>
            <a class="btn btn-outline btn-sm" href="contact.html">اتصل بنا</a>
          </div>`;
          return;
        }
        shopGrid.innerHTML = filtered.length
          ? filtered.map((p) => renderProductCard(p, locale)).join("")
          : `<div class="card" style="grid-column:1/-1;text-align:center;">
              <p style="margin:0 0 10px;font-weight:800;">مفيش قطع غيار مطابقة للفلتر ده.</p>
              <p style="margin:0 0 12px;color:#64748b;font-size:13px;">جرّب تشيل بعض الفلاتر أو تبعتلنا رقم القطعة وإحنا نجيبهالك.</p>
              <a class="btn btn-outline btn-sm" href="part-search.html">اطلب قطعة بالصورة أو الرقم</a>
            </div>`;
      };

      cbSel?.addEventListener("change", () => {
        const models = (cmRes.data || []).filter((m) => m.car_brand_id === cbSel.value);
        cmSel.innerHTML = `<option value="">كل الموديلات</option>` + models.map((m) => `<option value="${m.id}">${window.escHtml(m.name_ar)}</option>`).join("");
        applyFilters();
      });

      ["f-q", "f-part", "f-category", "f-car-model", "f-year", "f-engine", "f-brand", "f-min-price", "f-max-price", "f-condition", "f-sort", "f-deals", "f-my-car"].forEach((id) => {
        document.getElementById(id)?.addEventListener("input", applyFilters);
        document.getElementById(id)?.addEventListener("change", applyFilters);
      });

      applyFilters();
    }

    // 3. CATEGORIES PAGE
    const catsPageGrid = document.getElementById("all-categories-grid");
    if (catsPageGrid && db) {
      const { data, error } = await db.from("categories").select("*").eq("is_active", true).order("sort_order");
      if (error) {
        catsPageGrid.innerHTML = `<div class="card" style="grid-column:1/-1;text-align:center;">
          <p style="margin:0 0 10px;font-weight:800;">الأقسام مش ظاهرة دلوقتي.</p>
          <a class="btn btn-outline btn-sm" href="contact.html">اتصل بنا</a></div>`;
        return;
      }
      if (!(data || []).length) {
        catsPageGrid.innerHTML = `<div class="card" style="grid-column:1/-1;text-align:center;">
          <p style="margin:0 0 10px;font-weight:800;">مفيش أقسام مضافة لسه.</p>
          <a class="btn btn-outline btn-sm" href="products.html">شوف كل قطع الغيار</a></div>`;
        return;
      }
      catsPageGrid.innerHTML = (data || [])
        .map(
          (c) => `
        <a href="products.html?category=${encodeURIComponent(c.slug)}" class="category-card">
          <div class="category-icon">${c.image_url ? `<img loading="lazy" decoding="async" src="${window.escHtml(c.image_url)}" style="width:100%;height:100%;object-fit:cover;">` : "⚙️"}</div>
          <strong>${window.escHtml(locale === "ar" ? c.name_ar : c.name_en)}</strong>
        </a>`
        )
        .join("");
    }

    // 4. PRODUCT DETAILS PAGE
    const detailWrap = document.getElementById("product-detail-container");
    if (detailWrap && db) {
      const slug = new URLSearchParams(window.location.search).get("slug");
      if (!slug) {
        detailWrap.innerHTML = `<div class="card" style="text-align:center;">
          <p style="margin:0 0 12px;font-weight:800;">لم يتم تحديد المنتج.</p>
          <a class="btn btn-primary btn-sm" href="products.html">تصفح قطع الغيار</a>
        </div>`;
        return;
      }
      const { data: p } = await db
        .from("products")
        .select("*, product_images(*), categories(*), brands(*), provider_profiles(id, user_id, business_name, verification_status, rating_avg, completed_orders_count, cancelled_orders_count), product_compatibility(*, car_brands(*), car_models(*))")
        .eq("slug", slug)
        .maybeSingle();

      if (!p) {
        detailWrap.innerHTML = `<div class="card" style="text-align:center;">
          <p style="margin:0 0 12px;font-weight:800;">المنتج غير موجود أو اتشال من المتجر.</p>
          <a class="btn btn-primary btn-sm" href="products.html">تصفح قطع الغيار</a>
          <a class="btn btn-outline btn-sm" href="part-search.html" style="margin-inline-start:8px">اطلب القطعة</a>
        </div>`;
        return;
      }

      const calcTrust = (pr) => {
        if (!pr) return null;
        let score = pr.verification_status === "approved" ? 40 : 0;
        score += Math.min(35, Math.round((Number(pr.rating_avg || 0) / 5) * 35));
        score += Math.min(25, Number(pr.completed_orders_count || 0) * 2);
        score -= Math.min(25, Number(pr.cancelled_orders_count || 0) * 5);
        return Math.max(0, Math.min(100, score));
      };

      const [{ data: compareList }, { data: similarList }] = await Promise.all([
        db.from("products").select("*, provider_profiles(*), product_images(*)").eq("part_number", p.part_number).eq("is_published", true).neq("id", p.id),
        p.category_id ? db.from("products").select("*, product_images(*), brands(*)").eq("category_id", p.category_id).eq("is_published", true).neq("id", p.id).limit(4) : Promise.resolve({ data: [] }),
      ]);

      const imgs = p.product_images?.length ? p.product_images : [{ url: "https://images.unsplash.com/photo-1486262715619-67b85e0b08d3?auto=format&fit=crop&w=900&q=80" }];
      const out = Number(p.stock_qty) <= 0;
      const trust = calcTrust(p.provider_profiles);

      const compatHtml = (p.product_compatibility || []).length
        ? p.product_compatibility.map((c) => `<span class="status-pill" style="background:#eff6ff;color:#1d4ed8;border:1px solid #bfdbfe;">${window.escHtml(c.car_brands?.name_ar || "")} ${window.escHtml(c.car_models?.name_ar || "")} ${c.year_from ? `(${c.year_from}-${c.year_to || "..."})` : ""} ${window.escHtml(c.engine_type || "")}</span>`).join(" ")
        : `<span style="font-size:12px;color:#64748b;">لم تُحدد بيانات توافق سيارات لهذه القطعة بعد.</span>`;

      const compareHtml = (compareList || []).length
        ? `<div class="card" style="margin-top:20px;">
            <h2 style="margin-top:0;font-size:18px;">⚖️ CARAK Price Compare – قارن أسعار التجار لنفس القطعة (#${window.escHtml(p.part_number)})</h2>
            <div class="table-wrap">
              <table>
                <thead><tr><th>التاجر / المتجر</th><th>CARAK Trust Score</th><th>الحالة</th><th>السعر</th><th>التوفر</th><th>شراء</th></tr></thead>
                <tbody>
                  ${compareList.map((cp) => {
                    const ts = calcTrust(cp.provider_profiles);
                    return `<tr>
                      <td><strong>${window.escHtml(cp.provider_profiles?.business_name || "CARAK Direct")}</strong></td>
                      <td>${ts !== null ? `<span class="status-pill" style="background:#0ea5e9;">${ts}%</span>` : "—"}</td>
                      <td>${cp.condition === "new" ? tr.newCond : tr.usedCond}</td>
                      <td style="font-weight:900;color:#dc2626;">${Number(cp.price_egp).toLocaleString()} ${tr.currency}</td>
                      <td>${cp.stock_qty > 0 ? `${tr.inStock} (${cp.stock_qty})` : tr.outOfStock}</td>
                      <td><button class="btn btn-sm btn-navy" ${cp.stock_qty <= 0 ? "disabled" : ""} onclick='window.addProductToCart(${JSON.stringify({ id: cp.id, name_ar: cp.name_ar, name_en: cp.name_en, part_number: cp.part_number, price_egp: cp.price_egp, slug: cp.slug, img: cp.product_images?.[0]?.url || imgs[0].url })})'>${tr.addToCart}</button></td>
                    </tr>`;
                  }).join("")}
                </tbody>
              </table>
            </div>
          </div>`
        : "";

      const similarHtml = (similarList || []).length
        ? `<div style="margin-top:28px;">
            <h2 class="section-title" style="margin-bottom:16px;">منتجات مشابهة</h2>
            <div class="products-grid">${similarList.map((sp) => renderProductCard(sp, locale)).join("")}</div>
          </div>`
        : "";

      detailWrap.innerHTML = `
        <div class="card product-detail-grid">
          <div>
            <img id="pd-main-img" src="${window.escHtml(imgs[0].url)}" style="width:100%;aspect-ratio:4/3;object-fit:cover;border-radius:14px;">
            <div class="gallery-thumbs">
              ${imgs.map((im, i) => `<img src="${window.escHtml(im.url)}" class="${i === 0 ? "active" : ""}" onclick="document.getElementById('pd-main-img').src=this.src">`).join("")}
            </div>
          </div>
          <div style="display:flex;flex-direction:column;gap:14px;">
            <div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center;">
              ${p.is_demo ? `<span class="status-pill" style="background:#f59e0b;color:#0b172a;">⚠️ منتج تجريبي – ليس مخزوناً مؤكداً</span>` : ""}
              <span class="status-pill">${p.condition === "new" ? tr.newCond : tr.usedCond}</span>
              <span class="product-part">#${window.escHtml(p.part_number)}</span>
              ${p.provider_profiles ? `<span class="status-pill" style="background:#0284c7;">🏪 ${window.escHtml(p.provider_profiles.business_name)} ${trust !== null ? `• Trust ${trust}%` : ""}</span>` : ""}
            </div>
            <h1 style="margin:0;font-size:26px;font-weight:900;">${window.escHtml(locale === "ar" ? p.name_ar : p.name_en)}</h1>
            <div style="display:flex;align-items:baseline;gap:12px;">
              <div style="font-size:28px;font-weight:900;color:#dc2626;">${Number(p.price_egp).toLocaleString()} ${tr.currency}</div>
              ${p.compare_at_price_egp > p.price_egp ? `<div style="font-size:16px;color:#64748b;text-decoration:line-through;">${Number(p.compare_at_price_egp).toLocaleString()} ${tr.currency}</div>` : ""}
            </div>
            <p style="font-size:14px;color:#475569;margin:0;">${window.escHtml(locale === "ar" ? p.description_ar : p.description_en)}</p>
            <div style="display:grid;grid-template-columns:1fr 1fr;gap:10px;font-size:13px;">
              <div class="card" style="padding:10px;"><strong>الشركة المصنعة:</strong> ${window.escHtml(p.brands?.name || "OEM")}</div>
              <div class="card" style="padding:10px;"><strong>بلد المنشأ:</strong> ${window.escHtml(p.origin_country || "—")}</div>
              <div class="card" style="padding:10px;"><strong>الضمان:</strong> ${window.escHtml(p.warranty_ar || "6 أشهر")}</div>
              <div class="card" style="padding:10px;"><strong>التوفر:</strong> ${out ? tr.outOfStock : `${tr.inStock} (${p.stock_qty})`}</div>
            </div>
            <div>
              <strong style="font-size:13px;display:block;margin-bottom:6px;">🚗 السيارات المتوافقة (Smart Part Matching):</strong>
              <div style="display:flex;gap:6px;flex-wrap:wrap;">${compatHtml}</div>
            </div>
            <div style="display:flex;gap:10px;flex-wrap:wrap;">
              <button type="button" class="btn btn-primary" ${out ? "disabled" : ""} onclick='window.addProductToCart(${JSON.stringify({
                id: p.id,
                name_ar: p.name_ar,
                name_en: p.name_en,
                part_number: p.part_number,
                price_egp: p.price_egp,
                slug: p.slug,
                img: imgs[0].url,
              })})'>🛒 ${tr.addToCart}</button>
              ${p.provider_profiles?.user_id ? `<button type="button" class="btn btn-outline" onclick="window.contactMerchant('${p.provider_profiles.user_id}', '${p.id}')">💬 تواصل مع التاجر</button>` : ""}
            </div>
          </div>
        </div>
        ${compareHtml}
        ${similarHtml}
      `;

      window.contactMerchant = async (receiverUserId, productId) => {
        const user = await window.getCurrentUser();
        if (!user) { window.location.href = `login.html?redirect=${encodeURIComponent(window.location.pathname + window.location.search)}`; return; }
        const msg = prompt(locale === "ar" ? "اكتب رسالتك للتاجر:" : "Message to seller:");
        if (!msg || !msg.trim()) return;
        const { error } = await db.from("provider_messages").insert({
          sender_id: user.id,
          receiver_id: receiverUserId,
          context_type: "general",
          context_id: productId,
          message: msg.trim(),
        });
        if (error) alert(error.message);
        else alert(locale === "ar" ? "تم إرسال رسالتك للتاجر ✓" : "Message sent ✓");
      };

      // Load product reviews
      if (window.loadProductReviews) {
        window.loadProductReviews(p.id);
      }
    }
  });
})();
