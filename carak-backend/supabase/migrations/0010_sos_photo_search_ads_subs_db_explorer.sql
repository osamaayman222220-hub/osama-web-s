-- ============================================================================
-- CARAK – كارك | Migration 0010: Ads Manager, Photo Part Search & Quotes,
-- Subscriptions & Packages, CARAK SOS Extensions & Admin Database Explorer
-- Project ID: zgadatffggaolxpezpme
-- ============================================================================

-- 1. Extend roadside_status_enum & roadside_requests
ALTER TYPE roadside_status_enum ADD VALUE IF NOT EXISTS 'pending';
ALTER TYPE roadside_status_enum ADD VALUE IF NOT EXISTS 'searching';
ALTER TYPE roadside_status_enum ADD VALUE IF NOT EXISTS 'assigned';
ALTER TYPE roadside_status_enum ADD VALUE IF NOT EXISTS 'no_provider';

ALTER TABLE public.roadside_requests
  ADD COLUMN IF NOT EXISTS city TEXT,
  ADD COLUMN IF NOT EXISTS car_info JSONB DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS photos TEXT[] NOT NULL DEFAULT '{}';

-- 2. Advertisement Manager
CREATE TABLE IF NOT EXISTS public.advertisements (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title_ar TEXT NOT NULL,
  title_en TEXT,
  description_ar TEXT,
  image_url TEXT NOT NULL,
  link_url TEXT DEFAULT 'products.html',
  placement TEXT NOT NULL DEFAULT 'home' CHECK (placement IN ('home', 'shop_top', 'categories', 'services', 'products', 'offers')),
  target_audience TEXT DEFAULT 'all',
  start_at TIMESTAMPTZ DEFAULT NOW(),
  end_at TIMESTAMPTZ,
  sort_order INTEGER NOT NULL DEFAULT 0,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  views_count INTEGER NOT NULL DEFAULT 0,
  clicks_count INTEGER NOT NULL DEFAULT 0,
  created_by UUID REFERENCES public.profiles(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.advertisements ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Public read active ads" ON public.advertisements
  FOR SELECT USING ((is_active = TRUE AND (end_at IS NULL OR end_at > NOW())) OR public.is_admin(auth.uid()));
CREATE POLICY "Admins manage ads" ON public.advertisements
  FOR ALL USING (public.get_admin_role(auth.uid()) IN ('super_admin', 'product_manager'));

CREATE OR REPLACE FUNCTION public.track_ad_event(p_ad_id UUID, p_event TEXT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF p_event = 'view' THEN
    UPDATE public.advertisements SET views_count = views_count + 1 WHERE id = p_ad_id;
  ELSIF p_event = 'click' THEN
    UPDATE public.advertisements SET clicks_count = clicks_count + 1 WHERE id = p_ad_id;
  END IF;
END;
$$;

-- 3. Search by Part Photo & Merchant Quotes
CREATE TABLE IF NOT EXISTS public.part_quote_requests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  request_number TEXT NOT NULL UNIQUE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  car_brand_id UUID REFERENCES public.car_brands(id) ON DELETE SET NULL,
  car_model_id UUID REFERENCES public.car_models(id) ON DELETE SET NULL,
  car_year INTEGER,
  description TEXT,
  photo_path TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'quoted', 'accepted', 'closed')),
  accepted_quote_id UUID,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.part_quotes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  request_id UUID NOT NULL REFERENCES public.part_quote_requests(id) ON DELETE CASCADE,
  merchant_id UUID NOT NULL REFERENCES public.provider_profiles(id) ON DELETE CASCADE,
  price_egp NUMERIC(12,2) NOT NULL CHECK (price_egp > 0),
  condition TEXT NOT NULL DEFAULT 'new' CHECK (condition IN ('new', 'used', 'imported')),
  delivery_days INTEGER NOT NULL DEFAULT 2,
  warranty_text TEXT DEFAULT 'ضمان استبدال 14 يوم',
  notes TEXT,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'accepted', 'rejected')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE(request_id, merchant_id)
);

ALTER TABLE public.part_quote_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.part_quotes ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users and approved merchants read part requests" ON public.part_quote_requests
  FOR SELECT USING (
    user_id = auth.uid()
    OR public.is_admin(auth.uid())
    OR (status IN ('open', 'quoted') AND EXISTS (SELECT 1 FROM public.provider_profiles pp WHERE pp.user_id = auth.uid() AND pp.provider_type = 'merchant' AND pp.verification_status = 'approved'))
  );
CREATE POLICY "Users create own part requests" ON public.part_quote_requests
  FOR INSERT WITH CHECK (user_id = auth.uid());
CREATE POLICY "Users update own part requests" ON public.part_quote_requests
  FOR UPDATE USING (user_id = auth.uid() OR public.is_admin(auth.uid()));

CREATE POLICY "Request owner or merchant read quotes" ON public.part_quotes
  FOR SELECT USING (
    public.is_admin(auth.uid())
    OR EXISTS (SELECT 1 FROM public.part_quote_requests r WHERE r.id = request_id AND r.user_id = auth.uid())
    OR EXISTS (SELECT 1 FROM public.provider_profiles pp WHERE pp.id = merchant_id AND pp.user_id = auth.uid())
  );
CREATE POLICY "Approved merchants insert quotes" ON public.part_quotes
  FOR INSERT WITH CHECK (
    EXISTS (SELECT 1 FROM public.provider_profiles pp WHERE pp.id = merchant_id AND pp.user_id = auth.uid() AND pp.provider_type = 'merchant' AND pp.verification_status = 'approved')
  );

INSERT INTO storage.buckets (id, name, public) VALUES ('part-requests', 'part-requests', false)
ON CONFLICT (id) DO NOTHING;

DO $$ BEGIN
  CREATE POLICY "Users upload own part request photos" ON storage.objects
    FOR INSERT WITH CHECK (bucket_id = 'part-requests' AND auth.uid()::text = (storage.foldername(name))[1]);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE POLICY "Owner merchants admins read part request photos" ON storage.objects
    FOR SELECT USING (
      bucket_id = 'part-requests' AND (
        auth.uid()::text = (storage.foldername(name))[1]
        OR public.is_admin(auth.uid())
        OR EXISTS (SELECT 1 FROM public.provider_profiles pp WHERE pp.user_id = auth.uid() AND pp.provider_type = 'merchant' AND pp.verification_status = 'approved')
      )
    );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- 4. Subscriptions & Packages
CREATE TABLE IF NOT EXISTS public.subscription_plans (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  slug TEXT NOT NULL UNIQUE,
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  price_egp NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (price_egp >= 0),
  duration_days INTEGER NOT NULL DEFAULT 30,
  max_products INTEGER NOT NULL DEFAULT 10,
  features_ar TEXT[] NOT NULL DEFAULT '{}',
  search_boost BOOLEAN NOT NULL DEFAULT FALSE,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.partner_subscriptions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  provider_id UUID NOT NULL REFERENCES public.provider_profiles(id) ON DELETE CASCADE,
  plan_id UUID NOT NULL REFERENCES public.subscription_plans(id) ON DELETE RESTRICT,
  status TEXT NOT NULL DEFAULT 'pending_payment' CHECK (status IN ('pending_payment', 'active', 'expired', 'cancelled', 'rejected')),
  payment_method payment_method_enum NOT NULL DEFAULT 'vodafone_cash',
  amount_egp NUMERIC(12,2) NOT NULL DEFAULT 0,
  payment_reference TEXT,
  proof_url TEXT,
  starts_at TIMESTAMPTZ,
  ends_at TIMESTAMPTZ,
  reviewed_by UUID REFERENCES public.profiles(id),
  review_notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.subscription_plans ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.partner_subscriptions ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Public read active plans" ON public.subscription_plans FOR SELECT USING (is_active = TRUE OR public.is_admin(auth.uid()));
CREATE POLICY "Admins manage plans" ON public.subscription_plans FOR ALL USING (public.get_admin_role(auth.uid()) IN ('super_admin', 'finance_manager'));

CREATE POLICY "Providers read own subscriptions" ON public.partner_subscriptions
  FOR SELECT USING (public.is_admin(auth.uid()) OR EXISTS (SELECT 1 FROM public.provider_profiles pp WHERE pp.id = provider_id AND pp.user_id = auth.uid()));
CREATE POLICY "Providers create own subscription" ON public.partner_subscriptions
  FOR INSERT WITH CHECK (EXISTS (SELECT 1 FROM public.provider_profiles pp WHERE pp.id = provider_id AND pp.user_id = auth.uid()));
CREATE POLICY "Providers cancel own subscription" ON public.partner_subscriptions
  FOR UPDATE USING (public.is_admin(auth.uid()) OR EXISTS (SELECT 1 FROM public.provider_profiles pp WHERE pp.id = provider_id AND pp.user_id = auth.uid()));

INSERT INTO public.subscription_plans (slug, name_ar, name_en, price_egp, duration_days, max_products, features_ar, search_boost, sort_order) VALUES
  ('free', 'الباقة المجانية', 'Free Plan', 0, 30, 10, ARRAY['ملف متجر أو ورشة', 'حتى 10 منتجات', 'استقبال استفسارات العملاء'], false, 1),
  ('pro', 'الباقة الاحترافية', 'Pro Plan', 499, 30, 100, ARRAY['حتى 100 منتج', 'أولوية في نتائج البحث', 'عروض وخصومات', 'إحصائيات الأداء'], true, 2),
  ('business', 'باقة الأعمال', 'Business Plan', 999, 30, 1000, ARRAY['منتجات غير محدودة عملياً', 'ظهور مميز في البحث', 'تقارير موسعة', 'أدوات تسويق متقدمة'], true, 3)
ON CONFLICT (slug) DO NOTHING;

CREATE OR REPLACE FUNCTION public.admin_verify_subscription(p_sub_id UUID, p_decision TEXT, p_notes TEXT DEFAULT NULL)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role admin_role_enum;
  v_sub RECORD;
  v_plan RECORD;
  v_owner UUID;
BEGIN
  v_role := public.get_admin_role(auth.uid());
  IF v_role NOT IN ('super_admin', 'finance_manager') THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;
  SELECT * INTO v_sub FROM public.partner_subscriptions WHERE id = p_sub_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Subscription not found'; END IF;
  SELECT * INTO v_plan FROM public.subscription_plans WHERE id = v_sub.plan_id;
  SELECT user_id INTO v_owner FROM public.provider_profiles WHERE id = v_sub.provider_id;

  IF p_decision = 'active' THEN
    UPDATE public.partner_subscriptions
    SET status = 'active', starts_at = NOW(), ends_at = NOW() + (v_plan.duration_days || ' days')::interval,
        reviewed_by = auth.uid(), review_notes = p_notes
    WHERE id = p_sub_id;
  ELSE
    UPDATE public.partner_subscriptions
    SET status = 'rejected', reviewed_by = auth.uid(), review_notes = p_notes
    WHERE id = p_sub_id;
  END IF;

  IF v_owner IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, type, title_ar, title_en, body_ar, body_en, message, link_url)
    VALUES (v_owner, 'info', 'تحديث الاشتراك', 'Subscription Update',
      CASE WHEN p_decision = 'active' THEN 'تم تفعيل اشتراكك في ' || v_plan.name_ar || ' ✓' ELSE 'تم رفض طلب الاشتراك: ' || COALESCE(p_notes, '') END,
      'Subscription status: ' || p_decision,
      CASE WHEN p_decision = 'active' THEN 'تم تفعيل اشتراكك بنجاح ✓' ELSE 'تم رفض الاشتراك' END,
      'provider-portal.html');
  END IF;

  INSERT INTO public.admin_audit_logs (admin_id, action, entity_type, entity_id, details)
  VALUES (auth.uid(), 'verify_subscription', 'partner_subscriptions', p_sub_id::text, jsonb_build_object('decision', p_decision, 'notes', p_notes));
END;
$$;

-- 5. Admin Database Explorer RPC (super_admin ONLY, safe metadata ONLY — zero secrets/PII)
CREATE OR REPLACE FUNCTION public.admin_db_explorer()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role admin_role_enum;
  v_tables JSONB;
  v_policies JSONB;
  v_functions JSONB;
  v_triggers JSONB;
  v_buckets JSONB;
BEGIN
  v_role := public.get_admin_role(auth.uid());
  IF v_role IS DISTINCT FROM 'super_admin' THEN
    RAISE EXCEPTION 'Forbidden: super_admin only';
  END IF;

  SELECT COALESCE(jsonb_agg(t), '[]'::jsonb) INTO v_tables
  FROM (
    SELECT
      c.table_name,
      (SELECT reltuples::bigint FROM pg_class pc JOIN pg_namespace pn ON pn.oid = pc.relnamespace WHERE pn.nspname = 'public' AND pc.relname = c.table_name) AS approx_rows,
      (SELECT jsonb_agg(jsonb_build_object('column', col.column_name, 'type', col.data_type, 'nullable', col.is_nullable) ORDER BY col.ordinal_position)
       FROM information_schema.columns col WHERE col.table_schema = 'public' AND col.table_name = c.table_name) AS columns
    FROM information_schema.tables c
    WHERE c.table_schema = 'public' AND c.table_type = 'BASE TABLE'
    ORDER BY c.table_name
  ) t;

  SELECT COALESCE(jsonb_agg(jsonb_build_object('table', tablename, 'policy', policyname, 'cmd', cmd)), '[]'::jsonb) INTO v_policies
  FROM pg_policies WHERE schemaname = 'public';

  SELECT COALESCE(jsonb_agg(jsonb_build_object('name', p.proname, 'secdef', p.prosecdef)), '[]'::jsonb) INTO v_functions
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace WHERE n.nspname = 'public';

  SELECT COALESCE(jsonb_agg(jsonb_build_object('trigger', trigger_name, 'table', event_object_table, 'event', event_manipulation)), '[]'::jsonb) INTO v_triggers
  FROM information_schema.triggers WHERE trigger_schema = 'public';

  SELECT COALESCE(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'public', public)), '[]'::jsonb) INTO v_buckets
  FROM storage.buckets;

  RETURN jsonb_build_object(
    'tables', v_tables,
    'policies', v_policies,
    'functions', v_functions,
    'triggers', v_triggers,
    'buckets', v_buckets
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_db_explorer() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_db_explorer() TO authenticated;
REVOKE ALL ON FUNCTION public.admin_verify_subscription(UUID, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_verify_subscription(UUID, TEXT, TEXT) TO authenticated;
REVOKE ALL ON FUNCTION public.track_ad_event(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.track_ad_event(UUID, TEXT) TO anon, authenticated;
