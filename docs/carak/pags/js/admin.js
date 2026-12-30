// ============================================================================
// CARAK – كارك | Complete RTL Admin Dashboard & RBAC Controller
// ============================================================================

(function () {
  const ADMIN_LINKS = [
    { mod: "dashboard", href: "dashboard.html", label: "📊 لوحة الإحصائيات" },
    { mod: "products", href: "products.html", label: "📦 إدارة المنتجات" },
    { mod: "categories", href: "categories.html", label: "🗂️ إدارة الأقسام" },
    { mod: "orders", href: "orders.html", label: "🛍️ إدارة الطلبات" },
    { mod: "payments", href: "payments.html", label: "💳 المدفوعات والمرتجعات" },
    { mod: "merchants", href: "merchants.html", label: "🏪 التجار والموردين" },
    { mod: "workshops", href: "workshops.html", label: "🏭 الورش والمراكز" },
    { mod: "roadside", href: "roadside.html", label: "🚨 الإنقاذ على الطريق" },
    { mod: "services", href: "services.html", label: "🔧 الخدمات والحجوزات" },
    { mod: "inventory", href: "inventory.html", label: "📉 إدارة المخزون" },
    { mod: "customers", href: "customers.html", label: "👥 إدارة العملاء" },
    { mod: "reviews", href: "reviews.html", label: "💬 إدارة التقييمات" },
    { mod: "coupons", href: "coupons.html", label: "🎟️ الكوبونات والعروض" },
    { mod: "banners", href: "banners.html", label: "🖼️ البانرات والفيديو" },
    { mod: "ads", href: "ads.html", label: "📢 إدارة الإعلانات" },
    { mod: "subscriptions", href: "subscriptions.html", label: "💎 الباقات والاشتراكات" },
    { mod: "content", href: "content.html", label: "📝 المحتوى والأسئلة" },
    { mod: "support", href: "support.html", label: "🎧 الشكاوى والدعم" },
    { mod: "reports", href: "reports.html", label: "📈 التقارير والتصدير" },
    { mod: "audit", href: "audit.html", label: "🛡️ سجل الإدارة" },
    { mod: "database", href: "database.html", label: "🗄️ Database Explorer" },
    { mod: "settings", href: "settings.html", label: "⚙️ إعدادات الموقع" },
    { mod: "employees", href: "employees.html", label: "🔐 الموظفون والصلاحيات" },
  ];

  async function initAdminShell() {
    const db = window.carakDb;
    const sidebar = document.getElementById("admin-sidebar");
    if (!db) {
      if (sidebar) sidebar.innerHTML = `<div class="admin-brand"><h2>CARAK <span>Admin</span></h2></div><p style="font-size:12px;">يرجى ضبط Supabase في js/config.js</p>`;
      return null;
    }

    const user = await window.getCurrentUser();
    if (!user) {
      window.location.href = "../login.html?redirect=admin/dashboard.html";
      return null;
    }

    const { data: roleRow } = await db
      .from("admin_roles")
      .select("role, is_active")
      .eq("user_id", user.id)
      .eq("is_active", true)
      .maybeSingle();

    if (!roleRow) {
      window.location.href = "../index.html";
      return null;
    }

    const allowed = window.CARAK_RBAC[roleRow.role] || [];
    const currentFile = window.location.pathname.split("/").pop() || "dashboard.html";
    const currentItem = ADMIN_LINKS.find((l) => l.href === currentFile);
    if (currentItem && !allowed.includes(currentItem.mod)) {
      window.location.href = "dashboard.html";
      return null;
    }

    if (sidebar) {
      sidebar.innerHTML = `
        <div class="admin-brand">
          <h2>CARAK <span>Admin</span></h2>
          <div class="admin-role-badge">${window.CARAK_ROLE_LABELS[roleRow.role] || roleRow.role}</div>
        </div>
        <nav class="admin-nav">
          ${ADMIN_LINKS.filter((l) => allowed.includes(l.mod))
            .map((l) => `<a href="${l.href}" class="${l.href === currentFile ? "active" : ""}">${l.label}</a>`)
            .join("")}
        </nav>
        <div style="margin-top:16px;padding-top:12px;border-top:1px solid #1b3158;">
          <a href="../index.html" style="font-size:12px;color:#cbd5e1;">→ العودة للمتجر</a>
        </div>
      `;
    }

    return { db, user, role: roleRow.role };
  }

  document.addEventListener("DOMContentLoaded", async () => {
    const ctx = await initAdminShell();
    if (!ctx) return;
    const { db } = ctx;
    const tr = window.CARAK_I18N.ar;

    // 1. DASHBOARD
    if (document.getElementById("admin-dashboard-page")) {
      const [oRes, pRes, cRes] = await Promise.all([
        db.from("orders").select("*, order_items(quantity, line_total_egp, unit_cost_egp)").order("created_at", { ascending: false }),
        db.from("products").select("id, name_ar, stock_qty, is_best_seller"),
        db.from("profiles").select("id", { count: "exact", head: true }),
      ]);
      const orders = oRes.data || [];
      const products = pRes.data || [];

      const renderStats = (period) => {
        const now = new Date();
        const filtered = orders.filter((o) => {
          const d = new Date(o.created_at);
          if (period === "today") return d.toDateString() === now.toDateString();
          if (period === "week") return now - d <= 7 * 86400000;
          if (period === "month") return d.getMonth() === now.getMonth() && d.getFullYear() === now.getFullYear();
          return d.getFullYear() === now.getFullYear();
        });
        const valid = filtered.filter((o) => o.status !== "cancelled" && o.status !== "returned" && o.status !== "refunded");
        const sales = valid.reduce((s, o) => s + Number(o.total_egp || 0), 0);

        // Calculate REAL profit from order_items unit_cost_egp (NEVER fake 25% estimate)
        let hasCostData = false;
        let realProfit = 0;
        valid.forEach((o) => {
          (o.order_items || []).forEach((it) => {
            if (it.unit_cost_egp !== null && it.unit_cost_egp !== undefined) {
              hasCostData = true;
              realProfit += Number(it.line_total_egp || 0) - Number(it.unit_cost_egp) * Number(it.quantity || 1);
            }
          });
        });

        document.getElementById("kpi-sales").textContent = `${sales.toLocaleString()} ج.م`;
        document.getElementById("kpi-profit").textContent = hasCostData ? `${Math.round(realProfit).toLocaleString()} ج.م` : "غير محسوب";
        document.getElementById("kpi-orders").textContent = String(filtered.length);
        document.getElementById("kpi-new-orders").textContent = String(filtered.filter((o) => o.status === "new" || o.status === "pending").length);
        document.getElementById("kpi-products").textContent = String(products.length);
        document.getElementById("kpi-out").textContent = String(products.filter((p) => p.stock_qty <= 0).length);
        document.getElementById("kpi-customers").textContent = String(cRes.count || 0);
        document.getElementById("kpi-avg").textContent = `${valid.length ? Math.round(sales / valid.length).toLocaleString() : 0} ج.م`;

        document.getElementById("latest-orders-body").innerHTML = filtered
          .slice(0, 8)
          .map(
            (o) => `<tr><td><strong>${window.escHtml(o.order_number)}</strong></td><td>${window.escHtml(o.shipping_address?.full_name || "—")}</td><td style="color:#dc2626;font-weight:700;">${Number(o.total_egp).toLocaleString()} ج.م</td><td><span class="status-pill">${tr.orderStatuses[o.status] || o.status}</span></td></tr>`
          )
          .join("");
      };

      document.getElementById("period-filter")?.addEventListener("change", (e) => renderStats(e.target.value));
      renderStats("month");
    }

    // 2. ADMIN PRODUCTS
    if (document.getElementById("admin-products-page")) {
      const loadProducts = async () => {
        const [{ data: prods }, { data: cats }, { data: brands }] = await Promise.all([
          db.from("products").select("*, categories(name_ar)").order("created_at", { ascending: false }),
          db.from("categories").select("*").order("sort_order"),
          db.from("brands").select("*").order("name"),
        ]);
        document.getElementById("ap-cat").innerHTML = `<option value="">اختر القسم</option>` + (cats || []).map((c) => `<option value="${c.id}">${window.escHtml(c.name_ar)}</option>`).join("");
        document.getElementById("ap-brand").innerHTML = `<option value="">الشركة المصنعة</option>` + (brands || []).map((b) => `<option value="${b.id}">${window.escHtml(b.name)}</option>`).join("");

        document.getElementById("admin-products-body").innerHTML = (prods || [])
          .map(
            (p) => `<tr>
              <td>
                <strong>${window.escHtml(p.name_ar)}</strong>
                <div style="font-size:11px;color:#94a3b8;">${window.escHtml(p.name_en || "")}</div>
              </td>
              <td style="font-family:monospace;font-size:12px;">${window.escHtml(p.part_number)}</td>
              <td>${Number(p.price_egp).toLocaleString()} ج.م</td>
              <td style="font-weight:700;color:${p.stock_qty <= 0 ? '#dc2626' : '#059669'};">${p.stock_qty}</td>
              <td>${window.escHtml(p.categories?.name_ar || "—")}</td>
              <td>
                <button class="btn btn-sm btn-outline" onclick="window.toggleProdPub('${p.id}', ${p.is_published})">${p.is_published ? "منشور" : "مخفي"}</button>
              </td>
              <td style="display:flex;gap:6px;flex-wrap:wrap;">
                <button class="btn btn-sm btn-navy" onclick="window.openEditProd('${p.id}')">تعديل</button>
                <button class="btn btn-sm" style="background:#fef2f2;color:#dc2626;" onclick="window.delProd('${p.id}')">حذف</button>
              </td>
            </tr>`
          )
          .join("");
      };

      window.toggleProdPub = async (id, cur) => {
        await db.from("products").update({ is_published: !cur }).eq("id", id);
        loadProducts();
      };
      window.delProd = async (id) => {
        if (!confirm("حذف المنتج نهائياً؟")) return;
        await db.from("products").delete().eq("id", id);
        loadProducts();
      };

      // Open Edit Modal
      window.openEditProd = async (id) => {
        const { data: p } = await db
          .from("products")
          .select("*, product_images(*)")
          .eq("id", id)
          .maybeSingle();
        if (!p) return;

        const { data: cats } = await db.from("categories").select("*").order("sort_order");
        const { data: brands } = await db.from("brands").select("*").order("name");

        // Build modal HTML
        let modal = document.getElementById("edit-prod-modal");
        if (!modal) {
          modal = document.createElement("div");
          modal.id = "edit-prod-modal";
          modal.style.cssText = "position:fixed;inset:0;z-index:9999;background:rgba(0,0,0,0.6);display:flex;align-items:center;justify-content:center;padding:16px;";
          document.body.appendChild(modal);
        }

        modal.innerHTML = `
          <div style="background:#fff;border-radius:16px;padding:28px;width:100%;max-width:700px;max-height:90vh;overflow-y:auto;direction:rtl;">
            <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:20px;">
              <h2 style="margin:0;font-size:18px;">✏️ تعديل المنتج</h2>
              <button onclick="document.getElementById('edit-prod-modal').remove()" style="background:none;border:none;font-size:24px;cursor:pointer;color:#64748b;">×</button>
            </div>
            <form id="edit-prod-form" style="display:grid;grid-template-columns:1fr 1fr;gap:14px;">
              <div>
                <label style="font-size:12px;font-weight:600;color:#64748b;">اسم المنتج (عربي)</label>
                <input type="text" id="ep-name-ar" required class="form-control" value="${window.escHtml(p.name_ar)}">
              </div>
              <div>
                <label style="font-size:12px;font-weight:600;color:#64748b;">اسم المنتج (إنجليزي)</label>
                <input type="text" id="ep-name-en" required class="form-control" value="${window.escHtml(p.name_en)}">
              </div>
              <div>
                <label style="font-size:12px;font-weight:600;color:#64748b;">رقم القطعة</label>
                <input type="text" id="ep-part" required class="form-control" value="${window.escHtml(p.part_number)}">
              </div>
              <div>
                <label style="font-size:12px;font-weight:600;color:#64748b;">السعر (ج.م)</label>
                <input type="number" id="ep-price" required class="form-control" min="0" value="${p.price_egp}">
              </div>
              <div>
                <label style="font-size:12px;font-weight:600;color:#64748b;">السعر قبل الخصم (ج.م)</label>
                <input type="number" id="ep-compare" class="form-control" min="0" value="${p.compare_at_price_egp || ""}">
              </div>
              <div>
                <label style="font-size:12px;font-weight:600;color:#64748b;">نسبة الخصم %</label>
                <input type="number" id="ep-discount" class="form-control" min="0" max="100" value="${p.discount_percent || 0}">
              </div>
              <div>
                <label style="font-size:12px;font-weight:600;color:#64748b;">الكمية المتاحة</label>
                <input type="number" id="ep-stock" class="form-control" min="0" value="${p.stock_qty}">
              </div>
              <div>
                <label style="font-size:12px;font-weight:600;color:#64748b;">القسم</label>
                <select id="ep-cat" class="form-control">
                  <option value="">بدون قسم</option>
                  ${(cats || []).map(c => `<option value="${c.id}" ${p.category_id === c.id ? "selected" : ""}>${window.escHtml(c.name_ar)}</option>`).join("")}
                </select>
              </div>
              <div>
                <label style="font-size:12px;font-weight:600;color:#64748b;">الشركة المصنعة</label>
                <select id="ep-brand" class="form-control">
                  <option value="">بدون شركة</option>
                  ${(brands || []).map(b => `<option value="${b.id}" ${p.brand_id === b.id ? "selected" : ""}>${window.escHtml(b.name)}</option>`).join("")}
                </select>
              </div>
              <div>
                <label style="font-size:12px;font-weight:600;color:#64748b;">الحالة</label>
                <select id="ep-cond" class="form-control">
                  <option value="new" ${p.condition === "new" ? "selected" : ""}>جديد</option>
                  <option value="used" ${p.condition === "used" ? "selected" : ""}>مستعمل</option>
                </select>
              </div>
              <div>
                <label style="font-size:12px;font-weight:600;color:#64748b;">بلد المنشأ</label>
                <input type="text" id="ep-origin" class="form-control" value="${window.escHtml(p.origin_country || "")}">
              </div>
              <div>
                <label style="font-size:12px;font-weight:600;color:#64748b;">الضمان</label>
                <input type="text" id="ep-warranty" class="form-control" value="${window.escHtml(p.warranty_ar || "")}">
              </div>
              <div style="grid-column:1/-1;">
                <label style="font-size:12px;font-weight:600;color:#64748b;">الوصف (عربي)</label>
                <textarea id="ep-desc-ar" class="form-control" rows="3">${window.escHtml(p.description_ar || "")}</textarea>
              </div>
              <div style="grid-column:1/-1;">
                <label style="font-size:12px;font-weight:600;color:#64748b;">الوصف (إنجليزي)</label>
                <textarea id="ep-desc-en" class="form-control" rows="2">${window.escHtml(p.description_en || "")}</textarea>
              </div>
              <div style="grid-column:1/-1;">
                <label style="font-size:12px;font-weight:600;color:#64748b;">إضافة صور جديدة</label>
                <input type="file" id="ep-images" multiple accept="image/*" class="form-control">
              </div>
              <div style="grid-column:1/-1;display:flex;gap:8px;flex-wrap:wrap;">
                ${(p.product_images || []).map(img => `
                  <div style="position:relative;width:80px;height:80px;">
                    <img src="${window.escHtml(img.url)}" style="width:80px;height:80px;object-fit:cover;border-radius:8px;border:2px solid ${img.is_primary ? "#dc2626" : "#e2e8f0"};">
                    <button type="button" onclick="window.deleteProductImage('${img.id}', '${p.id}')" style="position:absolute;top:-6px;left:-6px;width:20px;height:20px;background:#dc2626;color:#fff;border:none;border-radius:50%;cursor:pointer;font-size:12px;line-height:20px;padding:0;">×</button>
                  </div>`).join("")}
              </div>
              <div style="grid-column:1/-1;display:flex;gap:10px;justify-content:flex-end;">
                <button type="button" onclick="document.getElementById('edit-prod-modal').remove()" class="btn btn-outline">إلغاء</button>
                <button type="submit" class="btn btn-primary">💾 حفظ التعديلات</button>
              </div>
            </form>
          </div>`;

        modal.style.display = "flex";

        window.deleteProductImage = async (imgId, prodId) => {
          if (!confirm("حذف الصورة؟")) return;
          await db.from("product_images").delete().eq("id", imgId);
          window.openEditProd(prodId);
        };

        document.getElementById("edit-prod-form").addEventListener("submit", async (ev) => {
          ev.preventDefault();
          const updates = {
            name_ar:              document.getElementById("ep-name-ar").value.trim(),
            name_en:              document.getElementById("ep-name-en").value.trim(),
            part_number:          document.getElementById("ep-part").value.trim(),
            price_egp:            Number(document.getElementById("ep-price").value),
            compare_at_price_egp: Number(document.getElementById("ep-compare").value || 0) || null,
            discount_percent:     Number(document.getElementById("ep-discount").value || 0),
            stock_qty:            Number(document.getElementById("ep-stock").value || 0),
            category_id:          document.getElementById("ep-cat").value || null,
            brand_id:             document.getElementById("ep-brand").value || null,
            condition:            document.getElementById("ep-cond").value,
            origin_country:       document.getElementById("ep-origin").value.trim(),
            warranty_ar:          document.getElementById("ep-warranty").value.trim(),
            description_ar:       document.getElementById("ep-desc-ar").value.trim(),
            description_en:       document.getElementById("ep-desc-en").value.trim(),
          };
          const { error } = await db.from("products").update(updates).eq("id", p.id);
          if (error) { alert(error.message); return; }

          // Upload new images
          const files = document.getElementById("ep-images").files;
          const existingCount = (p.product_images || []).length;
          for (let i = 0; i < files.length; i++) {
            const path = `${p.id}/${Date.now()}-${files[i].name}`;
            const { error: upErr } = await db.storage.from("product-images").upload(path, files[i]);
            if (!upErr) {
              const url = db.storage.from("product-images").getPublicUrl(path).data.publicUrl;
              await db.from("product_images").insert({ product_id: p.id, url, is_primary: existingCount === 0 && i === 0, sort_order: existingCount + i });
            }
          }

          document.getElementById("edit-prod-modal").remove();
          loadProducts();
          alert("تم حفظ التعديلات بنجاح ✓");
        });
      };

      document.getElementById("add-product-form")?.addEventListener("submit", async (e) => {
        e.preventDefault();
        const nameEn = document.getElementById("ap-name-en").value.trim();
        const slug = `${nameEn.toLowerCase().replace(/[^a-z0-9]+/g, "-")}-${Date.now().toString(36)}`;
        const { data: prod, error } = await db
          .from("products")
          .insert({
            name_ar:              document.getElementById("ap-name-ar").value.trim(),
            name_en:              nameEn,
            slug,
            part_number:          document.getElementById("ap-part").value.trim(),
            price_egp:            Number(document.getElementById("ap-price").value),
            compare_at_price_egp: Number(document.getElementById("ap-compare")?.value || 0) || null,
            discount_percent:     Number(document.getElementById("ap-discount").value || 0),
            stock_qty:            Number(document.getElementById("ap-stock").value || 0),
            category_id:          document.getElementById("ap-cat").value || null,
            brand_id:             document.getElementById("ap-brand").value || null,
            condition:            document.getElementById("ap-cond").value,
            description_ar:       document.getElementById("ap-desc").value.trim(),
            description_en:       document.getElementById("ap-desc-en")?.value.trim() || "",
            origin_country:       document.getElementById("ap-origin")?.value.trim() || "",
            warranty_ar:          document.getElementById("ap-warranty")?.value.trim() || "6 أشهر",
            is_featured:          document.getElementById("ap-featured")?.checked || false,
            is_best_seller:       document.getElementById("ap-bestseller")?.checked || false,
            is_published:         true,
          })
          .select()
          .single();

        if (error) {
          alert(error.message);
          return;
        }

        const files = document.getElementById("ap-images").files;
        for (let i = 0; i < files.length; i++) {
          const path = `${prod.id}/${Date.now()}-${files[i].name}`;
          const { error: upErr } = await db.storage.from("product-images").upload(path, files[i]);
          if (!upErr) {
            const url = db.storage.from("product-images").getPublicUrl(path).data.publicUrl;
            await db.from("product_images").insert({ product_id: prod.id, url, is_primary: i === 0, sort_order: i });
          }
        }
        e.target.reset();
        loadProducts();
      });

      // Product search filter
      document.getElementById("prod-search")?.addEventListener("input", (e) => {
        const q = e.target.value.toLowerCase();
        document.querySelectorAll("#admin-products-body tr").forEach((row) => {
          row.style.display = row.textContent.toLowerCase().includes(q) ? "" : "none";
        });
      });

      loadProducts();
    }

    // 3. ADMIN CATEGORIES
    if (document.getElementById("admin-categories-page")) {
      const loadCats = async () => {
        const { data } = await db.from("categories").select("*").order("sort_order");
        document.getElementById("admin-cats-body").innerHTML = (data || [])
          .map((c) => `<tr><td>${c.sort_order}</td><td><strong>${window.escHtml(c.name_ar)}</strong></td><td>${window.escHtml(c.name_en)}</td><td><button class="btn btn-sm" style="color:#dc2626;" onclick="window.delCat('${c.id}')">حذف</button></td></tr>`)
          .join("");
      };
      window.delCat = async (id) => {
        await db.from("categories").delete().eq("id", id);
        loadCats();
      };
      document.getElementById("add-cat-form")?.addEventListener("submit", async (e) => {
        e.preventDefault();
        const en = document.getElementById("ac-en").value.trim();
        await db.from("categories").insert({
          name_ar: document.getElementById("ac-ar").value.trim(),
          name_en: en,
          slug: en.toLowerCase().replace(/[^a-z0-9]+/g, "-"),
          sort_order: Number(document.getElementById("ac-order").value || 1),
        });
        e.target.reset();
        loadCats();
      });
      loadCats();
    }

    // 4. ADMIN SERVICES & BOOKINGS
    if (document.getElementById("admin-services-page")) {
      const loadSrv = async () => {
        const [{ data: srvs }, { data: bks }] = await Promise.all([
          db.from("services").select("*").order("created_at", { ascending: false }),
          db.from("service_bookings").select("*, services(name_ar)").order("created_at", { ascending: false }),
        ]);
        document.getElementById("admin-srv-body").innerHTML = (srvs || [])
          .map((s) => `<tr><td><strong>${window.escHtml(s.name_ar)}</strong></td><td>${s.price_egp} ج.م</td><td>${s.duration_minutes} د</td><td><button class="btn btn-sm" style="color:#dc2626;" onclick="window.delSrv('${s.id}')">حذف</button></td></tr>`)
          .join("");
        document.getElementById("admin-bookings-list").innerHTML = (bks || [])
          .map(
            (b) => `<div class="card" style="display:flex;justify-content:space-between;align-items:center;margin-bottom:10px;">
              <div><strong>${window.escHtml(b.services?.name_ar)}</strong> — ${window.escHtml(b.car_info?.summary)}<div style="font-size:12px;color:#64748b;">${b.booking_date} ${b.booking_time} • ${window.escHtml(b.phone)}</div></div>
              <select class="form-control" style="width:auto;" onchange="window.updBooking('${b.id}', this.value)">
                ${["pending", "confirmed", "in_progress", "completed", "cancelled"].map((st) => `<option value="${st}" ${b.status === st ? "selected" : ""}>${st}</option>`).join("")}
              </select>
            </div>`
          )
          .join("");
      };
      window.delSrv = async (id) => {
        await db.from("services").delete().eq("id", id);
        loadSrv();
      };
      window.updBooking = async (id, status) => {
        await db.from("service_bookings").update({ status }).eq("id", id);
        loadSrv();
      };
      document.getElementById("add-srv-form")?.addEventListener("submit", async (e) => {
        e.preventDefault();
        const en = document.getElementById("as-en").value.trim();
        await db.from("services").insert({
          name_ar: document.getElementById("as-ar").value.trim(),
          name_en: en,
          slug: `${en.toLowerCase().replace(/[^a-z0-9]+/g, "-")}-${Date.now().toString(36)}`,
          price_egp: Number(document.getElementById("as-price").value),
          duration_minutes: Number(document.getElementById("as-dur").value || 60),
          description_ar: document.getElementById("as-desc").value.trim(),
        });
        e.target.reset();
        loadSrv();
      });
      loadSrv();
    }

    // 5. ADMIN ORDERS
    if (document.getElementById("admin-orders-page")) {
      const loadOrders = async () => {
        const { data } = await db.from("orders").select("*, order_items(*)").order("created_at", { ascending: false });
        document.getElementById("admin-orders-list").innerHTML = (data || [])
          .map(
            (o) => `<div class="card" style="margin-bottom:14px;">
              <div style="display:flex;justify-content:space-between;flex-wrap:wrap;gap:8px;border-bottom:1px solid #e2e8f0;padding-bottom:10px;margin-bottom:10px;">
                <div><strong>${window.escHtml(o.order_number)}</strong><div style="font-size:12px;color:#64748b;">${window.escHtml(o.shipping_address?.full_name)} • ${window.escHtml(o.shipping_address?.phone)}</div></div>
                <div style="display:flex;gap:10px;align-items:center;">
                  <select class="form-control" style="width:auto;" onchange="window.updOrderStatus('${o.id}', this.value)">
                    ${Object.keys(tr.orderStatuses).map((st) => `<option value="${st}" ${o.status === st ? "selected" : ""}>${tr.orderStatuses[st]}</option>`).join("")}
                  </select>
                  <strong style="color:#dc2626;">${Number(o.total_egp).toLocaleString()} ج.م</strong>
                </div>
              </div>
              <div style="display:flex;gap:8px;align-items:center;">
                <input id="trk-${o.id}" class="form-control" style="max-width:240px;" value="${window.escHtml(o.tracking_number || "")}" placeholder="رقم تتبع الشحنة">
                <button class="btn btn-navy btn-sm" onclick="window.saveTracking('${o.id}')">حفظ التتبع</button>
              </div>
            </div>`
          )
          .join("");
      };
      window.updOrderStatus = async (id, status) => {
        const trk = document.getElementById(`trk-${id}`)?.value.trim() || null;
        const { error } = await db.rpc("admin_update_order_status", { p_order_id: id, p_new_status: status, p_tracking_number: trk });
        if (error) alert(error.message);
        loadOrders();
      };
      window.saveTracking = async (id) => {
        const trk = document.getElementById(`trk-${id}`).value.trim();
        await db.from("orders").update({ tracking_number: trk }).eq("id", id);
        await db.rpc("log_admin_action", { p_action: "update_tracking", p_entity_type: "order", p_entity_id: id, p_details: { tracking: trk } });
        loadOrders();
      };
      loadOrders();
    }

    // 6. ADMIN INVENTORY
    if (document.getElementById("admin-inventory-page")) {
      const loadInv = async () => {
        const { data } = await db.from("products").select("*").order("stock_qty", { ascending: true });
        document.getElementById("admin-inv-body").innerHTML = (data || [])
          .map(
            (p) => `<tr>
              <td><strong>${window.escHtml(p.name_ar)}</strong></td>
              <td style="font-family:monospace;">${window.escHtml(p.part_number)}</td>
              <td style="font-weight:900;color:${p.stock_qty <= 0 ? "#dc2626" : "#059669"};">${p.stock_qty}</td>
              <td>
                <button class="btn btn-sm btn-outline" onclick="window.adjStock('${p.id}', ${p.stock_qty}, 5)">+5</button>
                <button class="btn btn-sm btn-outline" onclick="window.adjStock('${p.id}', ${p.stock_qty}, -1)">-1</button>
              </td>
            </tr>`
          )
          .join("");
      };
      window.adjStock = async (id, cur, delta) => {
        const next = Math.max(0, Number(cur) + delta);
        await db.from("products").update({ stock_qty: next }).eq("id", id);
        await db.from("inventory_transactions").insert({ product_id: id, change_qty: delta, previous_qty: cur, new_qty: next, reason: "admin_adjust" });
        loadInv();
      };
      loadInv();
    }

    // 7. ADMIN CUSTOMERS
    if (document.getElementById("admin-customers-page")) {
      const { data } = await db.from("profiles").select("*, orders(total_egp)").order("created_at", { ascending: false });
      document.getElementById("admin-cust-body").innerHTML = (data || [])
        .map((c) => {
          const sum = (c.orders || []).reduce((s, o) => s + Number(o.total_egp || 0), 0);
          return `<tr><td><strong>${window.escHtml(c.full_name || "—")}</strong></td><td>${window.escHtml(c.email)}</td><td>${window.escHtml(c.phone || "—")}</td><td>${c.orders?.length || 0}</td><td>${sum.toLocaleString()} ج.م</td></tr>`;
        })
        .join("");
    }

    // 8. ADMIN REVIEWS
    if (document.getElementById("admin-reviews-page")) {
      const loadRevs = async () => {
        const { data } = await db.from("reviews").select("*, products(name_ar), profiles(full_name)").order("created_at", { ascending: false });
        document.getElementById("admin-reviews-list").innerHTML = (data || [])
          .map(
            (r) => `<div class="card" style="margin-bottom:12px;">
              <div style="display:flex;justify-content:space-between;"><strong>${window.escHtml(r.products?.name_ar)}</strong><button class="btn btn-sm btn-outline" onclick="window.toggleRev('${r.id}', ${r.is_approved})">${r.is_approved ? "معتمد" : "مخفي"}</button></div>
              <p>${window.escHtml(r.comment)}</p>
              <div style="display:flex;gap:8px;"><input id="rep-${r.id}" class="form-control" value="${window.escHtml(r.admin_reply || "")}" placeholder="رد الإدارة"><button class="btn btn-navy btn-sm" onclick="window.replyRev('${r.id}')">رد</button></div>
            </div>`
          )
          .join("");
      };
      window.toggleRev = async (id, cur) => {
        await db.from("reviews").update({ is_approved: !cur }).eq("id", id);
        loadRevs();
      };
      window.replyRev = async (id) => {
        await db.from("reviews").update({ admin_reply: document.getElementById(`rep-${id}`).value.trim() }).eq("id", id);
        loadRevs();
      };
      loadRevs();
    }

    // 9. ADMIN COUPONS
    if (document.getElementById("admin-coupons-page")) {
      const loadCoup = async () => {
        const { data } = await db.from("coupons").select("*").order("created_at", { ascending: false });
        document.getElementById("admin-coupons-body").innerHTML = (data || [])
          .map((c) => `<tr><td style="font-family:monospace;font-weight:800;">${window.escHtml(c.code)}</td><td>${c.discount_percent}%</td><td>${c.min_order_egp} ج.م</td><td><button class="btn btn-sm" style="color:#dc2626;" onclick="window.delCoup('${c.id}')">حذف</button></td></tr>`)
          .join("");
      };
      window.delCoup = async (id) => {
        await db.from("coupons").delete().eq("id", id);
        loadCoup();
      };
      document.getElementById("add-coupon-form")?.addEventListener("submit", async (e) => {
        e.preventDefault();
        await db.from("coupons").insert({
          code: document.getElementById("cp-code").value.trim().toUpperCase(),
          discount_percent: Number(document.getElementById("cp-disc").value),
          min_order_egp: Number(document.getElementById("cp-min").value || 0),
        });
        e.target.reset();
        loadCoup();
      });
      loadCoup();
    }

    // 10. ADMIN BANNERS & HERO VIDEO
    if (document.getElementById("admin-banners-page")) {
      const { data: hs } = await db.from("site_settings").select("hero_video_url, hero_use_banner").eq("id", 1).maybeSingle();
      if (hs) {
        if (document.getElementById("hv-url")) document.getElementById("hv-url").value = hs.hero_video_url || "";
        if (document.getElementById("hv-use-banner")) document.getElementById("hv-use-banner").checked = Boolean(hs.hero_use_banner);
      }

      document.getElementById("hero-video-form")?.addEventListener("submit", async (e) => {
        e.preventDefault();
        let videoUrl = document.getElementById("hv-url").value.trim();
        const file = document.getElementById("hv-file").files[0];
        if (file) {
          const path = `hero-video-${Date.now()}-${file.name}`;
          const { error: upErr } = await db.storage.from("banners").upload(path, file);
          if (upErr) { alert(upErr.message); return; }
          videoUrl = db.storage.from("banners").getPublicUrl(path).data.publicUrl;
          document.getElementById("hv-url").value = videoUrl;
        }
        const useBanner = document.getElementById("hv-use-banner").checked;
        const { error } = await db.from("site_settings").update({ hero_video_url: videoUrl || null, hero_use_banner: useBanner }).eq("id", 1);
        if (error) alert(error.message);
        else alert("تم حفظ إعدادات الواجهة الرئيسية ✓");
      });

      document.getElementById("hv-reset-3d")?.addEventListener("click", async () => {
        document.getElementById("hv-url").value = "";
        document.getElementById("hv-use-banner").checked = false;
        await db.from("site_settings").update({ hero_video_url: null, hero_use_banner: false }).eq("id", 1);
        alert("تمت استعادة المشهد ثلاثي الأبعاد التفاعلي (3D) ✓");
      });

      const loadBan = async () => {
        const { data } = await db.from("banners").select("*").order("sort_order");
        document.getElementById("admin-banners-list").innerHTML = (data || [])
          .map((b) => `<div class="card"><img src="${window.escHtml(b.image_url)}" style="width:100%;height:140px;object-fit:cover;border-radius:10px;"><div style="display:flex;justify-content:space-between;align-items:center;margin-top:10px;"><strong>${window.escHtml(b.title_ar)}</strong><button class="btn btn-sm" style="color:#dc2626;" onclick="window.delBan('${b.id}')">حذف</button></div></div>`)
          .join("");
      };
      window.delBan = async (id) => {
        await db.from("banners").delete().eq("id", id);
        loadBan();
      };
      document.getElementById("add-banner-form")?.addEventListener("submit", async (e) => {
        e.preventDefault();
        let url = "https://images.unsplash.com/photo-1486262715619-67b85e0b08d3?auto=format&fit=crop&w=1600&q=80";
        const file = document.getElementById("bn-file").files[0];
        if (file) {
          const path = `banner-${Date.now()}-${file.name}`;
          const { error } = await db.storage.from("banners").upload(path, file);
          if (!error) url = db.storage.from("banners").getPublicUrl(path).data.publicUrl;
        }
        await db.from("banners").insert({
          title_ar: document.getElementById("bn-ar").value.trim(),
          title_en: document.getElementById("bn-en").value.trim(),
          link_url: document.getElementById("bn-link").value.trim() || "products.html",
          image_url: url,
        });
        e.target.reset();
        loadBan();
      });
      loadBan();
    }

    // 11. ADMIN SETTINGS
    if (document.getElementById("admin-settings-page")) {
      const { data: s } = await db.from("site_settings").select("*").eq("id", 1).maybeSingle();
      if (s) {
        document.getElementById("st-name").value = s.site_name || "";
        document.getElementById("st-phone").value = s.phone || "";
        document.getElementById("st-whatsapp").value = s.whatsapp || "";
        document.getElementById("st-email").value = s.email || "";
        document.getElementById("st-addr").value = s.address_ar || "";
        if (document.getElementById("st-vc")) document.getElementById("st-vc").value = s.vodafone_cash_number || "";
        if (document.getElementById("st-ip")) document.getElementById("st-ip").value = s.instapay_address || "";
        if (document.getElementById("st-benef")) document.getElementById("st-benef").value = s.payment_beneficiary_name || "";
        if (document.getElementById("st-pay-inst")) document.getElementById("st-pay-inst").value = s.payment_instructions || "";
        if (document.getElementById("st-comm")) document.getElementById("st-comm").value = s.commission_parts_percent ?? s.commission_percent ?? 10;
        if (document.getElementById("st-comm-ws")) document.getElementById("st-comm-ws").value = s.commission_workshops_percent ?? 10;
        if (document.getElementById("st-comm-srv")) document.getElementById("st-comm-srv").value = s.commission_services_percent ?? 10;
        if (document.getElementById("st-comm-rs")) document.getElementById("st-comm-rs").value = s.commission_roadside_percent ?? 10;
        if (document.getElementById("st-add-fee")) document.getElementById("st-add-fee").value = s.additional_fee_egp ?? 0;
        document.getElementById("st-policy").value = s.return_policy_ar || "";
      }
      document.getElementById("settings-form")?.addEventListener("submit", async (e) => {
        e.preventDefault();
        await db
          .from("site_settings")
          .update({
            site_name: document.getElementById("st-name").value.trim(),
            phone: document.getElementById("st-phone").value.trim(),
            whatsapp: document.getElementById("st-whatsapp").value.trim(),
            email: document.getElementById("st-email").value.trim(),
            address_ar: document.getElementById("st-addr").value.trim(),
            vodafone_cash_number: document.getElementById("st-vc")?.value.trim() || null,
            instapay_address: document.getElementById("st-ip")?.value.trim() || null,
            payment_beneficiary_name: document.getElementById("st-benef")?.value.trim() || null,
            payment_instructions: document.getElementById("st-pay-inst")?.value.trim() || null,
            commission_percent: Number(document.getElementById("st-comm")?.value || 10),
            commission_parts_percent: Number(document.getElementById("st-comm")?.value || 10),
            commission_workshops_percent: Number(document.getElementById("st-comm-ws")?.value || 10),
            commission_services_percent: Number(document.getElementById("st-comm-srv")?.value || 10),
            commission_roadside_percent: Number(document.getElementById("st-comm-rs")?.value || 10),
            additional_fee_egp: Number(document.getElementById("st-add-fee")?.value || 0),
            return_policy_ar: document.getElementById("st-policy").value.trim(),
          })
          .eq("id", 1);
        await db.rpc("log_admin_action", { p_action: "update_settings", p_entity_type: "site_settings", p_entity_id: "1" });
        alert("تم حفظ إعدادات الموقع ✓");
      });
    }

    // 12. ADMIN EMPLOYEES (RBAC)
    if (document.getElementById("admin-employees-page")) {
      const loadEmp = async () => {
        const { data } = await db.from("admin_roles").select("*, profiles(full_name, email)");
        document.getElementById("admin-emp-body").innerHTML = (data || [])
          .map((r) => `<tr><td>${window.escHtml(r.profiles?.full_name || "—")}</td><td>${window.escHtml(r.profiles?.email)}</td><td>${window.CARAK_ROLE_LABELS[r.role] || r.role}</td><td><button class="btn btn-sm btn-outline" onclick="window.toggleEmp('${r.id}', ${r.is_active})">${r.is_active ? "نشط" : "معطل"}</button></td></tr>`)
          .join("");
      };
      window.toggleEmp = async (id, cur) => {
        await db.from("admin_roles").update({ is_active: !cur }).eq("id", id);
        loadEmp();
      };
      document.getElementById("add-emp-form")?.addEventListener("submit", async (e) => {
        e.preventDefault();
        const email = document.getElementById("emp-email").value.trim();
        const role = document.getElementById("emp-role").value;
        const { data: prof } = await db.from("profiles").select("id").eq("email", email).maybeSingle();
        if (!prof) {
          alert("لم يتم العثور على مستخدم بهذا البريد.");
          return;
        }
        await db.from("admin_roles").upsert({ user_id: prof.id, role, is_active: true }, { onConflict: "user_id" });
        e.target.reset();
        loadEmp();
      });
      loadEmp();
    }

    // 13. ADMIN MERCHANTS
    if (document.getElementById("admin-merchants-page")) {
      const loadMerchants = async () => {
        const [{ data: list }, { data: pendingProds }] = await Promise.all([
          db.from("provider_profiles").select("*, profiles(full_name, email)").eq("provider_type", "merchant").order("created_at", { ascending: false }),
          db.from("products").select("*, provider_profiles(business_name)").not("merchant_id", "is", null).order("created_at", { ascending: false }),
        ]);
        document.getElementById("admin-merchants-body").innerHTML = (list || []).map((m) => `<tr>
          <td><strong>${window.escHtml(m.business_name)}</strong></td>
          <td>${window.escHtml(m.profiles?.full_name || m.profiles?.email || "—")}</td>
          <td>${window.escHtml(m.phone)}</td>
          <td>${window.escHtml(m.governorate)}</td>
          <td><span class="status-pill">${m.verification_status}</span></td>
          <td>${m.commission_rate || 10}%</td>
          <td style="display:flex;gap:6px;">
            <button class="btn btn-sm btn-primary" onclick="window.setProviderStatus('${m.id}', 'approved')">اعتماد</button>
            <button class="btn btn-sm btn-outline" onclick="window.setProviderStatus('${m.id}', 'suspended')">تعليق</button>
          </td>
        </tr>`).join("") || `<tr><td colspan="7">لا يوجد تجار مسجلون.</td></tr>`;

        document.getElementById("admin-merchant-products-body").innerHTML = (pendingProds || []).map((pr) => `<tr>
          <td><strong>${window.escHtml(pr.name_ar)}</strong></td>
          <td>${window.escHtml(pr.provider_profiles?.business_name || "—")}</td>
          <td>${window.escHtml(pr.part_number)}</td>
          <td>${pr.price_egp} ج.م</td>
          <td>${pr.stock_qty}</td>
          <td>
            <button class="btn btn-sm btn-navy" onclick="window.approveMerchantProd('${pr.id}', true)">${pr.approval_status === "approved" ? "معتمد ✓" : "اعتماد ونشر"}</button>
          </td>
        </tr>`).join("") || `<tr><td colspan="6">لا توجد منتجات تجار.</td></tr>`;
      };
      window.setProviderStatus = async (id, status) => {
        await db.from("provider_profiles").update({ verification_status: status, verified_at: new Date().toISOString() }).eq("id", id);
        await db.rpc("log_admin_action", { p_action: "verify_provider", p_entity_type: "provider_profiles", p_entity_id: id, p_details: { status } });
        loadMerchants();
      };
      window.approveMerchantProd = async (id, pub) => {
        await db.from("products").update({ approval_status: "approved", is_published: pub }).eq("id", id);
        await db.rpc("log_admin_action", { p_action: "approve_merchant_product", p_entity_type: "products", p_entity_id: id });
        loadMerchants();
      };
      loadMerchants();
    }

    // 14. ADMIN WORKSHOPS & TECHNICIANS
    if (document.getElementById("admin-workshops-page")) {
      const loadWs = async () => {
        const { data } = await db.from("provider_profiles").select("*").in("provider_type", ["workshop", "technician", "car_wash", "oil_tech", "mobile_tech"]).order("created_at", { ascending: false });
        document.getElementById("admin-workshops-body").innerHTML = (data || []).map((w) => `<tr>
          <td><strong>${window.escHtml(w.business_name)}</strong> <span style="font-size:11px;color:#64748b;">(${window.escHtml(w.provider_type)})</span></td>
          <td>${window.escHtml(w.phone)}</td>
          <td>${window.escHtml(w.governorate)} - ${window.escHtml(w.city)}</td>
          <td>${window.escHtml(w.working_hours || "—")}</td>
          <td><span class="status-pill">${w.verification_status}</span></td>
          <td style="display:flex;gap:6px;">
            <button class="btn btn-sm btn-primary" onclick="window.setWsStatus('${w.id}', 'approved')">اعتماد</button>
            <button class="btn btn-sm btn-outline" style="color:#dc2626;" onclick="window.setWsStatus('${w.id}', 'rejected')">رفض</button>
            <button class="btn btn-sm btn-outline" onclick="window.setWsStatus('${w.id}', 'suspended')">تعليق</button>
          </td>
        </tr>`).join("") || `<tr><td colspan="6">لا توجد ورش أو فنيون مسجلون.</td></tr>`;
      };
      window.setWsStatus = async (id, status) => {
        await db.from("provider_profiles").update({ verification_status: status, verified_at: new Date().toISOString() }).eq("id", id);
        await db.rpc("log_admin_action", { p_action: "verify_workshop", p_entity_type: "provider_profiles", p_entity_id: id, p_details: { status } });
        loadWs();
      };
      loadWs();
    }

    // 15. ADMIN ROADSIDE
    if (document.getElementById("admin-roadside-page")) {
      const loadRs = async () => {
        const [{ data: provs }, { data: reqs }] = await Promise.all([
          db.from("provider_profiles").select("*").eq("provider_type", "roadside").order("created_at", { ascending: false }),
          db.from("roadside_requests").select("*").order("created_at", { ascending: false }),
        ]);
        document.getElementById("admin-rs-providers-body").innerHTML = (provs || []).map((p) => `<tr>
          <td><strong>${window.escHtml(p.business_name)}</strong></td>
          <td>${window.escHtml(p.phone)}</td>
          <td>${window.escHtml(p.governorate)}</td>
          <td><span class="status-pill">${p.verification_status}</span></td>
          <td><button class="btn btn-sm btn-primary" onclick="window.setRsProv('${p.id}', 'approved')">اعتماد</button></td>
        </tr>`).join("") || `<tr><td colspan="5">لا يوجد مزودو إنقاذ.</td></tr>`;
        const approvedProvs = (provs || []).filter((p) => p.verification_status === "approved");
        document.getElementById("admin-rs-requests-body").innerHTML = (reqs || []).map((r) => `<tr>
          <td><strong>${window.escHtml(r.request_number)}</strong></td>
          <td>${window.escHtml(r.service_type)}</td>
          <td>${window.escHtml(r.governorate)} - ${window.escHtml(r.location_text)}</td>
          <td>${window.escHtml(r.phone)}</td>
          <td><input id="rs-pr-${r.id}" type="number" class="form-control" style="width:90px;" value="${r.agreed_price_egp || 0}"></td>
          <td>
            <select id="rs-prov-${r.id}" class="form-control" style="width:auto;margin-bottom:4px;">
              <option value="">تعيين مزود...</option>
              ${approvedProvs.map((ap) => `<option value="${ap.id}" ${r.provider_id === ap.id ? "selected" : ""}>${window.escHtml(ap.business_name)}</option>`).join("")}
            </select>
            <select id="rs-st-${r.id}" class="form-control" style="width:auto;">
              ${["pending", "searching", "assigned", "accepted", "en_route", "arrived", "in_progress", "completed", "cancelled", "no_provider"].map((st) => `<option value="${st}" ${r.status === st ? "selected" : ""}>${st}</option>`).join("")}
            </select>
            <button class="btn btn-sm btn-navy" style="margin-top:4px;" onclick="window.updRoadside('${r.id}', '${r.user_id}')">حفظ</button>
          </td>
        </tr>`).join("") || `<tr><td colspan="6">لا توجد طلبات إنقاذ.</td></tr>`;
      };
      window.setRsProv = async (id, status) => {
        await db.from("provider_profiles").update({ verification_status: status, verified_at: new Date().toISOString() }).eq("id", id);
        loadRs();
      };
      window.updRoadside = async (id, userId) => {
        const provId = document.getElementById(`rs-prov-${id}`).value || null;
        const status = document.getElementById(`rs-st-${id}`).value;
        const price = Number(document.getElementById(`rs-pr-${id}`).value || 0);
        await db.from("roadside_requests").update({ provider_id: provId, status, agreed_price_egp: price }).eq("id", id);
        if (userId) {
          await db.from("notifications").insert({ user_id: userId, type: "order", title_ar: "تحديث طلب الطوارئ CARAK SOS", title_en: "SOS Update", body_ar: `حالة طلب الطوارئ: ${status}`, body_en: `SOS status: ${status}`, message: `تحديث طلب الطوارئ: ${status}`, link_url: "roadside.html" });
        }
        await db.rpc("log_admin_action", { p_action: "update_roadside_request", p_entity_type: "roadside_requests", p_entity_id: id, p_details: { status, provId, price } });
        loadRs();
      };
      loadRs();
    }

    // 16. ADMIN PAYMENTS & RETURNS
    if (document.getElementById("admin-payments-page")) {
      const loadPays = async () => {
        const [{ data: pays }, { data: rets }] = await Promise.all([
          db.from("payments").select("*, orders(order_number)").order("created_at", { ascending: false }),
          db.from("return_requests").select("*, orders(order_number)").order("created_at", { ascending: false }),
        ]);
        document.getElementById("admin-payments-body").innerHTML = (pays || []).map((p) => `<tr>
          <td><strong>${window.escHtml(p.orders?.order_number || p.order_id)}</strong></td>
          <td>${window.escHtml(p.payment_method)}</td>
          <td><strong>${Number(p.amount_egp).toLocaleString()} ج.م</strong></td>
          <td>${window.escHtml(p.reference_number || "—")} ${p.proof_url ? `<button class="btn btn-sm btn-outline" onclick="window.viewProof('${p.proof_url}')">عرض الإيصال</button>` : ""}</td>
          <td><span class="status-pill">${p.status}</span></td>
          <td style="display:flex;gap:6px;">
            <button class="btn btn-sm btn-primary" onclick="window.verifyPay('${p.id}', 'paid')">تأكيد الدفع</button>
            <button class="btn btn-sm btn-outline" style="color:#dc2626;" onclick="window.verifyPay('${p.id}', 'rejected')">رفض</button>
          </td>
        </tr>`).join("") || `<tr><td colspan="6">لا توجد مدفوعات.</td></tr>`;

        document.getElementById("admin-returns-body").innerHTML = (rets || []).map((r) => `<tr>
          <td><strong>${window.escHtml(r.orders?.order_number || "—")}</strong></td>
          <td>${window.escHtml(r.reason)}</td>
          <td>${r.refund_amount_egp} ج.م</td>
          <td><span class="status-pill">${r.status}</span></td>
          <td><button class="btn btn-sm btn-navy" onclick="window.updReturn('${r.id}', 'refunded')">اعتماد الاسترداد</button></td>
        </tr>`).join("") || `<tr><td colspan="5">لا توجد طلبات مرتجع.</td></tr>`;
      };
      window.viewProof = async (path) => {
        const { data } = await db.storage.from("payment-proofs").createSignedUrl(path, 120);
        if (data?.signedUrl) window.open(data.signedUrl, "_blank");
        else alert("تعذر فتح صورة الإيصال.");
      };
      window.verifyPay = async (id, decision) => {
        const notes = decision === "rejected" ? prompt("سبب الرفض:") : "تمت المراجعة والتأكيد";
        const { error } = await db.rpc("admin_verify_payment", { p_payment_id: id, p_decision: decision, p_notes: notes });
        if (error) alert(error.message);
        loadPays();
      };
      window.updReturn = async (id, status) => {
        await db.from("return_requests").update({ status }).eq("id", id);
        await db.rpc("log_admin_action", { p_action: "update_return", p_entity_type: "return_requests", p_entity_id: id, p_details: { status } });
        loadPays();
      };
      loadPays();
    }

    // 17. ADMIN CONTENT & FAQS
    if (document.getElementById("admin-content-page")) {
      const loadFaqs = async () => {
        const { data } = await db.from("faqs").select("*").order("sort_order");
        document.getElementById("admin-faqs-list").innerHTML = (data || []).map((f) => `<div class="card" style="margin-bottom:10px;display:flex;justify-content:space-between;align-items:center;">
          <div><strong>${window.escHtml(f.question_ar)}</strong><div style="font-size:12px;color:#64748b;">${window.escHtml(f.answer_ar)}</div></div>
          <button class="btn btn-sm" style="color:#dc2626;" onclick="window.delFaq('${f.id}')">حذف</button>
        </div>`).join("");
      };
      window.delFaq = async (id) => { await db.from("faqs").delete().eq("id", id); loadFaqs(); };
      document.getElementById("add-faq-form")?.addEventListener("submit", async (e) => {
        e.preventDefault();
        await db.from("faqs").insert({
          question_ar: document.getElementById("fq-qar").value.trim(),
          question_en: document.getElementById("fq-qen").value.trim(),
          answer_ar: document.getElementById("fq-aar").value.trim(),
          answer_en: document.getElementById("fq-aen").value.trim(),
        });
        e.target.reset();
        loadFaqs();
      });
      loadFaqs();
    }

    // 18. ADMIN REPORTS & CSV EXPORT
    if (document.getElementById("admin-reports-page")) {
      const { data: orders } = await db.from("orders").select("*").order("created_at", { ascending: false });
      const list = orders || [];
      const paidTotal = list.filter((o) => o.payment_status === "paid").reduce((s, o) => s + Number(o.total_egp || 0), 0);
      const pendingPay = list.filter((o) => o.payment_status === "pending_verification").length;
      document.getElementById("reports-summary").innerHTML = `
        <div class="kpi-card"><span>إجمالي الطلبات</span><strong>${list.length}</strong></div>
        <div class="kpi-card"><span>المدفوعات المؤكدة</span><strong>${paidTotal.toLocaleString()} ج.م</strong></div>
        <div class="kpi-card"><span>مدفوعات بانتظار المراجعة</span><strong style="color:#dc2626;">${pendingPay}</strong></div>
      `;
      document.getElementById("reports-orders-body").innerHTML = list.map((o) => `<tr>
        <td><strong>${window.escHtml(o.order_number)}</strong></td>
        <td>${new Date(o.created_at).toLocaleDateString("ar-EG")}</td>
        <td>${window.escHtml(o.shipping_address?.full_name || "—")}</td>
        <td>${o.status}</td>
        <td>${o.payment_status || "unpaid"}</td>
        <td>${o.total_egp} ج.م</td>
      </tr>`).join("");
      document.getElementById("export-orders-csv")?.addEventListener("click", () => {
        const rows = [["OrderNumber", "Date", "Customer", "Status", "PaymentStatus", "TotalEGP"], ...list.map((o) => [o.order_number, o.created_at, o.shipping_address?.full_name || "", o.status, o.payment_status || "unpaid", o.total_egp])];
        const csv = "\uFEFF" + rows.map((r) => r.map((v) => `"${String(v).replace(/"/g, '""')}"`).join(",")).join("\n");
        const a = document.createElement("a");
        a.href = URL.createObjectURL(new Blob([csv], { type: "text/csv;charset=utf-8;" }));
        a.download = `carak-orders-report.csv`;
        a.click();
      });
    }

    // 19. ADMIN AUDIT LOG
    if (document.getElementById("admin-audit-page")) {
      const { data } = await db.from("admin_audit_logs").select("*, profiles(full_name, email)").order("created_at", { ascending: false }).limit(100);
      document.getElementById("admin-audit-body").innerHTML = (data || []).map((a) => `<tr>
        <td>${new Date(a.created_at).toLocaleString("ar-EG")}</td>
        <td>${window.escHtml(a.profiles?.full_name || a.profiles?.email || a.admin_id)}</td>
        <td><strong>${window.escHtml(a.action)}</strong></td>
        <td>${window.escHtml(a.entity_type)}</td>
        <td style="font-size:11px;font-family:monospace;">${window.escHtml(JSON.stringify(a.details || {}))}</td>
      </tr>`).join("") || `<tr><td colspan="5">لا توجد سجلات بعد.</td></tr>`;
    }

    // 20. ADMIN SUPPORT & COMPLAINTS
    if (document.getElementById("admin-support-page")) {
      const loadTickets = async () => {
        const { data } = await db.from("support_tickets").select("*").order("created_at", { ascending: false });
        document.getElementById("admin-support-list").innerHTML = (data || []).map((t) => `<div class="card">
          <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:8px;">
            <strong>${window.escHtml(t.ticket_number)} • ${window.escHtml(t.name)} (${window.escHtml(t.phone)})</strong>
            <span class="status-pill">${t.status}</span>
          </div>
          <div style="font-size:13px;color:#475569;margin-bottom:8px;"><strong>${window.escHtml(t.subject)}:</strong> ${window.escHtml(t.message)}</div>
          <div style="display:flex;gap:8px;flex-wrap:wrap;">
            <input id="tk-rep-${t.id}" class="form-control" style="flex:1;" value="${window.escHtml(t.admin_reply || "")}" placeholder="اكتب رد الإدارة للعميل...">
            <button class="btn btn-sm btn-primary" onclick="window.replyTicket('${t.id}', '${t.user_id || ""}')">إرسال الرد</button>
          </div>
        </div>`).join("") || `<div class="card">لا توجد شكاوى أو تذاكر دعم حالياً.</div>`;
      };
      window.replyTicket = async (id, userId) => {
        const reply = document.getElementById(`tk-rep-${id}`).value.trim();
        if (!reply) return;
        await db.from("support_tickets").update({ admin_reply: reply, status: "resolved", replied_by: ctx.user.id, replied_at: new Date().toISOString() }).eq("id", id);
        if (userId) {
          await db.from("notifications").insert({ user_id: userId, type: "info", title_ar: "رد على تذكرة الدعم", title_en: "Support Reply", body_ar: reply, body_en: reply, message: `رد الإدارة: ${reply}`, link_url: "account.html" });
        }
        await db.rpc("log_admin_action", { p_action: "reply_support_ticket", p_entity_type: "support_tickets", p_entity_id: id });
        loadTickets();
      };
      loadTickets();
    }

    // 21. DATABASE EXPLORER (super_admin only)
    if (document.getElementById("admin-database-page")) {
      const { data: meta, error } = await db.rpc("admin_db_explorer");
      const stEl = document.getElementById("db-conn-status");
      if (error || !meta) {
        stEl.className = "alert alert-error";
        stEl.textContent = "تعذر تحميل بيانات القاعدة: " + (error?.message || "غير مصرح");
      } else {
        stEl.textContent = `متصل بـ Supabase (${window.CARAK_CONFIG.SUPABASE_PROJECT_ID}) ✓ — عرض البيانات الوصفية فقط (بدون أسرار أو PII)`;
        document.getElementById("db-stats-grid").innerHTML = `
          <div class="kpi-card"><span>الجداول</span><strong>${meta.tables.length}</strong></div>
          <div class="kpi-card"><span>سياسات RLS</span><strong>${meta.policies.length}</strong></div>
          <div class="kpi-card"><span>الدوال (Functions)</span><strong>${meta.functions.length}</strong></div>
          <div class="kpi-card"><span>Storage Buckets</span><strong>${meta.buckets.length}</strong></div>
        `;
        document.getElementById("db-tables-list").innerHTML = meta.tables.map((t) => `
          <details style="border:1px solid #e2e8f0;border-radius:10px;padding:10px;">
            <summary style="cursor:pointer;font-weight:800;">📋 ${window.escHtml(t.table_name)} <span style="font-size:12px;color:#64748b;font-weight:400;">(~${Math.max(0, Number(t.approx_rows || 0))} سجل • ${(t.columns || []).length} عمود)</span></summary>
            <div style="margin-top:8px;display:flex;gap:6px;flex-wrap:wrap;">
              ${(t.columns || []).map((c) => `<span style="font-size:11px;background:#f1f5f9;padding:3px 8px;border-radius:6px;font-family:monospace;">${window.escHtml(c.column)}: ${window.escHtml(c.type)}</span>`).join("")}
            </div>
          </details>`).join("");
        document.getElementById("db-policies-body").innerHTML = meta.policies.map((p) => `<tr><td>${window.escHtml(p.table)}</td><td>${window.escHtml(p.policy)}</td><td>${window.escHtml(p.cmd)}</td></tr>`).join("");
        document.getElementById("db-funcs-triggers").innerHTML = `
          <div><strong>Functions</strong><ul style="font-size:12px;font-family:monospace;">${meta.functions.map((f) => `<li>${window.escHtml(f.name)} ${f.secdef ? "(SECURITY DEFINER)" : ""}</li>`).join("")}</ul></div>
          <div><strong>Triggers</strong><ul style="font-size:12px;font-family:monospace;">${meta.triggers.map((tr) => `<li>${window.escHtml(tr.trigger)} ON ${window.escHtml(tr.table)} (${window.escHtml(tr.event)})</li>`).join("")}</ul></div>`;
        document.getElementById("db-buckets-list").innerHTML = meta.buckets.map((b) => `<span class="status-pill" style="background:${b.public ? "#059669" : "#0b172a"};">${window.escHtml(b.name)} (${b.public ? "Public" : "Private"})</span>`).join("");
        document.getElementById("export-db-csv")?.addEventListener("click", () => {
          const rows = [["Table", "ApproxRows", "ColumnsCount"], ...meta.tables.map((t) => [t.table_name, Math.max(0, Number(t.approx_rows || 0)), (t.columns || []).length])];
          const csv = "\uFEFF" + rows.map((r) => r.join(",")).join("\n");
          const a = document.createElement("a");
          a.href = URL.createObjectURL(new Blob([csv], { type: "text/csv;charset=utf-8;" }));
          a.download = "carak-database-schema.csv";
          a.click();
        });
      }
    }

    // 22. ADVERTISEMENT MANAGER (CTR, Paid Revenue & Approvals)
    if (document.getElementById("admin-ads-page")) {
      const loadAds = async () => {
        const { data } = await db.from("advertisements").select("*").order("sort_order");
        const list = data || [];
        const paidRev = list.filter((a) => a.payment_status === "paid").reduce((s, a) => s + Number(a.price_egp || 0), 0);
        const revEl = document.getElementById("ad-revenue-badge");
        if (revEl) revEl.textContent = `إيراد الإعلانات المحصل: ${paidRev.toLocaleString()} ج.م`;

        document.getElementById("admin-ads-list").innerHTML = list.map((a) => {
          const views = Number(a.views_count || 0);
          const clicks = Number(a.clicks_count || 0);
          const ctr = views > 0 ? ((clicks / views) * 100).toFixed(2) : "0.00";
          return `
          <div class="card">
            <img src="${window.escHtml(a.image_url)}" style="width:100%;height:130px;object-fit:cover;border-radius:10px;">
            <div style="margin-top:10px;">
              <strong>${window.escHtml(a.title_ar)}</strong>
              <span class="status-pill">${a.placement}</span>
              <span class="status-pill" style="background:${a.approval_status === "approved" ? "#059669" : "#d97706"};">${a.approval_status || "approved"}</span>
              <div style="font-size:12px;color:#64748b;margin:6px 0;">ظهور: ${views} • نقرات: ${clicks} • CTR: <strong>${ctr}%</strong> • السعر: ${a.price_egp || 0} ج.م (${a.payment_status || "unpaid"})</div>
              <div style="display:flex;gap:6px;margin-top:8px;flex-wrap:wrap;">
                <button class="btn btn-sm btn-outline" onclick="window.toggleAd('${a.id}', ${a.is_active})">${a.is_active ? "إيقاف" : "تشغيل"}</button>
                ${a.approval_status !== "approved" ? `<button class="btn btn-sm btn-primary" onclick="window.approvePaidAd('${a.id}')">اعتماد وتأكيد الدفع</button>` : ""}
                <button class="btn btn-sm" style="color:#dc2626;" onclick="window.delAd('${a.id}')">حذف</button>
              </div>
            </div>
          </div>`;
        }).join("") || `<div class="card">لا توجد إعلانات بعد.</div>`;
      };
      window.toggleAd = async (id, cur) => { await db.from("advertisements").update({ is_active: !cur }).eq("id", id); loadAds(); };
      window.approvePaidAd = async (id) => {
        await db.from("advertisements").update({ approval_status: "approved", payment_status: "paid", is_active: true }).eq("id", id);
        loadAds();
      };
      window.delAd = async (id) => { await db.from("advertisements").delete().eq("id", id); loadAds(); };
      document.getElementById("add-ad-form")?.addEventListener("submit", async (e) => {
        e.preventDefault();
        let url = "https://images.unsplash.com/photo-1486262715619-67b85e0b08d3?auto=format&fit=crop&w=1200&q=80";
        const file = document.getElementById("ad-file").files?.[0];
        if (file) {
          const path = `ad-${Date.now()}-${file.name.replace(/[^a-zA-Z0-9._-]/g, "_")}`;
          const { error } = await db.storage.from("banners").upload(path, file);
          if (!error) url = db.storage.from("banners").getPublicUrl(path).data.publicUrl;
        }
        await db.from("advertisements").insert({
          title_ar: document.getElementById("ad-title").value.trim(),
          description_ar: document.getElementById("ad-desc").value.trim(),
          link_url: document.getElementById("ad-link").value.trim() || "products.html",
          placement: document.getElementById("ad-place").value,
          price_egp: Number(document.getElementById("ad-price")?.value || 0),
          sort_order: Number(document.getElementById("ad-order").value || 1),
          start_at: document.getElementById("ad-start").value || new Date().toISOString(),
          end_at: document.getElementById("ad-end").value || null,
          image_url: url,
          approval_status: "approved",
          created_by: ctx.user.id,
        });
        e.target.reset();
        loadAds();
      });
      loadAds();

      const loadTicker = async () => {
        const { data } = await db.from("announcement_messages").select("*").order("sort_order");
        const el = document.getElementById("admin-ticker-list");
        if (!el) return;
        el.innerHTML = (data || []).map((m) => `<div style="display:flex;justify-content:space-between;align-items:center;border:1px solid #e2e8f0;border-radius:8px;padding:8px 12px;">
          <span>${window.escHtml(m.message_ar)} <small style="color:#64748b;">(${window.escHtml(m.link_url || "")})</small></span>
          <div style="display:flex;gap:6px;">
            <button class="btn btn-sm btn-outline" onclick="window.toggleTicker('${m.id}', ${m.is_active})">${m.is_active ? "نشط" : "متوقف"}</button>
            <button class="btn btn-sm" style="color:#dc2626;" onclick="window.delTicker('${m.id}')">حذف</button>
          </div>
        </div>`).join("");
      };
      window.toggleTicker = async (id, cur) => { await db.from("announcement_messages").update({ is_active: !cur }).eq("id", id); loadTicker(); };
      window.delTicker = async (id) => { await db.from("announcement_messages").delete().eq("id", id); loadTicker(); };
      document.getElementById("add-ticker-form")?.addEventListener("submit", async (e) => {
        e.preventDefault();
        await db.from("announcement_messages").insert({ message_ar: document.getElementById("tk-ar").value.trim(), link_url: document.getElementById("tk-link").value.trim() || "products.html" });
        e.target.reset();
        loadTicker();
      });
      loadTicker();
    }

    // 23. ADMIN SUBSCRIPTIONS, PLANS & CUSTOMER MEMBERSHIPS
    if (document.getElementById("admin-subscriptions-page")) {
      const loadSubs = async () => {
        const [{ data: plans }, { data: subs }, { data: mems }] = await Promise.all([
          db.from("subscription_plans").select("*").order("sort_order"),
          db.from("partner_subscriptions").select("*, provider_profiles(business_name), subscription_plans(name_ar)").order("created_at", { ascending: false }),
          db.from("customer_memberships").select("*, profiles(full_name, email), membership_plans(name_ar)").order("created_at", { ascending: false }),
        ]);
        const memBody = document.getElementById("admin-mems-body");
        if (memBody) {
          memBody.innerHTML = (mems || []).map((m) => `<tr>
            <td>${window.escHtml(m.profiles?.full_name || m.profiles?.email || "—")}</td>
            <td>${window.escHtml(m.membership_plans?.name_ar || "—")}</td>
            <td>${m.billing_cycle}</td>
            <td>${m.amount_egp} ج.م</td>
            <td><span class="status-pill">${m.status}</span></td>
            <td style="display:flex;gap:6px;">
              <button class="btn btn-sm btn-primary" onclick="window.verifyMem('${m.id}', 'active')">تفعيل</button>
              <button class="btn btn-sm btn-outline" style="color:#dc2626;" onclick="window.verifyMem('${m.id}', 'rejected')">رفض</button>
            </td>
          </tr>`).join("") || `<tr><td colspan="6">لا توجد عضويات عملاء.</td></tr>`;
          window.verifyMem = async (id, decision) => {
            await db.rpc("admin_verify_membership", { p_mem_id: id, p_decision: decision });
            loadSubs();
          };
        }
        document.getElementById("admin-plans-list").innerHTML = (plans || []).map((pl) => `
          <div style="border:1px solid #e2e8f0;border-radius:10px;padding:12px;">
            <strong>${window.escHtml(pl.name_ar)}</strong>
            <div style="display:flex;gap:6px;margin-top:8px;">
              <input id="pl-price-${pl.id}" type="number" class="form-control" value="${pl.price_egp}">
              <button class="btn btn-sm btn-navy" onclick="window.savePlanPrice('${pl.id}')">حفظ السعر</button>
            </div>
          </div>`).join("");
        document.getElementById("admin-subs-body").innerHTML = (subs || []).map((s) => `<tr>
          <td><strong>${window.escHtml(s.provider_profiles?.business_name || "—")}</strong></td>
          <td>${window.escHtml(s.subscription_plans?.name_ar || "—")}</td>
          <td>${s.amount_egp} ج.م</td>
          <td>${window.escHtml(s.payment_reference || "—")} ${s.proof_url ? `<button class="btn btn-sm btn-outline" onclick="window.viewSubProof('${s.proof_url}')">الإيصال</button>` : ""}</td>
          <td><span class="status-pill">${s.status}</span></td>
          <td style="display:flex;gap:6px;">
            <button class="btn btn-sm btn-primary" onclick="window.verifySub('${s.id}', 'active')">تفعيل</button>
            <button class="btn btn-sm btn-outline" style="color:#dc2626;" onclick="window.verifySub('${s.id}', 'rejected')">رفض</button>
          </td>
        </tr>`).join("") || `<tr><td colspan="6">لا توجد طلبات اشتراك.</td></tr>`;
      };
      window.savePlanPrice = async (id) => {
        await db.from("subscription_plans").update({ price_egp: Number(document.getElementById(`pl-price-${id}`).value) }).eq("id", id);
        alert("تم تحديث سعر الباقة ✓");
      };
      window.viewSubProof = async (path) => {
        const { data } = await db.storage.from("payment-proofs").createSignedUrl(path, 120);
        if (data?.signedUrl) window.open(data.signedUrl, "_blank");
      };
      window.verifySub = async (id, decision) => {
        const notes = decision === "rejected" ? prompt("سبب الرفض:") : "تم التفعيل";
        const { error } = await db.rpc("admin_verify_subscription", { p_sub_id: id, p_decision: decision, p_notes: notes });
        if (error) alert(error.message);
        loadSubs();
      };
      loadSubs();
    }
  });
})();
