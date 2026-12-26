/**
 * CARAK CRM - Backup & Restore Controller (backup.html)
 * Exports full JSON snapshot with SHA-256 checksum & schema_version validation.
 * Note: Excel export is NOT a database backup; only validated JSON snapshots
 * with matching schema_version ('carak-crm-v1.0') can be restored via RPC.
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { t } from './i18n.js';
import { escapeHtml, formatDateTime, showToast } from './app.js';

export const BACKUP_SCHEMA_VERSION = 'carak-crm-v1.0';

export async function computeSha256(text) {
  const data = new TextEncoder().encode(text);
  const hashBuf = await crypto.subtle.digest('SHA-256', data);
  return Array.from(new Uint8Array(hashBuf))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

export async function validateBackupPayload(parsed) {
  if (!parsed || typeof parsed !== 'object') {
    throw new Error('ملف النسخة الاحتياطية غير صالح (JSON غير سليم).');
  }
  if (parsed.schema_version !== BACKUP_SCHEMA_VERSION) {
    throw new Error(`إصدار النسخة غير متوافق: ${parsed.schema_version || 'غير معروف'} (المطلوب: ${BACKUP_SCHEMA_VERSION})`);
  }
  if (!parsed.data || typeof parsed.data !== 'object') {
    throw new Error('بيانات النسخة الاحتياطية مفقودة.');
  }
  if (!parsed.checksum_sha256) {
    throw new Error('بصمة التحقق (SHA-256) مفقودة في الملف.');
  }
  const expected = await computeSha256(JSON.stringify(parsed.data));
  if (expected !== parsed.checksum_sha256) {
    throw new Error('فشل التحقق من سلامة الملف: تم تعديل المحتوى أو تلفه.');
  }
  return true;
}

export async function mountBackupPage(ctx) {
  const { lang } = ctx;
  const btnExport = document.getElementById('btn-backup-export');
  const fileInput = document.getElementById('backup-file');
  const previewEl = document.getElementById('backup-preview');
  const historyEl = document.getElementById('backup-history');

  let validatedBackup = null;

  async function loadHistory() {
    if (!isSupabaseConfigured()) {
      historyEl.innerHTML = `<div class="crm-empty">${escapeHtml(t('common.notConnectedTitle', lang))}</div>`;
      return;
    }
    try {
      const supabase = getSupabaseClient();
      const { data, error } = await supabase
        .from('crm_backup_snapshots')
        .select('*, actor:crm_staff(full_name)')
        .order('created_at', { ascending: false })
        .limit(20);
      if (error) throw error;
      historyEl.innerHTML = (data || []).length
        ? `<div class="crm-table-wrap"><table class="crm-table"><thead><tr><th>Action</th><th>Version</th><th>Counts</th><th>By</th><th>Date</th></tr></thead><tbody>
          ${data.map((b) => `<tr><td><span class="crm-pill">${escapeHtml(b.action)}</span></td><td>${escapeHtml(b.schema_version)}</td><td><code>${escapeHtml(JSON.stringify(b.row_counts))}</code></td><td>${escapeHtml(b.actor?.full_name || '—')}</td><td>${escapeHtml(formatDateTime(b.created_at, lang))}</td></tr>`).join('')}
        </tbody></table></div>`
        : `<div class="crm-empty">${escapeHtml(t('common.noData', lang))}</div>`;
    } catch (err) {
      historyEl.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
    }
  }

  btnExport.addEventListener('click', async () => {
    if (!isSupabaseConfigured()) {
      showToast(t('common.notConnectedTitle', lang), 'warning');
      return;
    }
    try {
      const supabase = getSupabaseClient();
      const [leads, staff, tasks, activities, settings] = await Promise.all([
        supabase.from('crm_leads').select('*'),
        supabase.from('crm_staff').select('*'),
        supabase.from('crm_tasks').select('*'),
        supabase.from('crm_activities').select('*'),
        supabase.from('crm_settings').select('*'),
      ]);

      const dataObj = {
        crm_leads: leads.data || [],
        crm_staff: staff.data || [],
        crm_tasks: tasks.data || [],
        crm_activities: activities.data || [],
        crm_settings: settings.data || [],
      };
      const checksum = await computeSha256(JSON.stringify(dataObj));
      const rowCounts = {
        crm_leads: dataObj.crm_leads.length,
        crm_staff: dataObj.crm_staff.length,
        crm_tasks: dataObj.crm_tasks.length,
        crm_activities: dataObj.crm_activities.length,
        crm_settings: dataObj.crm_settings.length,
      };

      const snapshot = {
        schema_version: BACKUP_SCHEMA_VERSION,
        created_at: new Date().toISOString(),
        row_counts: rowCounts,
        checksum_sha256: checksum,
        data: dataObj,
      };

      await supabase.rpc('crm_log_backup', {
        p_action: 'BACKUP',
        p_schema_version: BACKUP_SCHEMA_VERSION,
        p_row_counts: rowCounts,
        p_checksum: checksum,
      });

      const blob = new Blob([JSON.stringify(snapshot, null, 2)], { type: 'application/json;charset=utf-8' });
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download = `carak_crm_backup_${new Date().toISOString().replace(/[:.]/g, '-')}.json`;
      document.body.appendChild(a);
      a.click();
      a.remove();
      URL.revokeObjectURL(url);

      showToast(lang === 'ar' ? 'تم إنشاء وتحميل النسخة الاحتياطية بنجاح' : 'Backup downloaded', 'success');
      await loadHistory();
    } catch (err) {
      showToast(err.message, 'error');
    }
  });

  fileInput.addEventListener('change', async (e) => {
    const file = e.target.files[0];
    if (!file) return;
    validatedBackup = null;
    try {
      const parsed = JSON.parse(await file.text());
      await validateBackupPayload(parsed);
      validatedBackup = parsed;
      previewEl.innerHTML = `
        <div class="crm-alert crm-alert-warning" style="margin:0 0 12px">
          <strong>${lang === 'ar' ? 'معاينة النسخة الاحتياطية السليمة:' : 'Valid Backup Preview:'}</strong><br/>
          ${lang === 'ar' ? 'الإصدار:' : 'Version:'} <code>${escapeHtml(parsed.schema_version)}</code> |
          ${lang === 'ar' ? 'التاريخ:' : 'Created:'} ${escapeHtml(formatDateTime(parsed.created_at, lang))}<br/>
          Leads: ${parsed.data.crm_leads?.length || 0} | Staff: ${parsed.data.crm_staff?.length || 0} | Tasks: ${parsed.data.crm_tasks?.length || 0} | Activities: ${parsed.data.crm_activities?.length || 0}
        </div>
        <button type="button" id="btn-backup-restore" class="btn btn-danger">${lang === 'ar' ? 'تأكيد استعادة النسخة الاحتياطية' : 'Confirm Restore'}</button>
      `;

      document.getElementById('btn-backup-restore').addEventListener('click', async () => {
        if (!isSupabaseConfigured()) {
          showToast(t('common.notConnectedTitle', lang), 'error');
          return;
        }
        const ok = window.confirm(
          lang === 'ar'
            ? 'تحذير: سيتم استعادة بيانات العملاء من هذه النسخة (Super Admin فقط). هل أنت متأكد؟'
            : 'Confirm restoring leads from this backup?'
        );
        if (!ok) return;
        try {
          const supabase = getSupabaseClient();
          const { data: res, error } = await supabase.rpc('crm_restore_backup_safe', { p_backup: validatedBackup });
          if (error) throw error;
          showToast(`${lang === 'ar' ? 'تمت الاستعادة بنجاح:' : 'Restored:'} ${res.restored_leads}`, 'success');
          await loadHistory();
        } catch (err) {
          showToast(err.message, 'error');
        }
      });
    } catch (err) {
      previewEl.innerHTML = `<div class="crm-alert crm-alert-danger" style="margin:0">${escapeHtml(err.message)}</div>`;
    }
  });

  await loadHistory();
}
