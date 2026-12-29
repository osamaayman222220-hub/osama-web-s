-- ============================================================================
-- CARAK – كارك | Default Categories, Services, Car Brands & Settings Seed
-- PostgreSQL / Supabase Migration 0002
-- NOTE: Review carefully before executing in Supabase SQL Editor.
-- ============================================================================

-- 1. Site Settings (singleton row)
INSERT INTO public.site_settings (
  id, site_name, primary_color, accent_color, phone, whatsapp, email,
  address_ar, address_en, return_policy_ar, return_policy_en
) VALUES (
  1,
  'CARAK – كارك',
  '#0B172A',
  '#DC2626',
  '+20 100 000 0000',
  '+201000000000',
  'support@carak.eg',
  'مدينة نصر، القاهرة، جمهورية مصر العربية',
  'Nasr City, Cairo, Egypt',
  'يمكنك استبدال أو استرجاع قطع الغيار خلال 14 يوماً من تاريخ الاستلام بشرط أن تكون في حالتها الأصلية وبغلاف المصنع.',
  'Parts can be exchanged or returned within 14 days of delivery in original unopened packaging.'
) ON CONFLICT (id) DO NOTHING;

-- 2. Default 10 Spare Parts Categories
INSERT INTO public.categories (name_ar, name_en, slug, sort_order, is_active) VALUES
  ('المحركات', 'Engines & Engine Parts', 'engines', 1, TRUE),
  ('الفرامل', 'Brakes & Pads', 'brakes', 2, TRUE),
  ('العفشة والتعليق', 'Suspension & Steering', 'suspension', 3, TRUE),
  ('الكهرباء', 'Electrical & Batteries', 'electrical', 4, TRUE),
  ('الفلاتر', 'Filters', 'filters', 5, TRUE),
  ('الزيوت والسوائل', 'Oils & Fluids', 'oils-fluids', 6, TRUE),
  ('الإضاءة', 'Lighting & Headlights', 'lighting', 7, TRUE),
  ('الإطارات والجنوط', 'Tires & Rims', 'tires-rims', 8, TRUE),
  ('الهيكل الخارجي', 'Body Parts', 'body-parts', 9, TRUE),
  ('الإكسسوارات', 'Accessories', 'accessories', 10, TRUE)
ON CONFLICT (slug) DO NOTHING;

-- 3. Default 6 Car Services
INSERT INTO public.services (name_ar, name_en, slug, description_ar, description_en, price_egp, duration_minutes, is_active) VALUES
  ('صيانة السيارات', 'General Car Maintenance', 'car-maintenance', 'فحص وصيانة شاملة للسيارة بأحدث أجهزة كشف الأعطال على يد مهندسين متخصصين.', 'Comprehensive vehicle maintenance and computer diagnostics by certified engineers.', 650, 90, TRUE),
  ('تركيب قطع الغيار', 'Spare Parts Installation', 'parts-installation', 'تركيب احترافي لجميع قطع الغيار الميكانيكية والكهربائية مع ضمان التركيب.', 'Professional installation of mechanical and electrical spare parts with warranty.', 350, 60, TRUE),
  ('تغيير الزيوت', 'Oil & Filter Change', 'oil-change', 'تغيير زيت المحرك وفلتر الزيت وفحص السوائل الأساسية بأعلى جودة.', 'Engine oil & filter replacement with essential fluid levels inspection.', 200, 30, TRUE),
  ('فحص السيارات', 'Pre-Purchase & Full Inspection', 'car-inspection', 'فحص شامل للسيارة قبل الشراء أو السفر يشمل الموتور والعفشة والكهرباء والبودي.', 'Full multi-point inspection covering engine, suspension, electrical, and chassis.', 500, 60, TRUE),
  ('الصيانة الدورية', 'Periodic Maintenance', 'periodic-maintenance', 'باقة الصيانة الدورية حسب الكيلومتر (10,000 - 100,000 كم) للحفاظ على أداء سيارتك.', 'Scheduled mileage-based maintenance package to keep your car in peak condition.', 950, 120, TRUE),
  ('خدمات أخرى', 'Other Custom Services', 'other-services', 'خدمات التكييف، الترصيص، ضبط الزوايا، وخدمات الطوارئ داخل القاهرة الكبرى.', 'AC service, wheel alignment, balancing, and roadside assistance.', 300, 60, TRUE)
ON CONFLICT (slug) DO NOTHING;

-- 4. Popular Car Brands in Egypt
INSERT INTO public.car_brands (name_ar, name_en) VALUES
  ('تويوتا', 'Toyota'),
  ('هيونداي', 'Hyundai'),
  ('كيا', 'Kia'),
  ('نيسان', 'Nissan'),
  ('شيفروليه', 'Chevrolet'),
  ('إم جي', 'MG'),
  ('شيري', 'Chery'),
  ('بيجو', 'Peugeot'),
  ('رينو', 'Renault'),
  ('مرسيدس', 'Mercedes-Benz'),
  ('بي إم دبليو', 'BMW')
ON CONFLICT DO NOTHING;

-- 5. Popular Parts Manufacturers
INSERT INTO public.brands (name, country) VALUES
  ('Bosch', 'Germany'),
  ('Brembo', 'Italy'),
  ('NGK', 'Japan'),
  ('Denso', 'Japan'),
  ('Castrol', 'UK'),
  ('Mobil 1', 'USA'),
  ('Mann-Filter', 'Germany'),
  ('KYB', 'Japan'),
  ('Valeo', 'France'),
  ('ACDelco', 'USA')
ON CONFLICT (name) DO NOTHING;

-- 6. Default Hero Banners
INSERT INTO public.banners (title_ar, title_en, subtitle_ar, subtitle_en, button_text_ar, button_text_en, link_url, image_url, sort_order, is_active) VALUES
  (
    'قطع غيار أصلية 100% لسيارتك في مصر',
    '100% Genuine Auto Parts Delivered Across Egypt',
    'ابحث برقم القطعة أو اختر سيارتك واحصل على قطع غيار مضمونة مع خدمة التركيب السريع.',
    'Search by part number or select your car for guaranteed parts and fast installation.',
    'تصفح المتجر',
    'Shop Now',
    '/shop',
    'https://images.unsplash.com/photo-1486262715619-67b85e0b08d3?auto=format&fit=crop&w=1600&q=80',
    1,
    TRUE
  ),
  (
    'عروض الصيانة الدورية والزيوت',
    'Periodic Maintenance & Oil Offers',
    'احجز موعد صيانتك أونلاين مع خصم يصل إلى 25% على الفلاتر والزيوت.',
    'Book your maintenance appointment online with up to 25% off filters & oils.',
    'احجز خدمتك',
    'Book Service',
    '/services',
    'https://images.unsplash.com/photo-1619642751034-765dfdf7c58e?auto=format&fit=crop&w=1600&q=80',
    2,
    TRUE
  )
ON CONFLICT DO NOTHING;

-- 7. Supabase Storage Buckets (run if using Supabase Storage)
INSERT INTO storage.buckets (id, name, public) VALUES
  ('product-images', 'product-images', TRUE),
  ('service-images', 'service-images', TRUE),
  ('banners', 'banners', TRUE),
  ('review-images', 'review-images', TRUE)
ON CONFLICT (id) DO NOTHING;
