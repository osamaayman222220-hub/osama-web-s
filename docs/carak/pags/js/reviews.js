// ============================================================================
// CARAK – كارك | Verified Buyer Reviews & Moderation
// ============================================================================

(function () {
  window.loadProductReviews = async (productId) => {
    const db = window.carakDb;
    const listEl = document.getElementById("product-reviews-list");
    const formWrap = document.getElementById("verified-review-form-wrap");
    if (!db || !listEl) return;

    const { data: reviews } = await db
      .from("reviews")
      .select("*, profiles(full_name)")
      .eq("product_id", productId)
      .eq("is_approved", true)
      .order("created_at", { ascending: false });

    listEl.innerHTML =
      (reviews || []).length === 0
        ? `<p style="color:#64748b;font-size:14px;">لا توجد تقييمات لهذا المنتج بعد.</p>`
        : reviews
            .map(
              (r) => `
          <div style="border-bottom:1px solid #e2e8f0;padding:12px 0;">
            <div style="display:flex;justify-content:space-between;">
              <strong>${window.escHtml(r.profiles?.full_name || "عميل موثق")}</strong>
              <button type="button" class="btn btn-outline btn-sm" onclick="window.reportReview('${r.id}')">إبلاغ</button>
            </div>
            <div style="color:#f59e0b;margin:4px 0;">${"★".repeat(r.rating)}${"☆".repeat(5 - r.rating)}</div>
            <p style="margin:4px 0;font-size:14px;">${window.escHtml(r.comment)}</p>
            ${r.admin_reply ? `<div class="alert alert-warn" style="margin-top:8px;padding:8px 12px;font-size:12px;"><strong>رد إدارة CARAK:</strong> ${window.escHtml(r.admin_reply)}</div>` : ""}
          </div>`
            )
            .join("");

    // Check if user is a verified delivered buyer & hasn't reviewed yet
    const user = await window.getCurrentUser();
    if (user && formWrap) {
      const { data: existing } = await db.from("reviews").select("id").eq("product_id", productId).eq("user_id", user.id).maybeSingle();
      if (!existing) {
        const { data: delivered } = await db
          .from("orders")
          .select("id, order_items!inner(product_id)")
          .eq("user_id", user.id)
          .eq("status", "delivered")
          .eq("order_items.product_id", productId)
          .limit(1)
          .maybeSingle();

        if (delivered) {
          formWrap.innerHTML = `
            <form id="submit-review-form" class="card" style="background:#f8fafc;margin-bottom:16px;display:flex;flex-direction:column;gap:10px;">
              <strong>أضف تقييمك (مشتري موثق)</strong>
              <select id="rev-rating" class="form-control" style="max-width:180px;">
                <option value="5">★★★★★ (5)</option>
                <option value="4">★★★★☆ (4)</option>
                <option value="3">★★★☆☆ (3)</option>
                <option value="2">★★☆☆☆ (2)</option>
                <option value="1">★☆☆☆☆ (1)</option>
              </select>
              <textarea id="rev-comment" required class="form-control" rows="3" placeholder="اكتب رأيك في قطعة الغيار..."></textarea>
              <button type="submit" class="btn btn-navy btn-sm" style="width:fit-content;">نشر التقييم</button>
            </form>
          `;
          document.getElementById("submit-review-form").addEventListener("submit", async (e) => {
            e.preventDefault();
            const { error } = await db.from("reviews").insert({
              product_id: productId,
              user_id: user.id,
              order_id: delivered.id,
              rating: Number(document.getElementById("rev-rating").value),
              comment: document.getElementById("rev-comment").value.trim(),
            });
            if (error) alert(error.message);
            else window.loadProductReviews(productId);
          });
        }
      }
    }
  };

  window.reportReview = async (id) => {
    const db = window.carakDb;
    if (!db) return;
    await db.from("reviews").update({ is_reported: true, report_reason: "User reported" }).eq("id", id);
    alert("تم الإبلاغ عن التقييم للمراجعة.");
  };

  document.addEventListener("DOMContentLoaded", async () => {
    const allRevEl = document.getElementById("all-reviews-list");
    if (!allRevEl || !window.carakDb) return;
    const { data } = await window.carakDb
      .from("reviews")
      .select("*, products(name_ar, slug), profiles(full_name)")
      .eq("is_approved", true)
      .order("created_at", { ascending: false });

    allRevEl.innerHTML =
      (data || [])
        .map(
          (r) => `
        <div class="card">
          <div style="color:#f59e0b;">${"★".repeat(r.rating)}</div>
          <a href="product-details.html?slug=${encodeURIComponent(r.products?.slug || "")}" style="font-weight:800;display:block;margin:4px 0;">${window.escHtml(r.products?.name_ar)}</a>
          <p style="font-size:14px;">${window.escHtml(r.comment)}</p>
          <small style="color:#64748b;">${window.escHtml(r.profiles?.full_name || "عميل موثق")}</small>
        </div>`
        )
        .join("") || `<p>لا توجد تقييمات بعد.</p>`;
  });
})();
