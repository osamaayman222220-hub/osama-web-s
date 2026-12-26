/**
 * CARAK CRM - Centralized Supabase Client Adapter (SDK v2.49.1)
 * Reuses window.carakSupabase / window.supabaseClient if present in host app.
 * Never embeds service_role or secret keys.
 */

import { CRM_CONFIG } from './config.js';

let cachedClient = null;

export class SupabaseNotConfiguredError extends Error {
  constructor(message = 'الاتصال بـ Supabase غير مهيأ بعد. يرجى إدخال المفتاح العام (Anon / Publishable Key) في صفحة إعدادات CRM.') {
    super(message);
    this.name = 'SupabaseNotConfiguredError';
  }
}

export function isSupabaseConfigured() {
  if (window.carakSupabase || window.supabaseClient) return true;
  return Boolean(CRM_CONFIG.supabaseUrl && CRM_CONFIG.supabaseAnonKey);
}

export function getSupabaseClient() {
  if (window.carakSupabase) return window.carakSupabase;
  if (window.supabaseClient) return window.supabaseClient;
  if (cachedClient) return cachedClient;

  const url = CRM_CONFIG.supabaseUrl;
  const key = CRM_CONFIG.supabaseAnonKey;

  if (!url || !key) {
    throw new SupabaseNotConfiguredError();
  }

  if (!window.supabase || typeof window.supabase.createClient !== 'function') {
    throw new SupabaseNotConfiguredError(
      'مكتبة @supabase/supabase-js (v2.49.1) غير محملة في الصفحة.'
    );
  }

  cachedClient = window.supabase.createClient(url, key, {
    auth: {
      persistSession: true,
      autoRefreshToken: true,
    },
  });
  return cachedClient;
}

export function resetSupabaseClientCache() {
  cachedClient = null;
}

export function withTimeout(promise, ms = 10000, timeoutMessage = 'انتهت مهلة الاتصال بقاعدة البيانات (Timeout). تحقق من الشبكة أو إعدادات CORS.') {
  let timer;
  const timeoutPromise = new Promise((_, reject) => {
    timer = setTimeout(() => reject(new Error(timeoutMessage)), ms);
  });
  return Promise.race([promise, timeoutPromise]).finally(() => clearTimeout(timer));
}

export async function testSupabaseConnection() {
  if (!isSupabaseConfigured()) {
    return {
      ok: false,
      step: 'config',
      message: 'لم يتم إدخال Supabase Public Anon / Publishable Key بعد.',
    };
  }

  try {
    const supabase = getSupabaseClient();
    const { data: userRes, error: authErr } = await withTimeout(supabase.auth.getUser(), 8000);
    if (authErr && authErr.message !== 'Auth session missing!') {
      return { ok: false, step: 'auth', message: authErr.message };
    }

    const { error: dbErr } = await withTimeout(
      supabase.from('crm_leads').select('id', { count: 'exact', head: true }),
      8000
    );

    if (dbErr) {
      return {
        ok: false,
        step: 'database',
        signedIn: Boolean(userRes?.user),
        message: dbErr.message,
      };
    }

    return {
      ok: true,
      signedIn: Boolean(userRes?.user),
      message: userRes?.user
        ? 'الاتصال بـ Supabase وجداول CRM يعمل بنجاح.'
        : 'الاتصال بـ Supabase يعمل، لكنك غير مسجل الدخول حاليًا (سيتم تطبيق RLS).',
    };
  } catch (err) {
    return { ok: false, step: 'network', message: err.message };
  }
}
