// ============================================================
// رعاية | REAYA — حالة الخدمة (متاح للشغل)
//
// المصدر الوحيد للحقيقة هو provider_presence.on_duty:
//   - القاعدة بتقرر: مفيش مطابقة إلا لو on_duty = true.
//   - الدخول في الخدمة محتاج جهاز مسجّل، وده بيرجع من set_on_duty
//     كـ {ok:false, error:'no_device'} — وقتها المفتاح مابيتقلبش،
//     لأن وعد الشغل من غير إشعار وعد مش هنقدر ننفذه.
//   - الموقع بيكتب lat/lng كل دقيقة وهو في الخدمة: ده مش شرط
//     للمطابقة، بس بيخلي الترتيب بالمسافة بدل المحافظة.
//
// الملف بيتحمّل على لوحة الممرض ولوحة أخصائي العلاج الطبيعي، وبيشتغل
// على user id بتاع الكادر في الحالتين.
// ============================================================
(function () {
  'use strict';

  var LOCATION_MS = 60000;   // كل دقيقة
  var NOTIFY_MS = 60000;     // فحص إشعارات الخدمة كل دقيقة
  var NOTICE_SEEN = {};      // عشان مانكررش نفس البانر كل دقيقة

  var state = {
    uid: null,
    onDuty: false,
    dutySince: null,
    snoozedUntil: null,
    hasRow: false,
    busy: false,
    locTimer: null,
    noticeTimer: null,
    booted: false
  };

  function sb() {
    try {
      return window.getSupabase ? window.getSupabase() : null;
    } catch (_) {
      return null;
    }
  }

  function toast(kind, msg) {
    try {
      if (window.Toast && typeof window.Toast[kind] === 'function') {
        window.Toast[kind](msg);
      }
    } catch (_) {}
  }

  function el(tag, attrs, text) {
    var node = document.createElement(tag);
    if (attrs) {
      Object.keys(attrs).forEach(function (k) {
        if (k === 'style') node.setAttribute('style', attrs[k]);
        else if (k === 'class') node.className = attrs[k];
        else if (k.indexOf('on') === 0 && typeof attrs[k] === 'function') {
          node.addEventListener(k.slice(2), attrs[k]);
        } else node.setAttribute(k, attrs[k]);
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
    if (h >= 1) return h + ' ساعة' + (h > 10 ? '' : '') + (m ? ' و' + m + ' دقيقة' : '');
    return m + ' دقيقة';
  }

  function fmtTime(iso) {
    if (!iso) return '';
    try {
      return new Date(iso).toLocaleTimeString('ar-EG', { hour: '2-digit', minute: '2-digit' });
    } catch (_) {
      return '';
    }
  }

  // ── قراءة الحالة ───────────────────────────────────────────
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
        state.hasRow = true;
        state.onDuty = res.data.on_duty === true;
        state.dutySince = res.data.duty_since || null;
        state.snoozedUntil = res.data.snoozed_until || null;
      } else {
        state.hasRow = false;
        state.onDuty = false;
        state.dutySince = null;
        state.snoozedUntil = null;
      }
    } catch (_) {
      // القراءة فشلت: منعرضش حالة كاذبة، بنسيب المفتاح على حاله
    }
  }

  // ── الرسم ──────────────────────────────────────────────────
  function mountNode() {
    return document.getElementById('duty-mount');
  }

  function bannerNode() {
    return document.getElementById('duty-banner-mount');
  }

  function render() {
    var mount = mountNode();
    if (!mount) return;

    var snoozed = state.snoozedUntil && new Date(state.snoozedUntil).getTime() > Date.now();
    var sub;
    if (state.onDuty) {
      var since = hoursSince(state.dutySince);
      sub = since ? 'متاح للشغل — بقالك ' + since : 'متاح للشغل — الطلبات بتوصل لك';
    } else if (snoozed) {
      sub = 'مش دلوقتي — العروض متوقفة لحد آخر اليوم (' + fmtTime(state.snoozedUntil) + ' لو حبيت ترجع قبل كده)';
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
      setDuty(wanted).then(function (ok) {
        input.disabled = false;
        input.checked = state.onDuty;
        if (!ok && wanted) {
          // المفتاح مايتقلبش: الحالة اللي في القاعدة هي اللي بتظهر
          input.checked = state.onDuty;
        }
      });
    });
    label.appendChild(input);
    label.appendChild(el('span', { class: 'slider' }));
    card.appendChild(label);

    mount.appendChild(card);
    mount.appendChild(noDevicePanel());
    renderProfileFlagHint(mount);
  }

  function noDevicePanel() {
    var box = el('div', {
      id: 'duty-nodevice',
      style: 'display:none; background:#fff7ed; border:1px solid #fed7aa; border-right:5px solid #f97316; border-radius:var(--radius); padding:14px 18px; margin-top:12px;'
    });
    box.appendChild(el('div', { style: 'font-weight:800; font-size:0.95rem; color:#9a3412; margin-bottom:6px;' }, 'سجّلي الإشعارات الأول'));
    box.appendChild(el('div', {
      style: 'font-size:0.85rem; color:#7c2d12; line-height:1.8; margin-bottom:10px;'
    }, 'من غير إشعارات، الطلبات مش هتوصلك — ومش هنخليك تستني شغل مش جاي. افتحي تطبيق رعاية، واسمحي بالإشعارات، وبعدها ارجعي هنا.'));
    var btn = el('button', {
      type: 'button',
      class: 'btn btn-primary btn-sm',
      id: 'duty-nodevice-retry',
      style: 'font-weight:700;'
    }, 'فعّلت الإشعارات — جرّبي تاني');
    btn.addEventListener('click', async function () {
      btn.disabled = true;
      btn.textContent = 'بنتأكد…';
      var ok = await setDuty(true);
      btn.disabled = false;
      btn.textContent = 'فعّلت الإشعارات — جرّبي تاني';
      if (ok) {
        hideNoDevice();
        toast('success', 'أنت دلوقتي متاح للشغل.');
      } else {
        toast('warning', 'لسه مفيش جهاز مسجّل. اتأكدي إن الإشعارات مسموحة في تطبيق رعاية.');
      }
    });
    box.appendChild(btn);
    return box;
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

  // تنبيه صغير: المطابقة بتحتاج كمان «استقبال طلبات جديدة» مفتوح في الملف
  function renderProfileFlagHint(mount) {
    var toggle = document.getElementById('accepting-toggle');
    var existing = document.getElementById('duty-profile-hint');
    if (existing) existing.remove();
    if (!toggle || toggle.checked || !state.onDuty) return;
    var hint = el('div', {
      id: 'duty-profile-hint',
      style: 'margin-top:10px; font-size:0.8rem; color:#92400e; background:#fffbeb; border:1px solid #fde68a; border-radius:var(--radius); padding:10px 14px;'
    }, 'أنت متاح للشغل، بس «استقبال طلبات جديدة» مقفول في ملفك — الطلبات مش هتوصلك غير لما تفتحه.');
    mount.appendChild(hint);
  }

  // ── تغيير الحالة ───────────────────────────────────────────
  async function setDuty(on) {
    var client = sb();
    if (!client) return false;
    if (state.busy) return false;
    state.busy = true;
    try {
      var res = await client.rpc('set_on_duty', { p_on: !!on });
      if (res && res.error) throw res.error;
      var data = res ? res.data : null;
      if (!data || data.ok !== true) {
        if (data && data.error === 'no_device') {
          state.onDuty = false;
          render();
          showNoDevice();
          return false;
        }
        throw new Error((data && data.error) || 'تعذّر تحديث الحالة');
      }
      state.onDuty = data.on_duty === true;
      await loadPresence();
      render();
      if (state.onDuty) {
        startLocation();
        toast('success', 'أنت دلوقتي متاح للشغل.');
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

  // ── الموقع وهو في الخدمة ───────────────────────────────────
  function startLocation() {
    if (state.locTimer) return;
    pushLocation();
    state.locTimer = setInterval(pushLocation, LOCATION_MS);
  }

  function stopLocation() {
    if (state.locTimer) {
      clearInterval(state.locTimer);
      state.locTimer = null;
    }
  }

  function pushLocation() {
    // فشل الموقع مش مشكلة: المطابقة بتقع على المحافظة والمدينة.
    if (!state.onDuty || document.visibilityState !== 'visible') return;
    if (!navigator.geolocation) return;
    try {
      navigator.geolocation.getCurrentPosition(function (pos) {
        var client = sb();
        if (!client) return;
        client
          .from('provider_presence')
          .update({
            lat: Number(pos.coords.latitude.toFixed(6)),
            lng: Number(pos.coords.longitude.toFixed(6)),
            updated_at: new Date().toISOString()
          })
          .eq('provider_id', state.uid)
          .then(function () {})
          .catch(function () {});
      }, function () {}, { enableHighAccuracy: false, timeout: 15000, maximumAge: 300000 });
    } catch (_) {}
  }

  // ── إشعارات الخدمة: «لسه على الخدمة؟» و«خدمتك اتقفلت تلقائيًا» ──
  async function checkDutyNotifications() {
    if (!window.DB || typeof window.DB.getNotifications !== 'function') return;
    var items = [];
    try {
      items = await window.DB.getNotifications(20);
    } catch (_) {
      return;
    }
    (items || []).forEach(function (n) {
      if (!n || n.is_read) return;
      if (n.type !== 'duty_check' && n.type !== 'duty_auto_off') return;
      if (NOTICE_SEEN[n.id]) return;
      NOTICE_SEEN[n.id] = true;
      if (n.type === 'duty_check') showDutyCheck(n);
      else showDutyAutoOff(n);
    });
  }

  function bannerHost() {
    var host = bannerNode();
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
      if (ok) {
        markRead(n.id);
        box.remove();
      } else {
        done.disabled = false;
      }
    });

    row.appendChild(still);
    row.appendChild(done);
    box.appendChild(row);
    host.insertBefore(box, host.firstChild);

    var card = document.getElementById('duty-card');
    if (card && card.scrollIntoView) {
      try { card.scrollIntoView({ behavior: 'smooth', block: 'center' }); } catch (_) {}
    }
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
      if (ok) {
        markRead(n.id);
        box.remove();
      }
    });
    var dismiss = el('button', { type: 'button', class: 'btn btn-ghost btn-sm' }, 'تمام');
    dismiss.addEventListener('click', function () {
      markRead(n.id);
      box.remove();
    });
    row.appendChild(again);
    row.appendChild(dismiss);
    box.appendChild(row);
    host.insertBefore(box, host.firstChild);
  }

  async function refreshPresence() {
    // «لسه شغال»: إشارة حياة جديدة، من غير ما نغيّر قرار الخدمة
    var client = sb();
    if (!client || !state.uid) return;
    try {
      await client
        .from('provider_presence')
        .update({ updated_at: new Date().toISOString() })
        .eq('provider_id', state.uid);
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
    } catch (_) {
      return null;
    }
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
    if (!user) return; // مش مسجل دخول: الصفحة نفسها بتتولى التحويل

    state.uid = user.id;
    state.booted = true;

    await loadPresence();
    render();
    if (state.onDuty) startLocation();

    checkDutyNotifications();
    state.noticeTimer = setInterval(checkDutyNotifications, NOTIFY_MS);

    document.addEventListener('visibilitychange', function () {
      if (document.visibilityState === 'visible') {
        pushLocation();
        checkDutyNotifications();
      }
    });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', boot);
  } else {
    boot();
  }

  window.ProviderDuty = {
    refresh: function () { return loadPresence().then(render); },
    setDuty: setDuty,
    state: state
  };
})();
