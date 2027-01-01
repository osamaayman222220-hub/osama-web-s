// ============================================================
// رعاية - Translations (i18n)
// Bilingual: Arabic (RTL) + English (LTR)
// ============================================================

const TRANSLATIONS = {
  ar: {
    // Top Emergency Banner
    emergency_label: 'تنبيه طبي عاجل',
    emergency_notice: 'منصة رعاية للرعاية التمريضية المجدولة فقط، ولا تحل محل خدمات الطوارئ. في الطوارئ اتصل بالإسعاف فوراً.',
    emergency_call: 'إسعاف مصر 123',

    // Physiotherapy page
    physio_badge: 'العلاج الطبيعي والتأهيل الحركي المنزلي',
    physio_header_title: 'أخصائيو علاج طبيعي معتمدون في منزلك',
    physio_header_subtitle: 'جلسات علاج طبيعي وتأهيل حركي في البيت مع أخصائيين مراجَع شهاداتهم وبطاقة النقابة، بتكمّل خطة طبيبك.',
    physio_verified_note_title: 'كل الأخصائيين المعروضين هنا معتمدون',
    physio_verified_note: 'المراجعة تشمل الشهادة الجامعية وبطاقة النقابة والترخيص. الجلسات مكمّلة لخطة طبيبك، ومش بديل عن الكشف أو التشخيص.',
    physio_section_title: 'أخصائيون متاحون الآن',
    physio_services_title: 'خدمات العلاج الطبيعي المنزلي',
    physio_services_subtitle: 'الأخصائي بيحدد الجلسة بعد تقييم الحالة، والسعر بيتأكد قبل الجلسة.',
    physio_cta_title: 'محتاج جلسة علاج طبيعي في البيت؟',
    physio_cta_desc: 'ابعت المحافظة ونوع الحالة على واتساب، وهنرشّح الأخصائي المناسب.',
    physio_cta_btn: '💬 اطلب جلسة على واتساب',

    // Navigation
    nav_home: 'الرئيسية',
    nav_nurses: 'الممرضون',
    nav_physiotherapists: 'العلاج الطبيعي',
    nav_how_it_works: 'كيف يعمل',
    nav_faq: 'الأسئلة الشائعة',
    nav_contact: 'تواصل معنا',
    nav_complaints: 'الشكاوى والمقترحات',

    // صفحة الشكاوى والمقترحات
    cmp_title: 'الشكاوى والمقترحات',
    cmp_intro: 'الصفحة دي مخصصة للشكاوى والاقتراحات بس، منفصلة عن الحجز والدعم الفني. اكتب شكوتك أو اقتراحك، وفريق رعاية بيرد عليك على رقم الموبايل اللي هتكتبه.',
    cmp_type_complaint: 'شكوى',
    cmp_type_suggestion: 'اقتراح',
    cmp_subject: 'الموضوع',
    cmp_details: 'التفاصيل',
    cmp_name: 'الاسم',
    cmp_phone: 'الموبايل',
    cmp_booking: 'رقم الحجز (اختياري)',
    cmp_send: 'إرسال',
    cmp_footnote: 'كل الشكاوى بتتراجع من إدارة المنصة، والرد بيوصلك على الموبايل. للطوارئ الطبية اتصل بالإسعاف على 123.',
    cmp_success_title: 'تم إرسال رسالتك',
    cmp_success_body: 'هنراجعها ونرد عليك على رقمك.',
    cmp_back_home: 'الرجوع للرئيسية',

    // صفحة الحجز الموحدة
    book_page_title: 'حجز زيارة منزلية',
    book_page_sub: 'اختار نوع الخدمة، المزوّد، والموعد، وحدد عنوانك.',
    book_pick_nurse: 'تمريض منزلي',
    book_pick_nurse_sub: 'ممرض معتمد لزيارة منزلية',
    book_pick_physio: 'علاج طبيعي',
    book_pick_physio_sub: 'أخصائي تأهيل حركي',
    book_step1: 'اختر نوع الخدمة المطلوبة',
    book_step2_nurse: 'اختر الممرض المفضل',
    book_step2_physio: 'اختر أخصائي العلاج الطبيعي المفضل',
    book_step3: 'تفاصيل الموعد والمدة',
    book_step4: 'بيانات المريض وموقع الزيارة في مصر',
    book_summary: 'ملخص الحجز',
    book_summary_service: 'الخدمة:',
    book_summary_visit: 'الموعد:',
    book_summary_total: 'المبلغ الإجمالي:',
    book_summary_note: 'الدفع بيتم في الصفحة التالية بعد تأكيد الحجز.',
    book_confirm_btn: 'تأكيد الحجز',
    book_confirmed_title: 'تم حجز الزيارة',
    book_confirmed_ref: 'رقم الحجز:',
    book_confirmed_redirect: 'جاري تحويلك لصفحة الدفع…',
    book_confirm_pay: 'اذهب للدفع الآن',
    pay_confirmed_title: 'تم حجز الزيارة',
    pay_confirmed_sub: 'حجزك اتسجل بنجاح. باقي خطوة الدفع عشان يتأكد الموعد.',
    nav_login: 'تسجيل الدخول',
    nav_register: 'إنشاء حساب',
    nav_dashboard: 'لوحة التحكم',
    nav_profile: 'الملف الشخصي',
    nav_logout: 'تسجيل الخروج',

    // Hero
    hero_badge: 'منصة التمريض المنزلي والرعاية الصحية في مصر',
    hero_title: 'رعاية تمريضية',
    hero_title_2: 'احترافية في منزلك',
    hero_subtitle: 'نربطك بممرضين مؤهلين لرعاية آمنة في بيتك.',
    hero_book_nurse: 'احجز ممرضاً',
    hero_customer_service: 'خدمة العملاء',
    hero_chip_care: 'رعاية منزلية باهتمام وأمان',
    hero_chip_specialized: 'رعاية متخصصة',
    hero_chip_followup: 'متابعة واهتمام',
    services_list_toggle: 'عرض قائمة الخدمات الطبية',
    hero_find_nurse: 'ابحث عن ممرض',
    stat_nurses: 'كوادر تمريضية',
    stat_governorates: 'محافظات فيها كوادر',
    stat_home_care: 'رعاية منزلية',

    // Services
    services_title: 'خدماتنا التمريضية',
    services_subtitle: 'خدمات تمريضية منزلية بأيدي كوادر مؤهلة.',
    service_wound: 'رعاية الجروح',
    service_wound_desc: 'تغيير الضمادات ورعاية الجروح والقرح السريرية.',
    service_injection: 'الحقن والأدوية',
    service_injection_desc: 'حقن عضلية ووريدية وتركيب محاليل.',
    service_elderly: 'رعاية كبار السن',
    service_elderly_desc: 'رعاية يومية ومتابعة صحية لكبار السن في البيت.',
    service_postop: 'ما بعد العمليات',
    service_postop_desc: 'متابعة التعافي والمؤشرات الحيوية بعد العمليات.',
    service_baby: 'رعاية الأطفال',
    service_baby_desc: 'رعاية لحديثي الولادة والأطفال وإرشاد الأمهات.',
    service_physiotherapy: 'العلاج الطبيعي',
    service_physiotherapy_desc: 'جلسات علاج طبيعي وتأهيل حركي مع أخصائيين.',

    // How it works
    how_title: 'كيف تعمل منصة رعاية؟',
    how_step1_title: 'سجّل حسابك',
    how_step1_desc: 'سجّل كمريض لتطلب الخدمة، أو كممرض لتقدّمها.',
    how_step2_title: 'اختر الممرض',
    how_step2_desc: 'تصفح حسب المحافظة والتخصص والتقييمات.',
    how_step3_title: 'حدد الموعد والعنوان',
    how_step3_desc: 'اختر الخدمة والوقت وأرسل طلب الزيارة.',
    how_step4_title: 'استقبل الرعاية',
    how_step4_desc: 'يصلك الممرض المؤهل في موعده.',

    // Featured Nurses
    nurses_title: 'الممرضون المتاحون',
    nurses_subtitle: 'تصفح الكوادر التمريضية المسجلة في مصر',
    view_all_nurses: 'عرض جميع الممرضين ←',

    // Nurses Directory Page
    nurses_header_title: 'اعثر على الممرض المناسب لرعايتك المنزلية',
    nurses_header_subtitle: 'كوادر تمريضية للزيارات المنزلية في محافظتك.',
    filter_search_label: 'بحث سريع',
    filter_search_placeholder: '🔍 ابحث باسم الممرض أو التخصص أو المدينة...',
    filter_gov_label: 'المحافظة',
    filter_gov_all: 'كل المحافظات المتاحة',
    filter_city_label: 'المدينة / المنطقة',
    filter_city_placeholder: 'اختر المحافظة أولاً',
    filter_specialty_label: 'التخصص',
    filter_specialty_all: 'جميع التخصصات',
    filter_price_label: 'الحد الأقصى لسعر الزيارة',
    filter_price_any: 'أي سعر',
    filter_reset_btn: 'إعادة ضبط الفلاتر',
    nurses_available_title: 'الممرضون المتاحون',
    nurses_count_suffix: 'ممرض متاح',
    nurse_exp_label: 'الخبرة',
    nurse_exp_years: 'سنوات',
    nurse_price_label: 'سعر الزيارة',
    nurse_price_per_visit: 'ج.م / زيارة',
    not_specified: 'لم يحدد بعد',
    status_verified: '✓ معتمد وموثق',
    status_pending: '⏳ قيد المراجعة',
    status_unavailable: 'حالة التوثيق غير متاحة',
    btn_view_profile: 'عرض الملف الشخصي',
    btn_book_visit: '📅 احجز زيارة',
    nurse_modal_title: 'الملف المهني للممرض',
    nurse_modal_bio: 'نبذة تعريفية',
    nurse_modal_qualifications: 'المؤهلات والاعتمادات',
    nurse_modal_location: 'منطقة الخدمة',
    nurse_modal_close: 'إغلاق',
    empty_no_nurses: 'لا يوجد كادر تمريضي معتمد معروض حالياً',
    empty_no_matches: 'لا يوجد ممرضون مطابقون لمعايير البحث المحددة',
    empty_no_matches_desc: 'جرّب تغيير خيارات البحث أو تصفية المحافظة أو إعادة ضبط الفلاتر.',
    error_fetch_nurses: 'تعذّر تحميل بيانات الممرضين من قاعدة البيانات',
    btn_retry: 'إعادة المحاولة 🔄',

    // Reviews
    reviews_title: 'تقييمات وتجارب المرضى',
    reviews_subtitle: 'تقييمات حقيقية من المرضى بعد كل زيارة.',

    // FAQ
    faq_title: 'الأسئلة الشائعة',
    faq1_q: 'كيف أسجل حساباً في منصة رعاية؟',
    faq1_a: 'اضغط «إنشاء حساب»، واختر نوع الحساب (مريض أو ممرض)، وأدخل بياناتك ورقم هاتفك المصري.',
    faq2_q: 'كيف يتم حجز زيارة تمريضية؟',
    faq2_a: 'بعد تسجيل الدخول، اختر الممرض المناسب لمحافظتك، واضغط «احجز زيارة» لتحديد الموعد والعنوان.',
    faq3_q: 'في أي محافظات تعمل المنصة؟',
    faq3_a: 'الحجز متاح حالياً في الفيوم، الدقهلية، البحيرة، الغربية، وبني سويف، والتوسع لمحافظات تانية قادم مع انضمام كوادر معتمدة.',
    faq4_q: 'هل المنصة بديل عن خدمات الطوارئ؟',
    faq4_a: 'لا. رعاية للزيارات المجدولة فقط. في الطوارئ اتصل بالإسعاف على 123.',
    faq5_q: 'كيف يتم التحقق من مؤهلات الممرض؟',
    faq5_a: 'تُراجع بيانات الاعتماد والتسجيل المهني قبل منح شارة التوثيق، والخبرة ظاهرة في الملف الشخصي.',
    view_all_faqs: 'عرض جميع الأسئلة الشائعة ←',

    // Contact & Inquiry
    contact_title: 'تواصل معنا',
    contact_subtitle: 'لأي استفسار عن خدماتنا.',
    contact_email: 'البريد الإلكتروني الرسمي',
    contact_phone: 'مركز خدمة المستفيدين',
    contact_address: 'نطاق الخدمة',
    contact_address_val: 'الفيوم، الدقهلية، البحيرة، الغربية، بني سويف',
    contact_form_title: 'أرسل استفسارك',
    contact_form_desc: 'اكتب سؤالك وسنرد عليك.',
    contact_name: 'الاسم بالكامل',
    contact_phone_field: 'رقم الهاتف (مصري)',
    contact_subject: 'موضوع الاستفسار',
    contact_message: 'نص الرسالة أو الاستفسار',
    contact_send: 'إرسال الاستفسار',
    contact_subj_general: 'استفسار عام عن الخدمات',
    contact_subj_nurse: 'الانضمام ككادر تمريضي',
    contact_subj_booking: 'مساعدة في حجز زيارة',
    contact_subj_complaint: 'اقتراح أو ملاحظة',

    // CTA
    cta_nurse_title: 'هل أنت ممرض/ة مؤهل/ة؟',
    cta_nurse_desc: 'انضم لشبكة رعاية، وقدّم الرعاية في محافظتك، وزد دخلك.',
    cta_join_nurse: 'انضم ككادر تمريضي الآن',
    cta_join_patient: '👤 سجّل كمريض',

    // Footer
    footer_desc: 'منصة رعاية تربط المرضى بممرضين مؤهلين لرعاية منزلية آمنة.',
    footer_services: 'الخدمات التمريضية',
    footer_useful_links: 'روابط هامة',
    footer_account: 'الحساب',
    footer_rights: 'جميع الحقوق محفوظة.',
    footer_privacy: 'سياسة الخصوصية',
    footer_terms: 'الشروط والأحكام',
    patient_dashboard: 'لوحة المريض',
    nurse_dashboard: 'لوحة الممرض',

    // Auth
    auth_full_name: 'الاسم الكامل',
    auth_email: 'البريد الإلكتروني',
    auth_phone: 'رقم الهاتف',
    auth_password: 'كلمة المرور',
    auth_confirm_password: 'تأكيد كلمة المرور',
    auth_account_type: 'نوع الحساب',
    auth_patient: 'مريض',
    auth_nurse: 'ممرض/ممرضة',
    auth_physiotherapist: 'أخصائي علاج طبيعي',
    auth_login: 'تسجيل الدخول',
    auth_register: 'إنشاء حساب',
    auth_forgot_password: 'نسيت كلمة المرور؟',
    auth_have_account: 'لديك حساب بالفعل؟',
    auth_no_account: 'ليس لديك حساب؟',
    auth_reset_password: 'إعادة تعيين كلمة المرور',
    auth_send_reset: 'إرسال رابط الاستعادة',

    // Misc
    loading: 'جاري التحميل...',
    error_generic: 'حدث خطأ غير متوقع. يرجى المحاولة مرة أخرى.',
    success_saved: 'تم الحفظ بنجاح',
    no_data: 'لا توجد بيانات متاحة حالياً',
    lang_toggle: 'English',

    // صفحة الأسعار
    prices_title: 'الأسعار',
    prices_h1: 'أسعار واضحة قبل ما تسجّل',
    prices_lead: 'دي أسعار الخدمات في رعاية، محدَّثة من نفس قايمة الخدمات اللي الحجز بيقرا منها. السعر النهائي للزيارة بيتأكد معاك قبل الحجز، وبتشوفه في شاشة الحجز قبل ما تدفع أي حاجة.',
    prices_lead2: 'السعر بيغطي الزيارة الواحدة بالمدة المكتوبة جنبها. لو الحالة محتاجة وقت أطول، بيتحدد قبل الزيارة مش بعدها.',
    prices_col_service: 'الخدمة',
    prices_col_duration: 'المدة',
    prices_per_visit: 'للزيارة',
    prices_equivalent: 'يعادل',
    prices_loading: 'بنحمّل الأسعار…',
    prices_error: 'مش قادرين نحمّل الأسعار دلوقتي. كلّمنا على واتساب ونقولك السعر.',
    prices_empty: 'مفيش خدمات معروضة دلوقتي. كلّمنا على واتساب ونقولك السعر.',
    prices_ask: 'اسأل عن السعر على واتساب',
    prices_book: 'احجز زيارة',
    prices_back: 'الرئيسية',
  },

  en: {
    // Top Emergency Banner
    emergency_label: 'Urgent Medical Notice',
    emergency_notice: 'Scheduled home nursing only; this is not an emergency service. In an emergency, call the ambulance.',
    emergency_call: 'Egypt Ambulance 123',

    // Physiotherapy page
    physio_badge: 'In-home physiotherapy and mobility rehab',
    physio_header_title: 'Verified physiotherapists, in your home',
    physio_header_subtitle: 'In-home physiotherapy and mobility rehab with specialists whose qualifications and syndicate card were reviewed. It complements your doctor\'s plan.',
    physio_verified_note_title: 'Every specialist listed here is verified',
    physio_verified_note: 'The review covers the university degree, syndicate card and licence. Sessions complement your doctor\'s plan and do not replace an examination or diagnosis.',
    physio_section_title: 'Available now',
    physio_services_title: 'In-home physiotherapy services',
    physio_services_subtitle: 'The specialist sets the session after assessing the case, and the price is confirmed before it.',
    physio_cta_title: 'Need a physiotherapy session at home?',
    physio_cta_desc: 'Send your governorate and case type on WhatsApp and we will suggest the right specialist.',
    physio_cta_btn: '💬 Request a session on WhatsApp',

    // Navigation
    nav_home: 'Home',
    nav_nurses: 'Nurses',
    nav_physiotherapists: 'Physiotherapy',
    nav_how_it_works: 'How It Works',
    nav_faq: 'FAQ',
    nav_complaints: 'Complaints & Suggestions',

    // Complaints page
    cmp_title: 'Complaints & Suggestions',
    cmp_intro: 'This page is for complaints and suggestions only, separate from booking and support. Write your complaint or suggestion and the Reaya team will reply to the mobile number you provide.',
    cmp_type_complaint: 'Complaint',
    cmp_type_suggestion: 'Suggestion',
    cmp_subject: 'Subject',
    cmp_details: 'Details',
    cmp_name: 'Name',
    cmp_phone: 'Mobile',
    cmp_booking: 'Booking number (optional)',
    cmp_send: 'Send',
    cmp_footnote: 'Every complaint is reviewed by the platform team and the reply reaches you on your mobile. For medical emergencies call 123.',
    cmp_success_title: 'Your message was sent',
    cmp_success_body: 'We will review it and reply to your number.',
    cmp_back_home: 'Back to home',

    // Unified booking page
    book_page_title: 'Book a home visit',
    book_page_sub: 'Pick the service, the provider and the time, then set your address.',
    book_pick_nurse: 'Home nursing',
    book_pick_nurse_sub: 'A verified nurse for a home visit',
    book_pick_physio: 'Physiotherapy',
    book_pick_physio_sub: 'A rehabilitation specialist',
    book_step1: 'Choose the service you need',
    book_step2_nurse: 'Choose your preferred nurse',
    book_step2_physio: 'Choose your preferred physiotherapist',
    book_step3: 'Visit date and duration',
    book_step4: 'Patient details and visit location in Egypt',
    book_summary: 'Booking summary',
    book_summary_service: 'Service:',
    book_summary_visit: 'Visit:',
    book_summary_total: 'Total amount:',
    book_summary_note: 'Payment is completed on the next page after you confirm the booking.',
    book_confirm_btn: 'Confirm booking',
    book_confirmed_title: 'Visit booked',
    book_confirmed_ref: 'Booking number:',
    book_confirmed_redirect: 'Taking you to the payment page…',
    book_confirm_pay: 'Go to payment now',
    pay_confirmed_title: 'Visit booked',
    pay_confirmed_sub: 'Your booking is saved. One step left: payment, so the appointment is confirmed.',
    nav_contact: 'Contact',
    nav_login: 'Login',
    nav_register: 'Register',
    nav_dashboard: 'Dashboard',
    nav_profile: 'Profile',
    nav_logout: 'Logout',

    // Hero
    hero_badge: 'Home Nursing & Healthcare Platform in Egypt',
    hero_title: 'Professional Nursing',
    hero_title_2: 'Care at Your Home',
    hero_subtitle: 'We connect you with qualified nurses for safe care at home.',
    hero_book_nurse: 'Book a Nurse',
    hero_customer_service: 'Customer service',
    hero_chip_care: 'Home care with attention and safety',
    hero_chip_specialized: 'Specialized care',
    hero_chip_followup: 'Follow-up and attention',
    services_list_toggle: 'Show the medical services list',
    hero_find_nurse: 'Find a Nurse',
    stat_nurses: 'Nursing Staff',
    stat_governorates: 'Governorates with providers',
    stat_home_care: 'Home Care',

    // Services
    services_title: 'Our Nursing Services',
    services_subtitle: 'Home nursing services delivered by qualified staff.',
    service_wound: 'Wound Care',
    service_wound_desc: 'Dressing changes and wound and pressure-ulcer care.',
    service_injection: 'Injections & IVs',
    service_injection_desc: 'Intramuscular and IV injections and IV fluids.',
    service_elderly: 'Elderly Care',
    service_elderly_desc: 'Daily care and health monitoring for seniors at home.',
    service_postop: 'Post-Operative',
    service_postop_desc: 'Recovery and vital-sign monitoring after surgery.',
    service_baby: 'Pediatric Care',
    service_baby_desc: 'Care for newborns and children, with guidance for mothers.',
    service_physiotherapy: 'Physiotherapy',
    service_physiotherapy_desc: 'In-home physiotherapy and mobility rehab with specialists.',

    // How it works
    how_title: 'How Does Reaya Work?',
    how_step1_title: 'Create Your Account',
    how_step1_desc: 'Register as a patient to request care, or as a nurse to provide it.',
    how_step2_title: 'Choose a Nurse',
    how_step2_desc: 'Browse by governorate, specialty and reviews.',
    how_step3_title: 'Set Date & Address',
    how_step3_desc: 'Pick the service and time, then send the visit request.',
    how_step4_title: 'Receive Care',
    how_step4_desc: 'Your qualified nurse arrives on time.',

    // Featured Nurses
    nurses_title: 'Available Nurses',
    nurses_subtitle: 'Browse qualified registered nurses in Egypt',
    view_all_nurses: 'View All Nurses →',

    // Nurses Directory Page
    nurses_header_title: 'Find the Right Nurse for Your Home Care',
    nurses_header_subtitle: 'Nursing staff for home visits in your governorate.',
    filter_search_label: 'Quick Search',
    filter_search_placeholder: '🔍 Search by nurse name, specialty, or city...',
    filter_gov_label: 'Governorate',
    filter_gov_all: 'All available governorates',
    filter_city_label: 'City / Area',
    filter_city_placeholder: 'Select governorate first',
    filter_specialty_label: 'Specialty',
    filter_specialty_all: 'All Specialties',
    filter_price_label: 'Max Visit Price',
    filter_price_any: 'Any Price',
    filter_reset_btn: 'Reset Filters',
    nurses_available_title: 'Available Nurses',
    nurses_count_suffix: 'available nurses',
    nurse_exp_label: 'Experience',
    nurse_exp_years: 'years',
    nurse_price_label: 'Visit Price',
    nurse_price_per_visit: 'EGP / visit',
    not_specified: 'Not specified yet',
    status_verified: '✓ Verified',
    status_pending: '⏳ Under Review',
    status_unavailable: 'Status Unavailable',
    btn_view_profile: 'View Profile',
    btn_book_visit: '📅 Book Visit',
    nurse_modal_title: 'Nurse Professional Profile',
    nurse_modal_bio: 'Professional Bio',
    nurse_modal_qualifications: 'Qualifications & Credentials',
    nurse_modal_location: 'Service Area',
    nurse_modal_close: 'Close',
    empty_no_nurses: 'No approved nursing staff are listed right now',
    empty_no_matches: 'No nurses match your search criteria',
    empty_no_matches_desc: 'Try adjusting your filters, changing the governorate, or resetting filters.',
    error_fetch_nurses: 'Failed to load nurse data from database',
    btn_retry: 'Retry 🔄',

    // Reviews
    reviews_title: 'Patient Reviews',
    reviews_subtitle: 'Real patient reviews after each visit.',

    // FAQ
    faq_title: 'Frequently Asked Questions',
    faq1_q: 'How do I register an account on Reaya?',
    faq1_a: 'Click "Register", choose Patient or Nurse, and enter your details and Egyptian phone number.',
    faq2_q: 'How do I book a home nursing visit?',
    faq2_a: 'After logging in, choose the nurse for your governorate and click "Book visit" to set the time and address.',
    faq3_q: 'Where does REAYA operate?',
    faq3_a: 'Booking is currently available in Fayoum, Dakahlia, Beheira, Gharbia and Beni Suef; more governorates follow as verified providers join.',
    faq4_q: 'Does REAYA handle medical emergencies?',
    faq4_a: 'No. Scheduled visits only. In an emergency, call the ambulance on 123.',
    faq5_q: 'How are nurses verified?',
    faq5_a: 'Credentials and professional registration are reviewed before the verified badge is granted; experience is shown on the profile.',
    view_all_faqs: 'View All FAQs →',

    // Contact & Inquiry
    contact_title: 'Contact Us',
    contact_subtitle: 'For any question about our services.',
    contact_email: 'Official Support Email',
    contact_phone: 'Customer Assistance',
    contact_address: 'Coverage Area',
    contact_address_val: 'Fayoum, Dakahlia, Gharbia, Beni Suef and Beheira',
    contact_form_title: 'Send an Inquiry',
    contact_form_desc: 'Write your question and we will reply.',
    contact_name: 'Full Name',
    contact_phone_field: 'Phone Number (Egypt)',
    contact_subject: 'Inquiry Subject',
    contact_message: 'Message / Inquiry Details',
    contact_send: 'Send Inquiry',
    contact_subj_general: 'General Service Inquiry',
    contact_subj_nurse: 'Join as Nursing Cadre',
    contact_subj_booking: 'Booking Assistance',
    contact_subj_complaint: 'Feedback or Suggestion',

    // CTA
    cta_nurse_title: 'Are You a Qualified Nurse?',
    cta_nurse_desc: 'Join the network, provide care in your governorate, and grow your income.',
    cta_join_nurse: 'Join as Nurse Now',
    cta_join_patient: '👤 Register as Patient',

    // Footer
    footer_desc: 'Connects patients with qualified nurses for safe home care.',
    footer_services: 'Nursing Services',
    footer_useful_links: 'Important Links',
    footer_account: 'Account',
    footer_rights: 'All rights reserved.',
    footer_privacy: 'Privacy Policy',
    footer_terms: 'Terms & Conditions',
    patient_dashboard: 'Patient Dashboard',
    nurse_dashboard: 'Nurse Dashboard',

    // Auth
    auth_full_name: 'Full Name',
    auth_email: 'Email Address',
    auth_phone: 'Phone Number',
    auth_password: 'Password',
    auth_confirm_password: 'Confirm Password',
    auth_account_type: 'Account Type',
    auth_patient: 'Patient',
    auth_nurse: 'Nurse',
    auth_physiotherapist: 'Physiotherapist',
    auth_login: 'Login',
    auth_register: 'Create Account',
    auth_forgot_password: 'Forgot your password?',
    auth_have_account: 'Already have an account?',
    auth_no_account: "Don't have an account?",
    auth_reset_password: 'Reset Password',
    auth_send_reset: 'Send Reset Link',

    // Misc
    loading: 'Loading...',
    error_generic: 'An unexpected error occurred. Please try again.',
    success_saved: 'Saved successfully',
    no_data: 'No data currently available',
    lang_toggle: 'عربي',

    // Prices page
    prices_title: 'Prices',
    prices_h1: 'Clear prices before you sign up',
    prices_lead: 'These are Reaya\'s service prices, read from the same service list the booking flow uses. The final price for the visit is confirmed with you before booking, and you see it on the booking screen before you pay anything.',
    prices_lead2: 'The price covers one visit at the duration shown beside it. If a case needs longer, that is agreed before the visit, not after.',
    prices_col_service: 'Service',
    prices_col_duration: 'Duration',
    prices_per_visit: 'per visit',
    prices_equivalent: 'equivalent to',
    prices_loading: 'Loading prices…',
    prices_error: 'We could not load the prices right now. Message us on WhatsApp and we will tell you the price.',
    prices_empty: 'No services are listed right now. Message us on WhatsApp and we will tell you the price.',
    prices_ask: 'Ask about a price on WhatsApp',
    prices_book: 'Book a visit',
    prices_back: 'Home',
  }
};

// ============================================================
// i18n Engine
// ============================================================
const i18n = {
  currentLang: (typeof localStorage !== 'undefined' ? (localStorage.getItem('raaya_lang') || localStorage.getItem('carenest_lang')) : null) || 'ar',

  t(key) {
    return (TRANSLATIONS[this.currentLang] && TRANSLATIONS[this.currentLang][key]) || 
           (TRANSLATIONS.ar && TRANSLATIONS.ar[key]) || 
           key;
  },

  setLang(lang) {
    this.currentLang = lang;
    if (typeof localStorage !== 'undefined') {
      localStorage.setItem('raaya_lang', lang);
      localStorage.setItem('carenest_lang', lang);
    }
    if (typeof document !== 'undefined') {
      document.documentElement.lang = lang;
      document.documentElement.dir = lang === 'ar' ? 'rtl' : 'ltr';
    }
    this.applyTranslations();
  },

  toggleLang() {
    this.setLang(this.currentLang === 'ar' ? 'en' : 'ar');
  },

  // Fallback translations for fixed Arabic interface text not yet tagged with data-i18n.
  // Exact text-node matching avoids changing user names, booking data, or other dynamic values.
  fallbackEnglish: {
    'اختار الخدمة والأخصائي والموعد، وحدد عنوانك.': 'Pick the service, the specialist and the time, then set your address.',
    'مرحباً بعودتك إلى رعاية': 'Welcome back to Reaya',
    'سياسة الخصوصية وأمن البيانات': 'Privacy and data security',
    '📄 وثيقة سياسة الخصوصية الرسمية المعتمدة (PDF)': '📄 Official approved privacy policy (PDF)',
    'الوثيقة الرسمية من إدارة المنصة.': 'The official document from the platform team.',
    'معاينة الوثيقة الرسمية': 'Preview the official document',
    'كيف نجمع بياناتك ونحميها:': 'How we collect and protect your data:',
    '1. البيانات التي نجمعها': '1. Data we collect',
    'نجمع ما يلزم للزيارة فقط: الاسم، الهاتف، العنوان، والملاحظات الصحية.': 'We collect only what the visit needs: name, phone, address and health notes.',
    '2. أمن وحماية البيانات': '2. Data security',
    'البيانات محفوظة على بنية سحابية مشفرة بسياسات أمان على مستوى الصفوف (Row Level Security)، وكل مستخدم يرى ما يُصرح له به فقط.': 'Data is stored on an encrypted cloud with row-level security policies; each user sees only what they are authorised to see.',
    '3. مشاركة البيانات': '3. Data sharing',
    'لا نبيع أو نؤجر بيانات المرضى. يُشارك العنوان وحالة الزيارة مع الممرض المنفذ فقط.': 'We never sell or rent patient data. The address and visit status are shared only with the assigned nurse.',
    'شروط وأحكام استخدام منصة رعاية': 'Terms of use',
    '📘 دليل وسياسات منصة رعاية المعتمدة (PDF)': '📘 Official platform guidelines (PDF)',
    'الدليل الرسمي الصادر عن المنصة.': 'The official guide issued by the platform.',
    'معاينة الدليل الرسمي': 'Preview the official guide',
    'باستخدامك المنصة أو تسجيلك كمريض أو ممرض، فإنك توافق على الشروط التالية:': 'By using the platform, or registering as a patient or nurse, you agree to the following terms:',
    '1. الخدمات والمسؤولية': '1. Services and responsibility',
    'رعاية منصة تقنية تربط المرضى بالكوادر التمريضية المرخصة، ويلتزم الممرض بممارسة اختصاصه وفق الأنظمة الصحية.': 'Reaya is a technology platform connecting patients with licensed nursing staff. Nurses practise their specialty in line with health regulations.',
    '2. الحسابات والبيانات': '2. Accounts and data',
    'المستخدم مسؤول عن دقة بياناته: الاسم، العنوان، الهاتف، والبيانات الصحية للزيارة.': 'The user is responsible for the accuracy of their data: name, address, phone and the health data for the visit.',
    '3. سياسة الإلغاء والحجوزات والاعتذار': '3. Cancellation, bookings and apologies',
    'يلغي المريض من لوحة التحكم ما دام الحجز «قيد الانتظار» أو «مقبول» قبل انطلاق الممرض. وللممرض الاعتذار قبل انطلاقه في الحالات الطارئة.': 'A patient cancels from the dashboard while the booking is pending or accepted, before the nurse sets out. A nurse may apologise before setting out in emergencies.',
    '4. خصوصية المريض وسرية المعلومات': '4. Patient privacy and confidentiality',
    'تلتزم المنصة ومزودو الخدمة بسرية بيانات المرضى وسجلاتهم الصحية وعدم مشاركتها مع أي جهة غير مصرح لها.': 'The platform and its providers keep patient data and health records confidential and do not share them with any unauthorised party.',
    'استعادة كلمة المرور': 'Reset password',
    'أدخل بريدك المسجل وسنرسل لك رابط إعادة التعيين.': 'Enter your registered email and we will send a reset link.',
    'تعيين كلمة مرور جديدة': 'Set a new password',
    'أدخل كلمة المرور الجديدة لحسابك': 'Enter a new password for your account',
    'كلمة المرور الجديدة': 'New password',
    'تأكيد كلمة المرور': 'Confirm password',
    '← العودة لتسجيل الدخول': '← Back to sign in',
    '8 أحرف على الأقل': 'At least 8 characters',
    'أعد إدخال كلمة المرور': 'Re-enter the password',
    '✅ تم إرسال الرابط إلى بريدك الإلكتروني!': '✅ The link has been sent to your email!',

    'حجز جلسة علاج طبيعي منزلية': 'Book a home physiotherapy session',
    'أنا ممرض مرخص، كيف أنضم إلى الكادر الطبي في رعاية؟': 'I am a licensed nurse. How do I join the Reaya team?',
    'الحجز متاح حالياً في الفيوم، الدقهلية، البحيرة، الغربية، وبني سويف، والتوسع لمحافظات تانية قادم مع انضمام كوادر معتمدة.': 'Booking is currently available in Fayoum, Dakahlia, Beheira, Gharbia and Beni Suef; more governorates follow as verified providers join.',
    'أنا ممرض مرخص، كيف أنضم إلى الكادر الطبي للمنصة؟': 'I am a licensed nurse. How do I join the platform?',
    'هل يمكنني إلغاء أو تعديل الحجز؟': 'Can I cancel or change a booking?',
    'في أي محافظات تعمل المنصة؟': 'Which governorates does the platform cover?',
    'كيف يتم اختيار واعتماد الممرضين في منصة رعاية؟': 'How are nurses selected and verified on Reaya?',
    'كيف يمكنني حجز ممرض لمنزلي؟': 'How do I book a nurse for my home?',
    'افتح صفحة الشكاوى والمقترحات': 'Open the complaints page',
    'الشكاوى والاقتراحات ليها صفحة مستقلة، بعيد عن الأسئلة الشائعة والحجز.': 'Complaints and suggestions have their own page, separate from the FAQ and booking.',
    'عندك شكوى أو اقتراح؟': 'Have a complaint or suggestion?',
    'حجزك اتسجل بنجاح. باقي خطوة الدفع عشان يتأكد الموعد.': 'Your booking is saved. One step left: payment, so the appointment is confirmed.',
    'اذهب للدفع الآن': 'Go to payment now',
    'جاري تحويلك لصفحة الدفع…': 'Taking you to the payment page…',
    'تم حجز الزيارة': 'Visit booked',
    'الدفع بيتم في الصفحة التالية بعد تأكيد الحجز.': 'Payment is completed on the next page after you confirm the booking.',
    'المبلغ الإجمالي:': 'Total amount:',
    'الموعد:': 'Visit:',
    'الخدمة:': 'Service:',
    'ملخص الحجز': 'Booking summary',
    'اختر الممرض المفضل': 'Choose your preferred nurse',
    'أخصائي تأهيل حركي': 'A rehabilitation specialist',
    'علاج طبيعي': 'Physiotherapy',
    'ممرض معتمد لزيارة منزلية': 'A verified nurse for a home visit',
    'تمريض منزلي': 'Home nursing',
    'حجز زيارة تمريضية منزلية': 'Book a home visit',
    'الرجوع للرئيسية': 'Back to home',
    'تم إرسال رسالتك': 'Your message was sent',
    'كل الشكاوى بتتراجع من إدارة المنصة، والرد بيوصلك على الموبايل. للطوارئ الطبية اتصل بالإسعاف على 123.': 'Every complaint is reviewed by the platform team and the reply reaches you on your mobile. For medical emergencies call 123.',
    'إرسال': 'Send',
    'رقم الحجز (اختياري)': 'Booking number (optional)',
    'الموبايل': 'Mobile',
    'الاسم': 'Name',
    'التفاصيل': 'Details',
    'الموضوع': 'Subject',
    'الصفحة دي مخصصة للشكاوى والاقتراحات بس، منفصلة عن الحجز والدعم الفني. اكتب شكوتك أو اقتراحك، وفريق رعاية بيرد عليك على رقم الموبايل اللي هتكتبه.': 'This page is for complaints and suggestions only, separate from booking and support. Write your complaint or suggestion and the Reaya team will reply to the mobile number you provide.',
    'الشكاوى والمقترحات': 'Complaints & Suggestions',
    'من نحن — منصة رعاية ': 'About Us — Reaya',
    'رعايتك التمريضية في أمان وراحة بيتك.': 'Professional nursing care in the safety and comfort of your home.',
    '🎯 رؤيتنا': '🎯 Our Vision',
    '💡 رسالتنا': '💡 Our Mission',
    '⭐ قيمنا الأساسية': '⭐ Our Core Values',
    'هل أنت ممرض أو ممرضة مرخصة؟': 'Are you a licensed nurse?',
    'انضم لفريق رعاية المعتمد، وحدد مواعيدك، وزد دخلك.': 'Join the verified team, set your own schedule, and grow your income.',
    'انضم ككادر تمريضي الآن 🩺': 'Join as a Nurse 🩺',
    'دليل الممرضين': 'Nurse Directory',
    'سياسة الإلغاء واسترداد الأموال': 'Cancellation & Refund Policy',
    'حقوق المريض والكادر التمريضي في الإلغاء والاسترداد.': 'Patient and staff rights on cancellation and refunds.',
    '1. إلغاء الحجز من جانب المريض': '1. Patient Booking Cancellation',
    '2. اعتذار الممرض عن الزيارة': '2. Nurse Cancellation',
    '3. آلية استرداد المدفوعات الإلكترونية': '3. Electronic Payment Refunds',
    '4. التواصل والدعم الفني للإلغاء': '4. Cancellation Support',
    'الحجز قيد الانتظار (Pending):': 'Pending booking:',
    'الحجز المقبول (Accepted):': 'Accepted booking:',
    'الزيارة قيد التنفيذ (In Progress):': 'In-progress visit:',
    'سياسة الخصوصية | رعاية': 'Privacy Policy | Reaya',
    'شروط وأحكام استخدام منصة رعاية': 'REAYA Platform Terms & Conditions',
    '📘 دليل وسياسات منصة رعاية المعتمدة (PDF)': '📘 Official REAYA Guidelines & Policies (PDF)',
    'الدليل الرسمي الصادر عن المنصة.': 'The official guide issued by the platform.',
    'معاينة الدليل الرسمي': 'View Official Guidelines',
    'أهلاً بك في منصة': 'Welcome to',
    '1. الخدمات والمسؤولية': '1. Services & Responsibilities',
    '2. الحسابات والبيانات': '2. Accounts & Data',
    '3. سياسة الإلغاء والحجوزات والاعتذار': '3. Cancellation, Bookings & Withdrawal Policy',
    '4. خصوصية المريض وسرية المعلومات': '4. Patient Privacy & Confidentiality',
    'تم تسجيل حجزك بنجاح 🎉': 'Your booking was successful 🎉',
    'أكمل الدفع من هنا.': 'Complete the payment here.',
    'جاري تحميل تفاصيل الحجز...': 'Loading booking details...',
    'إتمام الدفع': 'Complete Payment',
    'جاري تحميل طرق الدفع...': 'Loading payment methods...',
    'العودة إلى لوحة تحكمي': 'Back to My Dashboard',
    'الرقم المرجعي': 'Reference Number',
    'الخدمة': 'Service',
    'تاريخ الزيارة': 'Visit Date',
    'وقت الزيارة': 'Visit Time',
    'حالة الحجز': 'Booking Status',
    'المبلغ المطلوب': 'Amount Due',
    'جنيه مصري': 'EGP',
    'طريقة الدفع: نقداً عند الزيارة. تم تسجيل الحجز، ولا يلزم رفع إيصال.': 'Payment method: Cash on visit. Your booking is confirmed; no receipt is required.',
    'محفظة فودافون كاش الرسمية': 'Official Vodafone Cash Wallet',
    'حساب إنستاباي الرسمي': 'Official InstaPay Account',
    'رقم الهاتف:': 'Phone Number:',
    'اسم الحساب:': 'Account Name:',
    'عنوان الدفع:': 'Payment Address:',
    'ارفع صورة أو PDF لإيصال التحويل': 'Upload an image or PDF of your transfer receipt',
    'تأكيد التحويل ورفع الإيصال': 'Confirm Transfer & Upload Receipt',
    'اختار ملف الإيصال أولاً.': 'Please select the receipt file first.',
    'جاري رفع الإيصال...': 'Uploading receipt...',
    'تم رفع الإيصال بنجاح، والدفع الآن قيد مراجعة الإدارة.': 'Receipt uploaded successfully. Payment is now under admin review.',
    'فشل رفع الإيصال:': 'Receipt upload failed:',
    'إعادة المحاولة': 'Try Again',
    'رقم الحجز غير موجود في الرابط.': 'Booking ID is missing from the link.',
    'يرجى تسجيل الدخول أولاً لعرض تفاصيل الحجز.': 'Please log in first to view booking details.',
    'تعذر الاتصال بقاعدة البيانات.': 'Unable to connect to the database.',
    'الحجز غير موجود أو لا تملك صلاحية عرضه.': 'Booking not found or you do not have permission to view it.',
    'قيد المراجعة': 'Under Review',
    'بيانات فودافون كاش غير مضبوطة حالياً. تواصل مع الإدارة قبل التحويل.': 'Vodafone Cash details are not configured. Contact the administrator before transferring.',
    'بيانات إنستاباي غير مضبوطة حالياً. تواصل مع الإدارة قبل التحويل.': 'InstaPay details are not configured. Contact the administrator before transferring.',
    'فودافون كاش غير متاح حالياً. تواصل مع الإدارة.': 'Vodafone Cash is currently unavailable. Contact the administrator.',
    'إنستاباي غير متاح حالياً. تواصل مع الإدارة.': 'InstaPay is currently unavailable. Contact the administrator.',
    'طريقة الدفع المسجلة غير مدعومة.': 'The selected payment method is not supported.',
    'الدليل الرسمي قيد الإعداد والتوثيق من قبل إدارة المنصة.': 'The official guide is being prepared and verified by the platform administration.',
    'تعذر فتح الدليل حالياً.': 'The guide cannot be opened right now.',
    "رؤيتنا": "Our Vision",
    "رسالتنا": "Our Mission",
    "قيمنا الأساسية": "Our Core Values",
    "الأمان والموثوقية:": "Safety & Reliability:",
    "الشفافية:": "Transparency:",
    "الاستجابة السريعة:": "Fast Response:",
    "حفظ الخصوصية:": "Privacy Protection:",
    'فحص واعتماد الهوية والمستندات الطبية لكل كادر قبل تفعيله.': 'Identity and medical documents are checked before any nurse is activated.',
    'تسعيرة الزيارة ونوع الخدمة وتقييمات المرضى الحقيقية واضحة قبل الحجز.': 'Visit price, service type and real patient reviews are clear before booking.',
    'الفيوم، الدقهلية، البحيرة، الغربية، وبني سويف، والتوسع مستمر.': 'Coverage in Fayoum, Dakahlia, Beheira, Gharbia and Beni Suef, with ongoing expansion.',
    'تشفير البيانات الحساسة والأرقام القومية.': 'Sensitive data and national ID numbers are encrypted.',
    "جميع الحقوق محفوظة © 2026 رعاية ": "All rights reserved © 2026 REAYA",
    "سياسة الخصوصية وأمن البيانات": "Privacy & Data Security Policy",
    "سياسة الخصوصية | رعاية": "Privacy Policy | Reaya",
    "شروط وأحكام استخدام منصة رعاية": "REAYA Platform Terms & Conditions",
    "العودة للرئيسية": "Back to Home",
    "العودة إلى الرئيسية": "Back to Home",
    "الأسئلة الأكثر شيوعاً": "Frequently Asked Questions",
    "إجابات واضحة عن أكثر الأسئلة التي تهمك حول خدماتنا.": "Clear answers to common questions about our services.",
    "استعادة كلمة المرور": "Reset Password",
    'أدخل بريدك المسجل وسنرسل لك رابط إعادة التعيين.': 'Enter your registered email and we will send a reset link.',
    "إرسال رابط الاستعادة": "Send Reset Link",
    "تأكيد كلمة المرور الجديدة": "Confirm New Password",
    "كلمة المرور الجديدة": "New Password",
    "تأكيد كلمة المرور": "Confirm Password",
    "تغيير اللغة / Change language": "Change language",
    'كوادر معتمدة': 'Verified staff',
    "رعاية صحية آمنة في منزلك": "Safe healthcare at home",
    "كلمة المرور يجب أن تكون 8 أحرف على الأقل": "Password must be at least 8 characters",
    "كلمتا المرور غير متطابقتين": "Passwords do not match",
    "تعذر الاتصال بالخادم": "Unable to connect to the server",
    "تم تحديث كلمة المرور بنجاح ✅": "Password updated successfully ✅",
    "فشل تحديث كلمة المرور": "Failed to update password",
    "تم إرسال رابط إعادة تعيين كلمة المرور إلى بريدك الإلكتروني.": "A password reset link has been sent to your email.",
    "لم نتمكن من إرسال رابط الاستعادة. حاول مرة أخرى.": "Unable to send the reset link. Please try again.",
    'رعاية تمريضية منزلية آمنة لكل بيت في مصر، يختار فيها المريض كوادر مؤهلة ومعتمدة.': 'Safe home nursing for every home in Egypt, with qualified, verified staff the patient chooses.',
    'نتحقق من تراخيص ومؤهلات كل ممرض، ونوفر حجز الزيارات وتأكيدها بكود رقمي، مع حفظ حقوق المريض والممرض.': 'We verify every nurse\'s licence and qualifications, confirm visits with a digital code, and protect the rights of patients and nurses.',
    'إجابات سريعة عن الحجز والكوادر والتغطية.': 'Quick answers on booking, staff and coverage.',
    'التحقق من ترخيص مزاولة المهنة من الهيئة الصحية، والسجل الجنائي، وسنوات الخبرة في المستشفيات والمراكز.': 'We check the professional licence from the health authority, the criminal record, and hospital experience.',
    'أنشئ حساب مريض، واختر الخدمة والممرض والموعد، وأكد العنوان. يصلك إشعار عند قبول الممرض.': 'Create a patient account, choose the service, nurse and time, and confirm the address. You are notified when the nurse accepts.',
    'نعم، أي حجز قيد الانتظار يمكن إلغاؤه من لوحة التحكم بدون رسوم.': 'Yes. Any pending booking can be cancelled from the dashboard with no fees.',
    'سجّل كممرض، وارفع ترخيصك وخبراتك في لوحة التحكم لتفعيل ملفك.': 'Register as a nurse, then upload your licence and experience in the dashboard to activate your profile.',
    'إلغاء فوري من لوحة التحكم، بدون رسوم، قبل قبول الممرض.': 'Cancel from the dashboard, free, before the nurse accepts.',
    'الإلغاء ممكن بشرط ألا يكون الممرض قد انطلق للزيارة.': 'Cancellation is allowed as long as the nurse has not set off.',
    'لا إلغاء بعد وصول الممرض وبدء الرعاية.': 'No cancellation once the nurse arrives and care begins.',
    'إذا تعذر حضور الممرض لزيارة مقبولة، يعتذر فوراً عبر المنصة، وتُسند الزيارة لممرض بديل في نفس المنطقة أو يُرد المبلغ كاملاً.': 'If the nurse cannot attend an accepted visit, they cancel on the platform at once; the visit is reassigned to another verified nurse in the same area or the amount is refunded in full.',
    'عند السداد المسبق (فودافون كاش أو إنستاباي) وإلغاء مؤهل، يُرد المبلغ لنفس المحفظة أو الحساب خلال 24–48 ساعة عمل بعد مراجعة الإدارة.': 'With a prepaid visit (Vodafone Cash or InstaPay) and an eligible cancellation, the amount is returned to the same wallet or account within 24–48 business hours after review.',
    'للاستفسار عن الاسترداد أو تعديل المواعيد، تواصل مع الدعم عبر واتساب أو البريد:': 'For refund questions or rescheduling, contact support on WhatsApp or by email:',
    'الوثيقة الرسمية من إدارة المنصة.': 'The official document from the platform team.',
    'كيف نجمع بياناتك ونحميها:': 'How we collect and protect your data:',
    'نجمع ما يلزم للزيارة فقط: الاسم، الهاتف، العنوان، والملاحظات الصحية.': 'We collect only what the visit needs: name, phone, address and health notes.',
    'البيانات محفوظة على بنية سحابية مشفرة بسياسات أمان على مستوى الصفوف (Row Level Security)، وكل مستخدم يرى ما يُصرح له به فقط.': 'Data is stored on encrypted cloud infrastructure with Row Level Security, so each user sees only what they are authorised to see.',
    'لا نبيع أو نؤجر بيانات المرضى. يُشارك العنوان وحالة الزيارة مع الممرض المنفذ فقط.': 'We do not sell or rent patient data. The address and visit status are shared only with the nurse carrying out the visit.',
    'رعاية منصة تقنية تربط المرضى بالكوادر التمريضية المرخصة، ويلتزم الممرض بممارسة اختصاصه وفق الأنظمة الصحية.': 'The platform connects patients with licensed nursing staff; each nurse practises within the health regulations.',
    'المستخدم مسؤول عن دقة بياناته: الاسم، العنوان، الهاتف، والبيانات الصحية للزيارة.': 'The user is responsible for the accuracy of their details: name, address, phone and the health data needed for the visit.',
    'يلغي المريض من لوحة التحكم ما دام الحجز «قيد الانتظار» أو «مقبول» قبل انطلاق الممرض. وللممرض الاعتذار قبل انطلاقه في الحالات الطارئة.': 'The patient may cancel from the dashboard while the booking is pending or accepted, before the nurse sets off. The nurse may withdraw before setting off in emergencies.',
    'تلتزم المنصة ومزودو الخدمة بسرية بيانات المرضى وسجلاتهم الصحية وعدم مشاركتها مع أي جهة غير مصرح لها.': 'The platform and its providers keep patient data and health records confidential and share them with no unauthorised party.',
    'تابع زياراتك ومواعيدك من مكان واحد.': 'Track your visits and appointments in one place.',
    'مواعيدك في مكان واحد': 'Your appointments in one place',
    'تواصل مباشر مع الممرض': 'Direct contact with the nurse',
    'بياناتك الصحية محمية': 'Your health data is protected',
    'بيانات محمية': 'Protected data',
    'حجز في دقيقة': 'Book in a minute',
    'تُحفظ المستندات في مجلد مشفر، ولا يراها إلا إدارة المنصة للمراجعة.': 'Documents are kept in an encrypted folder, visible only to the platform team for review.',
    'اختار الخدمة والممرض والموعد، وحدد عنوانك.': 'Choose the service, nurse and time, then set your address.',
    'الحجز بيكون مع ممرض في نفس محافظتك. كمّل المحافظة والمدينة في ملفك الشخصي.': 'Bookings are with a nurse in your own governorate. Complete your governorate and city in your profile.',
    'التفضيل بيتسجل مع الحجز. القائمة كلها كوادر معتمدة في محافظتك.': 'Your preference is saved with the booking. The list shows all verified staff in your governorate.',
    'الحجز مربوط بمحافظتك المسجلة.': 'The booking is tied to your registered governorate.',
    'هات مستلزماتك مجاناً، أو اطلبها مع الممرض معقّمة.': 'Bring your own supplies free of charge, or have the nurse bring them sterile.',
    'باستخدامك المنصة أو تسجيلك كمريض أو ممرض، فإنك توافق على الشروط التالية:': 'By using the platform or registering as a patient or nurse, you agree to these terms:',
    'سجّل كمريض أو كممرض وابدأ من هنا.': 'Register as a patient or a nurse and start here.',
    'جميع الحقوق محفوظة': 'All rights reserved'
  },

  fallbackOriginalNodes: new WeakMap(),
  fallbackOriginalAttributes: new WeakMap(),
  fallbackOriginalTitle: null,

  translateFallbackText() {
    if (!document.body) return;
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    const nodes = [];
    while (walker.nextNode()) nodes.push(walker.currentNode);

    if (this.currentLang === 'ar') {
      nodes.forEach(node => {
        const original = this.fallbackOriginalNodes.get(node);
        if (original !== undefined) {
          node.nodeValue = original;
          this.fallbackOriginalNodes.delete(node);
        }
      });
      document.querySelectorAll('input[placeholder],textarea[placeholder],button[aria-label],a[aria-label]').forEach(el => {
        const saved = this.fallbackOriginalAttributes.get(el);
        if (!saved) return;
        Object.entries(saved).forEach(([attr, value]) => el.setAttribute(attr, value));
        this.fallbackOriginalAttributes.delete(el);
      });
      if (this.fallbackOriginalTitle !== null) {
        document.title = this.fallbackOriginalTitle;
        this.fallbackOriginalTitle = null;
      }
      return;
    }

    nodes.forEach(node => {
      const current = node.nodeValue;
      const trimmed = current.trim();
      if (!trimmed || !/[\u0600-\u06FF]/.test(trimmed)) return;
      const translated = this.fallbackEnglish[trimmed];
      if (!translated) return;
      if (!this.fallbackOriginalNodes.has(node)) this.fallbackOriginalNodes.set(node, current);
      node.nodeValue = current.replace(trimmed, translated);
    });

    document.querySelectorAll('input[placeholder],textarea[placeholder],button[aria-label],a[aria-label]').forEach(el => {
      ['placeholder', 'aria-label'].forEach(attr => {
        if (!el.hasAttribute(attr)) return;
        const current = el.getAttribute(attr) || '';
        const translated = this.fallbackEnglish[current.trim()];
        if (!translated) return;
        let saved = this.fallbackOriginalAttributes.get(el);
        if (!saved) {
          saved = {};
          this.fallbackOriginalAttributes.set(el, saved);
        }
        if (!(attr in saved)) saved[attr] = current;
        el.setAttribute(attr, translated);
      });
    });

    if (this.fallbackOriginalTitle === null) this.fallbackOriginalTitle = document.title;
    const title = this.fallbackEnglish[(document.title || '').trim()];
    if (title) document.title = title;
  },

  applyTranslations() {
    document.querySelectorAll('[data-i18n]').forEach(el => {
      const key = el.getAttribute('data-i18n');
      const translation = this.t(key);
      if (el.tagName === 'INPUT' || el.tagName === 'TEXTAREA') {
        el.placeholder = translation;
      } else {
        el.textContent = translation;
      }
    });

    document.querySelectorAll('[data-i18n-placeholder]').forEach(el => {
      el.placeholder = this.t(el.getAttribute('data-i18n-placeholder'));
    });

    document.querySelectorAll('[data-i18n-title]').forEach(el => {
      el.title = this.t(el.getAttribute('data-i18n-title'));
    });

    // Update lang toggle buttons
    document.querySelectorAll('.lang-toggle').forEach(btn => {
      btn.textContent = this.t('lang_toggle');
    });

    this.translateFallbackText();

    // Observe content rendered after initial page load (dashboards and booking details).
    if (!this.fallbackObserver && document.body) {
      this.fallbackObserver = new MutationObserver(() => {
        if (this.currentLang === 'en') this.translateFallbackText();
      });
      this.fallbackObserver.observe(document.body, { childList: true, subtree: true, characterData: true });
    }

    // Dispatch event for components that need to re-render
    document.dispatchEvent(new CustomEvent('langChanged', { detail: { lang: this.currentLang } }));
  },

  init() {
    document.documentElement.lang = this.currentLang;
    document.documentElement.dir = this.currentLang === 'ar' ? 'rtl' : 'ltr';
    this.applyTranslations();

    // تفويض حدث النقر على مستوى المستند حتى يعمل الزر حتى لو أُعيد
    // إنشاء الهيدر أو الزر بعد تحميل الصفحة.
    if (!document.documentElement.dataset.i18nClickBound) {
      document.documentElement.dataset.i18nClickBound = 'true';
      document.addEventListener('click', (event) => {
        const button = event.target && event.target.closest
          ? event.target.closest('.lang-toggle')
          : null;
        if (!button) return;
        event.preventDefault();
        this.toggleLang();
      }, true);
    }

  }
};

if (typeof window !== 'undefined') {
  window.i18n = i18n;
  window.TRANSLATIONS = TRANSLATIONS;

  // تهيئة الترجمة تلقائياً؛ كانت الدالة معرفة فقط دون استدعائها،
  // لذلك زر اللغة يظهر لكنه لا يستجيب للنقر.
  const initializeI18n = () => {
    if (window.i18n && typeof window.i18n.init === 'function') {
      window.i18n.init();
    }
  };

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', initializeI18n, { once: true });
  } else {
    initializeI18n();
  }
}
