// ============================================================================
// CARAK – كارك | Search by Part Photo & Merchant Quote Comparison
// ============================================================================

(function () {
  document.addEventListener("DOMContentLoaded", async () => {
    if (!document.getElementById("part-search-page")) return;
    const db = window.carakDb;
    if (!db) {
      const msg = document.getElementById("ps-msg");
      if (msg) { msg.className = "alert alert-warn"; msg.style.display = "block"; msg.textContent = "يرجى ربط SUPABASE_ANON_KEY في js/config.js لتفعيل البحث بالصورة وعروض التجار."; }
      return;
    }

    const user = await window.getCurrentUser();
    const [{ data: brands }, { data: models }] = await Promise.all([
      db.from("car_brands").select("*").order("name_ar"),
      db.from("car_models").select("*").order("name_ar"),
    ]);

    const bSel = document.getElementById("ps-brand");
    const mSel = document.getElementById("ps-model");
    if (bSel) {
      bSel.innerHTML = `<option value="">ماركة السيارة</option>` + (brands || []).map((b) => `<option value="${b.id}">${window.escHtml(b.name_ar)}</option>`).join("");
      bSel.addEventListener("change", () => {
        const f = (models || []).filter((m) => m.car_brand_id === bSel.value);
        mSel.innerHTML = `<option value="">موديل السيارة</option>` + f.map((m) => `<option value="${m.id}">${window.escHtml(m.name_ar)}</option>`).join("");
      });
    }

    const loadMyRequests = async () => {
      const list = document.getElementById("ps-requests-list");
      if (!user) return;
      const { data: reqs } = await db
        .from("part_quote_requests")
        .select("*, car_brands(name_ar), car_models(name_ar), part_quotes(*, provider_profiles(business_name, phone, rating_avg, verification_status))")
        .eq("user_id", user.id)
        .order("created_at", { ascending: false });

      if (!reqs || !reqs.length) {
        list.innerHTML = `<p style="font-size:13px;color:#64748b;">لا توجد طلبات بحث بالصورة بعد.</p>`;
        return;
      }

      list.innerHTML = reqs.map((r) => {
        const quotes = (r.part_quotes || []).sort((a, b) => Number(a.price_egp) - Number(b.price_egp));
        return `
        <div style="border:1px solid #e2e8f0;border-radius:12px;padding:14px;">
          <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:8px;">
            <strong>${window.escHtml(r.request_number)} • ${window.escHtml(r.car_brands?.name_ar || "")} ${window.escHtml(r.car_models?.name_ar || "")} ${r.car_year || ""}</strong>
            <span class="status-pill">${r.status}</span>
          </div>
          <div style="font-size:12px;color:#475569;margin-bottom:8px;">${window.escHtml(r.description || "بدون وصف إضافي")}</div>
          ${quotes.length ? `
            <div style="font-size:12px;">
              <strong>مقارنة عروض التجار (${quotes.length}):</strong>
              <div style="display:flex;flex-direction:column;gap:6px;margin-top:6px;">
                ${quotes.map((q) => `
                  <div style="background:#f8fafc;border:1px solid #e2e8f0;border-radius:8px;padding:8px;display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:6px;">
                    <div>
                      <strong>${window.escHtml(q.provider_profiles?.business_name || "تاجر معتمد")}</strong>
                      <span style="color:#f59e0b;"> ★ ${Number(q.provider_profiles?.rating_avg || 0).toFixed(1)}</span>
                      <div style="color:#64748b;">الحالة: ${q.condition} • التوصيل: ${q.delivery_days} يوم • ${window.escHtml(q.warranty_text || "")}</div>
                    </div>
                    <div style="display:flex;align-items:center;gap:8px;">
                      <strong style="color:#dc2626;font-size:14px;">${Number(q.price_egp).toLocaleString()} ج.م</strong>
                      ${r.status !== "accepted" ? `<button class="btn btn-sm btn-primary" onclick="window.acceptPartQuote('${r.id}', '${q.id}')">قبول العرض</button>` : q.status === "accepted" ? `<span class="status-pill" style="background:#059669;">مقبول ✓</span>` : ""}
                    </div>
                  </div>`).join("")}
              </div>
            </div>` : `<div style="font-size:12px;color:#94a3b8;">بانتظار عروض الأسعار من التجار المعتمدين...</div>`}
        </div>`;
      }).join("");
    };

    window.acceptPartQuote = async (reqId, quoteId) => {
      await db.from("part_quotes").update({ status: "accepted" }).eq("id", quoteId);
      await db.from("part_quote_requests").update({ status: "accepted", accepted_quote_id: quoteId }).eq("id", reqId);
      alert("تم قبول عرض السعر ✓");
      loadMyRequests();
    };

    document.getElementById("part-photo-form")?.addEventListener("submit", async (e) => {
      e.preventDefault();
      if (!user) { window.location.href = "login.html?redirect=part-search.html"; return; }
      const msg = document.getElementById("ps-msg");
      const file = document.getElementById("ps-photo").files?.[0];
      if (!file || !["image/png", "image/jpeg", "image/webp"].includes(file.type) || file.size > 5 * 1024 * 1024) {
        msg.className = "alert alert-error"; msg.style.display = "block";
        msg.textContent = "يرجى اختيار صورة (PNG/JPG/WEBP) بحد أقصى 5 ميجابايت.";
        return;
      }
      const path = `${user.id}/${Date.now()}-${file.name.replace(/[^a-zA-Z0-9._-]/g, "_")}`;
      const { error: upErr } = await db.storage.from("part-requests").upload(path, file);
      if (upErr) {
        msg.className = "alert alert-error"; msg.style.display = "block"; msg.textContent = upErr.message; return;
      }
      let audioPath = null;
      const audioFile = document.getElementById("ps-audio")?.files?.[0];
      if (audioFile) {
        if (audioFile.size > 10 * 1024 * 1024) {
          msg.className = "alert alert-error"; msg.style.display = "block";
          msg.textContent = "حجم التسجيل الصوتي يجب أن لا يتجاوز 10 ميجابايت.";
          return;
        }
        const aPath = `${user.id}/audio-${Date.now()}-${audioFile.name.replace(/[^a-zA-Z0-9._-]/g, "_")}`;
        const { error: aErr } = await db.storage.from("part-requests").upload(aPath, audioFile);
        if (!aErr) audioPath = aPath;
      }

      const reqNum = "PQ-" + Date.now().toString(36).toUpperCase();
      const { error } = await db.from("part_quote_requests").insert({
        request_number: reqNum,
        user_id: user.id,
        car_brand_id: bSel.value || null,
        car_model_id: mSel.value || null,
        car_year: Number(document.getElementById("ps-year").value || 0) || null,
        governorate: document.getElementById("ps-gov")?.value.trim() || null,
        city: document.getElementById("ps-city")?.value.trim() || null,
        description: document.getElementById("ps-desc").value.trim(),
        photo_path: path,
        audio_path: audioPath,
        status: "open",
      });
      if (error) {
        msg.className = "alert alert-error"; msg.style.display = "block"; msg.textContent = error.message; return;
      }
      msg.className = "alert alert-success"; msg.style.display = "block";
      msg.textContent = `تم إرسال طلبك رقم ${reqNum} للتجار المعتمدين بنجاح ✓`;
      e.target.reset();
      loadMyRequests();
    });

    loadMyRequests();
  });
})();
