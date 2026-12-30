// ============================================================================
// CARAK – كارك | CARAK Mobile Services at Home
// ============================================================================

(function () {
  document.addEventListener("DOMContentLoaded", async () => {
    if (!document.getElementById("mobile-services-page")) return;
    const db = window.carakDb;
    const msg = document.getElementById("mob-msg");
    if (!db) {
      msg.className = "alert alert-warn"; msg.style.display = "block";
      msg.textContent = "يرجى ربط SUPABASE_ANON_KEY في js/config.js لتفعيل الخدمات المتنقلة.";
      return;
    }

    const user = await window.getCurrentUser();
    const { data: srvs } = await db.from("services").select("id").eq("is_active", true).limit(1);

    let lat = null, lng = null;
    document.getElementById("mob-gps-btn")?.addEventListener("click", () => {
      if (!navigator.geolocation) return;
      navigator.geolocation.getCurrentPosition((pos) => {
        lat = pos.coords.latitude.toFixed(6);
        lng = pos.coords.longitude.toFixed(6);
        document.getElementById("mob-addr").value += ` (GPS: ${lat}, ${lng})`;
      });
    });

    const loadMyMobile = async () => {
      const list = document.getElementById("mob-list");
      if (!user) return;
      const { data } = await db
        .from("service_bookings")
        .select("*, provider_profiles(business_name, phone)")
        .eq("user_id", user.id)
        .eq("service_category", "mobile")
        .order("created_at", { ascending: false });
      list.innerHTML = (data || []).map((b) => `
        <div style="border:1px solid #e2e8f0;border-radius:10px;padding:12px;">
          <div style="display:flex;justify-content:space-between;align-items:center;">
            <strong>${window.escHtml(b.booking_details?.mobile_type || "خدمة متنقلة")}</strong>
            <span class="status-pill">${b.status}</span>
          </div>
          <div style="font-size:12px;color:#64748b;margin-top:4px;">${b.booking_date} ${b.booking_time} • ${window.escHtml(b.address_details || "")}</div>
          ${b.provider_profiles ? `<div style="font-size:12px;color:#059669;margin-top:4px;">الفني: ${window.escHtml(b.provider_profiles.business_name)} (${window.escHtml(b.provider_profiles.phone)})</div>` : ""}
        </div>`).join("") || `<p style="font-size:13px;color:#64748b;">لا توجد طلبات خدمات متنقلة بعد.</p>`;
    };
    loadMyMobile();

    document.getElementById("mob-form")?.addEventListener("submit", async (e) => {
      e.preventDefault();
      if (!user) { window.location.href = "login.html?redirect=mobile-services.html"; return; }
      const srvId = srvs?.[0]?.id;
      if (!srvId) { alert("لا توجد خدمات مفعلة."); return; }

      const { error } = await db.from("service_bookings").insert({
        user_id: user.id,
        service_id: srvId,
        service_category: "mobile",
        location_type: "home",
        car_info: { summary: document.getElementById("mob-car").value.trim() },
        booking_details: { mobile_type: document.getElementById("mob-type").value, lat, lng },
        booking_date: document.getElementById("mob-date").value,
        booking_time: document.getElementById("mob-time").value,
        governorate: document.getElementById("mob-gov").value.trim(),
        address_details: document.getElementById("mob-addr").value.trim(),
        phone: document.getElementById("mob-phone").value.trim(),
        notes: document.getElementById("mob-notes").value.trim(),
        price_egp: 0,
        status: "pending",
      });
      if (error) {
        msg.className = "alert alert-error"; msg.style.display = "block"; msg.textContent = error.message; return;
      }
      msg.className = "alert alert-success"; msg.style.display = "block";
      msg.textContent = "تم إرسال طلب الخدمة المتنقلة بنجاح ✓";
      e.target.reset();
      loadMyMobile();
    });
  });
})();
