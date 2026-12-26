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
  { key: 'super_admin', ar: 'مدير عام للنظام', en: 'Super Admin' },
  { key: 'admin', ar: 'مدير إداري', en: 'Admin' },
  { key: 'sales_manager', ar: 'مدير مبيعات', en: 'Sales Manager' },
  { key: 'sales_employee', ar: 'موظف مبيعات', en: 'Sales Employee' },
  { key: 'customer_support', ar: 'دعم العملاء', en: 'Customer Support' },
];
