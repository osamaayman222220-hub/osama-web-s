// ============================================================
// رعايه | CareNest - أيقونات الخدمات (بدل الإيموجي)
// ------------------------------------------------------------
// قاعدة services.icon فيها إيموجي، وده بيظهر بشكل مختلف على ويندوز
// وعن الموبايل. الملف ده بيربط كل خدمة بأيقونة Font Awesome ثابتة
// بالاسم أو النوع، من غير أي كتابة في قاعدة البيانات.
// لإرجاع الإيموجي: شيل السكربت من الصفحة، أو خلي USE_DB_EMOJI = true.
// ============================================================

(function (window) {
  'use strict';

  var USE_DB_EMOJI = false;

  // الترتيب مهم: الأخص قبل العام
  var RULES = [
    // جروح وضمادات وقرح
    [/جرح|جروح|ضماد|قرح|غيار|wound|dressing|bedsore|ulcer/i, 'bandage'],
    // عينات
    [/عينة|عيّنة|sample/i, 'vial'],
    // دم
    [/كيس دم|الدم|blood/i, 'hand-holding-droplet'],
    // تنفس وأكسجين
    [/تنفس|cpap|high flow|ventilat|oxygen|أكسجين/i, 'lungs'],
    // قسطرة
    [/قسطرة|catheter/i, 'hand-holding-droplet'],
    // مضاد حيوي
    [/مضاد حيوي|antibiotic/i, 'pills'],
    // محاليل وحقن وحديد وكانيولا
    [/حديد|كانيولا|cannula|محاليل|محلول|iv |حقن|inject/i, 'syringe'],
    // حقنة شرجية
    [/شرجية|enema/i, 'syringe'],
    // أنبوبة تغذية / رايل
    [/تغذية|رايل|ng tube|ryle/i, 'kit-medical'],
    // السوائل الداخلة والخارجة
    [/السوائل|intake|output/i, 'chart-simple'],
    // أورام وتلطيفية
    [/أورام|اورام|تلطيف|oncology|palliative/i, 'ribbon'],
    // شيفت طويل
    [/شيفت|shift/i, 'clock'],
    // جليس
    [/جليس|companion/i, 'hand-holding-medical'],
    // كبار السن
    [/كبار السن|elderly|geriatric/i, 'person-cane'],
    // أم وحديثي الولادة
    [/الأم|أمهات|حديثي الولادة|newborn|mother/i, 'baby'],
    // أطفال
    [/أطفال|اطفال|child|pediatric/i, 'child'],
    // حجامة
    [/حجامة|cupping/i, 'fire-flame-curved'],
    // ملاعب
    [/ملاعب|sports/i, 'futbol'],
    // جلطات
    [/جلط|stroke/i, 'brain'],
    // أعصاب
    [/أعصاب|اعصاب|neuro/i, 'brain'],
    // شلل
    [/شلل|paralysis/i, 'wheelchair'],
    // حركة وتوازن
    [/حركة|توازن|mobility|balance|walking/i, 'person-walking'],
    // ظهر ورقبة
    [/ظهر|رقبة|back|neck/i, 'user-injured'],
    // ما بعد العمليات
    [/بعد العمليات|بعد الجراح|ما بعد العمليه|post.?op|post.?surg|surgical/i, 'bed-pulse'],
    // عظام
    [/عظام|orthoped|bone/i, 'bone'],
    // قياسات حيوية
    [/قياسات|vital/i, 'heart-pulse'],
    // سكر وضغط وأمراض مزمنة
    [/سكر|ضغط|مزمن|diabet|hypertens|chronic/i, 'heart-pulse'],
    // متابعة عامة
    [/متابعة|monitor|follow.?up/i, 'notes-medical']
  ];

  function iconName(service) {
    if (!service) return 'user-nurse';
    var text = String(service.name_ar || '') + ' ' + String(service.name_en || '') + ' ' + String(service.service_name || '');
    for (var i = 0; i < RULES.length; i++) {
      if (RULES[i][0].test(text)) return RULES[i][1];
    }
    return service.provider_type === 'physiotherapist' ? 'person-walking' : 'user-nurse';
  }

  function iconClass(service) {
    return 'fa-solid fa-' + iconName(service);
  }

  // HTML جاهز للاستخدام جوه القوالب
  function iconHtml(service) {
    if (USE_DB_EMOJI && service && service.icon) return String(service.icon);
    return '<i class="' + iconClass(service) + '" aria-hidden="true"></i>';
  }

  window.ServiceIcons = { name: iconName, className: iconClass, html: iconHtml, USE_DB_EMOJI: USE_DB_EMOJI };
})(window);
