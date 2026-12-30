// ============================================================================
// CARAK – كارك | CARAK SMART GARAGE (Vehicles, Maintenance Logs & Reminders)
// ============================================================================

(function () {
  document.addEventListener("DOMContentLoaded", async () => {
    if (!document.getElementById("smart-garage-page")) return;
    const db = window.carakDb;
    if (!db) return;

    const user = await window.getCurrentUser();
    if (!user) {
      window.location.href = "login.html?redirect=garage.html";
      return;
    }

    const [{ data: brands }, { data: models }] = await Promise.all([
      db.from("car_brands").select("*").order("name_ar"),
      db.from("car_models").select("*").order("name_ar"),
    ]);

    const brandSel = document.getElementById("sg-brand");
    const modelSel = document.getElementById("sg-model");
    brandSel.innerHTML = `<option value="">ماركة السيارة</option>` + (brands || []).map((b) => `<option value="${b.id}">${window.escHtml(b.name_ar)}</option>`).join("");
    brandSel.addEventListener("change", () => {
      const f = (models || []).filter((m) => m.car_brand_id === brandSel.value);
      modelSel.innerHTML = `<option value="">الموديل</option>` + f.map((m) => `<option value="${m.id}">${window.escHtml(m.name_ar)}</option>`).join("");
    });

    const loadGarage = async () => {
      const [{ data: vehicles }, { data: logs }, { data: reminders }] = await Promise.all([
        db.from("customer_vehicles").select("*").eq("user_id", user.id).order("created_at", { ascending: false }),
        db.from("vehicle_maintenance_logs").select("*").eq("user_id", user.id).order("service_date", { ascending: false }),
        db.from("vehicle_reminders").select("*").eq("user_id", user.id).eq("is_completed", false).order("due_date"),
      ]);

      const wrap = document.getElementById("sg-vehicles-list");
      if (!vehicles || !vehicles.length) {
        wrap.innerHTML = `<div class="card" style="text-align:center;color:#64748b;">لم تضف أي سيارة في الجراج الذكي بعد.</div>`;
        return;
      }

      wrap.innerHTML = vehicles
        .map((v) => {
          const vLogs = (logs || []).filter((l) => l.vehicle_id === v.id);
          const vRem = (reminders || []).filter((r) => r.vehicle_id === v.id);
          return `
          <div class="card">
            <div style="display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:10px;border-bottom:1px solid #e2e8f0;padding-bottom:12px;margin-bottom:14px;">
              <div>
                <h2 style="margin:0;font-size:20px;">🚗 ${window.escHtml(v.brand_name)} ${window.escHtml(v.model_name)} (${v.year})</h2>
                <div style="font-size:12px;color:#64748b;margin-top:4px;">
                  المحرك: ${window.escHtml(v.engine_type)} • العداد: ${Number(v.mileage_km).toLocaleString()} كم
                  ${v.vin_number ? ` • الشاسيه: <code>${window.escHtml(v.vin_number)}</code>` : ""}
                  ${v.next_service_date ? ` • الصيانة القادمة: <strong style="color:#dc2626;">${v.next_service_date}</strong>` : ""}
                </div>
              </div>
              <div style="display:flex;gap:8px;flex-wrap:wrap;">
                <button class="btn btn-sm ${v.is_active ? "btn-primary" : "btn-navy"}" onclick='window.activateGarageCar(${JSON.stringify({ db_id: v.id, car_brand_id: v.car_brand_id, car_model_id: v.car_model_id, year: v.year, engine_type: v.engine_type, label: `${v.brand_name} ${v.model_name}` })})'>
                  ${v.is_active ? "✓ السيارة النشطة" : "تفعيل للبحث الذكي"}
                </button>
                <a href="products.html?carBrand=${encodeURIComponent(v.car_brand_id || "")}&carModel=${encodeURIComponent(v.car_model_id || "")}" class="btn btn-sm btn-outline">🔍 القطع المتوافقة</a>
              </div>
            </div>

            <div style="display:grid;grid-template-columns:1fr 1fr;gap:16px;">
              <div>
                <h3 style="margin:0 0 8px;font-size:15px;">🛠️ سجل الصيانة والإصلاحات</h3>
                ${vLogs.map((l) => `<div style="font-size:12px;padding:6px 0;border-bottom:1px dashed #e2e8f0;"><strong>${window.escHtml(l.title)}</strong> (${l.service_date}) — ${l.cost_egp} ج.م</div>`).join("") || `<p style="font-size:12px;color:#94a3b8;">لا توجد سجلات صيانة.</p>`}
                <form onsubmit="window.addMaintLog(event, '${v.id}')" style="display:flex;gap:6px;margin-top:8px;flex-wrap:wrap;">
                  <input id="ml-title-${v.id}" required class="form-control" style="flex:1;min-width:140px;" placeholder="مثال: تغيير زيت وفلتر">
                  <input id="ml-cost-${v.id}" type="number" min="0" class="form-control" style="width:90px;" placeholder="التكلفة">
                  <button type="submit" class="btn btn-sm btn-navy">+ تسجيل</button>
                </form>
              </div>
              <div>
                <h3 style="margin:0 0 8px;font-size:15px;">⏰ تنبيهات الصيانة القادمة</h3>
                ${vRem.map((r) => `<div style="font-size:12px;padding:6px 0;border-bottom:1px dashed #e2e8f0;display:flex;justify-content:space-between;"><span>${window.escHtml(r.title)} (${r.due_date || ""})</span><button class="btn btn-sm btn-outline" onclick="window.doneReminder('${r.id}')">تم ✓</button></div>`).join("") || `<p style="font-size:12px;color:#94a3b8;">لا توجد تنبيهات نشطة.</p>`}
                <form onsubmit="window.addMaintReminder(event, '${v.id}')" style="display:flex;gap:6px;margin-top:8px;flex-wrap:wrap;">
                  <input id="mr-title-${v.id}" required class="form-control" style="flex:1;min-width:140px;" placeholder="تذكير (تغيير تيل / زيت)">
                  <input id="mr-date-${v.id}" type="date" required class="form-control" style="width:140px;">
                  <button type="submit" class="btn btn-sm btn-outline">+ تذكير</button>
                </form>
              </div>
            </div>
          </div>`;
        })
        .join("");
    };

    window.activateGarageCar = async (carObj) => {
      await db.from("customer_vehicles").update({ is_active: false }).eq("user_id", user.id);
      await db.from("customer_vehicles").update({ is_active: true }).eq("id", carObj.db_id);
      localStorage.setItem("carak_active_car", JSON.stringify(carObj));
      window.carakLayout.updateHeaderBadges();
      loadGarage();
    };

    window.addMaintLog = async (e, vId) => {
      e.preventDefault();
      await db.from("vehicle_maintenance_logs").insert({
        vehicle_id: vId,
        user_id: user.id,
        service_type: "maintenance",
        title: document.getElementById(`ml-title-${vId}`).value.trim(),
        cost_egp: Number(document.getElementById(`ml-cost-${vId}`).value || 0),
      });
      loadGarage();
    };

    window.addMaintReminder = async (e, vId) => {
      e.preventDefault();
      await db.from("vehicle_reminders").insert({
        vehicle_id: vId,
        user_id: user.id,
        reminder_type: "periodic",
        title: document.getElementById(`mr-title-${vId}`).value.trim(),
        due_date: document.getElementById(`mr-date-${vId}`).value,
      });
      loadGarage();
    };

    window.doneReminder = async (id) => {
      await db.from("vehicle_reminders").update({ is_completed: true }).eq("id", id);
      loadGarage();
    };

    document.getElementById("sg-add-car-form")?.addEventListener("submit", async (e) => {
      e.preventDefault();
      const b = (brands || []).find((x) => x.id === brandSel.value);
      const m = (models || []).find((x) => x.id === modelSel.value);
      const { error } = await db.from("customer_vehicles").insert({
        user_id: user.id,
        car_brand_id: brandSel.value || null,
        car_model_id: modelSel.value || null,
        brand_name: b?.name_ar || "",
        model_name: m?.name_ar || "",
        year: Number(document.getElementById("sg-year").value),
        engine_type: document.getElementById("sg-engine").value.trim(),
        mileage_km: Number(document.getElementById("sg-mileage").value || 0),
        vin_number: document.getElementById("sg-vin").value.trim() || null,
        next_service_date: document.getElementById("sg-next-date").value || null,
      });
      if (error) alert(error.message);
      else {
        e.target.reset();
        loadGarage();
      }
    });

    loadGarage();
  });
})();
