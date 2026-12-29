-- ============================================================================
-- CARAK – كارك | Migration 0012: CARAK AI, Voice, Wash, Membership, Oil & Mobile
-- Project ID: zgadatffggaolxpezpme
-- Non-destructive & idempotent.
-- ============================================================================

-- 1. Extend provider_type_enum for Car Wash, Oil Tech, Mobile Tech
ALTER TYPE provider_type_enum ADD VALUE IF NOT EXISTS 'car_wash';
ALTER TYPE provider_type_enum ADD VALUE IF NOT EXISTS 'oil_tech';
ALTER TYPE provider_type_enum ADD VALUE IF NOT EXISTS 'mobile_tech';

-- 2. CARAK AI & Voice Settings on site_settings
ALTER TABLE public.site_settings
  ADD COLUMN IF NOT EXISTS ai_enabled BOOLEAN NOT NULL DEFAULT TRUE,
  ADD COLUMN IF NOT EXISTS voice_enabled BOOLEAN NOT NULL DEFAULT TRUE,
  ADD COLUMN IF NOT EXISTS voice_welcome_ar TEXT DEFAULT 'أهلاً بك في منصة كارك لخدمات السيارات وقطع الغيار في مصر. يمكنك البحث عن قطع الغيار، أو حجز صيانة وغسيل وتغيير زيت في المنزل.';

-- 3. CARAK AI Conversations & Messages
CREATE TABLE IF NOT EXISTS public.ai_conversations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
  title TEXT DEFAULT 'محادثة CARAK AI',
  escalated_ticket_id UUID REFERENCES public.support_tickets(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.ai_messages (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  conversation_id UUID NOT NULL REFERENCES public.ai_conversations(id) ON DELETE CASCADE,
  sender TEXT NOT NULL CHECK (sender IN ('user', 'assistant')),
  content TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.ai_conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_messages ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users manage own AI conversations" ON public.ai_conversations
  FOR ALL USING (user_id = auth.uid() OR public.is_admin(auth.uid()));
CREATE POLICY "Users manage own AI messages" ON public.ai_messages
  FOR ALL USING (
    public.is_admin(auth.uid())
    OR EXISTS (SELECT 1 FROM public.ai_conversations c WHERE c.id = conversation_id AND c.user_id = auth.uid())
  );

-- 4. Customer Membership Plans & Subscriptions (CARAK Membership)
CREATE TABLE IF NOT EXISTS public.membership_plans (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  slug TEXT NOT NULL UNIQUE,
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  monthly_price_egp NUMERIC(10,2) NOT NULL DEFAULT 0,
  yearly_price_egp NUMERIC(10,2) NOT NULL DEFAULT 0,
  wash_discount_percent INTEGER NOT NULL DEFAULT 0,
  maintenance_discount_percent INTEGER NOT NULL DEFAULT 0,
  priority_booking BOOLEAN NOT NULL DEFAULT FALSE,
  priority_sos BOOLEAN NOT NULL DEFAULT FALSE,
  features_ar TEXT[] NOT NULL DEFAULT '{}',
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.customer_memberships (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  plan_id UUID NOT NULL REFERENCES public.membership_plans(id) ON DELETE RESTRICT,
  billing_cycle TEXT NOT NULL DEFAULT 'monthly' CHECK (billing_cycle IN ('monthly', 'yearly')),
  status TEXT NOT NULL DEFAULT 'pending_payment' CHECK (status IN ('pending_payment', 'active', 'expired', 'cancelled', 'rejected')),
  amount_egp NUMERIC(10,2) NOT NULL DEFAULT 0,
  payment_method payment_method_enum NOT NULL DEFAULT 'vodafone_cash',
  payment_reference TEXT,
  proof_url TEXT,
  starts_at TIMESTAMPTZ,
  ends_at TIMESTAMPTZ,
  reviewed_by UUID REFERENCES public.profiles(id),
  review_notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.membership_plans ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_memberships ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Public read active membership plans" ON public.membership_plans FOR SELECT USING (is_active = TRUE OR public.is_admin(auth.uid()));
CREATE POLICY "Admins manage membership plans" ON public.membership_plans FOR ALL USING (public.get_admin_role(auth.uid()) IN ('super_admin', 'finance_manager'));
CREATE POLICY "Users manage own memberships" ON public.customer_memberships FOR ALL USING (user_id = auth.uid() OR public.is_admin(auth.uid()));

INSERT INTO public.membership_plans (slug, name_ar, name_en, monthly_price_egp, yearly_price_egp, wash_discount_percent, maintenance_discount_percent, priority_booking, priority_sos, features_ar, sort_order) VALUES
  ('basic', 'الباقة الأساسية', 'Basic Membership', 99, 990, 10, 5, false, false, ARRAY['خصم 10% على خدمات الغسيل', 'عروض خاصة للأعضاء', 'متابعة سريعة للطلبات'], 1),
  ('silver', 'الباقة الفضية', 'Silver Membership', 199, 1990, 20, 12, true, false, ARRAY['خصم 20% على الغسيل', 'خصم 12% على الصيانة', 'أولوية الحجز في المراكز'], 2),
  ('gold', 'الباقة الذهبية', 'Gold Membership', 349, 3490, 30, 20, true, true, ARRAY['خصم 30% على الغسيل وخدمات دورية', 'خصم 20% على تغيير الزيت والصيانة', 'أولوية في خدمات الطوارئ'], 3)
ON CONFLICT (slug) DO NOTHING;

CREATE OR REPLACE FUNCTION public.admin_verify_membership(p_mem_id UUID, p_decision TEXT, p_notes TEXT DEFAULT NULL)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role admin_role_enum;
  v_mem RECORD;
  v_plan RECORD;
  v_days INTEGER;
BEGIN
  v_role := public.get_admin_role(auth.uid());
  IF v_role NOT IN ('super_admin', 'finance_manager') THEN RAISE EXCEPTION 'Forbidden'; END IF;
  SELECT * INTO v_mem FROM public.customer_memberships WHERE id = p_mem_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Membership not found'; END IF;
  SELECT * INTO v_plan FROM public.membership_plans WHERE id = v_mem.plan_id;
  v_days := CASE WHEN v_mem.billing_cycle = 'yearly' THEN 365 ELSE 30 END;

  IF p_decision = 'active' THEN
    UPDATE public.customer_memberships
    SET status = 'active', starts_at = NOW(), ends_at = NOW() + (v_days || ' days')::interval,
        reviewed_by = auth.uid(), review_notes = p_notes
    WHERE id = p_mem_id;
  ELSE
    UPDATE public.customer_memberships
    SET status = 'rejected', reviewed_by = auth.uid(), review_notes = p_notes
    WHERE id = p_mem_id;
  END IF;

  INSERT INTO public.notifications (user_id, type, title_ar, title_en, body_ar, body_en, message, link_url)
  VALUES (v_mem.user_id, 'info', 'تحديث عضوية CARAK', 'Membership Update',
    CASE WHEN p_decision = 'active' THEN 'تم تفعيل عضويتك في ' || v_plan.name_ar || ' ✓' ELSE 'تم رفض طلب العضوية: ' || COALESCE(p_notes, '') END,
    'Membership status: ' || p_decision,
    CASE WHEN p_decision = 'active' THEN 'تم تفعيل عضويتك بنجاح ✓' ELSE 'تم رفض طلب العضوية' END,
    'membership.html');
END;
$$;

-- 5. Extend service_bookings for Wash & Oil itemized breakdown
ALTER TABLE public.service_bookings
  ADD COLUMN IF NOT EXISTS service_category TEXT DEFAULT 'general', -- 'general', 'wash', 'oil', 'mobile'
  ADD COLUMN IF NOT EXISTS booking_details JSONB DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS price_breakdown JSONB DEFAULT '{}'::jsonb;

-- 6. Oil Pricing Catalog (editable from Admin, validated server-side)
CREATE TABLE IF NOT EXISTS public.oil_catalog (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name_ar TEXT NOT NULL,
  viscosity TEXT NOT NULL,
  oil_price_egp NUMERIC(10,2) NOT NULL DEFAULT 0,
  filter_price_egp NUMERIC(10,2) NOT NULL DEFAULT 0,
  labor_price_egp NUMERIC(10,2) NOT NULL DEFAULT 150,
  home_visit_fee_egp NUMERIC(10,2) NOT NULL DEFAULT 100,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.oil_catalog ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Public read active oil catalog" ON public.oil_catalog FOR SELECT USING (is_active = TRUE OR public.is_admin(auth.uid()));
CREATE POLICY "Admins manage oil catalog" ON public.oil_catalog FOR ALL USING (public.get_admin_role(auth.uid()) IN ('super_admin', 'service_manager', 'product_manager'));

INSERT INTO public.oil_catalog (name_ar, viscosity, oil_price_egp, filter_price_egp, labor_price_egp, home_visit_fee_egp) VALUES
  ('زيت تخليقي بالكامل 4 لتر (5W-30)', '5W-30', 1650, 220, 150, 100),
  ('زيت تخليقي بالكامل 4 لتر (5W-40)', '5W-40', 1550, 220, 150, 100),
  ('زيت نصف تخليقي 4 لتر (10W-40)',   '10W-40', 980, 180, 120, 100),
  ('زيت موفر للوقود 4 لتر (0W-20)',    '0W-20', 1850, 240, 150, 100)
ON CONFLICT DO NOTHING;

-- Secure RPC for Oil Service Booking (Server-side itemized pricing)
CREATE OR REPLACE FUNCTION public.book_oil_service_secure(
  p_oil_id UUID,
  p_provider_id UUID DEFAULT NULL,
  p_location_type TEXT DEFAULT 'home',
  p_car_info JSONB DEFAULT '{}'::jsonb,
  p_booking_date DATE DEFAULT CURRENT_DATE,
  p_booking_time TEXT DEFAULT '10:00',
  p_governorate TEXT DEFAULT 'القاهرة',
  p_address_details TEXT DEFAULT '',
  p_phone TEXT DEFAULT '',
  p_filter_type TEXT DEFAULT 'أصلي'
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_oil RECORD;
  v_srv_id UUID;
  v_travel NUMERIC(10,2) := 0;
  v_total NUMERIC(12,2) := 0;
  v_bk_id UUID;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required'; END IF;
  SELECT * INTO v_oil FROM public.oil_catalog WHERE id = p_oil_id AND is_active = TRUE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Oil option not found'; END IF;

  SELECT id INTO v_srv_id FROM public.services WHERE is_active = TRUE LIMIT 1;
  v_travel := CASE WHEN p_location_type = 'home' THEN v_oil.home_visit_fee_egp ELSE 0 END;
  v_total := v_oil.oil_price_egp + v_oil.filter_price_egp + v_oil.labor_price_egp + v_travel;

  INSERT INTO public.service_bookings (
    user_id, service_id, provider_id, service_category, location_type, car_info,
    booking_date, booking_time, governorate, address_details, phone,
    booking_details, price_breakdown, price_egp, status
  ) VALUES (
    v_uid, v_srv_id, p_provider_id, 'oil', p_location_type, p_car_info,
    p_booking_date, p_booking_time, p_governorate, p_address_details, p_phone,
    jsonb_build_object('oil_name', v_oil.name_ar, 'viscosity', v_oil.viscosity, 'filter_type', p_filter_type),
    jsonb_build_object('oil', v_oil.oil_price_egp, 'filter', v_oil.filter_price_egp, 'labor', v_oil.labor_price_egp, 'travel', v_travel, 'total', v_total),
    v_total, 'pending'
  ) RETURNING id INTO v_bk_id;

  INSERT INTO public.notifications (user_id, type, title_ar, title_en, body_ar, body_en, message, link_url)
  VALUES (v_uid, 'order', 'تم تسجيل طلب تغيير الزيت', 'Oil Service Booked',
    'تم تسجيل طلب ' || v_oil.name_ar || ' بإجمالي ' || v_total || ' ج.م',
    'Oil service booked: ' || v_total || ' EGP',
    'تم تسجيل طلب تغيير الزيت (' || v_total || ' ج.م)', 'account.html');

  RETURN v_bk_id;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_verify_membership(UUID, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_verify_membership(UUID, TEXT, TEXT) TO authenticated;
REVOKE ALL ON FUNCTION public.book_oil_service_secure(UUID, UUID, TEXT, JSONB, DATE, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.book_oil_service_secure(UUID, UUID, TEXT, JSONB, DATE, TEXT, TEXT, TEXT, TEXT, TEXT) TO authenticated;
