/**
 * CARAK CRM - Trash & Recovery Controller (trash.html)
 * Soft-deleted leads with Restore and Super-Admin-only Permanent Delete.
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { t } from './i18n.js?v=2';
import { escapeHtml, formatDateTime, showToast } from './app.js';

export async function mountTrashPage(ctx) {
  const { lang, currentStaff } = ctx;
  const container = document.getElementById('trash-container');

  if (!isSupabaseConfigured()) {
    container.innerHTML = `<div class="crm-empty">${escapeHtml(t('common.notConnectedTitle', lang))}</div>`;
    return;
  }

  async function load() {
    container.innerHTML = `<div class="crm-loading">${escapeHtml(t('common.loading', lang))}</div>`;
    try {
      const supabase = getSupabaseClient();
      const { data, error } = await supabase
        .from('crm_leads')
        .select('id, name, phone, deleted_at, delete_reason, deleter:crm_staff!crm_leads_deleted_by_fkey(full_name)')
        .not('deleted_at', 'is', null)
        .order('deleted_at', { ascending: false });

      if (error) throw error;
      const rows = data || [];

      if (!rows.length) {
        container.innerHTML = `<div class="crm-empty">${lang === 'ar' ? 'سلة المحذوفات فارغة' : 'Trash is empty'}</div>`;
        return;
      }

      const isSuperAdmin = currentStaff?.role === 'super_admin';

      container.innerHTML = `
        <div class="crm-table-wrap">
          <table class="crm-table">
            <thead>
              <tr>
                <th>${lang === 'ar' ? 'اسم العميل' : 'Lead Name'}</th>
                <th>${lang === 'ar' ? 'رقم الهاتف' : 'Phone'}</th>
                <th>${lang === 'ar' ? 'حُذف بواسطة' : 'Deleted By'}</th>
                <th>${lang === 'ar' ? 'تاريخ الحذف' : 'Deleted At'}</th>
                <th>${lang === 'ar' ? 'السبب' : 'Reason'}</th>
                <th>${t('common.actions', lang)}</th>
              </tr>
            </thead>
            <tbody>
              ${rows.map((r) => `
                <tr>
                  <td><strong>${escapeHtml(r.name)}</strong></td>
                  <td>${escapeHtml(r.phone)}</td>
                  <td>${escapeHtml(r.deleter?.full_name || '—')}</td>
                  <td>${escapeHtml(formatDateTime(r.deleted_at, lang))}</td>
                  <td>${escapeHtml(r.delete_reason || '—')}</td>
                  <td class="flex-gap">
                    <button type="button" class="btn btn-sm btn-primary trash-restore" data-id="${escapeHtml(r.id)}">${lang === 'ar' ? 'استعادة' : 'Restore'}</button>
                    ${isSuperAdmin ? `<button type="button" class="btn btn-sm btn-danger trash-purge" data-id="${escapeHtml(r.id)}" data-name="${escapeHtml(r.name)}">${lang === 'ar' ? 'حذف نهائي' : 'Delete Forever'}</button>` : ''}
                  </td>
                </tr>
              `).join('')}
            </tbody>
          </table>
        </div>
      `;

      container.querySelectorAll('.trash-restore').forEach((btn) => {
        btn.addEventListener('click', async () => {
          try {
            const { error: rpcErr } = await supabase.rpc('crm_restore_lead', { p_lead_id: btn.dataset.id });
            if (rpcErr) throw rpcErr;
            showToast(lang === 'ar' ? 'تمت استعادة العميل بنجاح' : 'Lead restored', 'success');
            await load();
          } catch (err) { showToast(err.message, 'error'); }
        });
      });

      container.querySelectorAll('.trash-purge').forEach((btn) => {
        btn.addEventListener('click', async () => {
          const confirmText = window.prompt(
            lang === 'ar'
              ? `تأكيد إضافي: اكتب DELETE للحذف النهائي للعميل "${btn.dataset.name}"`
              : `Type DELETE to permanently delete "${btn.dataset.name}"`
          );
          if (confirmText !== 'DELETE') {
            showToast(lang === 'ar' ? 'تم إلغاء الحذف النهائي' : 'Cancelled', 'info');
            return;
          }
          try {
            const { error: rpcErr } = await supabase.rpc('crm_hard_delete_lead', { p_lead_id: btn.dataset.id });
            if (rpcErr) throw rpcErr;
            showToast(lang === 'ar' ? 'تم الحذف النهائي وتسجيله في سجل التدقيق' : 'Permanently deleted', 'success');
            await load();
          } catch (err) { showToast(err.message, 'error'); }
        });
      });
    } catch (err) {
      container.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
    }
  }

  await load();
}
