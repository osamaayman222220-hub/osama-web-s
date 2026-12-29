// ============================================================================
// CARAK – كارك | CARAK Wash Booking & Providers
// ============================================================================

(function () {
  document.addEventListener("DOMContentLoaded", async () => {
    if (!document.getElementById("wash-page")) return;
    const db = window.carakDb;
    const msg = document.getElementById("wash-msg");
    if (!db) {
      msg.className = "alert alert-warn"; msg.style.display = "block";
      msg.textContent = "يرجى ربط SUPABASE_ANON_KEY في js/config.js لتفعيل حجز المغسلة.";
      return;
    }

    const [{ data: washes }, { data: srvs }] = await Promise.all([
      db.from("provider_profiles").select("*").eq("provider_type", "car_wash").eq("verification_status", "approved").eq("is_active", true),
      db.from("services").select("id").eq("is_active", true).limit(1),
    ]);

    const provSel = document.getElementById("ws-provider");
    const listEl = document.getElementById("wash-providers-list");
    if (washes && washes.length) {
      provSel.innerHTML = `<option value="">اختيار المغسلة المعتمدة</option>` + washes.map((w) => `<option value="${w.id}">${window.escHtml(w.business_name)} (${window.escHtml(w.governorate)})</option>`).join("");
      listEl.innerHTML = washes.map((w) => `
        <div style="border:1px solid #e2e8f0;border-radius:10px;padding:12px;">
          <strong>🚿 ${window.escHtml(w.business_name)}</strong>
          <div style="font-size:12px;color:#64748b;">📍 ${window.escHtml(w.governorate)} - ${window.escHtml(w.city)} • ${window.escHtml(w.working_hours || "")}</div>
        </div>`).join("");
    } else {
      listEl.innerHTML = `<p style="font-size:13px;color:#64748b;">لا توجد مغاسل مسجلة معتمدة بعد — يصل طلبك للإدارة للمتابعة.</p>`;
    }

    document.getElementById("wash-form")?.addEventListener("submit", async (e) => {
      e.preventDefault();
      const user = await window.getCurrentUser();
      if (!user) { window.location.href = "login.html?redirect=wash.html"; return; }

      const srvId = srvs?.[0]?.id;
      if (!srvId) {
        msg.className = "alert alert-error"; msg.style.display = "block";
        msg.textContent = "لا توجد خدمات مفعلة في قاعدة البيانات بعد.";
        return;
      }

      const washType = document.getElementById("ws-type").value;
      const mode = document.getElementById("ws-mode").value;
      const { error } = await db.from("service_bookings").insert({
        user_id: user.id,
        service_id: srvId,
        provider_id: provSel.value || null,
        service_category: "wash",
        location_type: mode,
        car_info: { summary: document.getElementById("ws-car").value.trim() },
        booking_details: { wash_type: washType, mode },
        booking_date: document.getElementById("ws-date").value,
        booking_time: document.getElementById("ws-time").value,
        governorate: document.getElementById("ws-gov").value.trim(),
        address_details: document.getElementById("ws-addr").value.trim(),
        phone: document.getElementById("ws-phone").value.trim(),
        price_egp: 0,
        status: "pending",
      });

      if (error) {
        msg.className = "alert alert-error"; msg.style.display = "block"; msg.textContent = error.message; return;
      }
      msg.className = "alert alert-success"; msg.style.display = "block";
      msg.textContent = "تم تسجيل حجز الغسيل بنجاح ✓ يمكنك متابعته من حسابك.";
      e.target.reset();
    });
  });
})();
