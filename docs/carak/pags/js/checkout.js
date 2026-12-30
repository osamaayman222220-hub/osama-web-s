// ============================================================================
// CARAK – كارك | Secure Checkout (Coupons, Shipping, COD / Vodafone Cash / InstaPay)
// ============================================================================

(function () {
  document.addEventListener("DOMContentLoaded", async () => {
    const form = document.getElementById("checkout-form");
    if (!form) return;

    const db = window.carakDb;
    const locale = window.carakLayout.getLocale();
    const tr = window.CARAK_I18N[locale];
    const cart = window.carakLayout.getLocalCart();

    if (cart.length === 0) {
      window.location.href = "cart.html";
      return;
    }

    const user = await window.getCurrentUser();
    if (!user) {
      window.location.href = "login.html?redirect=checkout.html";
      return;
    }

    const settings = await window.getSiteSettings();
    const shippingRates = settings?.shipping_rates || { القاهرة: 60, الجيزة: 60, الإسكندرية: 80, أخرى: 100 };
    const govs = settings?.enabled_governorates || ["القاهرة", "الجيزة", "الإسكندرية", "القليوبية", "الدقهلية", "الشرقية"];

    const govSel = document.getElementById("co-gov");
    govSel.innerHTML = govs.map((g) => `<option value="${window.escHtml(g)}">${window.escHtml(g)}</option>`).join("");
    // the working area is Sharqia; keep it selected when the list has it
    if (govs.includes("الشرقية")) govSel.value = "الشرقية";

    let discountPercent = 0;
    let appliedCoupon = "";

    const subtotal = cart.reduce((s, i) => s + Number(i.product?.price_egp || 0) * Number(i.quantity || 1), 0);

    const updateTotals = () => {
      const gov = govSel.value;
      const shipping = Number(shippingRates[gov] ?? shippingRates["أخرى"] ?? 80);
      const discount = Math.round((subtotal * discountPercent) / 100);
      const total = Math.max(0, subtotal - discount + shipping);

      document.getElementById("co-subtotal").textContent = `${subtotal.toLocaleString()} ${tr.currency}`;
      document.getElementById("co-discount").textContent = `-${discount.toLocaleString()} ${tr.currency}`;
      document.getElementById("co-shipping").textContent = `${shipping.toLocaleString()} ${tr.currency}`;
      document.getElementById("co-total").textContent = `${total.toLocaleString()} ${tr.currency}`;
    };

    govSel.addEventListener("change", updateTotals);
    updateTotals();

    // Payment method reference toggle + target details from site_settings (NEVER use hardcoded fallback wallets)
    const vcNum = settings?.vodafone_cash_number || "";
    const ipAddr = settings?.instapay_address || "";
    const benef = settings?.payment_beneficiary_name || "";
    const instr = settings?.payment_instructions || "";
    document.querySelectorAll('input[name="payment_method"]').forEach((r) => {
      r.addEventListener("change", () => {
        const refBox = document.getElementById("co-ref-box");
        const targetEl = document.getElementById("co-transfer-target");
        if (r.value === "vodafone_cash") {
          refBox.style.display = "block";
          if (targetEl) {
            targetEl.innerHTML = vcNum
              ? `رقم التحويل فودافون كاش: <span dir="ltr">${window.escHtml(vcNum)}</span>${benef ? ` • المستفيد: ${window.escHtml(benef)}` : ""}${instr ? `<div style="font-weight:400;font-size:12px;margin-top:4px;">${window.escHtml(instr)}</div>` : ""}`
              : `<span style="color:#dc2626;">لم تقم الإدارة بإدخال رقم Vodafone Cash في الإعدادات بعد. يرجى اختيار الدفع عند الاستلام.</span>`;
          }
        } else if (r.value === "instapay") {
          refBox.style.display = "block";
          if (targetEl) {
            targetEl.innerHTML = ipAddr
              ? `عنوان التحويل InstaPay: <span dir="ltr">${window.escHtml(ipAddr)}</span>${benef ? ` • المستفيد: ${window.escHtml(benef)}` : ""}${instr ? `<div style="font-weight:400;font-size:12px;margin-top:4px;">${window.escHtml(instr)}</div>` : ""}`
              : `<span style="color:#dc2626;">لم تقم الإدارة بإدخال عنوان InstaPay في الإعدادات بعد. يرجى اختيار الدفع عند الاستلام.</span>`;
          }
        } else {
          refBox.style.display = "none";
        }
      });
    });

    // Apply coupon
    document.getElementById("apply-coupon-btn")?.addEventListener("click", async () => {
      const code = document.getElementById("co-coupon").value.trim();
      const msgEl = document.getElementById("coupon-msg");
      if (!code || !db) return;

      const { data: c } = await db.from("coupons").select("*").ilike("code", code).eq("is_active", true).maybeSingle();
      if (!c) {
        discountPercent = 0;
        appliedCoupon = "";
        msgEl.textContent = "كود الخصم غير صالح";
      } else if (subtotal < Number(c.min_order_egp)) {
        discountPercent = 0;
        msgEl.textContent = `الحد الأدنى للطلب ${c.min_order_egp} ج.م`;
      } else {
        discountPercent = Number(c.discount_percent);
        appliedCoupon = c.code;
        msgEl.textContent = `تم تطبيق خصم ${discountPercent}% ✓`;
      }
      updateTotals();
    });

    // Submit Order via PostgreSQL RPC create_secure_order
    let isSubmittingOrder = false;
    form.addEventListener("submit", async (e) => {
      e.preventDefault();
      if (isSubmittingOrder) return;
      isSubmittingOrder = true;
      const submitBtn = form.querySelector('button[type="submit"]');
      if (submitBtn) submitBtn.disabled = true;
      const errBox = document.getElementById("co-error");
      errBox.style.display = "none";

      const resetSubmit = () => {
        isSubmittingOrder = false;
        if (submitBtn) submitBtn.disabled = false;
      };

      const paymentMethod = document.querySelector('input[name="payment_method"]:checked')?.value || "cod";
      const paymentRef = document.getElementById("co-payment-ref").value.trim();
      const proofFile = document.getElementById("co-proof-file")?.files?.[0];

      if ((paymentMethod === "vodafone_cash" || paymentMethod === "instapay") && !paymentRef && !proofFile) {
        errBox.textContent = "يرجى إدخال رقم العملية المرجعي أو رفع صورة إثبات التحويل.";
        errBox.style.display = "block";
        resetSubmit();
        return;
      }

      let proofUrl = null;
      if (proofFile) {
        if (!["image/png", "image/jpeg", "image/webp"].includes(proofFile.type) || proofFile.size > 5 * 1024 * 1024) {
          errBox.textContent = "صيغة الصورة يجب أن تكون PNG/JPG/WEBP وبحد أقصى 5 ميجابايت.";
          errBox.style.display = "block";
          resetSubmit();
          return;
        }
        const path = `${user.id}/${Date.now()}-${proofFile.name.replace(/[^a-zA-Z0-9._-]/g, "_")}`;
        const { error: upErr } = await db.storage.from("payment-proofs").upload(path, proofFile);
        if (upErr) {
          errBox.textContent = "تعذر رفع صورة التحويل: " + upErr.message;
          errBox.style.display = "block";
          resetSubmit();
          return;
        }
        proofUrl = path;
      }

      const activeCar = window.carakLayout.getActiveCar();
      const itemsPayload = cart.map((c) => ({ product_id: c.product_id, quantity: c.quantity }));
      const { error } = await db.rpc("create_secure_order", {
        p_user_id: user.id,
        p_items: itemsPayload,
        p_shipping_address: {
          full_name: document.getElementById("co-name").value.trim(),
          phone: document.getElementById("co-phone").value.trim(),
          governorate: govSel.value,
          city: document.getElementById("co-city").value.trim(),
          street_address: document.getElementById("co-street").value.trim(),
        },
        p_payment_method: paymentMethod,
        p_payment_reference: paymentRef || null,
        p_coupon_code: appliedCoupon || null,
        p_payment_proof_url: proofUrl,
        p_vehicle_id: activeCar?.db_id || null,
      });

      if (error) {
        errBox.textContent = error.message;
        errBox.style.display = "block";
        resetSubmit();
        return;
      }

      window.carakLayout.setLocalCart([]);
      window.location.href = "orders.html";
    });
  });
})();
