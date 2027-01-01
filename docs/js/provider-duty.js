// ============================================================
// رعاية | REAYA — حالة الخدمة (متاح للشغل) + كارت الطلب
//
// المصدر الوحيد للحقيقة هو provider_presence.on_duty:
//   - القاعدة بتقرر: مفيش مطابقة إلا لو on_duty = true.
//   - الدخول في الخدمة محتاج جهاز مسجّل، وده بيرجع من set_on_duty
//     كـ {ok:false, error:'no_device'} — وقتها المفتاح مابيتقلبش.
//   - العروض بتوصل على الموبايل، فالكارت بيقولها كده بوضوح.
//   - الموقع بيكتب lat/lng كل دقيقة وهو في الخدمة: مش شرط للمطابقة،
//     بس بيخلي الترتيب بالمسافة بدل المحافظة.
//
// مفتاح واحد بس: «متاح للشغل» بيظبط on_duty وكمان أعلام الملف
// (is_active / accepting_bookings) اللي المطابقة كمان بتشترطها.
// ============================================================
(function () {
  'use strict';

  var LOCATION_MS = 60000;      // كتابة الموقع كل دقيقة
  var NOTIFY_MS = 60000;        // فحص إشعارات الخدمة كل دقيقة
  var OFFERS_POLL_MS = 20000;   // فحص العروض كل ٢٠ ثانية
  var NOTICE_SEEN = {};

  var state = {
    uid: null,
    onDuty: false,
    dutySince: null,
    snoozedUntil: null,
    busy: false,
    offers: [],
    locTimer: null,
    noticeTimer: null,
    offersTimer: null,
    tickTimer: null,
    booted: false,
    profileActive: null,
  };

  function sb() {
    try { return window.getSupabase ? window.getSupabase() : null; } catch (_) { return null; }
  }

  function role() {
    return location.pathname.indexOf('physiotherapist-dashboard') >= 0 ? 'physio' : 'nurse';
  }

  function toast(kind, msg) {
    try {
      if (window.Toast && typeof window.Toast[kind] === 'function') window.Toast[kind](msg);
    } catch (_) {}
  }

  function el(tag, attrs, text) {
    var node = document.createElement(tag);
    if (attrs) {
      Object.keys(attrs).forEach(function (k) {
        if (k === 'style') node.setAttribute('style', attrs[k]);
        else if (k === 'class') node.className = attrs[k];
        else if (k.indexOf('on') === 0 && typeof attrs[k] === 'function') node.addEventListener(k.slice(2), attrs[k]);
        else node.setAttribute(k, attrs[k]);
      });
    }
    if (text != null) node.textContent = text;
    return node;
  }

  function hoursSince(iso) {
    if (!iso) return '';
    var ms = Date.now() - new Date(iso).getTime();
    if (!isFinite(ms) || ms < 0) return '';
    var h = Math.floor(ms / 3600000);
    var m = Math.floor((ms % 3600000) / 60000);
    if (h >= 1) return h + ' ساعة' + (m ? ' و' + m + ' دقيقة' : '');
    return m + ' دقيقة';
  }

  function fmtTime(iso) {
    if (!iso) return '';
    try { return new Date(iso).toLocaleTimeString('ar-EG', { hour: '2-digit', minute: '2-digit' }); } catch (_) { return ''; }
  }

  function fmtDate(d) {
    if (!d) return '';
    try {
      return new Date(d + 'T00:00:00').toLocaleDateString('ar-EG', { weekday: 'long', day: 'numeric', month: 'long' });
    } catch (_) { return d; }
  }

  function fmtClock(t) {
    if (!t) return '';
    return String(t).slice(0, 5);
  }

  // ── الحالة ─────────────────────────────────────────────────
  async function loadPresence() {
    var client = sb();
    if (!client || !state.uid) return;
    try {
      var res = await client
        .from('provider_presence')
        .select('provider_id, on_duty, duty_since, snoozed_until, updated_at, lat, lng')
        .eq('provider_id', state.uid)
        .maybeSingle();
      if (res && res.data) {
        state.onDuty = res.data.on_duty === true;
        state.dutySince = res.data.duty_since || null;
        state.snoozedUntil = res.data.snoozed_until || null;
      } else {
        state.onDuty = false;
        state.dutySince = null;
        state.snoozedUntil = null;
      }
    } catch (_) {}
  }

  // ملفها مفعّل ولا لأ — قراءة بس. لو مش مفعّل، الطلبات مش هتوصلها،
  // وده حاجة الإدارة بتحلها، مش المفتاح.
  async function loadProfileState() {
    var client = sb();
    if (!client || !state.uid) return;
    var table = role() === 'physio' ? 'physiotherapist_profiles' : 'nurse_profiles';
    try {
      var res = await client.from(table).select('is_active').eq('user_id', state.uid).maybeSingle();
      state.profileActive = (res && res.data) ? res.data.is_active !== false : null;
    } catch (_) {
      state.profileActive = null;
    }
  }

  // ── المفتاح ────────────────────────────────────────────────
  function hideLegacyToggle() {
    var t = document.getElementById('accepting-toggle');
    if (!t) return;
    var card = t.parentElement && t.parentElement.parentElement;
    if (card && card !== document.body) card.style.display = 'none';
  }

  function renderSwitch() {
    var mount = document.getElementById('duty-mount');
    if (!mount) return;
    var snoozed = state.snoozedUntil && new Date(state.snoozedUntil).getTime() > Date.now();
    var sub;
    if (state.onDuty) {
      var since = hoursSince(state.dutySince);
      sub = since ? 'متاح للشغل — بقالك ' + since : 'متاح للشغل — الطلبات بتوصل لك';
    } else if (snoozed) {
      sub = 'مش دلوقتي — العروض متوقفة لحد آخر اليوم';
    } else {
      sub = 'مش متاح — مفيش طلبات هتوصلك';
    }

    mount.innerHTML = '';
    var card = el('div', {
      id: 'duty-card',
      style: 'display:flex; align-items:center; gap:12px; background:white; padding:10px 18px; border-radius:var(--radius); box-shadow:var(--shadow-sm);'
    });
    var text = el('div', { style: 'display:flex; flex-direction:column; gap:2px;' });
    text.appendChild(el('span', { style: 'font-weight:700; font-size:0.9rem; color:var(--gray-900);' }, 'متاح للشغل'));
    text.appendChild(el('span', { id: 'duty-sub', style: 'font-size:0.75rem; color:var(--gray-500);' }, sub));
    card.appendChild(text);

    var label = el('label', { class: 'toggle-switch' });
    var input = el('input', { type: 'checkbox', id: 'duty-toggle', 'aria-label': 'متاح للشغل' });
    input.checked = state.onDuty;
    input.addEventListener('change', function () {
      var wanted = input.checked;
      input.disabled = true;
      setDuty(wanted).then(function () {
        input.disabled = false;
        input.checked = state.onDuty;
      });
    });
    label.appendChild(input);
    label.appendChild(el('span', { class: 'slider' }));
    card.appendChild(label);
    mount.appendChild(card);

    if (state.onDuty && state.profileActive === false) {
      mount.appendChild(el('div', {
        id: 'duty-not-active',
        style: 'margin-top:10px; font-size:0.82rem; color:#92400e; background:#fffbeb; border:1px solid #fde68a; border-radius:var(--radius); padding:10px 14px; line-height:1.9;'
      }, 'أنت متاح للشغل، لكن ملفك لسه مش مفعّل من الإدارة — الطلبات مش هتوصلك لحد ما يتم اعتماده.'));
    }

    mount.appendChild(noDevicePanel());
  }

  function noDevicePanel() {
    var box = el('div', {
      id: 'duty-nodevice',
      style: 'display:none; background:#fff7ed; border:1px solid #fed7aa; border-right:5px solid #f97316; border-radius:var(--radius); padding:14px 18px; margin-top:12px;'
    });
    box.appendChild(el('div', { style: 'font-weight:800; font-size:0.95rem; color:#9a3412; margin-bottom:6px;' }, 'سجّلي الإشعارات الأول'));
    box.appendChild(el('div', {
      style: 'font-size:0.85rem; color:#7c2d12; line-height:1.9; margin-bottom:10px;'
    }, 'العروض بتوصل على الموبايل. من غير جهاز مسجّل، الطلبات مش هتوصلك — ومش هنخليك تستني شغل مش جاي. نزّلي تطبيق رعاية، واسمحي بالإشعارات، وبعدها ارجعي هنا.'));

    var row = el('div', { style: 'display:flex; gap:10px; flex-wrap:wrap; align-items:center;' });
    var dl = el('a', {
      id: 'duty-app-link',
      class: 'btn btn-primary btn-sm',
      href: '../app-update/reaya-app.apk',
      style: 'font-weight:700; text-decoration:none;'
    }, 'نزّل تطبيق رعاية');
    var retry = el('button', {
      type: 'button',
      class: 'btn btn-outline btn-sm',
      id: 'duty-nodevice-retry',
      style: 'font-weight:700;'
    }, 'فعّلت الإشعارات — جرّبي تاني');
    retry.addEventListener('click', async function () {
      retry.disabled = true;
      retry.textContent = 'بنتأكد…';
      var ok = await setDuty(true);
      retry.disabled = false;
      retry.textContent = 'فعّلت الإشعارات — جرّبي تاني';
      if (ok) {
        hideNoDevice();
        toast('success', 'أنت دلوقتي متاح للشغل.');
      } else {
        toast('warning', 'لسه مفيش جهاز مسجّل. اتأكدي إن الإشعارات مسموحة في تطبيق رعاية.');
      }
    });
    row.appendChild(dl);
    row.appendChild(retry);
    box.appendChild(row);
    resolveAppLink(dl);
    return box;
  }

  // رابط التحميل بيتغير مع كل إصدار، فبنقراه من ملف التحديث نفسه
  async function resolveAppLink(link) {
    try {
      var res = await fetch('../app-update/version.json', { cache: 'no-store' });
      if (!res.ok) return;
      var data = await res.json();
      if (data && data.apkUrl) link.setAttribute('href', data.apkUrl);
    } catch (_) {}
  }

  function showNoDevice() {
    var box = document.getElementById('duty-nodevice');
    if (box) box.style.display = 'block';
    var t = document.getElementById('duty-toggle');
    if (t) t.checked = false;
  }

  function hideNoDevice() {
    var box = document.getElementById('duty-nodevice');
    if (box) box.style.display = 'none';
  }

  // ── تغيير الحالة ───────────────────────────────────────────
  async function setDuty(on) {
    var client = sb();
    if (!client || state.busy) return false;
    state.busy = true;
    try {
      var res = await client.rpc('set_on_duty', { p_on: !!on });
      if (res && res.error) throw res.error;
      var data = res ? res.data : null;
      if (!data || data.ok !== true) {
        if (data && data.error === 'no_device') {
          state.onDuty = false;
          renderSwitch();
          showNoDevice();
          return false;
        }
        throw new Error((data && data.error) || 'تعذّر تحديث الحالة');
      }

      // المفتاح بيكلم set_on_duty وبس. أعلام الملف (is_active) مش قرار يومي،
      // ومش وظيفة المفتاح إنه يصلّحها في السر.
      await loadPresence();
      await loadProfileState();
      renderSwitch();
      if (state.onDuty) {
        startLocation();
        toast('success', 'أنت دلوقتي متاح للشغل.');
        loadOffers();
      } else {
        stopLocation();
        toast('info', 'قفلت الخدمة. مش هتوصلك طلبات لحد ما تفتحها تاني.');
      }
      return true;
    } catch (err) {
      toast('error', 'فشل تحديث الحالة: ' + ((err && err.message) || 'خطأ في الاتصال'));
      return false;
    } finally {
      state.busy = false;
    }
  }

  // ── الموقع ─────────────────────────────────────────────────
  function startLocation() {
    if (state.locTimer) return;
    pushLocation();
    state.locTimer = setInterval(pushLocation, LOCATION_MS);
  }

  function stopLocation() {
    if (state.locTimer) { clearInterval(state.locTimer); state.locTimer = null; }
  }

  function pushLocation() {
    if (!state.onDuty || document.visibilityState !== 'visible') return;
    if (!navigator.geolocation) return;
    try {
      navigator.geolocation.getCurrentPosition(function (pos) {
        var client = sb();
        if (!client) return;
        client.from('provider_presence')
          .update({
            lat: Number(pos.coords.latitude.toFixed(6)),
            lng: Number(pos.coords.longitude.toFixed(6)),
            updated_at: new Date().toISOString()
          })
          .eq('provider_id', state.uid)
          .then(function () {}).catch(function () {});
      }, function () {}, { enableHighAccuracy: false, timeout: 15000, maximumAge: 300000 });
    } catch (_) {}
  }

  // ── كارت الطلب ─────────────────────────────────────────────
  function offersHost() {
    var host = document.getElementById('duty-offers');
    if (host) return host;
    var banner = document.getElementById('duty-banner-mount');
    var anchor = banner || document.querySelector('.dashboard-main .container') || document.querySelector('main');
    if (!anchor) return null;
    host = el('div', { id: 'duty-offers' });
    if (banner && banner.parentElement) banner.parentElement.insertBefore(host, banner);
    else anchor.insertBefore(host, anchor.firstChild);
    return host;
  }

  async function loadOffers() {
    var client = sb();
    if (!client || !state.uid) return;
    try {
      var res = await client
        .from('booking_offers')
        .select('id, status, offered_at, distance_km, round, offers_count, request_id, booking_requests(id, service_name, visit_date, visit_time, duration_hours, total_price, governorate, city, district, status, accept_window_ends_at)')
        .eq('provider_id', state.uid)
        .eq('status', 'offered')
        .order('offered_at', { ascending: false });
      if (res && res.error) return;
      state.offers = (res && res.data) || [];
      renderOffers();
    } catch (_) {}
  }

  function requestOf(offer) {
    var r = offer && offer.booking_requests;
    if (Array.isArray(r)) return r[0] || null;
    return r || null;
  }

  function renderOffers() {
    var host = offersHost();
    if (!host) return;
    host.innerHTML = '';
    if (!state.offers.length) return;

    state.offers.forEach(function (offer) {
      var req = requestOf(offer);
      if (!req) return;
      var endsAt = req.accept_window_ends_at ? new Date(req.accept_window_ends_at).getTime() : 0;
      var closed = req.status !== 'searching' || (endsAt && endsAt <= Date.now());

      var card = el('div', {
        class: 'duty-offer-card',
        id: 'offer-' + offer.id,
        'data-offer-id': offer.id,
        'data-request-id': req.id || '',
        'data-ends-at': String(endsAt || 0),
        style: 'background:white; border:1px solid var(--gray-200); border-right:5px solid ' + (closed ? '#94a3b8' : 'var(--primary)') + '; border-radius:var(--radius-lg); padding:18px 20px; margin-bottom:16px; box-shadow:var(--shadow-sm);'
      });

      var head = el('div', { style: 'display:flex; justify-content:space-between; align-items:flex-start; gap:12px; flex-wrap:wrap;' });
      var left = el('div');
      left.appendChild(el('div', { style: 'font-weight:800; font-size:1.05rem; color:var(--gray-900); margin-bottom:4px;' }, req.service_name || 'طلب زيارة'));
      var bits = [fmtDate(req.visit_date), fmtClock(req.visit_time) + (req.duration_hours ? ' · ' + req.duration_hours + ' ساعة' : ''), req.district || req.city || req.governorate || ''].filter(Boolean);
      left.appendChild(el('div', { style: 'font-size:0.85rem; color:var(--gray-600); line-height:1.9;' }, bits.join(' — ')));
      if (offer.distance_km != null) {
        left.appendChild(el('div', { style: 'font-size:0.8rem; color:var(--gray-500);' }, 'على بعد ' + offer.distance_km + ' كم منك'));
      }
      head.appendChild(left);

      var price = el('div', { style: 'text-align:left;' });
      price.appendChild(el('div', { style: 'font-weight:800; font-size:1.1rem; color:var(--primary);' }, (req.total_price != null ? Number(req.total_price) + ' ج.م' : '')));
      price.appendChild(el('div', { class: 'offer-countdown', style: 'font-size:0.78rem; color:' + (closed ? '#94a3b8' : '#b45309') + '; font-weight:700;' }, closed ? 'انتهى وقت العرض' : ''));
      head.appendChild(price);
      card.appendChild(head);

      if (!closed) {
        var row = el('div', { style: 'display:flex; gap:10px; flex-wrap:wrap; margin-top:14px;' });

        var accept = el('button', { type: 'button', class: 'btn btn-primary btn-sm', style: 'font-weight:800;' }, 'اقبل الزيارة');
        accept.addEventListener('click', function () { acceptOffer(offer.id, card, accept); });

        var notNow = el('button', { type: 'button', class: 'btn btn-ghost btn-sm', style: 'font-weight:700;' }, 'مش دلوقتي');
        notNow.title = 'نوقف العروض لحد آخر اليوم — ده مش رفض';
        notNow.addEventListener('click', function () { notNowAction(card, notNow); });

        var decline = el('button', { type: 'button', class: 'btn btn-outline btn-sm' }, 'رفض');
        decline.addEventListener('click', function () { declineOffer(offer.id, card, decline); });

        row.appendChild(accept);
        row.appendChild(notNow);
        row.appendChild(decline);
        card.appendChild(row);
      } else {
        card.appendChild(el('div', { style: 'margin-top:12px; font-size:0.85rem; color:var(--gray-500);' }, 'الطلب ده مبقاش متاح — حد تاني خده أو الوقت خلص. مفيش حاجة محتاجة منك.'));
      }

      host.appendChild(card);
    });

    tickCountdowns();
    highlightFromUrl();
  }

  function tickCountdowns() {
    var cards = document.querySelectorAll('.duty-offer-card');
    Array.prototype.forEach.call(cards, function (card) {
      var ends = Number(card.getAttribute('data-ends-at') || 0);
      var label = card.querySelector('.offer-countdown');
      if (!label || !ends) return;
      var left = ends - Date.now();
      if (left <= 0) {
        label.textContent = 'انتهى وقت العرض';
        label.style.color = '#94a3b8';
        var buttons = card.querySelectorAll('button');
        Array.prototype.forEach.call(buttons, function (b) { b.disabled = true; });
        return;
      }
      var s = Math.floor(left / 1000);
      label.textContent = 'باقي ' + String(Math.floor(s / 60)).padStart(1, '0') + ':' + String(s % 60).padStart(2, '0');
    });
  }

  function highlightFromUrl() {
    var params = new URLSearchParams(location.search);
    var want = params.get('request');
    if (!want) return;
    var node = document.querySelector('.duty-offer-card[data-request-id="' + want + '"]');
    if (!node) return;
    node.style.boxShadow = '0 0 0 3px rgba(2,116,65,.25)';
    try { node.scrollIntoView({ behavior: 'smooth', block: 'center' }); } catch (_) {}
  }

  // كل كود بيرجع من accept_booking_offer له جملة. الكود اللي مش معروف بيتقال
  // زي ما هو مع رقمه، مش بيتخبى ورا «حصل خطأ» — القبول هو مسار الفلوس.
  var ERROR_TEXT = {
    window_closed: 'انتهى وقت العرض قبل ما تقبله.',
    request_taken: 'حد تاني خد الطلب ده.',
    offer_expired: 'العرض ده انتهى.',
    offer_withdrawn: 'العرض ده اتسحب.',
    offer_accepted: 'العرض ده اتقبل خلاص.',
    offer_declined: 'العرض ده مرفوض خلاص.',
    not_your_offer: 'العرض ده مش بتاعك.',
    offer_not_found: 'مش لاقيين العرض ده. حدّث الصفحة.',
    details_missing: 'بيانات الزيارة ناقصة عند المريض. كلّم الدعم قبل ما تأكد.',
    not_a_nurse: 'ملفك المهني مش مكتمل، فمش قادرين نأكد الزيارة.',
    not_authenticated: 'الجلسة انتهت. سجّل الدخول تاني.'
  };

  function errorCode(err) {
    var m = (err && (err.message || err.details || err.code)) || '';
    return String(m).trim();
  }

  function errorText(err) {
    var raw = errorCode(err);
    if (!raw) return 'مش عارفين نأكد الطلب. جرّب تاني.';
    var key = Object.keys(ERROR_TEXT).filter(function (k) { return raw.indexOf(k) >= 0; })[0];
    if (key) return ERROR_TEXT[key];
    try { console.error('accept/offer error code not mapped:', raw, err); } catch (_) {}
    return 'مش عارفين نأكد الطلب (كود: ' + raw + '). ابعت الكود ده للدعم.';
  }

  async function acceptOffer(offerId, card, btn) {
    var client = sb();
    if (!client) return;
    btn.disabled = true;
    btn.textContent = 'بنأكد…';
    try {
      var res = await client.rpc('accept_booking_offer', { p_offer_id: offerId });
      if (res && res.error) throw res.error;
      toast('success', 'تم قبول الزيارة. الطلب بقى في حجوزاتك.');
      if (card && card.parentElement) card.remove();
      await loadOffers();
      setTimeout(function () { location.reload(); }, 1400);
    } catch (err) {
      toast('error', errorText(err));
      btn.disabled = false;
      btn.textContent = 'اقبل الزيارة';
      loadOffers();
    }
  }

  async function declineOffer(offerId, card, btn) {
    var client = sb();
    if (!client) return;
    btn.disabled = true;
    try {
      var res = await client.rpc('decline_booking_offer', { p_offer_id: offerId });
      if (res && res.error) throw res.error;
      if (card && card.parentElement) card.remove();
      toast('info', 'رفضت الطلب. مش هيتبعت لك تاني.');
      loadOffers();
    } catch (err) {
      btn.disabled = false;
      toast('error', errorText(err));
    }
  }

  async function notNowAction(card, btn) {
    var client = sb();
    if (!client) return;
    btn.disabled = true;
    try {
      var res = await client.rpc('provider_not_now');
      if (res && res.error) throw res.error;
      await loadPresence();
      renderSwitch();
      await loadOffers();
      toast('info', 'تمام، وقفنا العروض لحد آخر اليوم. ده مش رفض.');
    } catch (err) {
      btn.disabled = false;
      toast('error', errorText(err));
    }
  }

  // ── إشعارات الخدمة ─────────────────────────────────────────
  async function checkDutyNotifications() {
    if (!window.DB || typeof window.DB.getNotifications !== 'function') return;
    var items = [];
    try { items = await window.DB.getNotifications(20); } catch (_) { return; }
    (items || []).forEach(function (n) {
      if (!n || n.is_read) return;
      if (n.type === 'booking_request') { loadOffers(); return; }
      if (n.type !== 'duty_check' && n.type !== 'duty_auto_off') return;
      if (NOTICE_SEEN[n.id]) return;
      NOTICE_SEEN[n.id] = true;
      if (n.type === 'duty_check') showDutyCheck(n);
      else showDutyAutoOff(n);
    });
  }

  function bannerHost() {
    var host = document.getElementById('duty-banner-mount');
    if (host) return host;
    var main = document.querySelector('.dashboard-main .container') || document.querySelector('main');
    if (!main) return null;
    var created = el('div', { id: 'duty-banner-mount' });
    main.insertBefore(created, main.firstChild);
    return created;
  }

  function showDutyCheck(n) {
    var host = bannerHost();
    if (!host) return;
    var box = el('div', {
      id: 'duty-check-banner',
      style: 'background:#eff6ff; border:1px solid #bfdbfe; border-right:5px solid #027441; border-radius:var(--radius-lg); padding:16px 20px; margin-bottom:20px; box-shadow:var(--shadow-sm);'
    });
    box.appendChild(el('div', { style: 'font-weight:800; font-size:1rem; color:var(--gray-900); margin-bottom:4px;' }, n.title || 'لسه على الخدمة؟'));
    box.appendChild(el('div', { style: 'font-size:0.875rem; color:var(--gray-600); margin-bottom:12px; line-height:1.8;' }, n.message || 'لو خلصت شغلك النهاردة، اقفل الخدمة عشان ماحدش يبعتلك طلبات وانت مش متاح.'));

    var row = el('div', { style: 'display:flex; gap:10px; flex-wrap:wrap;' });
    var still = el('button', { type: 'button', class: 'btn btn-primary btn-sm', style: 'font-weight:700;' }, 'لسه شغال');
    still.addEventListener('click', async function () {
      still.disabled = true;
      await refreshPresence();
      markRead(n.id);
      box.remove();
      toast('success', 'تمام، سجلنا إنك لسه على الخدمة.');
    });
    var done = el('button', { type: 'button', class: 'btn btn-outline btn-sm', style: 'font-weight:700;' }, 'خلصت');
    done.addEventListener('click', async function () {
      done.disabled = true;
      var ok = await setDuty(false);
      if (ok) { markRead(n.id); box.remove(); } else { done.disabled = false; }
    });
    row.appendChild(still);
    row.appendChild(done);
    box.appendChild(row);
    host.insertBefore(box, host.firstChild);

    var card = document.getElementById('duty-card');
    if (card && card.scrollIntoView) { try { card.scrollIntoView({ behavior: 'smooth', block: 'center' }); } catch (_) {} }
  }

  function showDutyAutoOff(n) {
    var host = bannerHost();
    if (!host) return;
    var box = el('div', {
      id: 'duty-autooff-banner',
      style: 'background:#fff7ed; border:1px solid #fed7aa; border-right:5px solid #f97316; border-radius:var(--radius-lg); padding:16px 20px; margin-bottom:20px; box-shadow:var(--shadow-sm);'
    });
    box.appendChild(el('div', { style: 'font-weight:800; font-size:1rem; color:#9a3412; margin-bottom:4px;' }, n.title || 'خدمتك اتقفلت تلقائيًا'));
    box.appendChild(el('div', { style: 'font-size:0.875rem; color:#7c2d12; margin-bottom:12px; line-height:1.8;' }, n.message || 'كنت على الخدمة أكتر من 14 ساعة، فقفلناها عشان ماحدش يبعتلك شغل وانت مش متاح. تقدر ترجع بأي وقت.'));

    var row = el('div', { style: 'display:flex; gap:10px; flex-wrap:wrap;' });
    var again = el('button', { type: 'button', class: 'btn btn-primary btn-sm', style: 'font-weight:700;' }, 'أنا جاهز أرجع');
    again.addEventListener('click', async function () {
      again.disabled = true;
      var ok = await setDuty(true);
      again.disabled = false;
      if (ok) { markRead(n.id); box.remove(); }
    });
    var dismiss = el('button', { type: 'button', class: 'btn btn-ghost btn-sm' }, 'تمام');
    dismiss.addEventListener('click', function () { markRead(n.id); box.remove(); });
    row.appendChild(again);
    row.appendChild(dismiss);
    box.appendChild(row);
    host.insertBefore(box, host.firstChild);
  }

  async function refreshPresence() {
    var client = sb();
    if (!client || !state.uid) return;
    try {
      await client.from('provider_presence').update({ updated_at: new Date().toISOString() }).eq('provider_id', state.uid);
    } catch (_) {}
    pushLocation();
  }

  function markRead(id) {
    try {
      if (window.DB && typeof window.DB.markNotificationRead === 'function') {
        window.DB.markNotificationRead(id).catch(function () {});
      }
    } catch (_) {}
  }

  // ── التشغيل ────────────────────────────────────────────────
  async function currentUser(client) {
    try {
      var res = await client.auth.getUser();
      return (res && res.data && res.data.user) || null;
    } catch (_) { return null; }
  }

  async function boot() {
    if (state.booted) return;
    var client = null;
    for (var i = 0; i < 40 && !client; i++) {
      client = sb();
      if (!client) await new Promise(function (r) { setTimeout(r, 250); });
    }
    if (!client) return;

    var user = null;
    for (var j = 0; j < 40 && !user; j++) {
      user = await currentUser(client);
      if (!user) await new Promise(function (r) { setTimeout(r, 500); });
    }
    if (!user) return;

    state.uid = user.id;
    state.booted = true;

    hideLegacyToggle();
    await loadPresence();
    await loadProfileState();
    renderSwitch();
    if (state.onDuty) startLocation();

    await loadOffers();
    state.offersTimer = setInterval(loadOffers, OFFERS_POLL_MS);
    state.tickTimer = setInterval(tickCountdowns, 1000);

    checkDutyNotifications();
    state.noticeTimer = setInterval(checkDutyNotifications, NOTIFY_MS);

    document.addEventListener('visibilitychange', function () {
      if (document.visibilityState === 'visible') {
        pushLocation();
        checkDutyNotifications();
        loadOffers();
      }
    });
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot);
  else boot();

  window.ProviderDuty = {
    refresh: function () { return loadPresence().then(function () { renderSwitch(); return loadOffers(); }); },
    setDuty: setDuty,
    loadOffers: loadOffers,
    state: state
  };
})();
