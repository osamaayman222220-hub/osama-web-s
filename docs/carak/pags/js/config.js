// ============================================================================
// CARAK – كارك | Public Configuration, I18N Dictionary & RBAC Map
// NOTE: Only place public Supabase URL and Publishable/Anon Key here.
// NEVER place service_role key or payment secrets in frontend code!
// ============================================================================

window.CARAK_CONFIG = {
  SUPABASE_PROJECT_ID: "zgadatffggaolxpezpme",
  SUPABASE_URL: "https://zgadatffggaolxpezpme.supabase.co",
  // Set your Supabase Publishable / Anon Key from Project Settings -> API:
  SUPABASE_ANON_KEY: "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InpnYWRhdGZmZ2dhb2x4cGV6cG1lIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTYwNzMyOTIsImV4cCI6MjExMTY0OTI5Mn0.Ipj6cquhuil6dGtifmOp4l4X-bLNNbcS_I1WylSeUdQ",
  DEFAULT_LOCALE: "ar",
  CURRENCY_AR: "ج.م",
  CURRENCY_EN: "EGP",
  PLATFORM_COMMISSION_PERCENT: 10
};

window.CARAK_I18N = {
  ar: {
    brand: "CARAK – كارك",
    tagline: "منصة السيارات المصرية المتكاملة: قطع غيار، صيانة، ورش، وإنقاذ على الطريق",
    searchPlaceholder: "ابحث باسم القطعة، رقم القطعة (Part Number)، ماركة السيارة أو الموديل...",
    searchBtn: "بحث",
    home: "الرئيسية",
    products: "المتجر",
    categories: "الأقسام",
    offers: "العروض",
    services: "الورش والصيانة",
    roadside: "الإنقاذ على الطريق",
    garage: "الجراج الذكي",
    myCar: "سيارتي",
    selectCar: "اختر سيارتك",
    login: "تسجيل الدخول",
    register: "إنشاء حساب",
    account: "حسابي",
    orders: "طلباتي",
    contact: "اتصل بنا",
    cart: "السلة",
    admin: "لوحة الإدارة",
    providerPortal: "بوابة التجار والورش",
    addToCart: "أضف للسلة",
    outOfStock: "نفد المخزون",
    inStock: "متوفر",
    newCond: "جديد",
    usedCond: "مستعمل",
    currency: "ج.م",
    bookService: "احجز الخدمة",
    orderStatuses: {
      new: "جديد",
      pending: "قيد الانتظار",
      reviewing: "قيد المراجعة",
      confirmed: "تم التأكيد",
      preparing: "جاري التجهيز",
      processing: "جاري التجهيز",
      shipped: "تم الشحن",
      out_for_delivery: "خرج للتوصيل",
      delivered: "تم التسليم",
      cancelled: "ملغي",
      returned: "مرتجع",
      refunded: "تم الاسترداد"
    },
    paymentStatuses: {
      unpaid: "غير مدفوع",
      pending_verification: "بانتظار مراجعة التحويل",
      paid: "مدفوع ومؤكد",
      rejected: "تم رفض الإثبات",
      refunded: "مسترد"
    }
  },
  en: {
    brand: "CARAK",
    tagline: "Egypt's Automotive Super Platform: Parts, Workshops, Maintenance & Roadside Rescue",
    searchPlaceholder: "Search by part name, part number, car brand or model...",
    searchBtn: "Search",
    home: "Home",
    products: "Shop",
    categories: "Categories",
    offers: "Offers",
    services: "Workshops & Services",
    roadside: "Roadside Rescue",
    garage: "Smart Garage",
    myCar: "My Car",
    selectCar: "Select Your Car",
    login: "Sign In",
    register: "Sign Up",
    account: "My Account",
    orders: "My Orders",
    contact: "Contact Us",
    cart: "Cart",
    admin: "Admin Panel",
    providerPortal: "Partner Portal",
    addToCart: "Add to Cart",
    outOfStock: "Out of Stock",
    inStock: "In Stock",
    newCond: "New",
    usedCond: "Used",
    currency: "EGP",
    bookService: "Book Service",
    orderStatuses: {
      new: "New",
      pending: "Pending",
      reviewing: "Reviewing",
      confirmed: "Confirmed",
      preparing: "Preparing",
      processing: "Processing",
      shipped: "Shipped",
      out_for_delivery: "Out for Delivery",
      delivered: "Delivered",
      cancelled: "Cancelled",
      returned: "Returned",
      refunded: "Refunded"
    },
    paymentStatuses: {
      unpaid: "Unpaid",
      pending_verification: "Pending Verification",
      paid: "Paid (Verified)",
      rejected: "Proof Rejected",
      refunded: "Refunded"
    }
  }
};

window.CARAK_RBAC = {
  super_admin: ["dashboard", "products", "categories", "orders", "payments", "customers", "merchants", "workshops", "roadside", "services", "inventory", "reviews", "coupons", "banners", "ads", "subscriptions", "content", "support", "reports", "audit", "database", "settings", "employees"],
  product_manager: ["dashboard", "products", "categories", "coupons", "banners", "ads", "content"],
  order_manager: ["dashboard", "orders", "services", "support"],
  finance_manager: ["dashboard", "payments", "orders", "subscriptions", "reports"],
  merchant_manager: ["dashboard", "merchants", "products", "subscriptions", "reports"],
  service_manager: ["dashboard", "workshops", "services", "roadside", "reviews"],
  customer_service: ["dashboard", "orders", "customers", "reviews", "services", "roadside", "support"],
  inventory_manager: ["dashboard", "inventory", "products"]
};

window.CARAK_ROLE_LABELS = {
  super_admin: "Super Admin (مدير عام)",
  product_manager: "مدير المنتجات",
  order_manager: "مدير الطلبات",
  finance_manager: "المدير المالي",
  merchant_manager: "مدير التجار والموردين",
  service_manager: "مدير الورش والإنقاذ",
  customer_service: "خدمة العملاء",
  inventory_manager: "مدير المخزون"
};
