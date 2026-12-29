// ============================================================================
// CARAK – كارك | Partner Subscriptions & Plans
// ============================================================================

(function () {
  document.addEventListener("DOMContentLoaded", async () => {
    if (!document.getElementById("subscriptions-page")) return;
    const db = window.carakDb;
    if (!db) {
      const g = document.getElementById("plans-grid");
      if (g) g.innerHTML = `<div class="alert alert-warn">يرجى ربط SUPABASE_ANON_KEY في js/config.js لعرض باقات الاشتراك.</div>`;
      return;
    }

    const [{ data: plans }, settings] = await Promise.all([
      db.from("subscription_plans").select("*").eq("is_active", true).order("sort_order"),
      window.getSiteSettings(),
    ]);

    const grid = document.getElementById("plans-grid");
    grid.innerHTML = (plans || []).map((pl) => `
      <div class="card" style="display:flex;flex-direction:column;justify-content:space-between;gap:14px;border:2px solid ${pl.slug === "pro" ? "#dc2626" : "#e2e8f0"};">
        <div>
          <h2 style="margin:0 0 6px;">${window.escHtml(pl.name_ar)}</h2>
          <div style="font-size:28px;font-weight:900;color:#dc2626;">${pl.price_egp > 0 ? `${Number(pl.price_egp).toLocaleString()} ج.م / ${pl.duration_days} يوم` : "مجاناً"}</div>
          <ul style="margin:12px 0 0;padding-inline-start:18px;font-size:13px;color:#475569;line-height:1.8;">
            ${(pl.features_ar || []).map((f) => `<li>${window.escHtml(f)}</li>`).join("")}
          </ul>
        </div>
        <button class="btn btn-primary" onclick='window.selectSubPlan(${JSON.stringify({ id: pl.id, name: pl.name_ar, price: pl.price_egp })})'>اشترك الآن</button>
      </div>`).join("") || `<div class="card">لا توجد باقات متاحة حالياً.</div>`;

    let selectedPlan = null;
    window.selectSubPlan = async (pl) => {
      const user = await window.getCurrentUser();
      if (!user) { window.location.href = "login.html?redirect=subscriptions.html"; return; }
      const { data: prov } = await db.from("provider_profiles").select("id").eq("user_id", user.id).maybeSingle();
      if (!prov) { alert("يرجى تسجيل حساب تاجر أو ورشة أولاً من بوابة الشركاء."); window.location.href = "provider-portal.html"; return; }

      if (Number(pl.price) === 0) {
        await db.from("partner_subscriptions").insert({
          provider_id: prov.id, plan_id: pl.id, status: "active", amount_egp: 0,
          starts_at: new Date().toISOString(), ends_at: new Date(Date.now() + 30 * 86400000).toISOString(),
        });
        alert("تم تفعيل الباقة المجانية بنجاح ✓");
        return;
      }

      selectedPlan = { ...pl, providerId: prov.id, userId: user.id };
      document.getElementById("sub-plan-title").textContent = `الاشتراك في ${pl.name} (${pl.price} ج.م)`;
      const vc = settings?.vodafone_cash_number || "";
      const ip = settings?.instapay_address || "";
      document.getElementById("sub-transfer-info").innerHTML = (vc || ip)
        ? `بيانات التحويل: ${vc ? `فودافون كاش: <strong dir="ltr">${window.escHtml(vc)}</strong>` : ""} ${ip ? `• InstaPay: <strong dir="ltr">${window.escHtml(ip)}</strong>` : ""}`
        : `لم تضبط الإدارة أرقام التحويل بعد.`;
      document.getElementById("sub-checkout-box").style.display = "block";
      document.getElementById("sub-checkout-box").scrollIntoView({ behavior: "smooth" });
    };

    document.getElementById("sub-form")?.addEventListener("submit", async (e) => {
      e.preventDefault();
      if (!selectedPlan) return;
      const file = document.getElementById("sub-proof").files?.[0];
      if (!file || !["image/png", "image/jpeg", "image/webp"].includes(file.type) || file.size > 5 * 1024 * 1024) {
        alert("يرجى رفع صورة إيصال صالحة (حد أقصى 5 ميجابايت)."); return;
      }
      const path = `${selectedPlan.userId}/sub-${Date.now()}-${file.name.replace(/[^a-zA-Z0-9._-]/g, "_")}`;
      const { error: upErr } = await db.storage.from("payment-proofs").upload(path, file);
      if (upErr) { alert(upErr.message); return; }

      const { error } = await db.from("partner_subscriptions").insert({
        provider_id: selectedPlan.providerId,
        plan_id: selectedPlan.id,
        status: "pending_payment",
        payment_method: document.getElementById("sub-method").value,
        amount_egp: selectedPlan.price,
        payment_reference: document.getElementById("sub-ref").value.trim(),
        proof_url: path,
      });
      if (error) { alert(error.message); return; }
      const msg = document.getElementById("sub-msg");
      msg.className = "alert alert-success"; msg.style.display = "block";
      msg.textContent = "تم إرسال طلب الاشتراك وإثبات التحويل لمراجعة الإدارة ✓";
      e.target.reset();
    });
  });
})();
