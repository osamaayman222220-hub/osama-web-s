-- ============================================================================
-- CARAK – كارك | Migration 0006: Technicians, Demo Catalog (30+ Products, 18 Services)
-- Project ID: zgadatffggaolxpezpme
-- Non-destructive & idempotent: Preserves all existing tables and data.
-- ============================================================================

-- 1. Extend Enums for Technicians & Service Booking Lifecycle
ALTER TYPE provider_type_enum ADD VALUE IF NOT EXISTS 'technician';
ALTER TYPE booking_status_enum ADD VALUE IF NOT EXISTS 'new';
ALTER TYPE booking_status_enum ADD VALUE IF NOT EXISTS 'reviewing';
ALTER TYPE booking_status_enum ADD VALUE IF NOT EXISTS 'en_route';

-- 2. Extend provider_profiles for Technician & Workshop details
ALTER TABLE public.provider_profiles
  ADD COLUMN IF NOT EXISTS manager_name TEXT,
  ADD COLUMN IF NOT EXISTS specialties TEXT[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS experience_years INTEGER DEFAULT 0,
  ADD COLUMN IF NOT EXISTS home_service BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS avatar_url TEXT;

-- 3. Extend products & services with is_demo flag (NEVER presented as real confirmed stock)
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS is_demo BOOLEAN NOT NULL DEFAULT FALSE;

ALTER TABLE public.services
  ADD COLUMN IF NOT EXISTS is_demo BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS service_type TEXT DEFAULT 'workshop'; -- 'workshop', 'home', 'roadside'

-- 4. Extend service_bookings with service location type & problem images
ALTER TABLE public.service_bookings
  ADD COLUMN IF NOT EXISTS location_type TEXT NOT NULL DEFAULT 'workshop' CHECK (location_type IN ('workshop', 'home', 'roadside_location')),
  ADD COLUMN IF NOT EXISTS problem_images TEXT[] NOT NULL DEFAULT '{}';

-- 5. Extend site_settings with beneficiary name & payment instructions
ALTER TABLE public.site_settings
  ADD COLUMN IF NOT EXISTS payment_beneficiary_name TEXT DEFAULT 'CARAK Automotive Egypt',
  ADD COLUMN IF NOT EXISTS payment_instructions TEXT DEFAULT 'يرجى التحويل للمحفظة أو عنوان InstaPay ثم رفع صورة الإيصال وإدخال الرقم المرجعي للمراجعة.';

-- 6. Storage buckets for avatars & booking problem images
INSERT INTO storage.buckets (id, name, public) VALUES
  ('avatars', 'avatars', true),
  ('booking-images', 'booking-images', false)
ON CONFLICT (id) DO NOTHING;

-- 7. Ensure all 15 Store Product Categories exist
INSERT INTO public.categories (name_ar, name_en, slug, sort_order, is_active) VALUES
  ('فلاتر الزيت',         'Oil Filters',          'oil-filters',    1,  true),
  ('فلاتر الهواء',        'Air Filters',          'air-filters',    2,  true),
  ('فلاتر التكييف',       'Cabin Filters',        'cabin-filters',  3,  true),
  ('تيل الفرامل',         'Brake Pads',           'brake-pads',     4,  true),
  ('أقراص الفرامل',       'Brake Discs',          'brake-discs',    5,  true),
  ('البطاريات',           'Batteries',            'batteries',      6,  true),
  ('الزيوت',              'Engine Oils',          'oils',           7,  true),
  ('البوجيهات',           'Spark Plugs',          'spark-plugs',    8,  true),
  ('السيور',              'Belts',                'belts',          9,  true),
  ('المساعدين',           'Shock Absorbers',      'shocks',         10, true),
  ('قطع نظام التعليق',    'Suspension Parts',     'suspension',     11, true),
  ('قطع المحرك',          'Engine Parts',         'engine-parts',   12, true),
  ('الإطارات',            'Tires',                'tires',          13, true),
  ('الإضاءة',             'Lighting',             'lighting',       14, true),
  ('الإكسسوارات',         'Accessories',          'accessories',    15, true)
ON CONFLICT (slug) DO NOTHING;

-- 8. Seed 30 Demo Products (marked is_demo = TRUE so UI clearly labels them as demo/sample)
DO $$
DECLARE
  c_oilf UUID; c_airf UUID; c_cabf UUID; c_pads UUID; c_disc UUID;
  c_batt UUID; c_oils UUID; c_plug UUID; c_belt UUID; c_shok UUID;
  c_susp UUID; c_eng  UUID; c_tire UUID; c_lght UUID; c_acc  UUID;
BEGIN
  SELECT id INTO c_oilf FROM public.categories WHERE slug = 'oil-filters' LIMIT 1;
  SELECT id INTO c_airf FROM public.categories WHERE slug = 'air-filters' LIMIT 1;
  SELECT id INTO c_cabf FROM public.categories WHERE slug = 'cabin-filters' LIMIT 1;
  SELECT id INTO c_pads FROM public.categories WHERE slug = 'brake-pads' LIMIT 1;
  SELECT id INTO c_disc FROM public.categories WHERE slug = 'brake-discs' LIMIT 1;
  SELECT id INTO c_batt FROM public.categories WHERE slug = 'batteries' LIMIT 1;
  SELECT id INTO c_oils FROM public.categories WHERE slug = 'oils' LIMIT 1;
  SELECT id INTO c_plug FROM public.categories WHERE slug = 'spark-plugs' LIMIT 1;
  SELECT id INTO c_belt FROM public.categories WHERE slug = 'belts' LIMIT 1;
  SELECT id INTO c_shok FROM public.categories WHERE slug = 'shocks' LIMIT 1;
  SELECT id INTO c_susp FROM public.categories WHERE slug = 'suspension' LIMIT 1;
  SELECT id INTO c_eng  FROM public.categories WHERE slug = 'engine-parts' LIMIT 1;
  SELECT id INTO c_tire FROM public.categories WHERE slug = 'tires' LIMIT 1;
  SELECT id INTO c_lght FROM public.categories WHERE slug = 'lighting' LIMIT 1;
  SELECT id INTO c_acc  FROM public.categories WHERE slug = 'accessories' LIMIT 1;

  INSERT INTO public.products (name_ar, name_en, slug, description_ar, part_number, price_egp, compare_at_price_egp, discount_percent, category_id, origin_country, condition, stock_qty, is_featured, is_best_seller, is_published, approval_status, is_demo) VALUES
  ('فلتر زيت تويوتا كورولا أصلي (تجريبي)', 'Toyota Corolla Oil Filter (Demo)', 'demo-oil-filter-toyota', 'منتج تجريبي لاختبار المتجر – فلتر زيت عالي الكفاءة', '90915-YZZD1', 280, 320, 12, c_oilf, 'اليابان', 'new', 15, true, true, true, 'approved', true),
  ('فلتر زيت هيونداي وكيا (تجريبي)', 'Hyundai/Kia Oil Filter (Demo)', 'demo-oil-filter-hyundai', 'منتج تجريبي – مناسب لسيارات هيونداي وكيا', '26300-35505', 220, 250, 12, c_oilf, 'كوريا', 'new', 20, false, true, true, 'approved', true),
  ('فلتر هواء نيسان صني N17 (تجريبي)', 'Nissan Sunny Air Filter (Demo)', 'demo-air-filter-sunny', 'منتج تجريبي – فلتر هواء محرك', '16546-1HC2A', 310, NULL, 0, c_airf, 'اليابان', 'new', 12, false, false, true, 'approved', true),
  ('فلتر هواء كيا سيراتو (تجريبي)', 'Kia Cerato Air Filter (Demo)', 'demo-air-filter-cerato', 'منتج تجريبي – تنقية هواء عالية', '28113-2F250', 290, 340, 15, c_airf, 'كوريا', 'new', 10, false, false, true, 'approved', true),
  ('فلتر تكييف كربوني تويوتا (تجريبي)', 'Toyota Carbon Cabin Filter (Demo)', 'demo-cabin-filter-toyota', 'منتج تجريبي – فلتر تكييف كربون نشط', '87139-02090', 340, 400, 15, c_cabf, 'ألمانيا', 'new', 8, true, false, true, 'approved', true),
  ('فلتر تكييف هيونداي إلنترا (تجريبي)', 'Hyundai Elantra Cabin Filter (Demo)', 'demo-cabin-filter-elantra', 'منتج تجريبي – حماية من الأتربة', '97133-F2000', 260, NULL, 0, c_cabf, 'كوريا', 'new', 14, false, false, true, 'approved', true),
  ('تيل فرامل أمامي بريمبو (تجريبي)', 'Brembo Front Brake Pads (Demo)', 'demo-brake-pads-brembo', 'منتج تجريبي – تيل فرامل سيراميك بدون صوت', 'P83145', 1450, 1650, 12, c_pads, 'إيطاليا', 'new', 9, true, true, true, 'approved', true),
  ('تيل فرامل خلفي بوش (تجريبي)', 'Bosch Rear Brake Pads (Demo)', 'demo-brake-pads-bosch', 'منتج تجريبي – أداء فرملة مستقر', '0986494500', 1100, NULL, 0, c_pads, 'ألمانيا', 'new', 11, false, true, true, 'approved', true),
  ('طنابير فرامل أمامية مهواة (تجريبي)', 'Ventilated Front Brake Discs (Demo)', 'demo-brake-discs-front', 'منتج تجريبي – طقم أقراص فرامل أمامية', 'BD-4420', 2200, 2500, 12, c_disc, 'إيطاليا', 'new', 6, false, false, true, 'approved', true),
  ('أقراص فرامل خلفية TRW (تجريبي)', 'TRW Rear Brake Discs (Demo)', 'demo-brake-discs-trw', 'منتج تجريبي – مقاومة عالية للحرارة', 'DF4821', 1850, NULL, 0, c_disc, 'ألمانيا', 'new', 5, false, false, true, 'approved', true),
  ('بطارية فارتا 70 أمبير جافة (تجريبي)', 'Varta 70Ah Dry Battery (Demo)', 'demo-battery-varta-70', 'منتج تجريبي – بطارية ألمانية جافة', '570500065', 4200, 4600, 9, c_batt, 'ألمانيا', 'new', 7, true, true, true, 'approved', true),
  ('بطارية كلورايد 55 أمبير (تجريبي)', 'Chloride 55Ah Battery (Demo)', 'demo-battery-chloride-55', 'منتج تجريبي – بطارية سيارات ملاكي', 'CHL-55D', 2950, NULL, 0, c_batt, 'مصر', 'new', 10, false, false, true, 'approved', true),
  ('زيت محرك شل هيلكس ألترا 5W-40 4L (تجريبي)', 'Shell Helix Ultra 5W-40 4L (Demo)', 'demo-oil-shell-5w40', 'منتج تجريبي – زيت تخليقي بالكامل 4 لتر', 'SHU-5W40-4L', 1650, 1850, 11, c_oils, 'ألمانيا', 'new', 25, true, true, true, 'approved', true),
  ('زيت محرك موبيل 1 5W-30 4L (تجريبي)', 'Mobil 1 5W-30 4L (Demo)', 'demo-oil-mobil1-5w30', 'منتج تجريبي – زيت محرك تخليقي', 'M1-5W30-4L', 1890, NULL, 0, c_oils, 'أمريكا', 'new', 18, false, true, true, 'approved', true),
  ('طقم بوجيهات NGK إيريديوم (تجريبي)', 'NGK Iridium Spark Plugs Set (Demo)', 'demo-spark-ngk-iridium', 'منتج تجريبي – طقم 4 بوجيهات إيريديوم', 'BKR6EIX-11', 980, 1150, 15, c_plug, 'اليابان', 'new', 16, true, false, true, 'approved', true),
  ('بوجيهات بوش بلاتينيوم (تجريبي)', 'Bosch Platinum Spark Plugs (Demo)', 'demo-spark-bosch-plat', 'منتج تجريبي – إشعال محسن وتوفير وقود', 'FR7DPP33', 750, NULL, 0, c_plug, 'ألمانيا', 'new', 14, false, false, true, 'approved', true),
  ('سير مجموعة كونتيتيك (تجريبي)', 'ContiTech Drive Belt (Demo)', 'demo-belt-contitech', 'منتج تجريبي – سير دينامو وتكييف', '6PK1880', 480, 550, 13, c_belt, 'ألمانيا', 'new', 12, false, false, true, 'approved', true),
  ('طقم سير كاتينة دايكو (تجريبي)', 'Dayco Timing Belt Kit (Demo)', 'demo-belt-dayco-timing', 'منتج تجريبي – سير كاتينة + بلي', 'KTB540', 2150, NULL, 0, c_belt, 'إيطاليا', 'new', 6, false, false, true, 'approved', true),
  ('طقم مساعدين أمامي KYB غاز (تجريبي)', 'KYB Front Gas Shock Absorbers (Demo)', 'demo-shocks-kyb-front', 'منتج تجريبي – طقم مساعدين ياباني', '339114-KYB', 3800, 4200, 10, c_shok, 'اليابان', 'new', 5, true, false, true, 'approved', true),
  ('مساعدين خلفي مونرو (تجريبي)', 'Monroe Rear Shocks (Demo)', 'demo-shocks-monroe-rear', 'منتج تجريبي – ثبات وراحة على المطبات', 'G21652', 2600, NULL, 0, c_shok, 'بلجيكا', 'new', 8, false, false, true, 'approved', true),
  ('مقص أمامي سفلي يمين (تجريبي)', 'Front Lower Control Arm RH (Demo)', 'demo-susp-control-arm', 'منتج تجريبي – مقص عفشة بالجلبة والبيضة', '48068-12300', 1350, 1500, 10, c_susp, 'تركيا', 'new', 7, false, false, true, 'approved', true),
  ('طقم تيش ميزان أمامي (تجريبي)', 'Front Stabilizer Link Kit (Demo)', 'demo-susp-stab-link', 'منتج تجريبي – طقم تيش ميزان مقوى', '54830-2H000', 520, NULL, 0, c_susp, 'كوريا', 'new', 15, false, false, true, 'approved', true),
  ('طلمبة مياه محرك أصلي (تجريبي)', 'Engine Water Pump (Demo)', 'demo-eng-water-pump', 'منتج تجريبي – طلمبة مياه بالجوين', '16100-39466', 1450, 1650, 12, c_eng, 'اليابان', 'new', 6, false, false, true, 'approved', true),
  ('ثرموستات حرارة محرك (تجريبي)', 'Engine Coolant Thermostat (Demo)', 'demo-eng-thermostat', 'منتج تجريبي – منظم حرارة دقيق', '25500-2B000', 420, NULL, 0, c_eng, 'كوريا', 'new', 12, false, false, true, 'approved', true),
  ('إطار بريدجستون 205/55 R16 (تجريبي)', 'Bridgestone Tire 205/55 R16 (Demo)', 'demo-tire-bridgestone-16', 'منتج تجريبي – إطار سرعات عالية وثبات', 'BS-2055516', 3950, 4300, 8, c_tire, 'اليابان', 'new', 8, true, true, true, 'approved', true),
  ('إطار ميشلان 195/65 R15 (تجريبي)', 'Michelin Tire 195/65 R15 (Demo)', 'demo-tire-michelin-15', 'منتج تجريبي – هدوء وعمر افتراضي طويل', 'MI-1956515', 3600, NULL, 0, c_tire, 'فرنسا', 'new', 10, false, false, true, 'approved', true),
  ('طقم لمبات LED H7 عالي الإضاءة (تجريبي)', 'High Power H7 LED Bulbs (Demo)', 'demo-light-led-h7', 'منتج تجريبي – إضاءة بيضاء 6000K', 'LED-H7-60W', 890, 1050, 15, c_lght, 'الصين', 'new', 14, false, true, true, 'approved', true),
  ('فانوس أمامي يمين ديبو (تجريبي)', 'DEPO Right Headlight Assembly (Demo)', 'demo-light-headlight-depo', 'منتج تجريبي – فانوس أمامي مطابق للأصلي', '212-11L4R', 2900, NULL, 0, c_lght, 'تايوان', 'new', 4, false, false, true, 'approved', true),
  ('طقم مساحات سيليكون بوش (تجريبي)', 'Bosch AeroTwin Wipers (Demo)', 'demo-acc-wipers-bosch', 'منتج تجريبي – مساحات زجاج أمامية', 'AR2416S', 450, 520, 13, c_acc, 'ألمانيا', 'new', 20, false, true, true, 'approved', true),
  ('منفاخ إطارات سيارة ديجيتال 12V (تجريبي)', 'Digital 12V Tire Inflator (Demo)', 'demo-acc-tire-inflator', 'منتج تجريبي – كمبروسر هواء محمول', 'CAR-COMP-12V', 1150, 1350, 15, c_acc, 'الصين', 'new', 9, true, false, true, 'approved', true)
  ON CONFLICT (slug) DO NOTHING;
END $$;

-- 9. Seed 18 Demo Services (marked is_demo = TRUE)
INSERT INTO public.services (name_ar, name_en, slug, description_ar, description_en, price_egp, duration_minutes, service_type, is_active, is_demo) VALUES
  ('تغيير زيت المحرك',          'Engine Oil Change',          'demo-srv-oil-change',     'خدمة تجريبية – تغيير زيت المحرك وفحص مستوى السوائل',       'Demo – Engine oil replacement & fluid check',       180, 30,  'workshop', true, true),
  ('تغيير فلتر الزيت',          'Oil Filter Replacement',     'demo-srv-oil-filter',     'خدمة تجريبية – فك وتركيب فلتر زيت جديد',                 'Demo – New oil filter installation',                80,  20,  'workshop', true, true),
  ('تغيير فلتر الهواء',         'Air Filter Replacement',     'demo-srv-air-filter',     'خدمة تجريبية – استبدال فلتر هواء المحرك',                'Demo – Engine air filter replacement',              70,  15,  'home',     true, true),
  ('فحص كمبيوتر السيارة',       'Computer Diagnostics',       'demo-srv-obd-scan',       'خدمة تجريبية – قراءة ومسح أكواد الأعطال بالكمبيوتر',      'Demo – OBD-II computer fault scan',                 200, 40,  'home',     true, true),
  ('كشف أعطال المحرك',          'Engine Troubleshooting',     'demo-srv-engine-check',   'خدمة تجريبية – فحص ميكانيكي وكهربائي للمحرك',            'Demo – Mechanical & electrical engine diagnostics', 300, 60,  'workshop', true, true),
  ('صيانة الفرامل',             'Brake System Service',       'demo-srv-brake-service',  'خدمة تجريبية – فحص وتنظيف وتهوية منظومة الفرامل',         'Demo – Brake inspection, cleaning & bleeding',      250, 60,  'workshop', true, true),
  ('تغيير تيل الفرامل',         'Brake Pads Replacement',     'demo-srv-brake-pads',     'خدمة تجريبية – فك وتركيب تيل فرامل أمامي أو خلفي',       'Demo – Front or rear brake pads replacement',       200, 45,  'home',     true, true),
  ('تغيير البطارية',            'Battery Replacement',        'demo-srv-battery-swap',   'خدمة تجريبية – فحص الدينامو وتركيب بطارية جديدة',         'Demo – Alternator check & battery swap',            120, 25,  'home',     true, true),
  ('شحن البطارية',              'Battery Jump Start',         'demo-srv-battery-jump',   'خدمة تجريبية – شحن وتوصيل البطارية في موقع السيارة',     'Demo – On-site battery jump start',                 150, 25,  'roadside', true, true),
  ('إصلاح الإطارات',            'Tire Repair',                'demo-srv-tire-repair',    'خدمة تجريبية – إصلاح ثقب الإطار وضبط الضغط',             'Demo – Puncture repair & pressure check',           100, 25,  'roadside', true, true),
  ('تغيير الإطارات',            'Tire Replacement',           'demo-srv-tire-swap',      'خدمة تجريبية – فك وتركيب الإطار وترصيص',                 'Demo – Tire mounting & balancing',                  180, 45,  'workshop', true, true),
  ('فحص التكييف',               'A/C Inspection',             'demo-srv-ac-check',       'خدمة تجريبية – فحص تسريب الفريون وضغط الكمبروسر',        'Demo – Refrigerant leak & compressor test',         150, 30,  'workshop', true, true),
  ('شحن فريون',                 'A/C Freon Recharge',         'demo-srv-ac-freon',       'خدمة تجريبية – تفريغ وشحن فريون أصلي للتكييف',            'Demo – Vacuum & A/C refrigerant recharge',          450, 50,  'workshop', true, true),
  ('صيانة نظام التعليق',        'Suspension Service',         'demo-srv-suspension',     'خدمة تجريبية – فحص المقصات والمساعدين وضبط العفشة',       'Demo – Control arms, shocks & linkage service',     350, 90,  'workshop', true, true),
  ('صيانة دورية',               'Periodic Maintenance',       'demo-srv-periodic',       'خدمة تجريبية – باقة صيانة دورية شاملة',                  'Demo – Complete periodic maintenance package',      400, 90,  'workshop', true, true),
  ('ونش وإنقاذ سيارات',         'Tow Truck & Rescue',         'demo-srv-tow-rescue',     'خدمة تجريبية – سحب ونقل السيارة لأقرب مركز',             'Demo – Vehicle towing & roadside recovery',         500, 45,  'roadside', true, true),
  ('فحص السيارة قبل الشراء',    'Pre-Purchase Inspection',    'demo-srv-pre-purchase',   'خدمة تجريبية – فحص فني شامل للهيكل والمحرك قبل الشراء',  'Demo – Full pre-purchase technical inspection',      550, 90,  'home',     true, true),
  ('خدمة ميكانيكي متنقل',       'Mobile Mechanic Service',    'demo-srv-mobile-mech',    'خدمة تجريبية – فني صيانة يصل لمنزلك أو موقع السيارة',     'Demo – Certified mechanic at your location',        300, 60,  'home',     true, true)
ON CONFLICT (slug) DO NOTHING;
