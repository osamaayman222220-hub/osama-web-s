// ============================================================================
// CARAK – كارك | Roadside Assistance System
// ============================================================================

(function () {
  const TYPE_LABELS = {
    tow_truck: "طلب ونش إنقاذ",
    car_transport: "نقل سيارة",
    tire_change: "تغيير إطار",
    battery_jump: "شحن بطارية",
    fuel_delivery: "توصيل وقود",
    emergency: "عطل طارئ",
  };
  const STATUS_LABELS = {
    pending: "قيد الانتظار (تم الإرسال للإدارة)",
    searching: "جاري البحث عن مزود",
    assigned: "تم تعيين مزود خدمة",
    requested: "تم الإرسال (بانتظار مزود)",
    accepted: "تم قبول الطلب",
    en_route: "المزود في الطريق",
    arrived: "وصل للموقع",
    in_progress: "جاري التنفيذ",
    completed: "مكتمل",
    cancelled: "ملغي",
    no_provider: "لا يوجد مزود متاح حالياً",
  };

  document.addEventListener("DOMContentLoaded", async () => {
    if (!document.getElementById("roadside-page")) return;
    const db = window.carakDb;
    if (!db) {
      const msg = document.getElementById("rs-msg");
      if (msg) { msg.className = "alert alert-warn"; msg.style.display = "block"; msg.textContent = "يرجى ربط SUPABASE_ANON_KEY في js/config.js لتفعيل إرسال ومتابعة طلبات الطوارئ."; }
      return;
    }

    const user = await window.getCurrentUser();

    document.getElementById("rs-gps-btn")?.addEventListener("click", () => {
      const st = document.getElementById("rs-gps-status");
      if (!navigator.geolocation) {
        st.textContent = "المتصفح لا يدعم تحديد الموقع.";
        return;
      }
      st.textContent = "جاري تحديد الإحداثيات...";
      navigator.geolocation.getCurrentPosition(
        (pos) => {
          document.getElementById("rs-lat").value = pos.coords.latitude.toFixed(6);
          document.getElementById("rs-lng").value = pos.coords.longitude.toFixed(6);
          st.textContent = `تم التقاط الإحداثيات: ${pos.coords.latitude.toFixed(4)}, ${pos.coords.longitude.toFixed(4)}`;
        },
        () => {
          st.textContent = "تعذر الحصول على الموقع، يرجى كتابة العنوان يدوياً.";
        }
      );
    });

    const loadMyRequests = async () => {
      const list = document.getElementById("rs-requests-list");
      if (!user) return;
      const { data } = await db
        .from("roadside_requests")
        .select("*, provider_profiles(business_name, phone, address)")
        .eq("user_id", user.id)
        .order("created_at", { ascending: false });

      if (!data || !data.length) {
        list.innerHTML = `<p style="font-size:13px;color:#64748b;">لا توجد طلبات إنقاذ سابقة.</p>`;
        return;
      }

      list.innerHTML = data
        .map(
          (r) => `
        <div style="border:1px solid #e2e8f0;border-radius:12px;padding:14px;">
          <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:6px;">
            <strong>${window.escHtml(r.request_number)} • ${TYPE_LABELS[r.service_type] || r.service_type}</strong>
            <span class="status-pill">${STATUS_LABELS[r.status] || r.status}</span>
          </div>
          <div style="font-size:12px;color:#475569;">📍 ${window.escHtml(r.governorate)} - ${window.escHtml(r.location_text)}</div>
          <div style="font-size:12px;color:#64748b;margin-top:4px;">${window.escHtml(r.problem_description)}</div>
          ${r.provider_profiles ? `
            <div class="alert alert-success" style="margin-top:8px;margin-bottom:0;padding:8px 12px;font-size:12px;">
              <strong>مقدم الخدمة:</strong> ${window.escHtml(r.provider_profiles.business_name)} •
              <span dir="ltr">${window.escHtml(r.provider_profiles.phone)}</span>
              ${Number(r.agreed_price_egp) > 0 ? ` • السعر المتفق عليه: <strong>${r.agreed_price_egp} ج.م</strong>` : ""}
            </div>` : ""}
          ${r.status === "completed" && !r.rating ? `
            <div style="margin-top:8px;display:flex;gap:8px;">
              <select id="rs-rate-${r.id}" class="form-control" style="width:auto;">
                <option value="5">5 نجوم</option><option value="4">4 نجوم</option><option value="3">3 نجوم</option><option value="2">نجمتان</option><option value="1">نجمة</option>
              </select>
              <button class="btn btn-sm btn-navy" onclick="window.rateRoadside('${r.id}')">تقييم الخدمة</button>
            </div>` : ""}
        </div>`
        )
        .join("");
    };

    window.rateRoadside = async (id) => {
      const rating = Number(document.getElementById(`rs-rate-${id}`).value);
      await db.from("roadside_requests").update({ rating }).eq("id", id);
      loadMyRequests();
    };

    document.getElementById("roadside-form")?.addEventListener("submit", async (e) => {
      e.preventDefault();
      if (!user) {
        window.location.href = "login.html?redirect=roadside.html";
        return;
      }
      const msg = document.getElementById("rs-msg");
      const photos = [];
      const files = document.getElementById("rs-photos")?.files || [];
      for (let i = 0; i < files.length; i++) {
        if (!["image/png", "image/jpeg", "image/webp"].includes(files[i].type) || files[i].size > 5 * 1024 * 1024) {
          msg.className = "alert alert-error"; msg.style.display = "block";
          msg.textContent = "صيغة الصور يجب أن تكون PNG/JPG/WEBP وبحد أقصى 5 ميجابايت.";
          return;
        }
        const path = `${user.id}/sos-${Date.now()}-${files[i].name.replace(/[^a-zA-Z0-9._-]/g, "_")}`;
        const { error: upErr } = await db.storage.from("booking-images").upload(path, files[i]);
        if (!upErr) photos.push(path);
      }

      const reqNum = "RS-" + Date.now().toString(36).toUpperCase();
      const { error } = await db.from("roadside_requests").insert({
        request_number: reqNum,
        user_id: user.id,
        service_type: document.getElementById("rs-type").value,
        governorate: document.getElementById("rs-gov").value,
        location_text: document.getElementById("rs-location").value.trim(),
        latitude: document.getElementById("rs-lat").value ? Number(document.getElementById("rs-lat").value) : null,
        longitude: document.getElementById("rs-lng").value ? Number(document.getElementById("rs-lng").value) : null,
        car_info: { summary: document.getElementById("rs-car")?.value.trim() || "" },
        photos,
        phone: document.getElementById("rs-phone").value.trim(),
        problem_description: document.getElementById("rs-desc").value.trim(),
        status: "pending",
      });
      if (error) {
        msg.className = "alert alert-error";
        msg.style.display = "block";
        msg.textContent = error.message;
        return;
      }
      msg.className = "alert alert-success";
      msg.style.display = "block";
      msg.textContent = `تم إرسال طلب الإنقاذ رقم ${reqNum} بنجاح!`;
      e.target.reset();
      loadMyRequests();
    });

    loadMyRequests();
  });
})();
