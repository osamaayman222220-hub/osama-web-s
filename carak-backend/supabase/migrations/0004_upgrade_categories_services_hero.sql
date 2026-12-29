-- ============================================================================
-- CARAK – كارك | Migration 0004: Hero Video Settings, 15 Categories & 16 Services
-- IMPORTANT: Review before running in Supabase SQL Editor!
-- ============================================================================

-- 1. Hero Video / Banner settings on site_settings
ALTER TABLE site_settings
  ADD COLUMN IF NOT EXISTS hero_video_url TEXT,
  ADD COLUMN IF NOT EXISTS hero_use_banner BOOLEAN NOT NULL DEFAULT false;

-- 2. Ensure all 15 Auto Spare Parts Categories exist
INSERT INTO categories (name_ar, name_en, slug, sort_order, is_active) VALUES
  ('قطع غيار المحرك',         'Engine Parts',            'engine-parts',  1,  true),
  ('الفرامل',                 'Brakes',                  'brakes',        2,  true),
  ('العفشة ونظام التعليق',    'Suspension',              'suspension',    3,  true),
  ('الكهرباء والبطاريات',     'Electrical & Batteries',  'electrical',    4,  true),
  ('الفلاتر',                 'Filters',                 'filters',       5,  true),
  ('الزيوت وسوائل السيارات',  'Oils & Fluids',           'oils-fluids',   6,  true),
  ('الإضاءة والكشافات',       'Lighting',                'lighting',      7,  true),
  ('الإطارات والجنوط',        'Tires & Wheels',          'tires-wheels',  8,  true),
  ('قطع غيار الهيكل الخارجي', 'Body Parts',              'body-parts',    9,  true),
  ('الإكسسوارات',             'Accessories',             'accessories',   10, true),
  ('التبريد والتكييف',        'Cooling & A/C',           'cooling-ac',    11, true),
  ('ناقل الحركة والفتيس',     'Transmission & Gearbox',  'transmission',  12, true),
  ('السيور والطلمبات',        'Belts & Pumps',           'belts-pumps',   13, true),
  ('الشكمان والعادم',         'Exhaust System',          'exhaust',       14, true),
  ('قطع غيار الصالون الداخلي','Interior Parts',          'interior',      15, true)
ON CONFLICT (slug) DO NOTHING;

-- 3. Ensure all 16 Car Services exist
INSERT INTO services (name_ar, name_en, slug, description_ar, description_en, price_egp, duration_minutes, is_active) VALUES
  ('الصيانة الدورية',              'Periodic Maintenance',       'periodic-maintenance',  'فحص دوري شامل وتغيير الزيت والفلاتر الأساسية',                 'Comprehensive periodic inspection, oil and filter change',      350,  90,  true),
  ('تغيير زيت المحرك',             'Engine Oil Change',          'oil-change',            'تغيير زيت المحرك مع فلتر الزيت وفحص السوائل',                 'Engine oil replacement with oil filter and fluid check',        180,  30,  true),
  ('تغيير الفلاتر',                'Filters Replacement',        'filters-replacement',   'تبديل فلاتر الهواء والتكييف والبنزين والزيت',                 'Replacement of air, cabin, fuel, and oil filters',              150,  30,  true),
  ('فحص السيارة الشامل',           'Full Vehicle Inspection',    'full-inspection',       'فحص شامل للمحرك والعفشة والكهرباء والهيكل قبل السفر أو الشراء','Full mechanical, suspension, electrical, and body inspection', 400,  75,  true),
  ('فحص الكمبيوتر وتشخيص الأعطال', 'Computer Diagnostics',       'computer-diagnostics',  'كشف أعطال السيارة بجهاز فحص الكمبيوتر الحديث',               'Modern OBD-II computer diagnostics and fault scanning',         200,  40,  true),
  ('صيانة المحرك',                 'Engine Repair',              'engine-repair',         'إصلاح وصيانة أعطال المحرك وضبط الأداء',                       'Engine troubleshooting, repair, and performance tuning',        0,    180, true),
  ('صيانة الفرامل',                'Brake Service',              'brake-service',         'فحص وتبديل تيل وطنابير الفرامل وتهوية الدورة',               'Brake pads, discs inspection/replacement and bleeding',         250,  60,  true),
  ('صيانة العفشة والمساعدين',      'Suspension & Shocks',        'suspension-service',    'فحص وتغيير المساعدين والمقصات وبارات التوجيه',               'Shocks, control arms, and steering linkage service',            300,  120, true),
  ('صيانة الكهرباء',               'Auto Electrical Service',    'electrical-service',    'فحص وإصلاح الضفيرة والدينامو والمارش والأنوار',               'Alternator, starter, wiring, and lighting repairs',             200,  60,  true),
  ('تغيير البطارية',               'Battery Replacement',        'battery-replacement',   'فحص البطارية والدينامو وتركيب بطارية جديدة بالضمان',         'Battery & alternator test plus new battery installation',       100,  20,  true),
  ('صيانة التكييف',                'A/C Service & Recharge',     'ac-service',            'شحن فريون أصلي وفحص الكمبروسر وتنظيف دورة التكييف',           'Refrigerant recharge, compressor check, and A/C cleaning',      350,  60,  true),
  ('تركيب قطع الغيار',             'Parts Installation',         'parts-installation',    'تركيب احترافي لأي قطعة غيار تم شراؤها من المتجر',             'Professional installation for spare parts purchased from CARAK',200,  60,  true),
  ('تغيير الإطارات',               'Tire Replacement',           'tire-replacement',      'فك وتركيب الإطارات الجديدة وفحص البلوف',                     'Tire mounting and valve inspection',                            150,  40,  true),
  ('ترصيص وضبط الزوايا',           'Wheel Alignment & Balancing','wheel-alignment',       'ضبط زوايا العجل وترصيص الإطارات بالكمبيوتر',                 'Computerized wheel alignment and balancing',                    250,  45,  true),
  ('إصلاح الأعطال الميكانيكية',    'Mechanical Repairs',         'mechanical-repairs',    'إصلاح جميع الأعطال الميكانيكية بأيدي فنيين معتمدين',         'All mechanical repairs by certified technicians',               0,    120, true),
  ('خدمة المساعدة على الطريق',     'Roadside Assistance',        'roadside-assistance',   'إنقاذ سريع وشحن بطارية وتبديل إطار في موقعك',               'Emergency roadside jump-start, tire change, and rescue',        300,  45,  true)
ON CONFLICT (slug) DO NOTHING;
