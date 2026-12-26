/**
 * CARAK CRM - Graceful degradation for screens whose database objects are new.
 * The four upgrade screens (targets, approvals, customer 360, role permissions)
 * need tables/functions added by 20261226_crm_upgrade_roles_targets_approvals.sql.
 * Until that migration is applied, they say so instead of showing a raw error.
 */

const MISSING_CODES = ['42P01', '42883', 'PGRST202', 'PGRST205', 'PGRST204'];

export function isMissingDbFeature(error) {
  if (!error) return false;
  const code = String(error.code || '');
  const msg = String(error.message || '');
  if (MISSING_CODES.includes(code)) return true;
  return /does not exist|Could not find the table|schema cache|function .* not found|relation .* not found/i.test(msg);
}

export function dbUpgradeNoticeHtml(lang = 'ar') {
  return lang === 'ar'
    ? `<div class="crm-alert crm-alert-warning">
         <strong>هذه الشاشة محتاجة تحديث قاعدة البيانات.</strong><br/>
         الملف <code style="overflow-wrap:anywhere;word-break:break-word">database/migrations/20261226_crm_upgrade_roles_targets_approvals.sql</code> لسه ما اتطبقش على مشروع Supabase،
         فالجداول والدوال اللي بتقرأ منها الشاشة مش موجودة. البيانات الحالية كلها زي ما هي ومفيش حاجة اتغيرت.
       </div>`
    : `<div class="crm-alert crm-alert-warning">
         <strong>This screen needs the database upgrade.</strong><br/>
         <code style="overflow-wrap:anywhere;word-break:break-word">database/migrations/20261226_crm_upgrade_roles_targets_approvals.sql</code> has not been applied to the Supabase project yet,
         so the tables and functions this screen reads do not exist. Existing data is untouched.
       </div>`;
}
