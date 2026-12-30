// ============================================================================
// CARAK – كارك | Authentication, Customer Account, Cars, Addresses & Orders
// ============================================================================

(function () {
  document.addEventListener("DOMContentLoaded", async () => {
    const db = window.carakDb;
    const locale = window.carakLayout.getLocale();
    const tr = window.CARAK_I18N[locale];

    // =========================================================
    // 1. LOGIN PAGE
    // =========================================================
    const loginForm = document.getElementById("login-form");
    if (loginForm) {
      loginForm.addEventListener("submit", async (e) => {
        e.preventDefault();
        const errBox = document.getElementById("auth-error");
        errBox.style.display = "none";
        if (!db) {
          errBox.textContent = "يرجى ضبط مفاتيح Supabase في js/config.js";
          errBox.style.display = "block";
          return;
        }
        const email    = document.getElementById("login-email").value.trim();
        const password = document.getElementById("login-password").value;
        const { error } = await db.auth.signInWithPassword({ email, password });
        if (error) {
          errBox.textContent = error.message;
          errBox.style.display = "block";
          return;
        }
        const params = new URLSearchParams(window.location.search);
        window.location.href = params.get("redirect") || "account.html";
      });

      // Link to forgot password
      const forgotLink = document.getElementById("forgot-link");
      if (!forgotLink) {
        const link = document.createElement("div");
        link.style.cssText = "text-align:center;margin-top:12px;font-size:13px;";
        link.innerHTML = '<a href="forgot-password.html" style="color:#dc2626;">نسيت كلمة المرور؟</a>';
        loginForm.after(link);
      }
    }

    // =========================================================
    // 2. REGISTER PAGE (Customer / Technician / Workshop)
    // =========================================================
    const regForm = document.getElementById("register-form");
    if (regForm) {
      const typeInput = document.getElementById("reg-account-type");
      const custFields = document.getElementById("reg-customer-fields");
      const techFields = document.getElementById("reg-tech-fields");
      const wsFields = document.getElementById("reg-workshop-fields");
      const nameLbl = document.getElementById("lbl-reg-name");

      document.querySelectorAll(".reg-type-btn").forEach((btn) => {
        btn.addEventListener("click", () => {
          document.querySelectorAll(".reg-type-btn").forEach((b) => {
            b.className = "btn btn-outline reg-type-btn";
          });
          btn.className = "btn btn-primary reg-type-btn";
          const t = btn.dataset.type;
          typeInput.value = t;
          if (custFields) custFields.style.display = t === "customer" ? "block" : "none";
          if (techFields) techFields.style.display = t === "technician" ? "flex" : "none";
          if (wsFields) wsFields.style.display = t === "workshop" ? "flex" : "none";
          if (nameLbl) nameLbl.textContent = t === "workshop" ? "اسم المسؤول عن الورشة *" : "الاسم بالكامل *";
        });
      });

      regForm.addEventListener("submit", async (e) => {
        e.preventDefault();
        const errBox = document.getElementById("auth-error");
        const okBox = document.getElementById("auth-success");
        errBox.style.display = "none";
        if (okBox) okBox.style.display = "none";
        if (!db) {
          errBox.textContent = "يرجى ضبط مفاتيح Supabase في js/config.js";
          errBox.style.display = "block";
          return;
        }
        const accType  = typeInput?.value || "customer";
        const fullName = document.getElementById("reg-name").value.trim();
        const phone    = document.getElementById("reg-phone").value.trim();
        const email    = document.getElementById("reg-email").value.trim();
        const password = document.getElementById("reg-password").value;
        const gov      = document.getElementById("reg-gov")?.value.trim() || "القاهرة";
        const city     = document.getElementById("reg-city")?.value.trim() || "";

        const { data, error } = await db.auth.signUp({
          email,
          password,
          options: { data: { full_name: fullName, account_type: accType } },
        });
        if (error) {
          errBox.textContent = error.message;
          errBox.style.display = "block";
          return;
        }

        if (data.user) {
          let avatarUrl = null;
          const avatarFile = document.getElementById("reg-avatar")?.files?.[0];
          if (avatarFile && data.session) {
            const path = `${data.user.id}/${Date.now()}-${avatarFile.name.replace(/[^a-zA-Z0-9._-]/g, "_")}`;
            const { error: avErr } = await db.storage.from("avatars").upload(path, avatarFile);
            if (!avErr) avatarUrl = db.storage.from("avatars").getPublicUrl(path).data.publicUrl;
          }

          const addrText = document.getElementById("reg-address")?.value.trim();
          const savedAddrs = addrText ? [{ id: `addr-${Date.now()}`, label: "العنوان الرئيسي", gov, city, street: addrText, zip: "" }] : [];

          await db.from("profiles").update({
            full_name: fullName,
            phone,
            avatar_url: avatarUrl,
            ...(savedAddrs.length ? { saved_addresses: savedAddrs } : {}),
          }).eq("id", data.user.id);

          if (accType === "technician") {
            let docs = [];
            const certFile = document.getElementById("tech-certs")?.files?.[0];
            if (certFile && data.session) {
              const cPath = `${data.user.id}/cert-${Date.now()}-${certFile.name.replace(/[^a-zA-Z0-9._-]/g, "_")}`;
              const { error: cErr } = await db.storage.from("provider-docs").upload(cPath, certFile);
              if (!cErr) docs.push(cPath);
            }
            const specs = (document.getElementById("tech-specialties")?.value || "").split(/[،,]/).map((s) => s.trim()).filter(Boolean);
            const areas = (document.getElementById("tech-areas")?.value || "").split(/[،,]/).map((s) => s.trim()).filter(Boolean);
            await db.from("provider_profiles").insert({
              user_id: data.user.id,
              provider_type: "technician",
              business_name: fullName,
              phone,
              governorate: gov,
              city,
              address: areas.join(" - ") || city,
              specialties: specs,
              experience_years: Number(document.getElementById("tech-exp")?.value || 0),
              home_service: document.getElementById("tech-home-srv")?.checked || false,
              covered_areas: areas,
              description_ar: document.getElementById("tech-bio")?.value.trim() || "",
              avatar_url: avatarUrl,
              documents: docs,
              verification_status: "pending",
            });
          } else if (accType === "workshop") {
            const wsName = document.getElementById("ws-name")?.value.trim() || fullName;
            const wsSrvs = (document.getElementById("ws-services")?.value || "").split(/[،,]/).map((s) => s.trim()).filter(Boolean);
            await db.from("provider_profiles").insert({
              user_id: data.user.id,
              provider_type: "workshop",
              business_name: wsName,
              manager_name: document.getElementById("ws-manager")?.value.trim() || fullName,
              phone,
              governorate: gov,
              city,
              address: document.getElementById("ws-address")?.value.trim() || city,
              working_hours: document.getElementById("ws-hours")?.value.trim() || "9 ص - 9 م",
              specialties: wsSrvs,
              description_ar: document.getElementById("ws-desc")?.value.trim() || "",
              avatar_url: avatarUrl,
              verification_status: "pending",
            });
          }
        }

        if (!data.session && okBox) {
          okBox.style.display = "block";
          okBox.textContent = "تم إنشاء الحساب! إذا كان تأكيد البريد مفعلاً في إعدادات Supabase، يرجى تعطيل Confirm Email من لوحة Supabase أو تسجيل الدخول بعد التفعيل.";
          return;
        }
        window.location.href = accType === "customer" ? "account.html" : "provider-portal.html";
      });
    }

    // =========================================================
    // 3. ACCOUNT PAGE
    // =========================================================
    const accountSection = document.getElementById("account-page");
    if (accountSection) {
      const user = await window.getCurrentUser();
      if (!user) {
        window.location.href = "login.html?redirect=account.html";
        return;
      }

      document.getElementById("logout-btn")?.addEventListener("click", async () => {
        await db.auth.signOut();
        window.location.href = "index.html";
      });

      const { data: profile } = await db.from("profiles").select("*").eq("id", user.id).maybeSingle();
      if (profile) {
        document.getElementById("prof-email").value = user.email || "";
        document.getElementById("prof-name").value  = profile.full_name || "";
        document.getElementById("prof-phone").value = profile.phone || "";
        const avImg = document.getElementById("prof-avatar-img");
        if (avImg && profile.avatar_url) avImg.src = profile.avatar_url;
      }

      document.getElementById("prof-avatar-input")?.addEventListener("change", async (e) => {
        const f = e.target.files?.[0];
        if (!f) return;
        if (!["image/png", "image/jpeg", "image/webp"].includes(f.type) || f.size > 5 * 1024 * 1024) {
          alert("صيغة الصورة يجب أن تكون PNG/JPG/WEBP وبحد أقصى 5 ميجابايت.");
          return;
        }
        const path = `${user.id}/${Date.now()}-${f.name.replace(/[^a-zA-Z0-9._-]/g, "_")}`;
        const { error: upErr } = await db.storage.from("avatars").upload(path, f);
        if (upErr) { alert(upErr.message); return; }
        const url = db.storage.from("avatars").getPublicUrl(path).data.publicUrl;
        await db.from("profiles").update({ avatar_url: url }).eq("id", user.id);
        document.getElementById("prof-avatar-img").src = url;
        alert("تم تحديث الصورة الشخصية ✓");
      });

      // --- Customer Service Bookings ---
      const loadCustomerBookings = async () => {
        const bkListEl = document.getElementById("account-bookings-list");
        if (!bkListEl) return;
        const { data: myBookings } = await db
          .from("service_bookings")
          .select("*, services(name_ar), provider_profiles(business_name)")
          .eq("user_id", user.id)
          .order("created_at", { ascending: false });
        bkListEl.innerHTML = (myBookings || []).length
          ? myBookings.map((b) => `
            <div style="border:1px solid #e2e8f0;border-radius:10px;padding:12px;display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:8px;">
              <div>
                <strong>${window.escHtml(b.services?.name_ar || "خدمة صيانة")}</strong>
                ${b.provider_profiles ? `<span style="font-size:12px;color:#0284c7;"> • ${window.escHtml(b.provider_profiles.business_name)}</span>` : ""}
                <div style="font-size:12px;color:#64748b;">${b.booking_date} ${b.booking_time} • ${window.escHtml(b.car_info?.summary || "")}</div>
              </div>
              <div style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;">
                <span class="status-pill">${b.status}</span>
                <strong>${Number(b.price_egp || 0).toLocaleString()} ج.م</strong>
                ${["pending", "accepted", "confirmed"].includes(b.status) ? `<button type="button" class="btn btn-sm btn-outline" style="color:#dc2626;" onclick="window.cancelMyBooking('${b.id}')">إلغاء</button>` : ""}
                ${b.status === "completed" ? `<button type="button" class="btn btn-sm btn-navy" onclick="window.rateCompletedBooking('${b.id}', '${b.provider_id || ""}')">★ تقييم</button>` : ""}
              </div>
            </div>`).join("")
          : `<p style="font-size:13px;color:#64748b;">لا توجد حجوزات صيانة سابقة.</p>`;
      };

      window.cancelMyBooking = async (id) => {
        if (!confirm("هل تريد إلغاء هذا الحجز؟")) return;
        const { error } = await db.rpc("cancel_own_booking", { p_booking_id: id });
        if (error) alert(error.message);
        else loadCustomerBookings();
      };

      window.rateCompletedBooking = async (bookingId, providerId) => {
        const rating = Number(prompt("أدخل التقييم من 1 إلى 5 نجوم:", "5"));
        if (!rating || rating < 1 || rating > 5) return;
        const comment = prompt("اكتب تعليقك حول الخدمة:") || "خدمة ممتازة";
        const { error } = await db.from("reviews").insert({
          user_id: user.id,
          booking_id: bookingId,
          provider_id: providerId || null,
          rating,
          comment: comment.trim(),
        });
        if (error) alert(error.message);
        else alert("شكراً لتقييمك! ✓");
      };

      await loadCustomerBookings();

      // --- Profile Update ---
      document.getElementById("profile-form")?.addEventListener("submit", async (e) => {
        e.preventDefault();
        await db.from("profiles").update({
          full_name: document.getElementById("prof-name").value.trim(),
          phone:     document.getElementById("prof-phone").value.trim(),
        }).eq("id", user.id);
        alert(locale === "ar" ? "تم حفظ البيانات بنجاح ✓" : "Profile updated ✓");
      });

      // --- Change Password ---
      document.getElementById("change-password-form")?.addEventListener("submit", async (e) => {
        e.preventDefault();
        const pwMsg = document.getElementById("pw-msg");
        const newPw = document.getElementById("new-password").value;
        const confirm = document.getElementById("confirm-password").value;

        if (newPw !== confirm) {
          pwMsg.style.cssText = "display:block;background:#fef2f2;color:#dc2626;border:1px solid #fca5a5;padding:12px;border-radius:8px;";
          pwMsg.textContent = "كلمتا المرور غير متطابقتين.";
          return;
        }
        if (newPw.length < 6) {
          pwMsg.style.cssText = "display:block;background:#fef2f2;color:#dc2626;border:1px solid #fca5a5;padding:12px;border-radius:8px;";
          pwMsg.textContent = "كلمة المرور يجب أن تكون 6 أحرف على الأقل.";
          return;
        }

        const { error } = await db.auth.updateUser({ password: newPw });
        if (error) {
          pwMsg.style.cssText = "display:block;background:#fef2f2;color:#dc2626;border:1px solid #fca5a5;padding:12px;border-radius:8px;";
          pwMsg.textContent = error.message;
        } else {
          pwMsg.style.cssText = "display:block;background:#ecfdf5;color:#059669;border:1px solid #a7f3d0;padding:12px;border-radius:8px;";
          pwMsg.textContent = "تم تغيير كلمة المرور بنجاح ✓";
          document.getElementById("change-password-form").reset();
        }
      });

      // --- Notifications ---
      await loadNotifications(db, user.id, locale);

      document.getElementById("mark-all-read-btn")?.addEventListener("click", async () => {
        await db.from("notifications")
          .update({ is_read: true })
          .eq("user_id", user.id)
          .eq("is_read", false);
        loadNotifications(db, user.id, locale);
      });

      // --- Addresses ---
      let savedAddresses = Array.isArray(profile?.saved_addresses) ? profile.saved_addresses : [];
      renderAddresses(savedAddresses, db, user.id);

      document.getElementById("add-address-form")?.addEventListener("submit", async (e) => {
        e.preventDefault();
        const addrObj = {
          id:     `addr-${Date.now()}`,
          label:  document.getElementById("addr-label").value.trim(),
          gov:    document.getElementById("addr-gov").value,
          city:   document.getElementById("addr-city").value.trim(),
          street: document.getElementById("addr-street").value.trim(),
          zip:    document.getElementById("addr-zip").value.trim(),
        };
        savedAddresses = [...savedAddresses, addrObj];
        await db.from("profiles").update({ saved_addresses: savedAddresses }).eq("id", user.id);
        renderAddresses(savedAddresses, db, user.id);
        e.target.reset();
      });

      window.deleteAddress = async (addrId) => {
        if (!confirm("حذف هذا العنوان؟")) return;
        savedAddresses = savedAddresses.filter(a => a.id !== addrId);
        await db.from("profiles").update({ saved_addresses: savedAddresses }).eq("id", user.id);
        renderAddresses(savedAddresses, db, user.id);
      };

      // --- My Cars ---
      const [{ data: carBrands }, { data: carModels }] = await Promise.all([
        db.from("car_brands").select("*").order("name_ar"),
        db.from("car_models").select("*").order("name_ar"),
      ]);

      const brandSel = document.getElementById("car-brand-select");
      const modelSel = document.getElementById("car-model-select");
      if (brandSel && carBrands) {
        brandSel.innerHTML =
          `<option value="">${locale === "ar" ? "ماركة السيارة" : "Car Brand"}</option>` +
          carBrands.map(b => `<option value="${b.id}">${window.escHtml(locale === "ar" ? b.name_ar : b.name_en)}</option>`).join("");

        brandSel.addEventListener("change", () => {
          const models = (carModels || []).filter(m => m.car_brand_id === brandSel.value);
          modelSel.innerHTML =
            `<option value="">${locale === "ar" ? "الموديل" : "Model"}</option>` +
            models.map(m => `<option value="${m.id}">${window.escHtml(locale === "ar" ? m.name_ar : m.name_en)}</option>`).join("");
        });
      }

      let savedCars = Array.isArray(profile?.saved_cars) ? profile.saved_cars : [];
      let activeCar = profile?.active_car || null;
      renderSavedCars(savedCars, activeCar);

      window.selectMyCar = async (carId) => {
        const found = savedCars.find(c => c.id === carId);
        if (!found) return;
        activeCar = found;
        localStorage.setItem("carak_active_car", JSON.stringify(found));
        await db.from("profiles").update({ active_car: found }).eq("id", user.id);
        renderSavedCars(savedCars, activeCar);
        window.carakLayout.updateHeaderBadges();
      };

      window.deleteMyCar = async (carId) => {
        if (!confirm("إزالة السيارة؟")) return;
        savedCars = savedCars.filter(c => c.id !== carId);
        if (activeCar?.id === carId) {
          activeCar = savedCars[0] || null;
          localStorage.setItem("carak_active_car", JSON.stringify(activeCar));
        }
        await db.from("profiles").update({ saved_cars: savedCars, active_car: activeCar }).eq("id", user.id);
        renderSavedCars(savedCars, activeCar);
        window.carakLayout.updateHeaderBadges();
      };

      document.getElementById("add-car-form")?.addEventListener("submit", async (e) => {
        e.preventDefault();
        const bId = brandSel.value;
        const mId = modelSel.value;
        const yr  = Number(document.getElementById("car-year-input").value || 2022);
        const eng = document.getElementById("car-engine-input").value || "1600cc";
        const b   = (carBrands || []).find(x => x.id === bId);
        const m   = (carModels || []).find(x => x.id === mId);
        const carObj = {
          id:            `${bId}-${mId}-${yr}`,
          car_brand_id:  bId,
          car_model_id:  mId,
          year:          yr,
          engine_type:   eng,
          label:         `${b?.name_ar || ""} ${m?.name_ar || ""}`.trim(),
        };
        savedCars = [...savedCars.filter(x => x.id !== carObj.id), carObj];
        activeCar = carObj;
        localStorage.setItem("carak_active_car", JSON.stringify(carObj));
        await db.from("profiles").update({ saved_cars: savedCars, active_car: carObj }).eq("id", user.id);
        renderSavedCars(savedCars, activeCar);
        window.carakLayout.updateHeaderBadges();
      });
    }

    // =========================================================
    // 4. ORDERS HISTORY PAGE
    // =========================================================
    const ordersContainer = document.getElementById("orders-list");
    if (ordersContainer) {
      const user = await window.getCurrentUser();
      if (!user) {
        window.location.href = "login.html?redirect=orders.html";
        return;
      }
      const { data: orders } = await db
        .from("orders")
        .select("*, order_items(*, products(slug)), order_status_history(*)")
        .eq("user_id", user.id)
        .order("created_at", { ascending: false });

      window.requestOrderReturn = async (orderId, total) => {
        const reason = prompt(locale === "ar" ? "اذكر سبب طلب المرتجع / الاسترداد:" : "Reason for return/refund:");
        if (!reason || !reason.trim()) return;
        const { error } = await db.from("return_requests").insert({
          order_id: orderId,
          user_id: user.id,
          reason: reason.trim(),
          refund_amount_egp: Number(total || 0),
        });
        if (error) alert(error.message);
        else alert(locale === "ar" ? "تم إرسال طلب المرتجع للمراجعة ✓" : "Return request submitted ✓");
      };

      window.printInvoice = (orderNum, total, itemsJson) => {
        const items = JSON.parse(decodeURIComponent(itemsJson));
        const win = window.open("", "_blank", "width=720,height=700");
        win.document.write(`
          <html lang="ar" dir="rtl"><head><title>فاتورة ${window.escHtml(orderNum)}</title>
          <style>body{font-family:sans-serif;padding:24px;color:#0b172a}table{width:100%;border-collapse:collapse;margin-top:16px}th,td{border:1px solid #cbd5e1;padding:8px;text-align:right}</style>
          </head><body>
          <h2>CARAK – كارك | فاتورة طلب #${window.escHtml(orderNum)}</h2>
          <table><thead><tr><th>القطعة</th><th>الكمية</th><th>الإجمالي</th></tr></thead>
          <tbody>${items.map(i => `<tr><td>${window.escHtml(i.product_name_ar)}</td><td>${i.quantity}</td><td>${i.line_total_egp} ج.م</td></tr>`).join("")}</tbody></table>
          <h3 style="color:#dc2626;">الإجمالي النهائي: ${Number(total).toLocaleString()} ج.م</h3>
          <script>window.print();<\/script></body></html>`);
        win.document.close();
      };

      if (!orders || orders.length === 0) {
        ordersContainer.innerHTML = `<div class="card"><p>لا توجد طلبات سابقة.</p><a href="products.html" class="btn btn-primary" style="margin-top:12px;">تصفح المتجر</a></div>`;
      } else {
        ordersContainer.innerHTML = orders.map(o => {
          const payBadgeColor = o.payment_status === "paid" ? "#059669" : o.payment_status === "rejected" ? "#dc2626" : "#d97706";
          const payLabel = tr.paymentStatuses?.[o.payment_status] || o.payment_status || "unpaid";
          const history = (o.order_status_history || []).sort((a, b) => new Date(a.created_at) - new Date(b.created_at));
          return `
          <div class="card" style="margin-bottom:16px;">
            <div style="display:flex;justify-content:space-between;flex-wrap:wrap;gap:8px;border-bottom:1px solid #e2e8f0;padding-bottom:10px;margin-bottom:10px;">
              <div>
                <strong>${window.escHtml(o.order_number)}</strong>
                <div style="font-size:12px;color:#64748b;">${new Date(o.created_at).toLocaleDateString("ar-EG")}</div>
              </div>
              <div style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;">
                <span class="status-pill">${tr.orderStatuses[o.status] || o.status}</span>
                <span class="status-pill" style="background:${payBadgeColor};">${payLabel}</span>
                <strong style="color:#dc2626;">${Number(o.total_egp).toLocaleString()} ${tr.currency}</strong>
              </div>
            </div>
            ${o.payment_method ? `<div style="font-size:12px;color:#64748b;margin-bottom:8px;">طريقة الدفع: <strong>${window.escHtml(o.payment_method)}</strong> ${o.payment_reference ? `• مرجع: <code>${window.escHtml(o.payment_reference)}</code>` : ""}</div>` : ""}
            ${o.tracking_number ? `<div class="alert alert-warn" style="padding:8px 12px;font-size:12px;margin-bottom:8px;">رقم التتبع: <strong>${window.escHtml(o.tracking_number)}</strong></div>` : ""}
            <div style="font-size:13px;">
              ${(o.order_items || []).map(it => `
                <div style="display:flex;justify-content:space-between;padding:4px 0;border-bottom:1px dashed #f1f5f9;">
                  <span>${window.escHtml(locale === "ar" ? it.product_name_ar : it.product_name_en)} × ${it.quantity}</span>
                  <div>
                    <strong>${Number(it.line_total_egp).toLocaleString()} ${tr.currency}</strong>
                    ${o.status === "delivered"
                      ? `<a href="product-details.html?slug=${encodeURIComponent(it.products?.slug || "")}" style="color:#dc2626;margin-inline-start:10px;font-weight:700;">★ قيّم</a>`
                      : ""}
                  </div>
                </div>`).join("")}
            </div>
            ${history.length ? `<div style="margin-top:10px;font-size:11px;color:#64748b;display:flex;gap:8px;flex-wrap:wrap;"><strong>سجل الحالة:</strong> ${history.map(h => `<span>${tr.orderStatuses[h.new_status] || h.new_status} (${new Date(h.created_at).toLocaleDateString("ar-EG")})</span>`).join(" ← ")}</div>` : ""}
            <div style="display:flex;gap:8px;margin-top:12px;flex-wrap:wrap;">
              <button type="button" class="btn btn-sm btn-outline" onclick="window.printInvoice('${window.escHtml(o.order_number)}', ${o.total_egp}, '${encodeURIComponent(JSON.stringify(o.order_items || []))}')">🖨️ طباعة الفاتورة</button>
              ${o.status === "delivered" ? `<button type="button" class="btn btn-sm btn-outline" style="color:#dc2626;" onclick="window.requestOrderReturn('${o.id}', ${o.total_egp})">↩️ طلب مرتجع</button>` : ""}
            </div>
          </div>`;
        }).join("");
      }
    }

    // =========================================================
    // HELPERS
    // =========================================================
    async function loadNotifications(db, userId, locale) {
      const list = document.getElementById("notifications-list");
      if (!list || !db) return;

      const { data: notifs } = await db
        .from("notifications")
        .select("*")
        .eq("user_id", userId)
        .order("created_at", { ascending: false })
        .limit(10);

      if (!notifs || notifs.length === 0) {
        list.innerHTML = `<p style="font-size:13px;color:#64748b;">لا توجد إشعارات جديدة.</p>`;
        return;
      }

      list.innerHTML = notifs.map(n => `
        <div onclick="window.markNotifRead('${n.id}')" style="cursor:pointer;display:flex;gap:12px;align-items:flex-start;padding:10px 0;border-bottom:1px solid #f1f5f9;${!n.is_read ? "background:#fffbeb;border-radius:8px;padding:10px;" : ""}">
          <span style="font-size:20px;">${n.type === "order" ? "📦" : n.type === "promo" ? "🎁" : "🔔"}</span>
          <div style="flex:1;">
            <div style="font-size:13px;font-weight:${n.is_read ? "normal" : "700"};">${window.escHtml(n.message || n.body_ar || n.title_ar || "")}</div>
            <div style="font-size:11px;color:#94a3b8;margin-top:4px;">${new Date(n.created_at).toLocaleString("ar-EG")}</div>
          </div>
          ${!n.is_read ? `<span style="width:8px;height:8px;background:#dc2626;border-radius:50%;flex-shrink:0;margin-top:5px;"></span>` : ""}
        </div>`).join("");

      window.markNotifRead = async (id) => {
        await db.from("notifications").update({ is_read: true }).eq("id", id).eq("user_id", userId);
        loadNotifications(db, userId, locale);
      };
    }

    function renderAddresses(addresses, db, userId) {
      const listEl = document.getElementById("saved-addresses-list");
      if (!listEl) return;
      listEl.innerHTML = (addresses || []).map(a => `
        <div class="card" style="padding:14px;position:relative;">
          <strong style="color:#0b172a;">${window.escHtml(a.label)}</strong>
          <button type="button" onclick="window.deleteAddress('${a.id}')" style="position:absolute;top:10px;left:10px;background:none;border:none;color:#dc2626;cursor:pointer;font-size:18px;">×</button>
          <div style="font-size:13px;color:#475569;margin-top:6px;line-height:1.6;">
            <div>${window.escHtml(a.street)}</div>
            <div>${window.escHtml(a.city)}، ${window.escHtml(a.gov)}</div>
            ${a.zip ? `<div>الرمز البريدي: ${window.escHtml(a.zip)}</div>` : ""}
          </div>
        </div>`).join("") || `<p style="font-size:13px;color:#64748b;grid-column:1/-1;">لا توجد عناوين محفوظة.</p>`;
    }

    function renderSavedCars(cars, active) {
      const listEl = document.getElementById("saved-cars-list");
      if (!listEl) return;
      listEl.innerHTML = (cars || []).map(c => `
        <div class="card" style="display:flex;justify-content:space-between;align-items:center;padding:12px;">
          <div>
            <strong>${window.escHtml(c.label)}</strong>
            <div style="font-size:12px;color:#64748b;">${c.year} • ${window.escHtml(c.engine_type)}</div>
          </div>
          <div style="display:flex;gap:6px;">
            <button type="button" class="btn btn-sm ${active?.id === c.id ? "btn-primary" : "btn-navy"}" onclick="window.selectMyCar('${c.id}')">
              ${active?.id === c.id ? "✓ نشطة" : "تفعيل"}
            </button>
            <button type="button" class="btn btn-sm btn-outline" style="color:#dc2626;" onclick="window.deleteMyCar('${c.id}')">×</button>
          </div>
        </div>`).join("") || `<p style="font-size:13px;color:#64748b;">لا توجد سيارات محفوظة.</p>`;
    }
  });
})();
