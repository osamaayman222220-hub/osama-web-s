-- ============================================================================
-- CARAK – كارك | Migration 0005: Automotive Super Platform Complete Schema
-- Project ID: zgadatffggaolxpezpme
-- Non-destructive & idempotent: Preserves all existing tables, functions, and data.
-- ============================================================================

-- ============================================================================
-- 1. EXTEND EXISTING ENUMS & CREATE NEW ENUMS
-- ============================================================================
ALTER TYPE order_status_enum ADD VALUE IF NOT EXISTS 'pending';
ALTER TYPE order_status_enum ADD VALUE IF NOT EXISTS 'processing';
ALTER TYPE order_status_enum ADD VALUE IF NOT EXISTS 'out_for_delivery';
ALTER TYPE order_status_enum ADD VALUE IF NOT EXISTS 'refunded';

ALTER TYPE admin_role_enum ADD VALUE IF NOT EXISTS 'finance_manager';
ALTER TYPE admin_role_enum ADD VALUE IF NOT EXISTS 'merchant_manager';
ALTER TYPE admin_role_enum ADD VALUE IF NOT EXISTS 'service_manager';

DO $$ BEGIN
  CREATE TYPE payment_status_enum AS ENUM (
    'unpaid', 'pending_verification', 'paid', 'rejected', 'refunded'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE provider_type_enum AS ENUM (
    'merchant', 'workshop', 'roadside'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE verification_status_enum AS ENUM (
    'pending', 'approved', 'rejected', 'suspended'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE roadside_status_enum AS ENUM (
    'requested', 'accepted', 'en_route', 'arrived', 'in_progress', 'completed', 'cancelled'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- ============================================================================
-- 2. EXTEND PROFILES, PRODUCTS, ORDERS, SITE_SETTINGS, NOTIFICATIONS
-- ============================================================================
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS is_active BOOLEAN NOT NULL DEFAULT TRUE,
  ADD COLUMN IF NOT EXISTS saved_addresses JSONB NOT NULL DEFAULT '[]'::jsonb;

ALTER TABLE public.notifications
  ADD COLUMN IF NOT EXISTS type TEXT NOT NULL DEFAULT 'info',
  ADD COLUMN IF NOT EXISTS message TEXT;

ALTER TABLE public.site_settings
  ADD COLUMN IF NOT EXISTS instapay_address TEXT,
  ADD COLUMN IF NOT EXISTS vodafone_cash_number TEXT,
  ADD COLUMN IF NOT EXISTS commission_percent NUMERIC(5,2) NOT NULL DEFAULT 10.00,
  ADD COLUMN IF NOT EXISTS hero_video_url TEXT,
  ADD COLUMN IF NOT EXISTS hero_use_banner BOOLEAN NOT NULL DEFAULT FALSE;

-- ============================================================================
-- 3. PROVIDER PROFILES (MERCHANTS, WORKSHOPS, ROADSIDE PROVIDERS)
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.provider_profiles (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  provider_type provider_type_enum NOT NULL,
  business_name TEXT NOT NULL,
  description_ar TEXT,
  description_en TEXT,
  phone TEXT NOT NULL,
  whatsapp TEXT,
  governorate TEXT NOT NULL,
  city TEXT NOT NULL,
  address TEXT NOT NULL,
  latitude NUMERIC(10,7),
  longitude NUMERIC(10,7),
  working_hours TEXT DEFAULT 'السبت - الخميس: 9 صباحاً - 9 مساءً',
  covered_areas TEXT[] NOT NULL DEFAULT '{}',
  photos TEXT[] NOT NULL DEFAULT '{}',
  documents TEXT[] NOT NULL DEFAULT '{}',
  verification_status verification_status_enum NOT NULL DEFAULT 'pending',
  rejection_reason TEXT,
  verified_by UUID REFERENCES public.profiles(id),
  verified_at TIMESTAMPTZ,
  commission_rate NUMERIC(5,2) DEFAULT 10.00,
  rating_avg NUMERIC(3,2) NOT NULL DEFAULT 0,
  rating_count INTEGER NOT NULL DEFAULT 0,
  completed_orders_count INTEGER NOT NULL DEFAULT 0,
  cancelled_orders_count INTEGER NOT NULL DEFAULT 0,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE(user_id, provider_type)
);

-- Link products and orders to merchant provider
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS merchant_id UUID REFERENCES public.provider_profiles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS approval_status verification_status_enum NOT NULL DEFAULT 'approved';

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS payment_status payment_status_enum NOT NULL DEFAULT 'unpaid',
  ADD COLUMN IF NOT EXISTS payment_proof_url TEXT,
  ADD COLUMN IF NOT EXISTS vehicle_id UUID,
  ADD COLUMN IF NOT EXISTS merchant_id UUID REFERENCES public.provider_profiles(id) ON DELETE SET NULL;

ALTER TABLE public.order_items
  ADD COLUMN IF NOT EXISTS merchant_id UUID REFERENCES public.provider_profiles(id) ON DELETE SET NULL;

-- ============================================================================
-- 4. CUSTOMER VEHICLES & CARAK SMART GARAGE
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.customer_vehicles (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  car_brand_id UUID REFERENCES public.car_brands(id) ON DELETE SET NULL,
  car_model_id UUID REFERENCES public.car_models(id) ON DELETE SET NULL,
  brand_name TEXT NOT NULL,
  model_name TEXT NOT NULL,
  year INTEGER NOT NULL CHECK (year BETWEEN 1970 AND 2030),
  engine_type TEXT NOT NULL DEFAULT '1600cc',
  vin_number TEXT,
  plate_number TEXT,
  mileage_km INTEGER NOT NULL DEFAULT 0 CHECK (mileage_km >= 0),
  last_service_date DATE,
  next_service_date DATE,
  is_active BOOLEAN NOT NULL DEFAULT FALSE,
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.vehicle_maintenance_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  vehicle_id UUID NOT NULL REFERENCES public.customer_vehicles(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  service_type TEXT NOT NULL,
  title TEXT NOT NULL,
  description TEXT,
  mileage_at_service INTEGER,
  cost_egp NUMERIC(12,2) NOT NULL DEFAULT 0,
  workshop_name TEXT,
  invoice_url TEXT,
  service_date DATE NOT NULL DEFAULT CURRENT_DATE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.vehicle_reminders (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  vehicle_id UUID NOT NULL REFERENCES public.customer_vehicles(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  reminder_type TEXT NOT NULL, -- 'oil_change', 'filters', 'brakes', 'tires', 'periodic'
  title TEXT NOT NULL,
  due_date DATE,
  due_mileage INTEGER,
  is_completed BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================================
-- 5. WORKSHOPS: SERVICE CATEGORIES, OFFERINGS & BOOKINGS EXTENSION
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.service_categories (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  slug TEXT NOT NULL UNIQUE,
  icon TEXT DEFAULT '🔧',
  sort_order INTEGER NOT NULL DEFAULT 0,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.service_offerings (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  provider_id UUID NOT NULL REFERENCES public.provider_profiles(id) ON DELETE CASCADE,
  service_category_id UUID REFERENCES public.service_categories(id) ON DELETE SET NULL,
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  description_ar TEXT,
  price_egp NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (price_egp >= 0),
  duration_minutes INTEGER NOT NULL DEFAULT 60,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.service_bookings
  ADD COLUMN IF NOT EXISTS provider_id UUID REFERENCES public.provider_profiles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS offering_id UUID REFERENCES public.service_offerings(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS vehicle_id UUID REFERENCES public.customer_vehicles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS invoice_number TEXT,
  ADD COLUMN IF NOT EXISTS invoice_notes TEXT,
  ADD COLUMN IF NOT EXISTS provider_notes TEXT;

-- ============================================================================
-- 6. ROADSIDE ASSISTANCE REQUESTS
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.roadside_requests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  request_number TEXT NOT NULL UNIQUE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  provider_id UUID REFERENCES public.provider_profiles(id) ON DELETE SET NULL,
  vehicle_id UUID REFERENCES public.customer_vehicles(id) ON DELETE SET NULL,
  service_type TEXT NOT NULL, -- 'tow_truck', 'car_transport', 'tire_change', 'battery_jump', 'fuel_delivery', 'emergency'
  problem_description TEXT NOT NULL,
  governorate TEXT NOT NULL,
  location_text TEXT NOT NULL,
  latitude NUMERIC(10,7),
  longitude NUMERIC(10,7),
  phone TEXT NOT NULL,
  agreed_price_egp NUMERIC(12,2) DEFAULT 0,
  payment_method payment_method_enum NOT NULL DEFAULT 'cod',
  status roadside_status_enum NOT NULL DEFAULT 'requested',
  rating INTEGER CHECK (rating IS NULL OR rating BETWEEN 1 AND 5),
  review_comment TEXT,
  accepted_at TIMESTAMPTZ,
  completed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================================
-- 7. PAYMENTS, ORDER HISTORY, RETURNS & ADMIN AUDIT LOGS
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.payments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  payment_method payment_method_enum NOT NULL,
  amount_egp NUMERIC(12,2) NOT NULL CHECK (amount_egp >= 0),
  reference_number TEXT,
  proof_url TEXT,
  status payment_status_enum NOT NULL DEFAULT 'unpaid',
  reviewed_by UUID REFERENCES public.profiles(id),
  reviewed_at TIMESTAMPTZ,
  review_notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.order_status_history (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  old_status TEXT,
  new_status TEXT NOT NULL,
  changed_by UUID REFERENCES public.profiles(id),
  note TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.return_requests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  reason TEXT NOT NULL,
  refund_amount_egp NUMERIC(12,2) NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected', 'refunded')),
  reviewed_by UUID REFERENCES public.profiles(id),
  review_notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.admin_audit_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  admin_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  action TEXT NOT NULL,
  entity_type TEXT NOT NULL,
  entity_id TEXT,
  details JSONB DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================================
-- 8. PROVIDER MESSAGES & CMS PAGES / FAQS
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.provider_messages (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  sender_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  receiver_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  context_type TEXT NOT NULL DEFAULT 'general', -- 'order', 'booking', 'roadside', 'general'
  context_id UUID,
  message TEXT NOT NULL,
  is_read BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.cms_pages (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  slug TEXT NOT NULL UNIQUE,
  title_ar TEXT NOT NULL,
  title_en TEXT NOT NULL,
  body_ar TEXT NOT NULL,
  body_en TEXT NOT NULL,
  is_published BOOLEAN NOT NULL DEFAULT TRUE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.faqs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  question_ar TEXT NOT NULL,
  question_en TEXT NOT NULL,
  answer_ar TEXT NOT NULL,
  answer_en TEXT NOT NULL,
  sort_order INTEGER NOT NULL DEFAULT 0,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================================
-- 9. INDEXES
-- ============================================================================
CREATE INDEX IF NOT EXISTS idx_provider_profiles_type ON public.provider_profiles(provider_type, verification_status);
CREATE INDEX IF NOT EXISTS idx_provider_profiles_user ON public.provider_profiles(user_id);
CREATE INDEX IF NOT EXISTS idx_products_merchant ON public.products(merchant_id);
CREATE INDEX IF NOT EXISTS idx_customer_vehicles_user ON public.customer_vehicles(user_id);
CREATE INDEX IF NOT EXISTS idx_vehicle_logs_vehicle ON public.vehicle_maintenance_logs(vehicle_id);
CREATE INDEX IF NOT EXISTS idx_vehicle_reminders_user ON public.vehicle_reminders(user_id, is_completed);
CREATE INDEX IF NOT EXISTS idx_service_offerings_provider ON public.service_offerings(provider_id);
CREATE INDEX IF NOT EXISTS idx_roadside_user ON public.roadside_requests(user_id, status);
CREATE INDEX IF NOT EXISTS idx_roadside_provider ON public.roadside_requests(provider_id, status);
CREATE INDEX IF NOT EXISTS idx_payments_order ON public.payments(order_id, status);
CREATE INDEX IF NOT EXISTS idx_order_history_order ON public.order_status_history(order_id);
CREATE INDEX IF NOT EXISTS idx_audit_logs_admin ON public.admin_audit_logs(admin_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_provider_messages_users ON public.provider_messages(sender_id, receiver_id, created_at DESC);

-- ============================================================================
-- 10. SECURE HELPER FUNCTIONS & RPCs (with search_path = public)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.is_admin(uid UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.admin_roles
    WHERE user_id = uid AND is_active = TRUE
  );
$$;

CREATE OR REPLACE FUNCTION public.get_admin_role(uid UUID)
RETURNS admin_role_enum
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT role FROM public.admin_roles
  WHERE user_id = uid AND is_active = TRUE
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.log_admin_action(
  p_action TEXT,
  p_entity_type TEXT,
  p_entity_id TEXT DEFAULT NULL,
  p_details JSONB DEFAULT '{}'::jsonb
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NOT public.is_admin(auth.uid()) THEN
    RETURN;
  END IF;
  INSERT INTO public.admin_audit_logs (admin_id, action, entity_type, entity_id, details)
  VALUES (auth.uid(), p_action, p_entity_type, p_entity_id, p_details);
END;
$$;

-- Updated create_secure_order: supports payment proofs, payment status (never auto-paid!), vehicle_id, and order_status_history
CREATE OR REPLACE FUNCTION public.create_secure_order(
  p_user_id UUID,
  p_items JSONB,
  p_shipping_address JSONB,
  p_payment_method payment_method_enum,
  p_payment_reference TEXT DEFAULT NULL,
  p_coupon_code TEXT DEFAULT NULL,
  p_payment_proof_url TEXT DEFAULT NULL,
  p_vehicle_id UUID DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_order_id UUID;
  v_order_number TEXT;
  v_subtotal NUMERIC(12,2) := 0;
  v_discount NUMERIC(12,2) := 0;
  v_shipping NUMERIC(12,2) := 0;
  v_total NUMERIC(12,2) := 0;
  v_gov TEXT;
  v_shipping_rates JSONB;
  v_coupon RECORD;
  v_item JSONB;
  v_product RECORD;
  v_qty INTEGER;
  v_pay_status payment_status_enum := 'unpaid';
  v_first_merchant UUID := NULL;
BEGIN
  IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN
    RAISE EXCEPTION 'Unauthorized order creation';
  END IF;

  IF jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'Cart is empty';
  END IF;

  IF p_payment_method IN ('vodafone_cash', 'instapay') THEN
    IF (p_payment_reference IS NULL OR length(trim(p_payment_reference)) = 0)
       AND (p_payment_proof_url IS NULL OR length(trim(p_payment_proof_url)) = 0) THEN
      RAISE EXCEPTION 'Payment reference or transfer proof image is required';
    END IF;
    v_pay_status := 'pending_verification';
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
  LOOP
    v_qty := (v_item->>'quantity')::INTEGER;
    IF v_qty <= 0 THEN
      RAISE EXCEPTION 'Invalid item quantity';
    END IF;

    SELECT * INTO v_product FROM public.products
    WHERE id = (v_item->>'product_id')::UUID
      AND is_published = TRUE
      AND approval_status = 'approved'
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Product not found or unpublished';
    END IF;

    IF v_product.stock_qty < v_qty THEN
      RAISE EXCEPTION 'Insufficient stock for %', v_product.name_ar;
    END IF;

    IF v_first_merchant IS NULL AND v_product.merchant_id IS NOT NULL THEN
      v_first_merchant := v_product.merchant_id;
    END IF;

    v_subtotal := v_subtotal + (v_product.price_egp * v_qty);
  END LOOP;

  IF p_coupon_code IS NOT NULL AND length(trim(p_coupon_code)) > 0 THEN
    SELECT * INTO v_coupon FROM public.coupons
    WHERE upper(code) = upper(trim(p_coupon_code))
      AND is_active = TRUE
      AND (expires_at IS NULL OR expires_at > NOW())
      AND (max_uses IS NULL OR used_count < max_uses)
    FOR UPDATE;

    IF FOUND AND v_subtotal >= v_coupon.min_order_egp THEN
      v_discount := ROUND((v_subtotal * v_coupon.discount_percent / 100.0)::numeric, 2);
      UPDATE public.coupons SET used_count = used_count + 1 WHERE id = v_coupon.id;
    END IF;
  END IF;

  SELECT shipping_rates INTO v_shipping_rates FROM public.site_settings WHERE id = 1;
  v_gov := COALESCE(p_shipping_address->>'governorate', 'أخرى');
  v_shipping := COALESCE((v_shipping_rates->>v_gov)::numeric, (v_shipping_rates->>'أخرى')::numeric, 80);

  v_total := GREATEST(0, v_subtotal - v_discount + v_shipping);
  v_order_number := 'CRK-' || to_char(NOW(), 'YYYYMMDD') || '-' || substr(gen_random_uuid()::text, 1, 6);

  INSERT INTO public.orders (
    order_number, user_id, status, payment_method, payment_reference,
    payment_status, payment_proof_url, vehicle_id, merchant_id,
    subtotal_egp, discount_egp, shipping_egp, total_egp, coupon_code, shipping_address
  ) VALUES (
    v_order_number, p_user_id, 'pending', p_payment_method, p_payment_reference,
    v_pay_status, p_payment_proof_url, p_vehicle_id, v_first_merchant,
    v_subtotal, v_discount, v_shipping, v_total, p_coupon_code, p_shipping_address
  ) RETURNING id INTO v_order_id;

  -- Record initial payment row
  INSERT INTO public.payments (
    order_id, user_id, payment_method, amount_egp, reference_number, proof_url, status
  ) VALUES (
    v_order_id, p_user_id, p_payment_method, v_total, p_payment_reference, p_payment_proof_url, v_pay_status
  );

  -- Record status history
  INSERT INTO public.order_status_history (order_id, old_status, new_status, changed_by, note)
  VALUES (v_order_id, NULL, 'pending', p_user_id, 'تم إنشاء الطلب');

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
  LOOP
    v_qty := (v_item->>'quantity')::INTEGER;
    SELECT * INTO v_product FROM public.products WHERE id = (v_item->>'product_id')::UUID;

    INSERT INTO public.order_items (
      order_id, product_id, merchant_id, product_name_ar, product_name_en, part_number,
      unit_price_egp, quantity, line_total_egp
    ) VALUES (
      v_order_id, v_product.id, v_product.merchant_id, v_product.name_ar, v_product.name_en, v_product.part_number,
      v_product.price_egp, v_qty, v_product.price_egp * v_qty
    );

    UPDATE public.products SET stock_qty = stock_qty - v_qty WHERE id = v_product.id;

    INSERT INTO public.inventory_transactions (
      product_id, change_qty, previous_qty, new_qty, reason, reference_id, performed_by
    ) VALUES (
      v_product.id, -v_qty, v_product.stock_qty, v_product.stock_qty - v_qty,
      'order_placed', v_order_id, p_user_id
    );
  END LOOP;

  DELETE FROM public.cart_items WHERE user_id = p_user_id;

  INSERT INTO public.notifications (user_id, type, title_ar, title_en, body_ar, body_en, message, link_url)
  VALUES (
    p_user_id,
    'order',
    'تم تسجيل طلبك بنجاح',
    'Order Received',
    'تم تسجيل طلبك رقم ' || v_order_number || CASE WHEN v_pay_status = 'pending_verification' THEN ' وإثبات التحويل قيد المراجعة.' ELSE ' وجاري مراجعته.' END,
    'Your order ' || v_order_number || ' has been placed.',
    'تم تسجيل طلبك رقم ' || v_order_number,
    'orders.html'
  );

  RETURN v_order_id;
END;
$$;

-- Admin Payment Verification RPC
CREATE OR REPLACE FUNCTION public.admin_verify_payment(
  p_payment_id UUID,
  p_decision payment_status_enum,
  p_notes TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role admin_role_enum;
  v_pay RECORD;
BEGIN
  v_role := public.get_admin_role(auth.uid());
  IF v_role NOT IN ('super_admin', 'finance_manager', 'order_manager') THEN
    RAISE EXCEPTION 'Forbidden: insufficient permissions to verify payments';
  END IF;

  IF p_decision NOT IN ('paid', 'rejected', 'refunded') THEN
    RAISE EXCEPTION 'Invalid payment verification decision';
  END IF;

  SELECT * INTO v_pay FROM public.payments WHERE id = p_payment_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Payment not found'; END IF;

  UPDATE public.payments
  SET status = p_decision, reviewed_by = auth.uid(), reviewed_at = NOW(), review_notes = p_notes, updated_at = NOW()
  WHERE id = p_payment_id;

  UPDATE public.orders
  SET payment_status = p_decision, updated_at = NOW()
  WHERE id = v_pay.order_id;

  INSERT INTO public.admin_audit_logs (admin_id, action, entity_type, entity_id, details)
  VALUES (auth.uid(), 'verify_payment', 'payment', p_payment_id::text, jsonb_build_object('decision', p_decision, 'notes', p_notes, 'order_id', v_pay.order_id));

  INSERT INTO public.notifications (user_id, type, title_ar, title_en, body_ar, body_en, message, link_url)
  VALUES (
    v_pay.user_id,
    'order',
    CASE WHEN p_decision = 'paid' THEN 'تم تأكيد الدفع ✓' WHEN p_decision = 'rejected' THEN 'تم رفض إثبات الدفع' ELSE 'تم استرداد المبلغ' END,
    'Payment Update',
    CASE WHEN p_decision = 'paid' THEN 'تمت مراجعة وتأكيد الدفع لطلبك بنجاح.' WHEN p_decision = 'rejected' THEN 'يرجى مراجعة سبب رفض التحويل: ' || COALESCE(p_notes, 'غير واضح') ELSE 'تم تسجيل استرداد المبلغ.' END,
    'Payment status updated to ' || p_decision::text,
    CASE WHEN p_decision = 'paid' THEN 'تم تأكيد الدفع لطلبك ✓' ELSE 'تحديث حالة الدفع: ' || COALESCE(p_notes, p_decision::text) END,
    'orders.html'
  );
END;
$$;

-- Admin Order Status Update RPC (restores stock on cancellation if previously active)
CREATE OR REPLACE FUNCTION public.admin_update_order_status(
  p_order_id UUID,
  p_new_status order_status_enum,
  p_tracking_number TEXT DEFAULT NULL,
  p_note TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role admin_role_enum;
  v_order RECORD;
  v_item RECORD;
  v_prod RECORD;
BEGIN
  v_role := public.get_admin_role(auth.uid());
  IF v_role NOT IN ('super_admin', 'order_manager', 'customer_service', 'finance_manager') THEN
    RAISE EXCEPTION 'Forbidden: insufficient permissions';
  END IF;

  SELECT * INTO v_order FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Order not found'; END IF;

  -- Restore stock when transitioning into cancelled from a non-cancelled/non-returned state
  IF p_new_status = 'cancelled' AND v_order.status NOT IN ('cancelled', 'returned', 'refunded') THEN
    FOR v_item IN SELECT * FROM public.order_items WHERE order_id = p_order_id
    LOOP
      SELECT * INTO v_prod FROM public.products WHERE id = v_item.product_id FOR UPDATE;
      IF FOUND THEN
        UPDATE public.products SET stock_qty = stock_qty + v_item.quantity WHERE id = v_prod.id;
        INSERT INTO public.inventory_transactions (product_id, change_qty, previous_qty, new_qty, reason, reference_id, performed_by)
        VALUES (v_prod.id, v_item.quantity, v_prod.stock_qty, v_prod.stock_qty + v_item.quantity, 'order_cancelled', p_order_id, auth.uid());
      END IF;
    END LOOP;
  END IF;

  UPDATE public.orders
  SET status = p_new_status,
      tracking_number = COALESCE(NULLIF(trim(p_tracking_number), ''), tracking_number),
      updated_at = NOW()
  WHERE id = p_order_id;

  INSERT INTO public.order_status_history (order_id, old_status, new_status, changed_by, note)
  VALUES (p_order_id, v_order.status::text, p_new_status::text, auth.uid(), p_note);

  INSERT INTO public.admin_audit_logs (admin_id, action, entity_type, entity_id, details)
  VALUES (auth.uid(), 'update_order_status', 'order', p_order_id::text, jsonb_build_object('old', v_order.status, 'new', p_new_status, 'tracking', p_tracking_number));
END;
$$;

-- ============================================================================
-- 11. ROW LEVEL SECURITY (RLS) ON ALL NEW TABLES
-- ============================================================================
ALTER TABLE public.provider_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.customer_vehicles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vehicle_maintenance_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.vehicle_reminders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.service_categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.service_offerings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.roadside_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_status_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.return_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.admin_audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.provider_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cms_pages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.faqs ENABLE ROW LEVEL SECURITY;

-- Provider Profiles: only approved providers are public; owners & admins see own/all
CREATE POLICY "Public read approved providers" ON public.provider_profiles
  FOR SELECT USING (verification_status = 'approved' OR user_id = auth.uid() OR public.is_admin(auth.uid()));
CREATE POLICY "Users create own provider application" ON public.provider_profiles
  FOR INSERT WITH CHECK (user_id = auth.uid() AND verification_status = 'pending');
CREATE POLICY "Providers update own profile" ON public.provider_profiles
  FOR UPDATE USING (user_id = auth.uid() OR public.is_admin(auth.uid()));

-- Merchants can manage their own products (pending approval until admin publishes)
CREATE POLICY "Merchants insert own products" ON public.products
  FOR INSERT WITH CHECK (
    public.is_admin(auth.uid())
    OR EXISTS (SELECT 1 FROM public.provider_profiles pp WHERE pp.id = merchant_id AND pp.user_id = auth.uid() AND pp.verification_status = 'approved')
  );
CREATE POLICY "Merchants update own products" ON public.products
  FOR UPDATE USING (
    public.is_admin(auth.uid())
    OR EXISTS (SELECT 1 FROM public.provider_profiles pp WHERE pp.id = merchant_id AND pp.user_id = auth.uid())
  );

-- Customer Vehicles & Smart Garage
CREATE POLICY "Users manage own vehicles" ON public.customer_vehicles
  FOR ALL USING (user_id = auth.uid() OR public.is_admin(auth.uid()));
CREATE POLICY "Users manage own maintenance logs" ON public.vehicle_maintenance_logs
  FOR ALL USING (user_id = auth.uid() OR public.is_admin(auth.uid()));
CREATE POLICY "Users manage own vehicle reminders" ON public.vehicle_reminders
  FOR ALL USING (user_id = auth.uid() OR public.is_admin(auth.uid()));

-- Service Categories & Offerings
CREATE POLICY "Public read service categories" ON public.service_categories FOR SELECT USING (TRUE);
CREATE POLICY "Admins manage service categories" ON public.service_categories FOR ALL USING (public.is_admin(auth.uid()));
CREATE POLICY "Public read active offerings" ON public.service_offerings
  FOR SELECT USING (is_active = TRUE OR public.is_admin(auth.uid()) OR EXISTS (SELECT 1 FROM public.provider_profiles pp WHERE pp.id = provider_id AND pp.user_id = auth.uid()));
CREATE POLICY "Workshops manage own offerings" ON public.service_offerings
  FOR ALL USING (public.is_admin(auth.uid()) OR EXISTS (SELECT 1 FROM public.provider_profiles pp WHERE pp.id = provider_id AND pp.user_id = auth.uid()));

-- Roadside Requests
CREATE POLICY "Users and providers read roadside" ON public.roadside_requests
  FOR SELECT USING (
    user_id = auth.uid()
    OR public.is_admin(auth.uid())
    OR EXISTS (SELECT 1 FROM public.provider_profiles pp WHERE pp.user_id = auth.uid() AND pp.provider_type = 'roadside' AND pp.verification_status = 'approved')
  );
CREATE POLICY "Users create roadside request" ON public.roadside_requests
  FOR INSERT WITH CHECK (user_id = auth.uid());
CREATE POLICY "Providers or owner update roadside" ON public.roadside_requests
  FOR UPDATE USING (
    user_id = auth.uid()
    OR public.is_admin(auth.uid())
    OR EXISTS (SELECT 1 FROM public.provider_profiles pp WHERE pp.user_id = auth.uid() AND pp.provider_type = 'roadside' AND pp.verification_status = 'approved')
  );

-- Payments & Order History & Returns
CREATE POLICY "Users read own payments" ON public.payments
  FOR SELECT USING (user_id = auth.uid() OR public.is_admin(auth.uid()));
CREATE POLICY "Users read own order history" ON public.order_status_history
  FOR SELECT USING (EXISTS (SELECT 1 FROM public.orders o WHERE o.id = order_id AND (o.user_id = auth.uid() OR public.is_admin(auth.uid()))));
CREATE POLICY "Users manage own returns" ON public.return_requests
  FOR ALL USING (user_id = auth.uid() OR public.is_admin(auth.uid()));

-- Audit logs: admins read only; inserts via SECURITY DEFINER RPCs
CREATE POLICY "Admins read audit logs" ON public.admin_audit_logs
  FOR SELECT USING (public.is_admin(auth.uid()));

-- Messages
CREATE POLICY "Participants manage messages" ON public.provider_messages
  FOR ALL USING (sender_id = auth.uid() OR receiver_id = auth.uid() OR public.is_admin(auth.uid()));

-- CMS & FAQs
CREATE POLICY "Public read cms pages" ON public.cms_pages FOR SELECT USING (is_published = TRUE OR public.is_admin(auth.uid()));
CREATE POLICY "Admins manage cms pages" ON public.cms_pages FOR ALL USING (public.is_admin(auth.uid()));
CREATE POLICY "Public read faqs" ON public.faqs FOR SELECT USING (is_active = TRUE OR public.is_admin(auth.uid()));
CREATE POLICY "Admins manage faqs" ON public.faqs FOR ALL USING (public.is_admin(auth.uid()));

-- ============================================================================
-- 12. STORAGE BUCKETS & DEFAULT CMS/FAQ SEED
-- ============================================================================
INSERT INTO storage.buckets (id, name, public) VALUES
  ('payment-proofs', 'payment-proofs', false),
  ('provider-docs', 'provider-docs', false)
ON CONFLICT (id) DO NOTHING;

INSERT INTO public.faqs (question_ar, question_en, answer_ar, answer_en, sort_order) VALUES
  ('كيف أتأكد أن قطعة الغيار متوافقة مع سيارتي؟', 'How do I know a part fits my car?', 'أضف سيارتك في الجراج الذكي (Smart Garage) أو اخترها من شريط البحث الذكي لتظهر لك القطع المتوافقة فقط.', 'Add your vehicle to Smart Garage or select it in Smart Search to view only compatible parts.', 1),
  ('متى يتم تأكيد الدفع عبر InstaPay أو Vodafone Cash؟', 'When is InstaPay or Vodafone Cash confirmed?', 'بعد رفع صورة إثبات التحويل والرقم المرجعي، يقوم فريق المالية بمراجعة التحويل وتأكيده وإشعارك فوراً.', 'After uploading the transfer proof and reference, our finance team verifies it and notifies you.', 2),
  ('هل الورش والتجار على CARAK موثقون؟', 'Are workshops and merchants verified?', 'نعم، لا يُنشر أي متجر أو ورشة أو مزود إنقاذ إلا بعد مراجعة مستنداته وتوثيقه من إدارة CARAK.', 'Yes, all merchants, workshops, and roadside providers are verified by CARAK admin before publishing.', 3)
ON CONFLICT DO NOTHING;

INSERT INTO public.cms_pages (slug, title_ar, title_en, body_ar, body_en) VALUES
  ('terms', 'الشروط والأحكام', 'Terms & Conditions', 'تخضع جميع عمليات البيع والحجز على منصة CARAK – كارك لقوانين التجارة الإلكترونية وحماية المستهلك في جمهورية مصر العربية.', 'All purchases and bookings on CARAK are governed by Egyptian consumer protection laws.'),
  ('privacy', 'سياسة الخصوصية', 'Privacy Policy', 'نلتزم في CARAK بحماية بياناتك الشخصية وبيانات سياراتك وعدم مشاركتها مع أي طرف غير مخول.', 'CARAK protects your personal and vehicle data and never shares it with unauthorized parties.')
ON CONFLICT (slug) DO NOTHING;
