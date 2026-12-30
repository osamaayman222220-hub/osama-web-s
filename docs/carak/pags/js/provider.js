// ============================================================================
// CARAK – كارك | Partner Portal (Merchants, Workshops, Roadside Providers)
// ============================================================================

(function () {
  document.addEventListener("DOMContentLoaded", async () => {
    if (!document.getElementById("provider-portal-page")) return;
    const db = window.carakDb;
    if (!db) return;

    const user = await window.getCurrentUser();
    if (!user) {
      window.location.href = "login.html?redirect=provider-portal.html";
      return;
    }

    const loadPortal = async () => {
      const { data: providers } = await db
        .from("provider_profiles")
        .select("*")
        .eq("user_id", user.id)
        .order("created_at", { ascending: false });

      const regBox = document.getElementById("pp-register-box");
      const dashBox = document.getElementById("pp-dashboard");
      const badgeEl = document.getElementById("pp-status-badge");

      if (!providers || providers.length === 0) {
        regBox.style.display = "block";
        dashBox.style.display = "none";
        return;
      }

      const p = providers[0];
      regBox.style.display = "none";
      dashBox.style.display = "flex";

      const statusMap = {
        pending: { txt: "⏳ قيد المراجعة", color: "#d97706" },
        approved: { txt: "✅ موثق ومعتمد", color: "#059669" },
        rejected: { txt: "❌ مرفوض", color: "#dc2626" },
        suspended: { txt: "⛔ موقوف", color: "#64748b" },
      };
      const st = statusMap[p.verification_status] || statusMap.pending;
      badgeEl.innerHTML = `<span class="status-pill" style="background:${st.color};">${window.escHtml(p.business_name)} • ${st.txt}</span>`;

      const pendingNotice = document.getElementById("pp-pending-notice");
      if (p.verification_status !== "approved") {
        pendingNotice.style.display = "block";
        return;
      }
      pendingNotice.style.display = "none";

      // 1. MERCHANT DASHBOARD
      if (p.provider_type === "merchant") {
        document.getElementById("pp-merchant-sec").style.display = "flex";
        const [{ data: myProds }, { data: myOrders }, { data: myComms }, { data: photoReqs }, { data: mySubs }, { data: myMsgs }] = await Promise.all([
          db.from("products").select("*").eq("merchant_id", p.id).order("created_at", { ascending: false }),
          db.from("orders").select("*, order_items(*)").eq("merchant_id", p.id).order("created_at", { ascending: false }),
          db.from("commissions").select("*").eq("provider_id", p.id).neq("collection_status", "cancelled"),
          db.from("part_quote_requests").select("*, car_brands(name_ar), car_models(name_ar)").in("status", ["open", "quoted"]).order("created_at", { ascending: false }).limit(20),
          db.from("partner_subscriptions").select("*, subscription_plans(name_ar)").eq("provider_id", p.id).order("created_at", { ascending: false }).limit(1),
          db.from("provider_messages").select("*, profiles!provider_messages_sender_id_fkey(full_name)").eq("receiver_id", user.id).order("created_at", { ascending: false }).limit(15),
        ]);

        const msgEl = document.getElementById("mp-messages-list");
        if (msgEl) {
          msgEl.innerHTML = (myMsgs || []).map((m) => `
            <div style="border:1px solid #e2e8f0;border-radius:8px;padding:10px;display:flex;justify-content:space-between;align-items:center;gap:8px;">
              <div><strong>${window.escHtml(m.profiles?.full_name || "عميل")}:</strong> ${window.escHtml(m.message)}</div>
              <button class="btn btn-sm btn-outline" onclick="window.replyCustomerMsg('${m.sender_id}')">رد</button>
            </div>`).join("") || `<p style="font-size:13px;color:#64748b;">لا توجد رسائل واردة.</p>`;
          window.replyCustomerMsg = async (custId) => {
            const rep = prompt("اكتب ردك للعميل:");
            if (!rep || !rep.trim()) return;
            await db.from("provider_messages").insert({ sender_id: user.id, receiver_id: custId, message: rep.trim() });
            alert("تم إرسال الرد ✓");
          };
        }

        const subEl = document.getElementById("mp-sub-status");
        if (subEl) {
          const s = mySubs?.[0];
          subEl.innerHTML = s
            ? `الباقة: <strong>${window.escHtml(s.subscription_plans?.name_ar || "—")}</strong> • الحالة: <span class="status-pill">${s.status}</span> ${s.ends_at ? `• ينتهي: ${new Date(s.ends_at).toLocaleDateString("ar-EG")}` : ""}`
            : "لا يوجد اشتراك نشط حالياً. يمكنك الاشتراك مجاناً أو الترقية من صفحة الباقات.";
        }

        const prEl = document.getElementById("mp-photo-requests");
        if (prEl) {
          prEl.innerHTML = (photoReqs || []).map((rq) => `
            <div style="border:1px solid #e2e8f0;border-radius:10px;padding:12px;display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:8px;">
              <div>
                <strong>${window.escHtml(rq.request_number)} • ${window.escHtml(rq.car_brands?.name_ar || "")} ${window.escHtml(rq.car_models?.name_ar || "")} ${rq.car_year || ""}</strong>
                <div style="font-size:12px;color:#64748b;">${window.escHtml(rq.description || "")}</div>
              </div>
              <div style="display:flex;gap:6px;flex-wrap:wrap;">
                <button class="btn btn-sm btn-outline" onclick="window.viewPartReqPhoto('${rq.photo_path}')">عرض الصورة</button>
                <button class="btn btn-sm btn-primary" onclick="window.sendPartQuote('${rq.id}')">إرسال عرض سعر</button>
              </div>
            </div>`).join("") || `<p style="font-size:13px;color:#64748b;">لا توجد طلبات بحث بالصورة متاحة حالياً.</p>`;
          window.viewPartReqPhoto = async (path) => {
            const { data } = await db.storage.from("part-requests").createSignedUrl(path, 120);
            if (data?.signedUrl) window.open(data.signedUrl, "_blank");
          };
          window.sendPartQuote = async (reqId) => {
            const price = Number(prompt("السعر المقترح (ج.م):", "500"));
            if (!price || price <= 0) return;
            const days = Number(prompt("مدة التوصيل بالأيام:", "2") || 2);
            const { error } = await db.from("part_quotes").insert({ request_id: reqId, merchant_id: p.id, price_egp: price, delivery_days: days, condition: "new" });
            if (error) alert(error.message);
            else alert("تم إرسال عرض السعر للعميل ✓");
          };
        }

        const gross = (myComms || []).reduce((s, c) => s + Number(c.gross_amount_egp || 0), 0);
        const comm = (myComms || []).reduce((s, c) => s + Number(c.commission_amount_egp || 0), 0);
        const net = (myComms || []).reduce((s, c) => s + Number(c.seller_net_egp || 0), 0);
        document.getElementById("mp-sales").textContent = `${gross.toLocaleString()} ج.م`;
        document.getElementById("mp-comm").textContent = `${comm.toLocaleString()} ج.م`;
        document.getElementById("mp-net").textContent = `${net.toLocaleString()} ج.م`;

        const moEl = document.getElementById("mp-orders-list");
        if (moEl) {
          moEl.innerHTML = (myOrders || []).map((o) => `
            <div style="border:1px solid #e2e8f0;border-radius:10px;padding:12px;">
              <div style="display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:8px;">
                <strong>${window.escHtml(o.order_number)} • ${window.escHtml(o.shipping_address?.full_name || "")} (${window.escHtml(o.shipping_address?.governorate || "")})</strong>
                <strong style="color:#dc2626;">${Number(o.total_egp).toLocaleString()} ج.م</strong>
              </div>
              <div style="font-size:12px;color:#64748b;margin:6px 0;">${(o.order_items || []).map((it) => `${window.escHtml(it.product_name_ar)} × ${it.quantity}`).join("، ")}</div>
              <div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center;">
                <select id="mo-st-${o.id}" class="form-control" style="width:auto;">
                  ${["pending", "confirmed", "preparing", "shipped", "delivered", "cancelled"].map((st) => `<option value="${st}" ${o.status === st ? "selected" : ""}>${st}</option>`).join("")}
                </select>
                <select id="mo-del-${o.id}" class="form-control" style="width:auto;">
                  <option value="self_delivery" ${o.delivery_mode === "self_delivery" ? "selected" : ""}>توصيل ذاتي من التاجر</option>
                  <option value="shipping_company" ${o.delivery_mode === "shipping_company" ? "selected" : ""}>شركة شحن</option>
                </select>
                <input id="mo-trk-${o.id}" class="form-control" style="width:160px;" value="${window.escHtml(o.tracking_number || "")}" placeholder="رقم التتبع">
                <button class="btn btn-sm btn-navy" onclick="window.updMerchantOrder('${o.id}')">تحديث الطلب</button>
              </div>
            </div>`).join("") || `<p style="font-size:13px;color:#64748b;">لا توجد طلبات لمتجرك بعد.</p>`;

          window.updMerchantOrder = async (id) => {
            await db.from("orders").update({
              status: document.getElementById(`mo-st-${id}`).value,
              delivery_mode: document.getElementById(`mo-del-${id}`).value,
              tracking_number: document.getElementById(`mo-trk-${id}`).value.trim() || null,
            }).eq("id", id);
            alert("تم تحديث حالة الطلب ✓");
            loadPortal();
          };
        }

        document.getElementById("mp-products-body").innerHTML =
          (myProds || [])
            .map(
              (pr) => `<tr>
              <td><strong>${window.escHtml(pr.name_ar)}</strong></td>
              <td style="font-family:monospace;">${window.escHtml(pr.part_number)}</td>
              <td>${Number(pr.price_egp).toLocaleString()} ج.م</td>
              <td>${pr.stock_qty}</td>
              <td><span class="status-pill" style="background:${pr.approval_status === "approved" ? "#059669" : "#d97706"};">${pr.approval_status === "approved" ? "منشور" : "بانتظار موافقة الإدارة"}</span></td>
            </tr>`
            )
            .join("") || `<tr><td colspan="5">لا توجد منتجات بعد.</td></tr>`;

        document.getElementById("mp-add-product-form").onsubmit = async (e) => {
          e.preventDefault();
          const en = document.getElementById("mp-en").value.trim();
          const { error } = await db.from("products").insert({
            merchant_id: p.id,
            name_ar: document.getElementById("mp-ar").value.trim(),
            name_en: en,
            slug: `${en.toLowerCase().replace(/[^a-z0-9]+/g, "-")}-${Date.now().toString(36)}`,
            part_number: document.getElementById("mp-part").value.trim(),
            price_egp: Number(document.getElementById("mp-price").value),
            stock_qty: Number(document.getElementById("mp-stock").value),
            condition: document.getElementById("mp-cond").value,
            approval_status: "pending",
            is_published: false,
          });
          if (error) alert(error.message);
          else {
            e.target.reset();
            alert("تم إرسال المنتج للمراجعة من الإدارة ✓");
            loadPortal();
          }
        };
      }

      // 2. WORKSHOP, TECHNICIAN, CAR WASH, OIL & MOBILE DASHBOARD
      if (["workshop", "technician", "car_wash", "oil_tech", "mobile_tech"].includes(p.provider_type)) {
        document.getElementById("pp-workshop-sec").style.display = "flex";
        const { data: bks } = await db
          .from("service_bookings")
          .select("*, services(name_ar)")
          .or(`provider_id.eq.${p.id},and(provider_id.is.null,status.eq.new)`)
          .order("created_at", { ascending: false });

        const bkStatuses = {
          pending: "قيد الانتظار",
          accepted: "تم القبول",
          rejected: "مرفوض",
          in_progress: "جاري تنفيذ الخدمة",
          completed: "مكتمل",
          cancelled: "ملغي",
        };

        document.getElementById("wp-bookings-list").innerHTML =
          (bks || [])
            .map(
              (b) => `<div style="border:1px solid #e2e8f0;border-radius:12px;padding:12px;display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:10px;">
              <div>
                <strong>${window.escHtml(b.services?.name_ar || "صيانة")}</strong> — ${window.escHtml(b.car_info?.summary || "")}
                <div style="font-size:12px;color:#64748b;">${b.booking_date} ${b.booking_time} • ${window.escHtml(b.governorate)} • ${window.escHtml(b.phone)}</div>
                <div style="font-size:12px;color:#475569;">المكان: ${b.location_type === "home" ? "منزل العميل" : b.location_type === "roadside_location" ? "موقع السيارة" : "مركز الصيانة"} • ${Number(b.price_egp || 0).toLocaleString()} ج.م</div>
                ${b.invoice_number ? `<div style="font-size:12px;color:#059669;">فاتورة: ${window.escHtml(b.invoice_number)}</div>` : ""}
              </div>
              <div style="display:flex;gap:8px;align-items:center;flex-wrap:wrap;">
                ${!b.provider_id ? `<button class="btn btn-sm btn-primary" onclick="window.wpClaimBooking('${b.id}')">قبول الطلب</button>` : ""}
                <select class="form-control" style="width:auto;" onchange="window.wpUpdateBooking('${b.id}', this.value)">
                  ${Object.keys(bkStatuses).map((s) => `<option value="${s}" ${b.status === s ? "selected" : ""}>${bkStatuses[s]}</option>`).join("")}
                </select>
                <button class="btn btn-sm btn-outline" onclick="window.wpIssueInvoice('${b.id}')">🧾 فاتورة</button>
              </div>
            </div>`
            )
            .join("") || `<p style="font-size:13px;color:#64748b;">لا توجد حجوزات حالياً.</p>`;

        window.wpClaimBooking = async (id) => {
          const { error } = await db.rpc("provider_update_booking_status", { p_booking_id: id, p_new_status: "accepted" });
          if (error) alert(error.message);
          loadPortal();
        };
        window.wpUpdateBooking = async (id, status) => {
          const { error } = await db.rpc("provider_update_booking_status", { p_booking_id: id, p_new_status: status });
          if (error) alert(error.message);
          loadPortal();
        };
        window.wpIssueInvoice = async (id) => {
          const inv = "INV-" + Date.now().toString(36).toUpperCase();
          await db.from("service_bookings").update({ invoice_number: inv, status: "completed" }).eq("id", id);
          alert(`تم إصدار الفاتورة رقم ${inv} ✓`);
          loadPortal();
        };

        document.getElementById("wp-add-service-form").onsubmit = async (e) => {
          e.preventDefault();
          const { error } = await db.from("service_offerings").insert({
            provider_id: p.id,
            name_ar: document.getElementById("ws-ar").value.trim(),
            name_en: document.getElementById("ws-en").value.trim(),
            price_egp: Number(document.getElementById("ws-price").value),
            duration_minutes: Number(document.getElementById("ws-dur").value || 60),
          });
          if (error) alert(error.message);
          else {
            e.target.reset();
            alert("تمت إضافة الخدمة لملف الورشة ✓");
          }
        };
      }

      // 3. ROADSIDE PROVIDER DASHBOARD
      if (p.provider_type === "roadside") {
        document.getElementById("pp-roadside-sec").style.display = "flex";
        const { data: reqs } = await db
          .from("roadside_requests")
          .select("*")
          .or(`status.eq.requested,provider_id.eq.${p.id}`)
          .order("created_at", { ascending: false });

        document.getElementById("rp-requests-list").innerHTML =
          (reqs || [])
            .map(
              (r) => `<div style="border:1px solid #e2e8f0;border-radius:12px;padding:12px;display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:10px;">
              <div>
                <strong>${window.escHtml(r.request_number)} • ${window.escHtml(r.governorate)}</strong>
                <div style="font-size:12px;color:#475569;">📍 ${window.escHtml(r.location_text)} • 📞 ${window.escHtml(r.phone)}</div>
                <div style="font-size:12px;color:#64748b;">${window.escHtml(r.problem_description)}</div>
              </div>
              <div style="display:flex;gap:8px;align-items:center;">
                ${r.status === "requested"
                  ? `<button class="btn btn-sm btn-primary" onclick="window.rpAccept('${r.id}')">قبول الطلب</button>`
                  : `<select class="form-control" style="width:auto;" onchange="window.rpStatus('${r.id}', this.value)">
                      ${["accepted", "en_route", "arrived", "in_progress", "completed"].map((s) => `<option value="${s}" ${r.status === s ? "selected" : ""}>${s}</option>`).join("")}
                    </select>`}
              </div>
            </div>`
            )
            .join("") || `<p style="font-size:13px;color:#64748b;">لا توجد طلبات إنقاذ متاحة حالياً.</p>`;

        window.rpAccept = async (id) => {
          const price = Number(prompt("أدخل السعر المتفق عليه بالجنيه المصري (EGP):", "350") || 0);
          await db.from("roadside_requests").update({ provider_id: p.id, status: "accepted", agreed_price_egp: price, accepted_at: new Date().toISOString() }).eq("id", id);
          loadPortal();
        };
        window.rpStatus = async (id, status) => {
          await db.from("roadside_requests").update({ status, ...(status === "completed" ? { completed_at: new Date().toISOString() } : {}) }).eq("id", id);
          loadPortal();
        };
      }
    };

    document.getElementById("pp-register-form")?.addEventListener("submit", async (e) => {
      e.preventDefault();
      const msg = document.getElementById("pp-reg-msg");
      let docs = [];
      const docFile = document.getElementById("pp-doc")?.files?.[0];
      if (docFile) {
        const path = `${user.id}/${Date.now()}-${docFile.name.replace(/[^a-zA-Z0-9._-]/g, "_")}`;
        const { error: upErr } = await db.storage.from("provider-docs").upload(path, docFile);
        if (!upErr) docs.push(path);
      }
      const { error } = await db.from("provider_profiles").insert({
        user_id: user.id,
        provider_type: document.getElementById("pp-type").value,
        business_name: document.getElementById("pp-name").value.trim(),
        phone: document.getElementById("pp-phone").value.trim(),
        governorate: document.getElementById("pp-gov").value.trim(),
        city: document.getElementById("pp-city").value.trim(),
        address: document.getElementById("pp-addr").value.trim(),
        description_ar: document.getElementById("pp-desc").value.trim(),
        documents: docs,
        verification_status: "pending",
      });
      if (error) {
        msg.className = "alert alert-error";
        msg.style.display = "block";
        msg.textContent = error.message;
        return;
      }
      loadPortal();
    });

    loadPortal();
  });
})();
