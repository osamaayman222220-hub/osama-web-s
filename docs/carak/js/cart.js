// ============================================================================
// CARAK – كارك | Shopping Cart Page Logic
// ============================================================================

(function () {
  function renderCart() {
    const wrap = document.getElementById("cart-items-list");
    const summaryEl = document.getElementById("cart-summary");
    if (!wrap) return;

    const locale = window.carakLayout.getLocale();
    const tr = window.CARAK_I18N[locale];
    const cart = window.carakLayout.getLocalCart();

    if (cart.length === 0) {
      wrap.innerHTML = `<div class="card" style="text-align:center;"><p>سلة المشتريات فارغة حالياً.</p><a href="products.html" class="btn btn-primary">تصفح قطع الغيار</a></div>`;
      if (summaryEl) summaryEl.style.display = "none";
      return;
    }

    let subtotal = 0;
    wrap.innerHTML = cart
      .map((item) => {
        const p = item.product || {};
        const lineTotal = Number(p.price_egp || 0) * Number(item.quantity || 1);
        subtotal += lineTotal;
        return `
        <div class="card" style="display:flex;justify-content:space-between;align-items:center;gap:16px;margin-bottom:12px;flex-wrap:wrap;">
          <div style="display:flex;align-items:center;gap:14px;">
            <img src="${window.escHtml(p.img || "")}" style="width:72px;height:72px;object-fit:cover;border-radius:10px;">
            <div>
              <a href="product-details.html?slug=${encodeURIComponent(p.slug || "")}" style="font-weight:800;">${window.escHtml(locale === "ar" ? p.name_ar : p.name_en)}</a>
              <div style="font-size:12px;color:#64748b;font-family:monospace;">#${window.escHtml(p.part_number)}</div>
              <strong style="color:#dc2626;">${Number(p.price_egp || 0).toLocaleString()} ${tr.currency}</strong>
            </div>
          </div>
          <div style="display:flex;align-items:center;gap:10px;">
            <button class="btn btn-outline btn-sm" onclick="window.updateCartItem('${item.product_id}', ${item.quantity - 1})">-</button>
            <strong>${item.quantity}</strong>
            <button class="btn btn-outline btn-sm" onclick="window.updateCartItem('${item.product_id}', ${item.quantity + 1})">+</button>
            <button class="btn btn-sm" style="background:#fef2f2;color:#dc2626;" onclick="window.updateCartItem('${item.product_id}', 0)">🗑</button>
          </div>
        </div>`;
      })
      .join("");

    if (summaryEl) {
      summaryEl.style.display = "block";
      document.getElementById("cart-subtotal").textContent = `${subtotal.toLocaleString()} ${tr.currency}`;
    }
  }

  window.updateCartItem = async (productId, qty) => {
    let cart = window.carakLayout.getLocalCart();
    if (qty <= 0) cart = cart.filter((c) => c.product_id !== productId);
    else cart = cart.map((c) => (c.product_id === productId ? { ...c, quantity: qty } : c));
    window.carakLayout.setLocalCart(cart);

    const db = window.carakDb;
    const user = await window.getCurrentUser();
    if (db && user) {
      if (qty <= 0) await db.from("cart_items").delete().eq("user_id", user.id).eq("product_id", productId);
      else await db.from("cart_items").update({ quantity: qty }).eq("user_id", user.id).eq("product_id", productId);
    }
    renderCart();
  };

  document.addEventListener("DOMContentLoaded", renderCart);
})();
