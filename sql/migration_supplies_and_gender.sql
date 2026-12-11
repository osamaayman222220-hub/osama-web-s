-- ============================================================
-- CareNest Migration: Medical Supplies & Gender Columns
-- اقرأ هذا الملف بعناية قبل التنفيذ. لا تنفذ تلقائياً.
-- نفّذ في Supabase SQL Editor: https://supabase.com/dashboard
-- ============================================================

-- 1. حقل الجنس على جدول الممرضين
ALTER TABLE public.nurse_profiles
  ADD COLUMN IF NOT EXISTS gender text
  CHECK (gender IN ('male', 'female'));

-- 2. حقل الجنس على جدول أخصائيي العلاج الطبيعي
ALTER TABLE public.physiotherapist_profiles
  ADD COLUMN IF NOT EXISTS gender text
  CHECK (gender IN ('male', 'female'));

-- 3. تفضيل جنس الممرض في الحجوزات
ALTER TABLE public.bookings
  ADD COLUMN IF NOT EXISTS preferred_nurse_gender text
  CHECK (preferred_nurse_gender IN ('male', 'female', 'no_preference'));

-- 4. المستلزمات الطبية المطلوبة في الحجز (JSON)
ALTER TABLE public.bookings
  ADD COLUMN IF NOT EXISTS medical_supplies jsonb DEFAULT NULL;

-- 5. تكلفة المستلزمات الطبية في الحجز
ALTER TABLE public.bookings
  ADD COLUMN IF NOT EXISTS supplies_cost numeric(10,2) DEFAULT 0.00;

-- ============================================================
-- ملاحظات:
-- • يستخدم IF NOT EXISTS لتجنب الأخطاء عند التشغيل المتكرر.
-- • لا يحذف أي بيانات موجودة.
-- • نسبة عمولة رعاية (15%) لا تتأثر بهذا الملف.
-- • بعد التنفيذ: يُنصح بالضغط على "Schema Cache → Reload"
--   في Supabase Dashboard > API Settings.
-- ============================================================
