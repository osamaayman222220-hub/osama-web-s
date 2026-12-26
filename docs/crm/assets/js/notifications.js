/**
 * CARAK CRM - Notifications Service
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';

export const notificationsService = {
  async listUnread() {
    if (!isSupabaseConfigured()) return [];
    const supabase = getSupabaseClient();
    const { data, error } = await supabase
      .from('crm_notifications')
      .select('*')
      .eq('is_read', false)
      .order('created_at', { ascending: false })
      .limit(20);
    if (error) throw error;
    return data || [];
  },

  async markRead(id) {
    const supabase = getSupabaseClient();
    const { error } = await supabase
      .from('crm_notifications')
      .update({ is_read: true, read_at: new Date().toISOString() })
      .eq('id', id);
    if (error) throw error;
  },
};

export async function refreshNotificationBadge() {
  const badge = document.getElementById('notif-count');
  if (!badge) return;
  try {
    const list = await notificationsService.listUnread();
    badge.textContent = String(list.length);
  } catch {
    badge.textContent = '0';
  }
}
