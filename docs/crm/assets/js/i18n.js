/**
 * CARAK CRM - Bilingual (Arabic RTL / English LTR) Dictionary & Helpers
 */

export const TRANSLATIONS = {
  ar: {
    brand: 'CARAK CRM',
    subtitle: 'نظام إدارة العملاء والمبيعات — كارك',
    nav: {
      dashboard: 'لوحة التحكم',
      leads: 'العملاء (Leads)',
      addLead: 'إضافة عميل',
      importExcel: 'استيراد Excel',
      pipeline: 'مسار المبيعات',
      requests: 'طلبات العملاء',
      activities: 'الأنشطة والمتابعات',
      tasks: 'المهام والتنبيهات',
      partners: 'الموردون والشركاء',
      orders: 'الطلبات والفلوس',
      owner: 'لوحة المالك',
      staff: 'إدارة الموظفين',
      targets: 'الأهداف والأداء',
      approvals: 'طلبات الموافقة',
      permissions: 'إدارة الصلاحيات',
      trash: 'سلة المحذوفات',
      backup: 'النسخ الاحتياطي',
      audit: 'سجل العمليات',
      reports: 'التقارير والتصدير',
      settings: 'إعدادات CRM',
    },
    common: {
      search: 'بحث بالاسم، الهاتف، السيارة...',
      filter: 'تصفية',
      save: 'حفظ',
      view: 'عرض',
      exportCsv: 'تصدير CSV',
      exportExcel: 'تصدير Excel',
      loading: 'جاري التحميل...',
      noData: 'لا توجد بيانات مطابقة',
      notConnectedTitle: 'الاتصال بـ Supabase غير متاح حاليًا',
      notConnectedBody: 'يرجى ربط مشروع Supabase وتنفيذ ملفات SQL أولًا، أو إدخال بيانات الاتصال من صفحة إعدادات CRM.',
      commissionNotice: 'EGP | عمولة المنصة 10% (نظام CARAK محفوظ)',
      prev: 'السابق',
      next: 'التالي',
      page: 'صفحة',
      of: 'من',
      all: 'الكل',
      actions: 'إجراءات',
    },
  },
  en: {
    brand: 'CARAK CRM',
    subtitle: 'Customer & Sales Management — CARAK',
    nav: {
      dashboard: 'CRM Dashboard',
      leads: 'Leads List',
      addLead: 'Add New Lead',
      importExcel: 'Smart Excel Import',
      pipeline: 'Sales Pipeline',
      requests: 'Lead Requests',
      activities: 'Activities',
      tasks: 'Tasks & Alerts',
      partners: 'Partners',
      orders: 'Orders & Money',
      owner: 'Owner board',
      staff: 'Staff Management',
      targets: 'Targets & Performance',
      approvals: 'Approvals',
      permissions: 'Permissions',
      trash: 'Trash',
      backup: 'Backup & Restore',
      audit: 'Audit Logs',
      reports: 'Reports & Export',
      settings: 'CRM Settings',
    },
    common: {
      search: 'Search by name, phone, car...',
      filter: 'Filter',
      save: 'Save',
      view: 'View',
      exportCsv: 'Export CSV',
      exportExcel: 'Export Excel',
      loading: 'Loading...',
      noData: 'No matching records found',
      notConnectedTitle: 'Supabase Connection Unavailable',
      notConnectedBody: 'Please connect Supabase and run the SQL migrations first, or configure URL & Anon Key in CRM Settings.',
      commissionNotice: 'EGP | 10% Platform Commission (CARAK preserved)',
      prev: 'Previous',
      next: 'Next',
      page: 'Page',
      of: 'of',
      all: 'All',
      actions: 'Actions',
    },
  },
};

export function getLang() {
  return localStorage.getItem('carak_crm_lang') || 'ar';
}

export function setLang(lang) {
  const next = lang === 'en' ? 'en' : 'ar';
  localStorage.setItem('carak_crm_lang', next);
  document.documentElement.lang = next;
  document.documentElement.dir = next === 'ar' ? 'rtl' : 'ltr';
  return next;
}

export function t(path, lang = getLang()) {
  const parts = path.split('.');
  let cur = TRANSLATIONS[lang] || TRANSLATIONS.ar;
  for (const p of parts) {
    cur = cur?.[p];
    if (cur === undefined) return path;
  }
  return cur;
}

export function labelOf(catalog, key, lang = getLang()) {
  const item = catalog.find((c) => c.key === key);
  if (!item) return key || '—';
  return lang === 'ar' ? item.ar : item.en;
}
