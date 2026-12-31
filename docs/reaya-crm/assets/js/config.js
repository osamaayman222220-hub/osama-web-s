/**
 * CRM رعاية - Central configuration & catalogs
 *
 * The CRM is published as its own site (osamaayman222220-hub.github.io/reaya-crm),
 * so it carries the Reaya Supabase project settings here. These are the same
 * public values the platform ships in docs/js/config.js: the project URL and the
 * publishable (anon) browser key. Never put a service_role or secret key here.
 */

export const CRM_CONFIG = {
  supabaseUrl: 'https://tfolrgauojmbeofartaq.supabase.co',
  supabaseAnonKey: 'sb_publishable_kZ_9fmxv6HTpNg9Ual_LWA_WG_tJNeF',
  currencySymbolAr: 'ج.م',
  loginPath: './login.html',
  platformUrl: 'https://osamaayman222220-hub.github.io/osama-web-s/docs/',
  adminDashboardPath: 'https://osamaayman222220-hub.github.io/osama-web-s/docs/pages/admin-dashboard.html',
  publicSitePath: 'https://osamaayman222220-hub.github.io/osama-web-s/docs/',
};

/** Provider roles this CRM covers. */
export const PROVIDER_ROLES = ['nurse', 'physiotherapist'];

export const ROLE_LABELS = {
  nurse: { ar: 'تمريض منزلي', short: 'تمريض', icon: '🩺' },
  physiotherapist: { ar: 'علاج طبيعي', short: 'علاج طبيعي', icon: '🦵' },
};

/** verification_status values found on nurse_profiles / physiotherapist_profiles. */
export const VERIFICATION_STATUS = {
  approved: { ar: 'معتمد', cls: 'status-approved' },
  pending: { ar: 'قيد المراجعة', cls: 'status-pending' },
  rejected: { ar: 'مرفوض', cls: 'status-rejected' },
  suspended: { ar: 'موقوف', cls: 'status-suspended' },
  none: { ar: 'غير محدد', cls: 'status-none' },
  no_profile: { ar: 'بدون ملف مقدم خدمة', cls: 'status-none' },
};

export const CONTRACT_STATUS = {
  not_uploaded: 'لم يُرفع',
  draft: 'مسودة',
  pending: 'قيد المراجعة',
  approved: 'معتمد',
  rejected: 'مرفوض',
};

/** document_type values used by nurse_documents and physiotherapist_documents. */
export const DOCUMENT_LABELS = {
  id_front: 'بطاقة (أمام)',
  id_back: 'بطاقة (خلف)',
  national_id: 'الرقم القومي',
  license: 'ترخيص مزاولة',
  practice_license: 'ترخيص مزاولة',
  certificate: 'شهادة',
  graduation_cert: 'شهادة تخرج',
  syndicate_card: 'كارنيه النقابة',
  platform_contract: 'عقد المنصة',
  contract: 'العقد',
};

export const DOC_REVIEW_LABELS = {
  approved: { ar: 'معتمد', cls: 'ok' },
  pending: { ar: 'قيد المراجعة', cls: 'wait' },
  rejected: { ar: 'مرفوض', cls: 'no' },
};
