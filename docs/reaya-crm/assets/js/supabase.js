/**
 * REAYA CRM - Supabase client adapter.
 * Reuses the platform's own client (docs/js/supabase.js) so the admin session
 * saved by the login page is the same session this CRM reads.
 */

import { CRM_CONFIG } from './config.js';

let cachedClient = null;

export class SupabaseNotConfiguredError extends Error {
  constructor(message = 'الاتصال بـ Supabase غير مهيأ: لم يتم العثور على إعدادات المنصة (docs/js/config.js).') {
    super(message);
    this.name = 'SupabaseNotConfiguredError';
  }
}

export function isSupabaseConfigured() {
  if (typeof window.getSupabase === 'function') return true;
  return Boolean(CRM_CONFIG.supabaseUrl && CRM_CONFIG.supabaseAnonKey);
}

export function getSupabaseClient() {
  if (typeof window.getSupabase === 'function') {
    const client = window.getSupabase();
    if (client) return client;
  }
  if (window.supabaseClient) return window.supabaseClient;
  if (cachedClient) return cachedClient;

  if (!CRM_CONFIG.supabaseUrl || !CRM_CONFIG.supabaseAnonKey) {
    throw new SupabaseNotConfiguredError();
  }
  if (!window.supabase || typeof window.supabase.createClient !== 'function') {
    throw new SupabaseNotConfiguredError('مكتبة @supabase/supabase-js غير محملة في الصفحة.');
  }

  cachedClient = window.supabase.createClient(CRM_CONFIG.supabaseUrl, CRM_CONFIG.supabaseAnonKey, {
    auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true },
  });
  return cachedClient;
}

export function withTimeout(promise, ms = 15000, timeoutMessage = 'انتهت مهلة الاتصال بقاعدة البيانات. تحقق من الشبكة ثم أعد المحاولة.') {
  let timer;
  const timeoutPromise = new Promise((_, reject) => {
    timer = setTimeout(() => reject(new Error(timeoutMessage)), ms);
  });
  return Promise.race([promise, timeoutPromise]).finally(() => clearTimeout(timer));
}
