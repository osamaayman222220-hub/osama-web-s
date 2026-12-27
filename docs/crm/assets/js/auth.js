/**
 * CARAK CRM - Authentication, Session Guard & Staff Profile Helper
 * Uses Supabase Auth exclusively (never insecure custom password tables).
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';

export async function getCurrentUser() {
  if (!isSupabaseConfigured()) return null;
  const supabase = getSupabaseClient();
  const { data, error } = await supabase.auth.getUser();
  if (error) return null;
  return data?.user || null;
}

export async function getCurrentStaffProfile() {
  if (!isSupabaseConfigured()) return null;
  const user = await getCurrentUser();
  if (!user) return null;
  const supabase = getSupabaseClient();
  const { data, error } = await supabase
    .from('crm_staff')
    .select('*')
    .eq('user_id', user.id)
    .maybeSingle();
  if (error) throw error;
  return data;
}

export async function signInWithPassword(email, password) {
  const supabase = getSupabaseClient();
  const { data, error } = await supabase.auth.signInWithPassword({ email, password });
  if (error) throw error;

  const { data: staff, error: staffErr } = await supabase
    .from('crm_staff')
    .select('id, is_active, role')
    .eq('user_id', data.user.id)
    .maybeSingle();

  if (staffErr || !staff || !staff.is_active) {
    await supabase.auth.signOut().catch(() => {});
    throw new Error('حسابك معطل أو غير مسجل في قائمة الموظفين. تواصل مع المدير العام.');
  }

  try {
    await supabase.rpc('crm_log_auth_event', { p_event: 'LOGIN' });
  } catch { /* non-fatal if migration 018 not yet applied */ }
  return data;
}

export async function signOut() {
  if (!isSupabaseConfigured()) return;
  const supabase = getSupabaseClient();
  try {
    await supabase.rpc('crm_log_auth_event', { p_event: 'LOGOUT' });
  } catch { /* non-fatal */ }
  const { error } = await supabase.auth.signOut();
  if (error) throw error;
  // A session is over: the employee code unlock must not survive it.
  try {
    Object.keys(sessionStorage)
      .filter((k) => k.startsWith('crm_code_unlock'))
      .forEach((k) => sessionStorage.removeItem(k));
  } catch { /* nothing to clear */ }
}
