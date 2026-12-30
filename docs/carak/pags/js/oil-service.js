// ============================================================================
// CARAK – كارك | CARAK Oil Service at Home / Center
// ============================================================================

(function () {
  document.addEventListener("DOMContentLoaded", async () => {
    if (!document.getElementById("oil-page")) return;
    const db = window.carakDb;
    const msg = document.getElementById("oil-msg");
    if (!db) {
      msg.className = "alert alert-warn"; msg.style.display = "block";
      msg.textContent = "يرجى ربط SUPABASE_ANON_KEY في js/config.js لتفعيل حجز تغيير الزيت.";
      return;
    }

    const [{ data: oils }, { data: techs }] = await Promise.all([
      db.from("oil_catalog").select("*").eq("is_active", true).order("oil_price_egp"),
      db.from("provider_profiles").select("id, business_name, governorate").in("provider_type", ["oil_tech", "technician", "workshop"]).eq("verification_status", "approved"),
    ]);

    const oilSel = document.getElementById("oil-select");
    const techSel = document.getElementById("oil-tech");
    const modeSel = document.getElementById("oil-mode");

    if (oils && oils.length) {
      oilSel.innerHTML = `<option value="">اختر نوع الزيت ودرجة اللزوجة</option>` + oils.map((o) => `<option value="${o.id}">${window.escHtml(o.name_ar)} (${o.viscosity})</option>`).join("");
    }
    if (techs && techs.length) {
      techSel.innerHTML = `<option value="">اختيار فني متخصص (اختياري)</option>` + techs.map((t) => `<option value="${t.id}">${window.escHtml(t.business_name)} (${window.escHtml(t.governorate)})</option>`).join("");
    }

    const updateBreakdown = () => {
      const o = (oils || []).find((x) => x.id === oilSel.value);
      const isHome = modeSel.value === "home";
      const oilP = o ? Number(o.oil_price_egp) : 0;
      const fltP = o ? Number(o.filter_price_egp) : 0;
      const labP = o ? Number(o.labor_price_egp) : 0;
      const trvP = o && isHome ? Number(o.home_visit_fee_egp) : 0;
      document.getElementById("ob-oil").textContent = `${oilP.toLocaleString()} ج.م`;
      document.getElementById("ob-filter").textContent = `${fltP.toLocaleString()} ج.م`;
      document.getElementById("ob-labor").textContent = `${labP.toLocaleString()} ج.م`;
      document.getElementById("ob-travel").textContent = `${trvP.toLocaleString()} ج.م`;
      document.getElementById("ob-total").textContent = `${(oilP + fltP + labP + trvP).toLocaleString()} ج.م`;
    };
    oilSel.addEventListener("change", updateBreakdown);
    modeSel.addEventListener("change", updateBreakdown);

    document.getElementById("oil-form")?.addEventListener("submit", async (e) => {
      e.preventDefault();
      const user = await window.getCurrentUser();
      if (!user) { window.location.href = "login.html?redirect=oil-service.html"; return; }
      const { error } = await db.rpc("book_oil_service_secure", {
        p_oil_id: oilSel.value,
        p_provider_id: techSel.value || null,
        p_location_type: modeSel.value,
        p_car_info: { summary: `${document.getElementById("oil-brand").value.trim()} ${document.getElementById("oil-model").value.trim()} (${document.getElementById("oil-year").value})` },
        p_booking_date: document.getElementById("oil-date").value,
        p_booking_time: document.getElementById("oil-time").value,
        p_governorate: document.getElementById("oil-gov").value.trim(),
        p_address_details: document.getElementById("oil-addr").value.trim(),
        p_phone: document.getElementById("oil-phone").value.trim(),
        p_filter_type: document.getElementById("oil-filter").value,
      });
      if (error) {
        msg.className = "alert alert-error"; msg.style.display = "block"; msg.textContent = error.message; return;
      }
      msg.className = "alert alert-success"; msg.style.display = "block";
      msg.textContent = "تم تسجيل حجز تغيير الزيت بنجاح ✓ يمكنك المتابعة من حسابك.";
      e.target.reset();
      updateBreakdown();
    });
  });
})();
