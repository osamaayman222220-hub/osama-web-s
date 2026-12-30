// ============================================================================
// CARAK – كارك | Favorites / Wishlist Page
// ============================================================================

(function () {
  document.addEventListener("DOMContentLoaded", async () => {
    const favGrid = document.getElementById("favorites-grid");
    const favEmpty = document.getElementById("fav-empty");
    const favCount = document.getElementById("fav-count");
    if (!favGrid) return;

    const db = window.carakDb;
    const locale = window.carakLayout.getLocale();
    const tr = window.CARAK_I18N[locale];
    const user = await window.getCurrentUser();

    if (!user) {
      window.location.href = "login.html?redirect=favorites.html";
      return;
    }

    if (!db) {
      favGrid.innerHTML = '<div class="card">يرجى ضبط Supabase في js/config.js</div>';
      return;
    }

    const loadFavorites = async () => {
      const { data: favs } = await db
        .from("favorites")
        .select("*, products(*, product_images(*), brands(*), categories(*))")
        .eq("user_id", user.id)
        .order("created_at", { ascending: false });

      if (!favs || favs.length === 0) {
        favGrid.style.display = "none";
        favEmpty.style.display = "block";
        favCount.textContent = "";
        return;
      }

      favGrid.style.display = "";
      favEmpty.style.display = "none";
      favCount.textContent = `${favs.length} ${locale === "ar" ? "منتج في المفضلة" : "items"}`;

      favGrid.innerHTML = favs
        .map((f) => {
          const p = f.products;
          if (!p) return "";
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
                  ${p.discount_percent > 0 ? `<span class="badge-discount">-${p.discount_percent}%</span>` : ""}
                  <span class="badge-cond">${p.condition === "new" ? tr.newCond : tr.usedCond}</span>
                </div>
                <button type="button" class="fav-btn active" onclick="window.removeFavorite('${p.id}', this)" aria-label="Remove from Favorites" title="إزالة من المفضلة">♥</button>
              </div>
              <div class="product-body">
                <div>
                  <div class="product-meta">
                    <span>${window.escHtml(p.brands?.name || "OEM")}</span>
                    <span class="product-part">#${window.escHtml(p.part_number)}</span>
                  </div>
                  <a href="product-details.html?slug=${encodeURIComponent(p.slug)}" class="product-title">${window.escHtml(name)}</a>
                  <div style="font-size:12px;color:#f59e0b;">★ ${Number(p.rating_avg || 0).toFixed(1)} <span style="color:#94a3b8;">(${p.rating_count || 0})</span></div>
                </div>
                <div>
                  <div style="font-size:12px;font-weight:700;color:${outOfStock ? "#dc2626" : "#059669"};margin-bottom:6px;">
                    ${outOfStock ? tr.outOfStock : `${tr.inStock} (${p.stock_qty})`}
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
        })
        .join("");
    };

    window.removeFavorite = async (productId, btn) => {
      if (!confirm(locale === "ar" ? "إزالة المنتج من المفضلة؟" : "Remove from favorites?")) return;
      await db.from("favorites").delete().eq("user_id", user.id).eq("product_id", productId);
      loadFavorites();
    };

    loadFavorites();
  });
})();
