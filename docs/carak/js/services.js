// ============================================================================
// CARAK – كارك | Car Services & Online Booking
// ============================================================================

(function () {
  document.addEventListener("DOMContentLoaded", async () => {
    const grid = document.getElementById("services-page-grid");
    if (!grid) return;

    const db = window.carakDb;
    const locale = window.carakLayout.getLocale();
    const tr = window.CARAK_I18N[locale];
    if (!db) return;

    const [{ data: services }, { data: workshops }] = await Promise.all([
      db.from("services").select("*").eq("is_active", true),
      db.from("provider_profiles").select("*, service_offerings(*)").in("provider_type", ["workshop", "technician"]).eq("verification_status", "approved").eq("is_active", true),
    ]);
    const list = services || [];
    const wsList = workshops || [];

    const renderWorkshops = (filterGov = "") => {
      const wsGrid = document.getElementById("workshops-grid");
      if (!wsGrid) return;
      const filtered = wsList.filter((w) => !filterGov || (w.governorate || "").includes(filterGov));
      wsGrid.innerHTML = filtered.length
        ? filtered.map((w) => `
          <div class="card" style="display:flex;flex-direction:column;gap:10px;justify-content:space-between;">
            <div>
              <div style="display:flex;justify-content:space-between;align-items:center;">
                <h3 style="margin:0;font-size:17px;">${window.escHtml(w.business_name)}</h3>
                <span class="status-pill" style="background:#059669;">✓ موثق</span>
              </div>
              <div style="font-size:12px;color:#64748b;margin-top:4px;">📍 ${window.escHtml(w.governorate)} - ${window.escHtml(w.city)} • ${window.escHtml(w.working_hours || "")}</div>
              <p style="font-size:13px;color:#475569;margin:8px 0;">${window.escHtml(w.description_ar || "")}</p>
              ${(w.service_offerings || []).length ? `<div style="font-size:12px;display:flex;flex-direction:column;gap:4px;"><strong>الخدمات المتاحة:</strong>${w.service_offerings.slice(0, 4).map((o) => `<div style="display:flex;justify-content:space-between;"><span>• ${window.escHtml(o.name_ar)}</span><strong>${o.price_egp > 0 ? `${o.price_egp} ج.م` : "حسب الفحص"}</strong></div>`).join("")}</div>` : ""}
            </div>
            <button type="button" class="btn btn-navy btn-sm" onclick="window.openBookingModal('${list[0]?.id || ""}', '${window.escHtml(w.business_name)}', ${w.service_offerings?.[0]?.price_egp || 200}, '${w.id}')">حجز موعد بالورشة</button>
          </div>`).join("")
        : `<div class="card" style="grid-column:1/-1;text-align:center;color:#64748b;">لا توجد ورش مسجلة مطابقة حالياً.</div>`;
    };
    renderWorkshops();
    document.getElementById("ws-filter-gov")?.addEventListener("input", (e) => renderWorkshops(e.target.value.trim()));

    grid.innerHTML = list
      .map(
        (s) => `
      <div class="service-card-light">
        ${s.image_url ? `<img loading="lazy" decoding="async" src="${window.escHtml(s.image_url)}" style="width:100%;height:180px;object-fit:cover;">` : ""}
        <div style="padding:20px;display:flex;flex-direction:column;gap:10px;flex:1;justify-content:space-between;">
          <div>
            <div style="display:flex;justify-content:space-between;align-items:center;">
              <h3 style="margin:0;font-size:18px;"><a href="service-details.html?slug=${encodeURIComponent(s.slug)}">${window.escHtml(locale === "ar" ? s.name_ar : s.name_en)}</a></h3>
              <span class="badge-discount">${Number(s.price_egp).toLocaleString()} ${tr.currency}</span>
            </div>
            <p style="font-size:13px;color:#475569;">${window.escHtml(locale === "ar" ? s.description_ar : s.description_en)}</p>
          </div>
          <div style="display:flex;justify-content:space-between;align-items:center;border-top:1px solid #f1f5f9;padding-top:12px;">
            <span style="font-size:12px;color:#64748b;">⏱️ ${s.duration_minutes} ${locale === "ar" ? "دقيقة" : "mins"}</span>
            <button type="button" class="btn btn-navy btn-sm" onclick="window.openBookingModal('${s.id}', '${window.escHtml(s.name_ar)}', ${s.price_egp})">${tr.bookService}</button>
          </div>
        </div>
      </div>`
      )
      .join("");

    const modal = document.getElementById("booking-modal");
    let selectedServiceId = null;
    let selectedServicePrice = 0;
    let selectedProviderId = null;

    window.openBookingModal = async (id, name, price, providerId = null) => {
      const user = await window.getCurrentUser();
      if (!user) {
        window.location.href = "login.html?redirect=services.html";
        return;
      }
      selectedServiceId = id;
      selectedServicePrice = price;
      selectedProviderId = providerId;
      document.getElementById("booking-modal-title").textContent = `${name} (${price} ج.م)`;
      const activeCar = window.carakLayout.getActiveCar();
      if (activeCar) {
        document.getElementById("bk-car").value = `${activeCar.label} (${activeCar.year})`;
      }
      modal.classList.add("open");
    };

    document.getElementById("close-booking-modal")?.addEventListener("click", () => modal.classList.remove("open"));

    document.getElementById("booking-form")?.addEventListener("submit", async (e) => {
      e.preventDefault();
      const user = await window.getCurrentUser();
      if (!user || !selectedServiceId) return;

      const problemImgs = [];
      const files = document.getElementById("bk-images")?.files || [];
      for (let i = 0; i < files.length; i++) {
        if (!["image/png", "image/jpeg", "image/webp"].includes(files[i].type) || files[i].size > 5 * 1024 * 1024) {
          alert("يرجى اختيار صور PNG/JPG/WEBP فقط وبحد أقصى 5 ميجابايت.");
          return;
        }
        const path = `${user.id}/${Date.now()}-${files[i].name.replace(/[^a-zA-Z0-9._-]/g, "_")}`;
        const { error: upErr } = await db.storage.from("booking-images").upload(path, files[i]);
        if (!upErr) problemImgs.push(path);
      }

      const { error } = await db.rpc("book_service_secure", {
        p_service_id: selectedServiceId,
        p_provider_id: selectedProviderId || null,
        p_location_type: document.getElementById("bk-location-type")?.value || "workshop",
        p_car_info: { summary: document.getElementById("bk-car").value.trim() },
        p_booking_date: document.getElementById("bk-date").value,
        p_booking_time: document.getElementById("bk-time").value,
        p_governorate: document.getElementById("bk-gov").value.trim(),
        p_address_details: document.getElementById("bk-address").value.trim(),
        p_phone: document.getElementById("bk-phone").value.trim(),
        p_notes: document.getElementById("bk-notes").value.trim(),
        p_problem_images: problemImgs,
      });

      if (error) {
        alert(error.message);
        return;
      }
      modal.classList.remove("open");
      alert("تم تسجيل حجزك بنجاح! سيتواصل معك فريق كارك لتأكيد الموعد.");
    });
  });
})();
