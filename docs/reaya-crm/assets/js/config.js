/**
 * REAYA CRM - Central Configuration & Catalogs
 * Reads the Supabase project from the platform's own docs/js/config.js.
 * Never store service_role or secret keys here.
 */

function platformConfig() {
  return window.CARENEST_CONFIG || window.RAAYA_CONFIG || null;
}

export const CRM_CONFIG = {
  get supabaseUrl() {
    const cfg = platformConfig();
    return (cfg && cfg.supabase && cfg.supabase.url) || '';
  },
  get supabaseAnonKey() {
    const cfg = platformConfig();
    return (cfg && cfg.supabase && cfg.supabase.anonKey) || '';
  },
  get siteUrl() {
    const cfg = platformConfig();
    return (cfg && cfg.app && cfg.app.siteUrl) || '';
  },
  currencySymbolAr: 'ج.م',
  // The admin dashboard and the login page live one level up, in docs/pages/.
  loginPath: '../../pages/login.html',
  adminDashboardPath: '../../pages/admin-dashboard.html',
  publicSitePath: '../../index.html',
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
