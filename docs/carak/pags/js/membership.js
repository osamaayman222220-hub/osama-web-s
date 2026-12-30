// ============================================================================
// CARAK – كارك | Customer Membership Plans (Monthly / Yearly)
// ============================================================================

(function () {
  document.addEventListener("DOMContentLoaded", async () => {
    if (!document.getElementById("membership-page")) return;
    const db = window.carakDb;
    const grid = document.getElementById("membership-plans-grid");
    if (!db) {
      grid.innerHTML = `<div class="alert alert-warn">يرجى ربط SUPABASE_ANON_KEY في js/config.js لعرض باقات العضوية.</div>`;
      return;
    }

    let cycle = "monthly";
    const [{ data: plans }, settings, user] = await Promise.all([
      db.from("membership_plans").select("*").eq("is_active", true).order("sort_order"),
      window.getSiteSettings(),
      window.getCurrentUser(),
    ]);

    const loadStatus = async () => {
      const box = document.getElementById("my-membership-status");
      if (!user) return;
      const { data: mems } = await db
        .from("customer_memberships")
        .select("*, membership_plans(name_ar, features_ar)")
        .eq("user_id", user.id)
        .order("created_at", { ascending: false })
        .limit(1);
      const m = mems?.[0];
      if (!m) return;
      box.style.display = "block";
      box.innerHTML = `
        <div style="display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:10px;">
          <div>
            <strong>عضويتك الحالية: ${window.escHtml(m.membership_plans?.name_ar || "")} (${m.billing_cycle === "yearly" ? "سنوي" : m.billing_cycle === "quarterly" ? "ربع سنوي" : "شهري"})</strong>
            <div style="font-size:12px;color:#64748b;">الحالة: <span class="status-pill">${m.status}</span> • الاستخدامات المتبقية: <strong>${m.remaining_uses ?? 0}</strong> ${m.ends_at ? `• ينتهي: ${new Date(m.ends_at).toLocaleDateString("ar-EG")}` : ""}</div>
          </div>
          ${m.status === "active" ? `<button class="btn btn-sm btn-outline" style="color:#dc2626;" onclick="window.cancelMembership('${m.id}')">إلغاء الاشتراك</button>` : ""}
        </div>`;
    };
    window.cancelMembership = async (id) => {
      if (!confirm("إلغاء الاشتراك؟")) return;
      await db.from("customer_memberships").update({ status: "cancelled" }).eq("id", id);
      loadStatus();
    };
    loadStatus();

    const renderPlans = () => {
      grid.innerHTML = (plans || []).map((pl) => {
        const price = cycle === "yearly" ? pl.yearly_price_egp : cycle === "quarterly" ? (pl.quarterly_price_egp || Math.round(pl.monthly_price_egp * 3 * 0.9)) : pl.monthly_price_egp;
        const unitLabel = cycle === "yearly" ? "سنة" : cycle === "quarterly" ? "3 شهور" : "شهر";
        return `
        <div class="card" style="display:flex;flex-direction:column;justify-content:space-between;gap:14px;border:2px solid ${pl.slug === "gold" ? "#f59e0b" : "#e2e8f0"};">
          <div>
            <h2 style="margin:0 0 6px;">${window.escHtml(pl.name_ar)}</h2>
            <div style="font-size:26px;font-weight:900;color:#dc2626;">${Number(price).toLocaleString()} ج.م / ${unitLabel}</div>
            <div style="font-size:12px;color:#64748b;margin-top:4px;">الاستخدامات المشمولة: ${pl.included_uses_limit || 4} مرات</div>
            <ul style="margin:12px 0 0;padding-inline-start:18px;font-size:13px;color:#475569;line-height:1.8;">
              ${(pl.features_ar || []).map((f) => `<li>${window.escHtml(f)}</li>`).join("")}
            </ul>
          </div>
          <button class="btn btn-primary" onclick='window.chooseMemPlan(${JSON.stringify({ id: pl.id, name: pl.name_ar, price })})'>اشترك / جدد الآن</button>
        </div>`;
      }).join("");
    };

    document.querySelectorAll(".cycle-btn").forEach((b) => {
      b.addEventListener("click", () => {
        document.querySelectorAll(".cycle-btn").forEach((x) => { x.className = "btn btn-outline btn-sm cycle-btn"; });
        b.className = "btn btn-primary btn-sm cycle-btn";
        cycle = b.dataset.cycle;
        renderPlans();
      });
    });
    renderPlans();

    let chosen = null;
    window.chooseMemPlan = (pl) => {
      if (!user) { window.location.href = "login.html?redirect=membership.html"; return; }
      chosen = pl;
      document.getElementById("mem-plan-title").textContent = `طلب ${pl.name} (${pl.price} ج.م)`;
      const vc = settings?.vodafone_cash_number || "";
      const ip = settings?.instapay_address || "";
      document.getElementById("mem-transfer-info").innerHTML = (vc || ip)
        ? `بيانات التحويل: ${vc ? `فودافون كاش: <strong dir="ltr">${window.escHtml(vc)}</strong>` : ""} ${ip ? `• InstaPay: <strong dir="ltr">${window.escHtml(ip)}</strong>` : ""}`
        : `لم تضبط الإدارة أرقام التحويل بعد.`;
      document.getElementById("mem-checkout-box").style.display = "block";
      document.getElementById("mem-checkout-box").scrollIntoView({ behavior: "smooth" });
    };

    document.getElementById("mem-form")?.addEventListener("submit", async (e) => {
      e.preventDefault();
      if (!chosen || !user) return;
      const file = document.getElementById("mem-proof").files?.[0];
      if (!file || !["image/png", "image/jpeg", "image/webp"].includes(file.type) || file.size > 5 * 1024 * 1024) {
        alert("يرجى رفع صورة إيصال صالحة (حد أقصى 5 ميجابايت)."); return;
      }
      const path = `${user.id}/mem-${Date.now()}-${file.name.replace(/[^a-zA-Z0-9._-]/g, "_")}`;
      const { error: upErr } = await db.storage.from("payment-proofs").upload(path, file);
      if (upErr) { alert(upErr.message); return; }

      const { error } = await db.from("customer_memberships").insert({
        user_id: user.id,
        plan_id: chosen.id,
        billing_cycle: cycle,
        status: "pending_payment",
        amount_egp: chosen.price,
        payment_method: document.getElementById("mem-method").value,
        payment_reference: document.getElementById("mem-ref").value.trim(),
        proof_url: path,
      });
      if (error) { alert(error.message); return; }
      const msg = document.getElementById("mem-msg");
      msg.className = "alert alert-success"; msg.style.display = "block";
      msg.textContent = "تم إرسال طلب العضوية لمراجعة الإدارة ✓";
      e.target.reset();
      loadStatus();
    });
  });
})();
