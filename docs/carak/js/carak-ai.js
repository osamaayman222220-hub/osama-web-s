// ============================================================================
// CARAK – كارك | CARAK AI Assistant & CARAK Voice (Web Speech API + Supabase)
// ============================================================================

(function () {
  if (window.location.pathname.includes("/admin/")) return;

  let voiceEnabled = localStorage.getItem("carak_voice_enabled") !== "false";
  let voiceLang = localStorage.getItem("carak_voice_lang") || "ar-EG";
  let voiceRate = Number(localStorage.getItem("carak_voice_rate") || "1.0");
  let activeConvId = null;

  function speakText(text) {
    if (!voiceEnabled || !("speechSynthesis" in window)) return;
    window.speechSynthesis.cancel();
    const clean = String(text).replace(/<[^>]+>/g, " ").replace(/[#*`]/g, "").trim();
    const utter = new SpeechSynthesisUtterance(clean);
    utter.lang = voiceLang;
    utter.rate = voiceRate;
    window.speechSynthesis.speak(utter);
  }

  async function processAiQuery(queryText) {
    const q = queryText.toLowerCase();
    const db = window.carakDb;
    const isEn = /[a-z]{4,}/.test(q) && !/[\u0600-\u06FF]/.test(q);

    // 1. Order / Booking Status lookup
    if (/(طلب|حجز|متابعة|order|booking|track)/.test(q)) {
      if (!db) return "قاعدة البيانات غير متصلة حالياً. يرجى ضبط SUPABASE_ANON_KEY لمتابعة طلباتك.";
      const user = await window.getCurrentUser();
      if (!user) return isEn ? "Please sign in first to check your orders & bookings: <a href='login.html'>Sign In</a>" : "من فضلك سجّل الدخول أولاً لمتابعة طلباتك وحجوزاتك: <a href='login.html' style='color:#dc2626;font-weight:700;'>تسجيل الدخول</a>";
      const [{ data: ords }, { data: bks }] = await Promise.all([
        db.from("orders").select("order_number, status, total_egp").eq("user_id", user.id).order("created_at", { ascending: false }).limit(2),
        db.from("service_bookings").select("status, booking_date, services(name_ar)").eq("user_id", user.id).order("created_at", { ascending: false }).limit(2),
      ]);
      const oTxt = (ords || []).map((o) => `• طلب <strong>${window.escHtml(o.order_number)}</strong> (${o.status}) - ${o.total_egp} ج.م`).join("<br>");
      const bTxt = (bks || []).map((b) => `• حجز <strong>${window.escHtml(b.services?.name_ar || "صيانة")}</strong> (${b.status}) يوم ${b.booking_date}`).join("<br>");
      return `${oTxt || "لا توجد طلبات شراء حالية."}<br>${bTxt || "لا توجد حجوزات صيانة حالية."}`;
    }

    // 2. Symptom Diagnosis (Egyptian Arabic)
    if (/(بتسخن|حرارة|سخونة|مية|ردياتير|overheat)/.test(q)) {
      return `ارتفاع حرارة المحرك قد يكون بسبب نقص سائل التبريد أو الثرموستات أو مروحة الردياتير. ننصحك بإيقاف السيارة فوراً وطلب فحص من <a href="services.html" style="color:#dc2626;font-weight:700;">مراكز الصيانة</a> أو <a href="roadside.html" style="color:#dc2626;font-weight:700;">طوارئ الطريق</a>.`;
    }
    if (/(بتصفر|فرامل|تيل|طنابير|brake)/.test(q)) {
      return `صوت التصفير في الفرامل يدل غالباً على تآكل تيل الفرامل. يمكنك حجز فحص وتغيير تيل من <a href="services.html" style="color:#2563eb;font-weight:700;">قسم الصيانة</a> أو شراء التيل المناسب من <a href="products.html" style="color:#2563eb;font-weight:700;">المتجر</a>.`;
    }
    if (/(مش بتدور|بطارية|شحن|نايمة|مارش|دينامو|battery)/.test(q)) {
      return `لو العربية مش بتدور، ممكن تكون البطارية محتاجة شحن أو تغيير. اطلب فني يصل لمنزلك فوراً من <a href="mobile-services.html" style="color:#dc2626;font-weight:700;">🚐 الخدمات المتنقلة</a>.`;
    }

    // 3. Emergency / SOS
    if (/(ونش|طوارئ|عطل|اتعطلت|وقفت|بنزين|كوتش|بطارية|sos|tow|emergency)/.test(q)) {
      return `للحالات الطارئة على الطريق يمكنك إرسال طلب فوري من صفحة <a href="roadside.html" style="color:#dc2626;font-weight:800;">🚨 طوارئ CARAK SOS</a> أو طلب خدمة متنقلة من <a href="mobile-services.html" style="color:#2563eb;font-weight:700;">الخدمات المتنقلة</a>.`;
    }

    // 3. Car Wash
    if (/(غسيل|مغسلة|تلميع|بخار|wash)/.test(q)) {
      return `نوفر خدمة <a href="wash.html" style="color:#2563eb;font-weight:800;">🚿 CARAK Wash</a> (غسيل خارجي/داخلي/شامل/بخار) سواء في المغسلة أو عند منزلك!`;
    }

    // 4. Oil Change
    if (/(زيت|فلتر|تغيير زيت|oil)/.test(q)) {
      return `يمكنك حجز <a href="oil-service.html" style="color:#2563eb;font-weight:800;">🛢️ تغيير الزيت في المنزل أو المركز</a> مع عرض تكلفة الزيت والفلتر والمصنعية قبل التأكيد.`;
    }

    // 5. Membership
    if (/(اشتراك|باقة|عضوية|خصم|membership)/.test(q)) {
      return `تعرّف على باقات <a href="membership.html" style="color:#dc2626;font-weight:800;">💎 CARAK Membership</a> (الأساسية، الفضية، الذهبية) لخصومات الغسيل والصيانة وأولوية الحجز.`;
    }

    // 6. Services & Prices from DB
    if (/(سعر|اسعار|أسعار|خدمات|صيانة|ورشة|فرامل|تكييف|كهرباء|كمبيوتر|price|service|workshop)/.test(q)) {
      if (!db) return "يمكنك تصفح <a href='services.html'>صفحة الخدمات والورش</a> و<a href='products.html'>متجر قطع الغيار</a>.";
      const [{ data: srvs }, { data: ws }] = await Promise.all([
        db.from("services").select("name_ar, price_egp, slug").eq("is_active", true).limit(5),
        db.from("provider_profiles").select("business_name, governorate").in("provider_type", ["workshop", "technician"]).eq("verification_status", "approved").limit(3),
      ]);
      const srvHtml = (srvs || []).map((s) => `• <a href="service-details.html?slug=${encodeURIComponent(s.slug)}">${window.escHtml(s.name_ar)}</a> (${s.price_egp > 0 ? s.price_egp + " ج.م" : "حسب الفحص"})`).join("<br>");
      const wsHtml = (ws || []).length ? `<br><strong>مراكز وفنيون معتمدون:</strong><br>` + ws.map((w) => `• ${window.escHtml(w.business_name)} (${window.escHtml(w.governorate)})`).join("<br>") : "";
      return `<strong>أبرز الخدمات المتاحة:</strong><br>${srvHtml || "—"} ${wsHtml}<br><a href="services.html" style="color:#dc2626;font-weight:700;">عرض كل الخدمات والحجز ←</a>`;
    }

    // 7. Spare parts & Photo Search
    if (/(قطعة|قطع غيار|صورة|تاجر|part|spare)/.test(q)) {
      return `يمكنك البحث في <a href="products.html" style="color:#2563eb;font-weight:700;">متجر قطع الغيار</a> أو رفع صورة/صوت للقطعة عبر <a href="part-search.html" style="color:#dc2626;font-weight:700;">📷 طلب قطعة بالصورة</a> لتصلك عروض التجار المعتمدين.`;
    }

    return isEn
      ? `Welcome to CARAK AI! Ask me about spare parts, car wash, home oil change, workshops, membership, or order status.`
      : `أهلاً بك في <strong>CARAK AI</strong>! اسألني عن: أسعار الخدمات، حجز ورشة، تغيير الزيت بالمنزل، غسيل السيارة، قطع الغيار، باقات العضوية، أو متابعة طلبك.`;
  }

  function initWidget() {
    if (document.getElementById("carak-ai-fab")) return;

    const fab = document.createElement("button");
    fab.id = "carak-ai-fab";
    fab.type = "button";
    fab.innerHTML = "🤖 CARAK AI & Voice";
    fab.style.cssText = "position:fixed;bottom:20px;right:20px;z-index:999;background:#0b172a;color:#fff;border:2px solid #2563eb;padding:12px 18px;border-radius:99px;font-weight:800;font-size:13px;cursor:pointer;box-shadow:0 8px 24px rgba(11,23,42,0.4);display:inline-flex;align-items:center;gap:6px;";
    document.body.appendChild(fab);

    const box = document.createElement("div");
    box.id = "carak-ai-box";
    box.style.cssText = "position:fixed;bottom:76px;right:20px;z-index:1000;width:360px;max-width:calc(100vw - 32px);background:#fff;border:1px solid #cbd5e1;border-radius:16px;box-shadow:0 20px 48px rgba(11,23,42,0.25);display:none;flex-direction:column;overflow:hidden;direction:rtl;";
    box.innerHTML = `
      <div style="background:#0b172a;color:#fff;padding:12px 14px;display:flex;justify-content:space-between;align-items:center;">
        <div><strong>🤖 CARAK AI</strong><div style="font-size:11px;color:#94a3b8;">المساعد الذكي والصوتي</div></div>
        <div style="display:flex;gap:6px;align-items:center;">
          <button type="button" id="ai-voice-toggle" title="تشغيل/إيقاف الصوت" style="background:#1b3158;color:#fff;border:none;border-radius:6px;padding:4px 8px;cursor:pointer;font-size:12px;">${voiceEnabled ? "🔊" : "🔇"}</button>
          <button type="button" id="ai-tour-btn" title="اشرح لي الموقع صوتياً" style="background:#2563eb;color:#fff;border:none;border-radius:6px;padding:4px 8px;cursor:pointer;font-size:11px;">🎙️ شرح الموقع</button>
          <button type="button" id="ai-close-btn" style="background:none;border:none;color:#fff;font-size:18px;cursor:pointer;">×</button>
        </div>
      </div>
      <div style="background:#f8fafc;padding:6px 12px;border-bottom:1px solid #e2e8f0;display:flex;gap:8px;align-items:center;font-size:11px;">
        <select id="ai-lang-sel" style="border:1px solid #cbd5e1;border-radius:4px;padding:2px 4px;font-size:11px;">
          <option value="ar-EG" ${voiceLang === "ar-EG" ? "selected" : ""}>عربي (مصر)</option>
          <option value="en-US" ${voiceLang === "en-US" ? "selected" : ""}>English</option>
        </select>
        <label>السرعة:</label>
        <input id="ai-rate-sel" type="range" min="0.8" max="1.4" step="0.1" value="${voiceRate}" style="width:70px;">
        <button type="button" id="ai-escalate-btn" style="margin-inline-start:auto;background:#fef2f2;color:#dc2626;border:1px solid #fecaca;border-radius:4px;padding:2px 6px;cursor:pointer;font-size:11px;font-weight:700;">تحويل لموظف</button>
      </div>
      <div id="ai-messages-area" style="height:260px;overflow-y:auto;padding:12px;display:flex;flex-direction:column;gap:8px;font-size:13px;">
        <div style="background:#f1f5f9;padding:8px 12px;border-radius:10px;align-self:flex-start;max-width:88%;">
          أهلاً بك في CARAK AI! كيف أساعدك اليوم؟ يمكنك الكتابة أو الضغط على 🎙️ للتحدث.
        </div>
      </div>
      <form id="ai-chat-form" style="display:flex;gap:6px;padding:10px;border-top:1px solid #e2e8f0;">
        <button type="button" id="ai-mic-btn" title="تحدث بالميكروفون" style="background:#f1f5f9;border:1px solid #cbd5e1;border-radius:8px;padding:0 10px;cursor:pointer;font-size:16px;">🎙️</button>
        <input id="ai-chat-input" type="text" class="form-control" placeholder="اكتب استفسارك أو مشكلة سيارتك..." style="flex:1;">
        <button type="submit" class="btn btn-primary btn-sm">إرسال</button>
      </form>`;
    document.body.appendChild(box);

    fab.addEventListener("click", () => {
      box.style.display = box.style.display === "none" ? "flex" : "none";
    });
    document.getElementById("ai-close-btn").addEventListener("click", () => { box.style.display = "none"; });

    document.getElementById("ai-voice-toggle").addEventListener("click", (e) => {
      voiceEnabled = !voiceEnabled;
      localStorage.setItem("carak_voice_enabled", String(voiceEnabled));
      e.target.textContent = voiceEnabled ? "🔊" : "🔇";
      if (!voiceEnabled && "speechSynthesis" in window) window.speechSynthesis.cancel();
    });

    document.getElementById("ai-lang-sel").addEventListener("change", (e) => {
      voiceLang = e.target.value;
      localStorage.setItem("carak_voice_lang", voiceLang);
    });
    document.getElementById("ai-rate-sel").addEventListener("input", (e) => {
      voiceRate = Number(e.target.value);
      localStorage.setItem("carak_voice_rate", String(voiceRate));
    });

    document.getElementById("ai-tour-btn").addEventListener("click", async () => {
      const settings = await window.getSiteSettings();
      const welcome = settings?.voice_welcome_ar || "أهلاً بك في منصة كارك. يمكنك تصفح متجر قطع الغيار، أو طلب قطعة بالصورة، أو حجز غسيل وتغيير زيت في المنزل، أو طلب طوارئ الطريق.";
      voiceEnabled = true;
      localStorage.setItem("carak_voice_enabled", "true");
      document.getElementById("ai-voice-toggle").textContent = "🔊";
      speakText(welcome);
    });

    document.getElementById("ai-escalate-btn").addEventListener("click", async () => {
      const db = window.carakDb;
      const user = await window.getCurrentUser();
      if (!db || !user) { window.location.href = "contact.html"; return; }
      const note = prompt("اكتب ملخص مشكلتك لتحويلها لموظف خدمة العملاء:");
      if (!note || !note.trim()) return;
      const tk = "AI-" + Date.now().toString(36).toUpperCase();
      await db.from("support_tickets").insert({ ticket_number: tk, user_id: user.id, name: user.email, phone: "-", subject: "تحويل من CARAK AI", message: note.trim() });
      appendMsg("assistant", `تم تحويل محادثتك إلى خدمة العملاء برقم تذكرة <strong>${tk}</strong> وسيتواصل معك فريقنا.`);
    });

    // Speech Recognition (Mic)
    const micBtn = document.getElementById("ai-mic-btn");
    const SpeechRec = window.SpeechRecognition || window.webkitSpeechRecognition;
    if (SpeechRec) {
      micBtn.addEventListener("click", () => {
        const rec = new SpeechRec();
        rec.lang = voiceLang;
        rec.interimResults = false;
        micBtn.textContent = "🔴";
        rec.onresult = (ev) => {
          document.getElementById("ai-chat-input").value = ev.results[0][0].transcript;
          micBtn.textContent = "🎙️";
          document.getElementById("ai-chat-form").dispatchEvent(new Event("submit"));
        };
        rec.onerror = () => { micBtn.textContent = "🎙️"; };
        rec.onend = () => { micBtn.textContent = "🎙️"; };
        rec.start();
      });
    } else {
      micBtn.title = "المتصفح لا يدعم الإدخال الصوتي";
      micBtn.style.opacity = "0.5";
    }

    const area = document.getElementById("ai-messages-area");
    function appendMsg(sender, html) {
      const div = document.createElement("div");
      div.style.cssText = sender === "user"
        ? "background:#0b172a;color:#fff;padding:8px 12px;border-radius:10px;align-self:flex-end;max-width:85%;"
        : "background:#f1f5f9;color:#0b172a;padding:8px 12px;border-radius:10px;align-self:flex-start;max-width:88%;";
      div.innerHTML = html + (sender === "assistant" ? ` <button type="button" onclick="window.carakSpeakReply(this)" style="background:none;border:none;cursor:pointer;font-size:12px;" title="قراءة الرد">🔊</button>` : "");
      area.appendChild(div);
      area.scrollTop = area.scrollHeight;
    }

    window.carakSpeakReply = (btn) => speakText(btn.parentElement.textContent);

    document.getElementById("ai-chat-form").addEventListener("submit", async (e) => {
      e.preventDefault();
      const inp = document.getElementById("ai-chat-input");
      const text = inp.value.trim();
      if (!text) return;
      inp.value = "";
      appendMsg("user", window.escHtml(text));

      // Thinking indicator
      const thinkingDiv = document.createElement("div");
      thinkingDiv.style.cssText = "background:#f1f5f9;color:#64748b;padding:8px 12px;border-radius:10px;align-self:flex-start;font-size:12px;";
      thinkingDiv.textContent = "⏳ جاري التفكير...";
      area.appendChild(thinkingDiv);
      area.scrollTop = area.scrollHeight;

      let reply = null;
      const db = window.carakDb;
      if (db) {
        try {
          const { data: fnData } = await db.functions.invoke("carak-ai", {
            body: { message: text, locale: window.carakLayout?.getLocale?.() || "ar" },
          });
          if (fnData?.reply) reply = window.escHtml(fnData.reply).replace(/\n/g, "<br>");
        } catch {
          // Edge function not deployed yet -> fall back to DB-backed local engine
        }
      }
      if (!reply) reply = await processAiQuery(text);
      thinkingDiv.remove();

      appendMsg("assistant", reply);
      speakText(reply);

      // Persist to Supabase if logged in
      const user = await window.getCurrentUser();
      if (db && user) {
        if (!activeConvId) {
          const { data: conv } = await db.from("ai_conversations").insert({ user_id: user.id, title: text.slice(0, 40) }).select("id").single();
          activeConvId = conv?.id || null;
        }
        if (activeConvId) {
          await db.from("ai_messages").insert([
            { conversation_id: activeConvId, sender: "user", content: text },
            { conversation_id: activeConvId, sender: "assistant", content: reply.replace(/<[^>]+>/g, " ") },
          ]);
        }
      }
    });
  }

  document.addEventListener("DOMContentLoaded", initWidget);
})();
