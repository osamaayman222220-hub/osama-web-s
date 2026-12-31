/**
 * REAYA CRM - Session guard for the platform admin.
 * Same rule as the admin dashboard: a signed-in user whose profiles.role = 'admin'.
 */

import { getSupabaseClient, isSupabaseConfigured, withTimeout } from './supabase.js';
import { CRM_CONFIG } from './config.js';

export function currentPagePath() {
  // Absolute path the login page can send the admin back to.
  const path = window.location.pathname;
  return path.startsWith('/') ? path : `/${path}`;
}

export function goToLogin() {
  const target = `${CRM_CONFIG.loginPath}?redirect=${encodeURIComponent(currentPagePath())}`;
  window.location.replace(target);
}

export async function getSessionUser() {
  if (!isSupabaseConfigured()) return null;
  const supabase = getSupabaseClient();
  const { data, error } = await withTimeout(supabase.auth.getSession(), 10000);
  if (error) return null;
  return data?.session?.user || null;
}

export async function getAdminProfile() {
  const user = await getSessionUser();
  if (!user) return { user: null, profile: null, reason: 'no_session' };

  const supabase = getSupabaseClient();
  const { data, error } = await withTimeout(
    supabase.from('profiles').select('id, full_name, email, role, is_active').eq('id', user.id).maybeSingle(),
    12000
  );

  if (error) throw error;
  if (!profileIsAdmin(data)) return { user, profile: data || null, reason: 'not_admin' };
  return { user, profile: data, reason: null };
}

export function profileIsAdmin(profile) {
  return Boolean(profile && profile.role === 'admin' && profile.is_active !== false);
}

export async function signOut() {
  if (!isSupabaseConfigured()) return;
  const supabase = getSupabaseClient();
  await supabase.auth.signOut().catch(() => {});
}
