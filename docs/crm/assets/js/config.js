/**
 * CARAK CRM - Central Configuration & Domain Catalogs
 * Never store service_role or secret keys here.
 */

export const CRM_CONFIG = {
  defaultSupabaseUrl: 'https://zgadatffggaolxpezpme.supabase.co',
  get supabaseUrl() {
    return (
      window.CARAK_CONFIG?.supabaseUrl ||
      localStorage.getItem('carak_crm_supabase_url') ||
      this.defaultSupabaseUrl
    ).trim();
  },
  get supabaseAnonKey() {
    return (
      window.CARAK_CONFIG?.supabaseAnonKey ||
      localStorage.getItem('carak_crm_supabase_anon_key') ||
      'sb_publishable_8A2B2wI9V1ftJajz3TIywA_uPi0Deuj'
    ).trim();
  },
  currency: 'EGP',
  currencySymbolAr: 'ج.م',
  commissionRatePercent: 10,
  defaultPageSize: 20,
};

export const PIPELINE_STAGES = [
  { key: 'new_lead', ar: 'عميل جديد', en: 'New Lead', rank: 1, color: '#64748b' },
  { key: 'first_contact', ar: 'أول تواصل', en: 'First Contact', rank: 2, color: '#0ea5e9' },
  { key: 'interested', ar: 'مهتم', en: 'Interested', rank: 3, color: '#6366f1' },
  { key: 'negotiation', ar: 'تفاوض', en: 'Negotiation', rank: 4, color: '#f59e0b' },
  { key: 'waiting_for_decision', ar: 'بانتظار القرار', en: 'Waiting for Decision', rank: 5, color: '#8b5cf6' },
  { key: 'converted', ar: 'تم التحويل', en: 'Converted', rank: 6, color: '#10b981' },
  { key: 'lost', ar: 'مفقود', en: 'Lost', rank: 0, color: '#ef4444' },
];

export const LEAD_TYPES = [
  { key: 'customer', ar: 'عميل', en: 'Customer' },
  { key: 'parts_trader', ar: 'تاجر قطع غيار', en: 'Parts Trader' },
  { key: 'workshop', ar: 'ورشة', en: 'Workshop' },
  { key: 'tow_truck', ar: 'ونش إنقاذ', en: 'Tow Truck' },
];

export const LEAD_SOURCES = [
  { key: 'website_form', ar: 'نموذج الموقع', en: 'Website Form' },
  { key: 'company_list', ar: 'قائمة الشركة', en: 'Company List' },
  { key: 'whatsapp', ar: 'واتساب', en: 'WhatsApp' },
  { key: 'social_media', ar: 'سوشيال ميديا', en: 'Social Media' },
  { key: 'referral', ar: 'ترشيح / إحالة', en: 'Referral' },
  { key: 'manual_entry', ar: 'إدخال يدوي', en: 'Manual Entry' },
];

export const ACTIVITY_TYPES = [
  { key: 'phone_call', ar: 'مكالمة هاتفية', en: 'Phone Call' },
  { key: 'whatsapp', ar: 'واتساب', en: 'WhatsApp' },
  { key: 'meeting', ar: 'اجتماع', en: 'Meeting' },
  { key: 'email', ar: 'بريد إلكتروني', en: 'Email' },
  { key: 'follow_up', ar: 'متابعة', en: 'Follow-up' },
  { key: 'internal_note', ar: 'ملاحظة داخلية', en: 'Internal Note' },
];

export const REQUEST_TYPES = [
  { key: 'spare_parts', ar: 'طلب قطعة غيار', en: 'Spare Parts' },
  { key: 'maintenance', ar: 'طلب صيانة', en: 'Maintenance' },
  { key: 'workshop', ar: 'طلب ورشة', en: 'Workshop' },
  { key: 'tow_truck', ar: 'طلب ونش', en: 'Tow Truck' },
  { key: 'other_service', ar: 'خدمة أخرى', en: 'Other Service' },
];

export const TASK_STATUSES = [
  { key: 'pending', ar: 'قيد الانتظار', en: 'Pending' },
  { key: 'in_progress', ar: 'جاري التنفيذ', en: 'In Progress' },
  { key: 'completed', ar: 'مكتملة', en: 'Completed' },
  { key: 'cancelled', ar: 'ملغاة', en: 'Cancelled' },
];

export const TASK_PRIORITIES = [
  { key: 'low', ar: 'منخفضة', en: 'Low' },
  { key: 'medium', ar: 'متوسطة', en: 'Medium' },
  { key: 'high', ar: 'عالية', en: 'High' },
  { key: 'urgent', ar: 'عاجلة', en: 'Urgent' },
];

export const STAFF_ROLES = [
  { key: 'super_admin', ar: 'مدير عام للنظام', en: 'System Owner', level: 100 },
  { key: 'admin', ar: 'مدير إداري', en: 'Administrator', level: 80 },
  { key: 'cs_manager', ar: 'مدير خدمة العملاء', en: 'Customer Service Manager', level: 70 },
  { key: 'key_account_manager', ar: 'مسؤول كبار العملاء', en: 'Key Account Manager', level: 50 },
  { key: 'pr_manager', ar: 'مدير علاقات عامة', en: 'PR Manager', level: 45 },
  { key: 'sales_manager', ar: 'مشرف مبيعات', en: 'Sales Supervisor', level: 60 },
  { key: 'sales_employee', ar: 'مندوب مبيعات', en: 'Sales Agent', level: 40 },
  { key: 'followup_agent', ar: 'مسؤول متابعة', en: 'Follow-up Agent', level: 20 },
  { key: 'customer_support', ar: 'دعم العملاء', en: 'Customer Support', level: 30 },
];

/** Roles that may see and decide the approval queue. */
export const MANAGER_ROLES = ['super_admin', 'admin', 'cs_manager', 'sales_manager'];

/** Approval request catalog: what waits for the manager. */
export const APPROVAL_TYPES = [
  { key: 'lead_convert', ar: 'تحويل عميل إلى «تم التحويل»', en: 'Convert a lead', money: true },
  { key: 'request_discount', ar: 'خصم على طلب عميل', en: 'Discount on a request', money: true },
  { key: 'request_refund', ar: 'رد مبلغ / إلغاء طلب مدفوع', en: 'Refund or cancel a paid request', money: true },
  { key: 'lead_delete', ar: 'حذف عميل', en: 'Delete a lead', money: false },
  { key: 'lead_reassign', ar: 'نقل عميل لموظف آخر', en: 'Reassign a lead', money: false },
  { key: 'other', ar: 'طلب آخر', en: 'Other request', money: false },
];

/** Target periods the targets screen offers. */
export const TARGET_PERIODS = [
  { key: 'month', ar: 'شهري', en: 'Monthly' },
  { key: 'quarter', ar: 'ربع سنوي', en: 'Quarterly' },
];
