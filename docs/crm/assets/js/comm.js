/**
 * CARAK CRM - outbound communication helpers.
 * wa.me and mailto only: the message opens in the user's own WhatsApp or mail
 * app and he taps send. Nothing is sent by this app, and no account or key is
 * involved. Using a button logs an activity so the timeline and last touch
 * update by themselves.
 */

import { getSupabaseClient } from './supabase.js';
import { LEAD_TYPES } from './config.js';
import { escapeHtml, showToast } from './app.js';

const INTRO = 'أنا من كارك — كل ما تحتاجه لسيارتك في مكان واحد (قطع غيار، صيانة، وونش إنقاذ). بنشتغل في الشرقية.';

export const COMM_TEMPLATES = {
  // First contact with a workshop / parts trader / tow truck we want as a partner.
  partner_onboarding: {
    ar: (name) => `أهلاً ${name}،\n${INTRO}\nإحنا بنوصّل عملاء الشرقية لورش وموَرّدين موثوقين، والشغل اللي بييجي من كارك بيوصلكم جاهز — العميل بيسأل، إحنا بنرشّح، ونتقابل على الحساب: 10% على الطلبات اللي تيجي من كارك والباقي ليكم.\nينفع نتكلم 5 دقايق ونشوف لو يناسبكم؟`,
    en: (name) => `Hello ${name},\n${INTRO}\nWe connect Sharqia customers with trusted workshops and suppliers. Jobs that come through CARAK reach you ready: 10% on orders that come from CARAK, the rest is yours.\nCan we talk for five minutes?`,
  },
  parts_trader: {
    ar: (name) => `أهلاً ${name}،\n${INTRO}\nعايزين نعرض قطع الغيار بتاعتكم على عملاء كارك، والعميل يطلب مننا وإحنا نوصّله لكم. الحساب: 10% على الطلبات اللي تيجي من كارك، والباقي ليكم.\nينفع نتكلم 10 دقايق؟`,
    subject: (name) => `كارك — عرض شراكة قطع غيار مع ${name}`,
  },
  workshop: {
    ar: (name) => `أهلاً ${name}،\n${INTRO}\nالطلبات اللي تيجي من عملاء في منطقتكم نوجّهها لكم، والحساب 10% على الطلبات اللي تيجي من كارك والباقي ليكم.\nتحبوا نبعتلكم تفاصيل الشغل إزاي بيوصل؟`,
    subject: (name) => `كارك — شغل ورشة مع ${name}`,
  },
  tow_truck: {
    ar: (name) => `أهلاً ${name}،\n${INTRO}\nعايزين نعرف مناطق شغلكم ومواعيدكم، ولو عندكم سعر للكيلو نقوله للعميل من الأول. الحساب: 10% على الطلبات اللي تيجي من كارك.\nينفع نتكلم؟`,
    subject: (name) => `كارك — تعاون ونش إنقاذ مع ${name}`,
  },
  customer: {
    ar: (name) => `أهلاً ${name}،\nمعاك كارك — كل ما تحتاجه لسيارتك في مكان واحد. عايزين نتأكد إن طلبك وصل صح ونساعدك في أي حاجة تانية.`,
    subject: () => 'كارك — متابعة طلبك',
  },
};

export const FOLLOWUP_TEMPLATE = (name) => `أهلاً ${name}،\nبتابع معاك بخصوص رسالتي السابقة من كارك. لو مش مناسب دلوقتي قولي وأنا مش هزنّ تاني.`;

export function templateFor(lead) {
  if (lead?.type === 'partner_onboarding') return COMM_TEMPLATES.partner_onboarding;
  const key = lead?.type === 'parts_trader' || lead?.type === 'workshop' || lead?.type === 'tow_truck' ? lead.type : 'customer';
  return COMM_TEMPLATES[key];
}

/** Egyptian numbers stored as 01xxxxxxxxx become 201xxxxxxxxx for wa.me. */
export function waNumber(rawPhone) {
  const digits = String(rawPhone || '').replace(/[^\d]/g, '');
  if (!digits) return '';
  if (digits.startsWith('00')) return digits.slice(2);
  if (digits.startsWith('20')) return digits;
  if (digits.startsWith('0')) return '20' + digits.slice(1);
  if (digits.length === 10) return '20' + digits;
  return digits;
}

export function waUrl(phone, text) {
  const n = waNumber(phone);
  if (!n) return '';
  return `https://wa.me/${n}?text=${encodeURIComponent(text)}`;
}

export function mailtoUrl(email, subject, body) {
  if (!email) return '';
  return `mailto:${email}?subject=${encodeURIComponent(subject)}&body=${encodeURIComponent(body)}`;
}

function ensureModal() {
  let el = document.getElementById('comm-modal');
  if (el) return el;
  el = document.createElement('div');
  el.id = 'comm-modal';
  el.className = 'crm-modal-backdrop';
  el.style.display = 'none';
  el.innerHTML = `
    <div class="crm-modal" style="max-width:560px;width:calc(100% - 24px)">
      <div class="crm-modal-header">
        <h3 id="comm-title" style="margin:0;font-size:17px"></h3>
        <button type="button" class="btn btn-sm btn-ghost" id="comm-close">✕</button>
      </div>
      <div style="padding:14px 16px 18px">
        <p class="text-muted" id="comm-hint" style="margin:0 0 10px;font-size:12.5px"></p>
        <textarea id="comm-text" class="crm-textarea" rows="8" style="width:100%"></textarea>
        <div class="flex-gap" style="gap:8px;margin-top:12px;flex-wrap:wrap">
          <button type="button" class="btn btn-primary" id="comm-send-wa">واتساب</button>
          <button type="button" class="btn btn-secondary" id="comm-send-mail">إيميل</button>
          <button type="button" class="btn btn-outline" id="comm-followup">نص المتابعة</button>
        </div>
        <p class="text-muted" style="margin:10px 0 0;font-size:12px" id="comm-foot"></p>
      </div>
    </div>`;
  document.body.appendChild(el);
  el.addEventListener('click', (e) => { if (e.target === el) el.style.display = 'none'; });
  document.getElementById('comm-close').addEventListener('click', () => { el.style.display = 'none'; });
  return el;
}

/**
 * Opens the composer for one lead. Nothing is sent: each button opens the
 * user's own app, then records the activity.
 */
export function openCommModal({ lead, lang = 'ar', staffId = null, onLogged = null, logTo = 'lead' }) {
  const modal = ensureModal();
  const tpl = templateFor(lead);
  const textarea = document.getElementById('comm-text');
  const title = document.getElementById('comm-title');
  const hint = document.getElementById('comm-hint');
  const foot = document.getElementById('comm-foot');
  const waBtn = document.getElementById('comm-send-wa');
  const mailBtn = document.getElementById('comm-send-mail');
  const fuBtn = document.getElementById('comm-followup');

  title.textContent = `${lang === 'ar' ? 'رسالة إلى' : 'Message to'} ${lead.name}`;
  hint.textContent = lang === 'ar'
    ? 'راجع النص وعدّله قبل الإرسال. الزرار بيفتح واتساب أو تطبيق الإيميل عندك، ومفيش حاجة بتتبعت لوحدها.'
    : 'Review and edit before sending. The button opens your own WhatsApp or mail app; nothing is sent automatically.';
  textarea.value = tpl.ar(lead.name);
  foot.textContent = lang === 'ar'
    ? `هيتسجل نشاط على العميل باسم «رسالة واتساب» أو «إيميل» بمجرد ما تفتح التطبيق.`
    : 'An activity is logged on this customer as soon as you open the app.';
  waBtn.disabled = !waNumber(lead.phone);
  mailBtn.disabled = !lead.email;
  if (!lead.email) mailBtn.title = lang === 'ar' ? 'مفيش إيميل مسجل للعميل' : 'No email on this customer';

  modal.style.display = 'flex';
  textarea.focus();

  async function log(channel, text) {
    try {
      const supabase = getSupabaseClient();
      const { error } = await supabase.from('crm_activities').insert({
        lead_id: logTo === 'partner' ? null : lead.id,
        partner_id: logTo === 'partner' ? lead.id : null,
        staff_id: staffId,
        activity_type: channel === 'whatsapp' ? 'whatsapp' : 'email',
        outcome: `${channel === 'whatsapp' ? 'رسالة واتساب' : 'إيميل'}: ${String(text).replace(/\s+/g, ' ').slice(0, 140)}`,
        notes: text,
      });
      if (error) throw error;
      showToast(lang === 'ar'
        ? (logTo === 'partner' ? 'تم تسجيل الرسالة على الشريك' : 'تم تسجيل الرسالة على العميل')
        : 'Message logged', 'success');
      if (onLogged) onLogged();
    } catch (err) {
      showToast(lang === 'ar' ? `الرسالة اتفتحت، بس التسجيل فشل: ${err.message}` : `Opened, but logging failed: ${err.message}`, 'error');
    }
  }

  waBtn.onclick = async () => {
    const text = textarea.value.trim();
    const url = waUrl(lead.phone, text);
    if (!url) return;
    window.open(url, '_blank', 'noopener');
    await log('whatsapp', text);
    modal.style.display = 'none';
  };

  mailBtn.onclick = async () => {
    const text = textarea.value.trim();
    const url = mailtoUrl(lead.email, tpl.subject(lead.name), text);
    if (!url) return;
    window.location.href = url;
    await log('email', text);
    modal.style.display = 'none';
  };

  fuBtn.onclick = () => { textarea.value = FOLLOWUP_TEMPLATE(lead.name); textarea.focus(); };
}

export function commButtonsHtml(lead, lang = 'ar') {
  const wa = waNumber(lead.phone);
  const mail = lead.email;
  return `
    ${wa ? `<button type="button" class="btn btn-sm btn-outline comm-open" data-id="${escapeHtml(lead.id)}" title="${lang === 'ar' ? 'رسالة واتساب' : 'WhatsApp message'}">💬</button>` : ''}
    ${mail ? `<button type="button" class="btn btn-sm btn-outline comm-open" data-id="${escapeHtml(lead.id)}" title="${lang === 'ar' ? 'إيميل' : 'Email'}">✉️</button>` : ''}`;
}
