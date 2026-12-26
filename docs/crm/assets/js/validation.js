/**
 * CARAK CRM - Input Validation & Phone Normalization
 * Mirrors public.crm_normalize_phone(TEXT) in PostgreSQL.
 */

const ARABIC_DIGITS_MAP = {
  '٠': '0', '١': '1', '٢': '2', '٣': '3', '٤': '4',
  '٥': '5', '٦': '6', '٧': '7', '٨': '8', '٩': '9',
  '۰': '0', '۱': '1', '۲': '2', '۳': '3', '۴': '4',
  '۵': '5', '۶': '6', '۷': '7', '۸': '8', '۹': '9',
};

export function normalizePhone(rawPhone) {
  if (rawPhone === null || rawPhone === undefined) return '';
  let str = String(rawPhone)
    .split('')
    .map((ch) => ARABIC_DIGITS_MAP[ch] ?? ch)
    .join('')
    .replace(/[^0-9]/g, '');

  if (!str) return '';
  if (str.startsWith('00')) str = str.slice(2);

  if (str.length === 11 && str.startsWith('01')) {
    str = '2' + str;
  } else if (str.length === 10 && str.startsWith('1')) {
    str = '20' + str;
  }
  return str;
}

export function isValidPhone(rawPhone) {
  const norm = normalizePhone(rawPhone);
  return norm.length >= 6 && norm.length <= 15;
}

export function validateLeadPayload(payload) {
  if (!payload.name || String(payload.name).trim().length < 2) {
    throw new Error('الاسم مطلوب (حرفان على الأقل).');
  }
  if (!isValidPhone(payload.phone)) {
    throw new Error('رقم الهاتف غير صالح. يرجى إدخال رقم صحيح.');
  }
  if (payload.stage === 'lost' && !String(payload.reason || '').trim()) {
    throw new Error('يجب تسجيل سبب الخسارة عند اختيار مرحلة Lost.');
  }
  if (payload.email && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(payload.email)) {
    throw new Error('صيغة البريد الإلكتروني غير صحيحة.');
  }
}
