-- ==============================================================================
-- CareNest - Migration: Marketing, Promotions & Coupon Codes System
-- Phase 2: Full Management for Offers (Promotions) and Coupon Codes (Promo Codes)
-- ==============================================================================

-- 1. جدول العروض والحملات الترويجية (Promotions / Offers)
CREATE TABLE IF NOT EXISTS public.promotions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title TEXT NOT NULL,
  description TEXT,
  discount_type TEXT NOT NULL CHECK (discount_type IN ('percentage', 'fixed')),
  discount_value NUMERIC(10,2) NOT NULL CHECK (discount_value > 0),
  start_date TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
  end_date TIMESTAMPTZ NOT NULL,
  applicable_services TEXT[] DEFAULT NULL, -- NULL تعني جميع الخدمات
  min_booking_amount NUMERIC(10,2) DEFAULT 0.00 CHECK (min_booking_amount >= 0),
  max_uses INTEGER DEFAULT NULL CHECK (max_uses IS NULL OR max_uses > 0),
  current_uses INTEGER DEFAULT 0 CHECK (current_uses >= 0),
  bearer TEXT NOT NULL DEFAULT 'platform' CHECK (bearer IN ('platform', 'nurse', 'shared')),
  shared_platform_ratio NUMERIC(5,2) DEFAULT 0.50 CHECK (shared_platform_ratio >= 0 AND shared_platform_ratio <= 1.00),
  is_active BOOLEAN DEFAULT true,
  created_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()),
  updated_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now())
);

-- 2. جدول أكواد وكوبونات الخصم (Promo Codes / Coupons)
CREATE TABLE IF NOT EXISTS public.promo_codes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code TEXT NOT NULL UNIQUE,
  description TEXT,
  discount_type TEXT NOT NULL CHECK (discount_type IN ('percentage', 'fixed')),
  discount_value NUMERIC(10,2) NOT NULL CHECK (discount_value > 0),
  max_discount_cap NUMERIC(10,2) DEFAULT NULL, -- أقصى مبلغ خصم في حالة النسبة المئوية
  min_booking_amount NUMERIC(10,2) DEFAULT 0.00 CHECK (min_booking_amount >= 0),
  start_date TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
  end_date TIMESTAMPTZ NOT NULL,
  max_uses INTEGER DEFAULT NULL CHECK (max_uses IS NULL OR max_uses > 0),
  current_uses INTEGER DEFAULT 0 CHECK (current_uses >= 0),
  once_per_customer BOOLEAN DEFAULT true,
  applicable_services TEXT[] DEFAULT NULL, -- NULL تعني جميع الخدمات
  target_customer_ids UUID[] DEFAULT NULL, -- NULL تعني متاح لجميع العملاء
  bearer TEXT NOT NULL DEFAULT 'platform' CHECK (bearer IN ('platform', 'nurse', 'shared')),
  shared_platform_ratio NUMERIC(5,2) DEFAULT 0.50 CHECK (shared_platform_ratio >= 0 AND shared_platform_ratio <= 1.00),
  is_active BOOLEAN DEFAULT true,
  created_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()),
  updated_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now())
);

-- 3. جدول سجل استخدام أكواد الخصم والعروض (Redemptions Log)
CREATE TABLE IF NOT EXISTS public.promo_code_redemptions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  promo_code_id UUID REFERENCES public.promo_codes(id) ON DELETE SET NULL,
  promotion_id UUID REFERENCES public.promotions(id) ON DELETE SET NULL,
  code TEXT,
  booking_id UUID REFERENCES public.bookings(id) ON DELETE SET NULL,
  patient_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  discount_applied NUMERIC(10,2) NOT NULL CHECK (discount_applied >= 0),
  original_amount NUMERIC(10,2) NOT NULL,
  final_amount NUMERIC(10,2) NOT NULL,
  bearer TEXT NOT NULL DEFAULT 'platform',
  platform_borne_amount NUMERIC(10,2) DEFAULT 0.00,
  nurse_borne_amount NUMERIC(10,2) DEFAULT 0.00,
  redeemed_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now())
);

-- فهارس لتحسين سرعة البحث
CREATE INDEX IF NOT EXISTS idx_promotions_active_dates ON public.promotions(is_active, start_date, end_date);
CREATE INDEX IF NOT EXISTS idx_promo_codes_lookup ON public.promo_codes(code, is_active);
CREATE INDEX IF NOT EXISTS idx_promo_redemptions_patient ON public.promo_code_redemptions(patient_id, promo_code_id);
CREATE INDEX IF NOT EXISTS idx_promo_redemptions_booking ON public.promo_code_redemptions(booking_id);

-- تفعيل سياسات الأمان RLS
ALTER TABLE public.promotions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.promo_codes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.promo_code_redemptions ENABLE ROW LEVEL SECURITY;

-- سياسات الوصول للأدمن: تحكم كامل
DROP POLICY IF EXISTS "Admins full access on promotions" ON public.promotions;
CREATE POLICY "Admins full access on promotions" ON public.promotions
  FOR ALL TO authenticated
  USING (public.is_admin() OR EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid() AND role = 'admin'))
  WITH CHECK (public.is_admin() OR EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid() AND role = 'admin'));

DROP POLICY IF EXISTS "Admins full access on promo_codes" ON public.promo_codes;
CREATE POLICY "Admins full access on promo_codes" ON public.promo_codes
  FOR ALL TO authenticated
  USING (public.is_admin() OR EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid() AND role = 'admin'))
  WITH CHECK (public.is_admin() OR EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid() AND role = 'admin'));

DROP POLICY IF EXISTS "Admins full access on promo_code_redemptions" ON public.promo_code_redemptions;
CREATE POLICY "Admins full access on promo_code_redemptions" ON public.promo_code_redemptions
  FOR ALL TO authenticated
  USING (public.is_admin() OR EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid() AND role = 'admin'))
  WITH CHECK (public.is_admin() OR EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid() AND role = 'admin'));

-- سياسات قراءة العروض النشطة للمستخدمين والعملاء (المصادق عليهم والزوار)
DROP POLICY IF EXISTS "Public read active promotions" ON public.promotions;
CREATE POLICY "Public read active promotions" ON public.promotions
  FOR SELECT TO authenticated, anon
  USING (is_active = true AND now() >= start_date AND now() <= end_date);

-- دالة أمان للتحقق من كود الخصم واحتسابه برمجياً من السيرفر (Validate Promo Code RPC)
CREATE OR REPLACE FUNCTION public.validate_and_calculate_promo(
  p_code TEXT,
  p_booking_amount NUMERIC,
  p_service_name TEXT DEFAULT NULL,
  p_patient_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_promo RECORD;
  v_discount NUMERIC(10,2) := 0.00;
  v_patient_uses INT := 0;
  v_platform_share NUMERIC(10,2) := 0.00;
  v_nurse_share NUMERIC(10,2) := 0.00;
BEGIN
  -- 1. جلب الكود والتحقق من وجوده ونشاطه وتاريخه
  SELECT * INTO v_promo
  FROM public.promo_codes
  WHERE UPPER(code) = UPPER(TRIM(p_code))
  LIMIT 1;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('valid', false, 'message', 'كود الخصم غير موجود.');
  END IF;

  IF NOT v_promo.is_active THEN
    RETURN jsonb_build_object('valid', false, 'message', 'تم إيقاف هذا الكود ولا يمكن استخدامه حالياً.');
  END IF;

  IF now() < v_promo.start_date THEN
    RETURN jsonb_build_object('valid', false, 'message', 'هذا الكود غير سارٍ بعد.');
  END IF;

  IF now() > v_promo.end_date THEN
    RETURN jsonb_build_object('valid', false, 'message', 'عذراً، انتهت صلاحية كود الخصم هذا.');
  END IF;

  IF v_promo.max_uses IS NOT NULL AND v_promo.current_uses >= v_promo.max_uses THEN
    RETURN jsonb_build_object('valid', false, 'message', 'عذراً، استنفد هذا الكود الحد الأقصى لمرات الاستخدام.');
  END IF;

  IF p_booking_amount < COALESCE(v_promo.min_booking_amount, 0) THEN
    RETURN jsonb_build_object('valid', false, 'message', format('الحد الأدنى لقيمة الحجز لتفعيل هذا الكود هو %s ج.م.', v_promo.min_booking_amount));
  END IF;

  -- 2. التحقق من الخدمات المشمولة
  IF v_promo.applicable_services IS NOT NULL AND array_length(v_promo.applicable_services, 1) > 0 AND p_service_name IS NOT NULL THEN
    IF NOT (p_service_name = ANY(v_promo.applicable_services)) THEN
      RETURN jsonb_build_object('valid', false, 'message', 'هذا الكود غير متاح للخدمة المحددة.');
    END IF;
  END IF;

  -- 3. التحقق من استخدام العميل الواحد
  IF v_promo.once_per_customer AND p_patient_id IS NOT NULL THEN
    SELECT COUNT(*) INTO v_patient_uses
    FROM public.promo_code_redemptions
    WHERE promo_code_id = v_promo.id AND patient_id = p_patient_id;

    IF v_patient_uses > 0 THEN
      RETURN jsonb_build_object('valid', false, 'message', 'لقد استخدمت هذا الكود مسبقاً، وهو صالح لمرة واحدة لكل عميل.');
    END IF;
  END IF;

  -- 4. احتساب قيمة الخصم بدقة
  IF v_promo.discount_type = 'percentage' THEN
    v_discount := ROUND((p_booking_amount * (v_promo.discount_value / 100.0)), 2);
    IF v_promo.max_discount_cap IS NOT NULL AND v_discount > v_promo.max_discount_cap THEN
      v_discount := v_promo.max_discount_cap;
    END IF;
  ELSE
    v_discount := LEAST(v_promo.discount_value, p_booking_amount);
  END IF;

  -- 5. احتساب نصيب تحمل الخصم
  IF v_promo.bearer = 'nurse' THEN
    v_nurse_share := v_discount;
    v_platform_share := 0.00;
  ELSIF v_promo.bearer = 'shared' THEN
    v_platform_share := ROUND(v_discount * COALESCE(v_promo.shared_platform_ratio, 0.50), 2);
    v_nurse_share := v_discount - v_platform_share;
  ELSE
    v_platform_share := v_discount;
    v_nurse_share := 0.00;
  END IF;

  RETURN jsonb_build_object(
    'valid', true,
    'code_id', v_promo.id,
    'code', v_promo.code,
    'discount_type', v_promo.discount_type,
    'discount_value', v_promo.discount_value,
    'discount_applied', v_discount,
    'final_amount', (p_booking_amount - v_discount),
    'bearer', v_promo.bearer,
    'platform_share', v_platform_share,
    'nurse_share', v_nurse_share,
    'message', format('تم تفعيل كود الخصم بنجاح! وفرت %s ج.م.', v_discount)
  );
END;
$$;

-- 5. تحديث كاش PostgREST في Supabase فوراً لالتقاط الجداول الجديدة
NOTIFY pgrst, 'reload schema';
