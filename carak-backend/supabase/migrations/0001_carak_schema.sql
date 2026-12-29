-- ============================================================================
-- CARAK – كارك | Complete E-Commerce & Auto Services Database Schema
-- PostgreSQL / Supabase Migration 0001
-- NOTE: Review carefully before executing in Supabase SQL Editor.
-- ============================================================================

-- Extensions
CREATE EXTENSION IF NOT EXISTS "pgcrypto";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";

-- ============================================================================
-- 1. ENUMS
-- ============================================================================
DO $$ BEGIN
  CREATE TYPE order_status_enum AS ENUM (
    'new', 'reviewing', 'confirmed', 'preparing',
    'shipped', 'delivered', 'cancelled', 'returned'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE payment_method_enum AS ENUM (
    'cod', 'vodafone_cash', 'instapay', 'online_gateway'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE admin_role_enum AS ENUM (
    'super_admin', 'product_manager', 'order_manager',
    'customer_service', 'inventory_manager'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE product_condition_enum AS ENUM ('new', 'used');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE TYPE booking_status_enum AS ENUM (
    'pending', 'confirmed', 'in_progress', 'completed', 'cancelled'
  );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- ============================================================================
-- 2. PROFILES & ADMIN ROLES
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.profiles (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  full_name TEXT,
  phone TEXT,
  email TEXT,
  avatar_url TEXT,
  saved_cars JSONB NOT NULL DEFAULT '[]'::jsonb,
  active_car JSONB,
  preferred_locale TEXT NOT NULL DEFAULT 'ar' CHECK (preferred_locale IN ('ar', 'en')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.admin_roles (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL UNIQUE REFERENCES public.profiles(id) ON DELETE CASCADE,
  role admin_role_enum NOT NULL,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_by UUID REFERENCES public.profiles(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================================
-- 3. CATEGORIES & BRANDS & VEHICLES
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.categories (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  slug TEXT NOT NULL UNIQUE,
  image_url TEXT,
  parent_id UUID REFERENCES public.categories(id) ON DELETE SET NULL,
  sort_order INTEGER NOT NULL DEFAULT 0,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.brands (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL UNIQUE,
  logo_url TEXT,
  country TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.car_brands (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  logo_url TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.car_models (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  car_brand_id UUID NOT NULL REFERENCES public.car_brands(id) ON DELETE CASCADE,
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  year_from INTEGER NOT NULL DEFAULT 2000,
  year_to INTEGER NOT NULL DEFAULT 2026,
  engine_types TEXT[] NOT NULL DEFAULT ARRAY['1600cc'],
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================================
-- 4. PRODUCTS, IMAGES & COMPATIBILITY
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.products (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  slug TEXT NOT NULL UNIQUE,
  description_ar TEXT,
  description_en TEXT,
  part_number TEXT NOT NULL,
  price_egp NUMERIC(12,2) NOT NULL CHECK (price_egp >= 0),
  compare_at_price_egp NUMERIC(12,2) CHECK (compare_at_price_egp IS NULL OR compare_at_price_egp >= 0),
  discount_percent INTEGER NOT NULL DEFAULT 0 CHECK (discount_percent BETWEEN 0 AND 95),
  category_id UUID REFERENCES public.categories(id) ON DELETE SET NULL,
  brand_id UUID REFERENCES public.brands(id) ON DELETE SET NULL,
  origin_country TEXT,
  condition product_condition_enum NOT NULL DEFAULT 'new',
  stock_qty INTEGER NOT NULL DEFAULT 0 CHECK (stock_qty >= 0),
  low_stock_threshold INTEGER NOT NULL DEFAULT 5,
  warranty_ar TEXT,
  warranty_en TEXT,
  is_featured BOOLEAN NOT NULL DEFAULT FALSE,
  is_best_seller BOOLEAN NOT NULL DEFAULT FALSE,
  is_published BOOLEAN NOT NULL DEFAULT TRUE,
  rating_avg NUMERIC(3,2) NOT NULL DEFAULT 0,
  rating_count INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.product_images (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  url TEXT NOT NULL,
  is_primary BOOLEAN NOT NULL DEFAULT FALSE,
  sort_order INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS public.product_compatibility (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  car_brand_id UUID NOT NULL REFERENCES public.car_brands(id) ON DELETE CASCADE,
  car_model_id UUID REFERENCES public.car_models(id) ON DELETE CASCADE,
  year_from INTEGER,
  year_to INTEGER,
  engine_type TEXT
);

-- ============================================================================
-- 5. SERVICES & BOOKINGS
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.services (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name_ar TEXT NOT NULL,
  name_en TEXT NOT NULL,
  slug TEXT NOT NULL UNIQUE,
  description_ar TEXT,
  description_en TEXT,
  image_url TEXT,
  price_egp NUMERIC(12,2) NOT NULL CHECK (price_egp >= 0),
  duration_minutes INTEGER NOT NULL DEFAULT 60,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.service_bookings (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  service_id UUID NOT NULL REFERENCES public.services(id) ON DELETE RESTRICT,
  car_info JSONB NOT NULL,
  booking_date DATE NOT NULL,
  booking_time TEXT NOT NULL,
  governorate TEXT NOT NULL,
  address_details TEXT,
  phone TEXT NOT NULL,
  notes TEXT,
  price_egp NUMERIC(12,2) NOT NULL,
  status booking_status_enum NOT NULL DEFAULT 'pending',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================================
-- 6. ADDRESSES, CART, FAVORITES, COUPONS, ORDERS
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.addresses (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  label TEXT NOT NULL DEFAULT 'المنزل',
  full_name TEXT NOT NULL,
  phone TEXT NOT NULL,
  governorate TEXT NOT NULL,
  city TEXT NOT NULL,
  street_address TEXT NOT NULL,
  notes TEXT,
  is_default BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.cart_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  quantity INTEGER NOT NULL CHECK (quantity > 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE(user_id, product_id)
);

CREATE TABLE IF NOT EXISTS public.favorites (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE(user_id, product_id)
);

CREATE TABLE IF NOT EXISTS public.coupons (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code TEXT NOT NULL UNIQUE,
  discount_percent INTEGER NOT NULL CHECK (discount_percent BETWEEN 1 AND 90),
  min_order_egp NUMERIC(12,2) NOT NULL DEFAULT 0,
  max_uses INTEGER,
  used_count INTEGER NOT NULL DEFAULT 0,
  expires_at TIMESTAMPTZ,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.orders (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_number TEXT NOT NULL UNIQUE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  status order_status_enum NOT NULL DEFAULT 'new',
  payment_method payment_method_enum NOT NULL DEFAULT 'cod',
  payment_reference TEXT,
  subtotal_egp NUMERIC(12,2) NOT NULL,
  discount_egp NUMERIC(12,2) NOT NULL DEFAULT 0,
  shipping_egp NUMERIC(12,2) NOT NULL DEFAULT 0,
  total_egp NUMERIC(12,2) NOT NULL,
  coupon_code TEXT,
  shipping_address JSONB NOT NULL,
  tracking_number TEXT,
  admin_notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.order_items (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE RESTRICT,
  product_name_ar TEXT NOT NULL,
  product_name_en TEXT NOT NULL,
  part_number TEXT NOT NULL,
  unit_price_egp NUMERIC(12,2) NOT NULL,
  quantity INTEGER NOT NULL CHECK (quantity > 0),
  line_total_egp NUMERIC(12,2) NOT NULL
);

-- ============================================================================
-- 7. REVIEWS, BANNERS, NOTIFICATIONS, INVENTORY LOGS, SITE SETTINGS
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.reviews (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  order_id UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  rating INTEGER NOT NULL CHECK (rating BETWEEN 1 AND 5),
  comment TEXT NOT NULL,
  images TEXT[] NOT NULL DEFAULT '{}',
  admin_reply TEXT,
  is_approved BOOLEAN NOT NULL DEFAULT TRUE,
  is_reported BOOLEAN NOT NULL DEFAULT FALSE,
  report_reason TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE(product_id, user_id)
);

CREATE TABLE IF NOT EXISTS public.banners (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title_ar TEXT NOT NULL,
  title_en TEXT NOT NULL,
  subtitle_ar TEXT,
  subtitle_en TEXT,
  button_text_ar TEXT,
  button_text_en TEXT,
  link_url TEXT,
  image_url TEXT NOT NULL,
  sort_order INTEGER NOT NULL DEFAULT 0,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.notifications (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  title_ar TEXT NOT NULL,
  title_en TEXT NOT NULL,
  body_ar TEXT NOT NULL,
  body_en TEXT NOT NULL,
  is_read BOOLEAN NOT NULL DEFAULT FALSE,
  link_url TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.inventory_transactions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  change_qty INTEGER NOT NULL,
  previous_qty INTEGER NOT NULL,
  new_qty INTEGER NOT NULL,
  reason TEXT NOT NULL,
  reference_id UUID,
  performed_by UUID REFERENCES public.profiles(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.site_settings (
  id INTEGER PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  site_name TEXT NOT NULL DEFAULT 'CARAK – كارك',
  logo_url TEXT,
  primary_color TEXT NOT NULL DEFAULT '#0B172A',
  accent_color TEXT NOT NULL DEFAULT '#DC2626',
  phone TEXT NOT NULL DEFAULT '+201000000000',
  whatsapp TEXT NOT NULL DEFAULT '+201000000000',
  email TEXT NOT NULL DEFAULT 'support@carak.eg',
  address_ar TEXT NOT NULL DEFAULT 'القاهرة، مصر',
  address_en TEXT NOT NULL DEFAULT 'Cairo, Egypt',
  facebook_url TEXT,
  instagram_url TEXT,
  shipping_rates JSONB NOT NULL DEFAULT '{"القاهرة": 60, "الجيزة": 60, "الإسكندرية": 80, "أخرى": 100}'::jsonb,
  enabled_governorates TEXT[] NOT NULL DEFAULT ARRAY['القاهرة', 'الجيزة', 'الإسكندرية', 'القليوبية', 'الدقهلية', 'الشرقية', 'المنوفية', 'الغربية', 'طنطا', 'المنصورة'],
  payment_methods JSONB NOT NULL DEFAULT '{"cod": true, "vodafone_cash": true, "instapay": true, "online_gateway": false}'::jsonb,
  return_policy_ar TEXT,
  return_policy_en TEXT,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================================
-- 8. INDEXES
-- ============================================================================
CREATE INDEX IF NOT EXISTS idx_products_category ON public.products(category_id);
CREATE INDEX IF NOT EXISTS idx_products_brand ON public.products(brand_id);
CREATE INDEX IF NOT EXISTS idx_products_part_number ON public.products(part_number);
CREATE INDEX IF NOT EXISTS idx_products_published ON public.products(is_published);
CREATE INDEX IF NOT EXISTS idx_product_compat_car ON public.product_compatibility(car_brand_id, car_model_id);
CREATE INDEX IF NOT EXISTS idx_orders_user ON public.orders(user_id);
CREATE INDEX IF NOT EXISTS idx_orders_status ON public.orders(status);
CREATE INDEX IF NOT EXISTS idx_order_items_order ON public.order_items(order_id);
CREATE INDEX IF NOT EXISTS idx_reviews_product ON public.reviews(product_id);
CREATE INDEX IF NOT EXISTS idx_bookings_user ON public.service_bookings(user_id);
CREATE INDEX IF NOT EXISTS idx_notifications_user ON public.notifications(user_id, is_read);

-- ============================================================================
-- 9. HELPER FUNCTIONS & TRIGGERS
-- ============================================================================
CREATE OR REPLACE FUNCTION public.is_admin(uid UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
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
AS $$
  SELECT role FROM public.admin_roles
  WHERE user_id = uid AND is_active = TRUE
  LIMIT 1;
$$;

-- Auto-create profile on auth.users signup
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
  INSERT INTO public.profiles (id, full_name, email)
  VALUES (NEW.id, COALESCE(NEW.raw_user_meta_data->>'full_name', ''), NEW.email)
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- Recalculate product rating on review insert/update/delete
CREATE OR REPLACE FUNCTION public.recalc_product_rating()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
  target_product UUID;
BEGIN
  target_product := COALESCE(NEW.product_id, OLD.product_id);
  UPDATE public.products
  SET
    rating_avg = COALESCE((
      SELECT ROUND(AVG(rating)::numeric, 2)
      FROM public.reviews
      WHERE product_id = target_product AND is_approved = TRUE
    ), 0),
    rating_count = (
      SELECT COUNT(*)
      FROM public.reviews
      WHERE product_id = target_product AND is_approved = TRUE
    )
  WHERE id = target_product;
  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_recalc_rating ON public.reviews;
CREATE TRIGGER trg_recalc_rating
  AFTER INSERT OR UPDATE OR DELETE ON public.reviews
  FOR EACH ROW EXECUTE FUNCTION public.recalc_product_rating();

-- ============================================================================
-- 10. SECURE ORDER CREATION RPC (Prevents Client-Side Price Tampering)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.create_secure_order(
  p_user_id UUID,
  p_items JSONB,
  p_shipping_address JSONB,
  p_payment_method payment_method_enum,
  p_payment_reference TEXT DEFAULT NULL,
  p_coupon_code TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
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
BEGIN
  IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN
    RAISE EXCEPTION 'Unauthorized order creation';
  END IF;

  IF jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'Cart is empty';
  END IF;

  -- Calculate subtotal from authoritative DB prices
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
  LOOP
    v_qty := (v_item->>'quantity')::INTEGER;
    IF v_qty <= 0 THEN
      RAISE EXCEPTION 'Invalid item quantity';
    END IF;

    SELECT * INTO v_product FROM public.products
    WHERE id = (v_item->>'product_id')::UUID AND is_published = TRUE
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Product not found or unpublished';
    END IF;

    IF v_product.stock_qty < v_qty THEN
      RAISE EXCEPTION 'Insufficient stock for %', v_product.name_ar;
    END IF;

    v_subtotal := v_subtotal + (v_product.price_egp * v_qty);
  END LOOP;

  -- Validate coupon if provided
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

  -- Shipping rate from site_settings
  SELECT shipping_rates INTO v_shipping_rates FROM public.site_settings WHERE id = 1;
  v_gov := COALESCE(p_shipping_address->>'governorate', 'أخرى');
  v_shipping := COALESCE((v_shipping_rates->>v_gov)::numeric, (v_shipping_rates->>'أخرى')::numeric, 80);

  v_total := GREATEST(0, v_subtotal - v_discount + v_shipping);
  v_order_number := 'CRK-' || to_char(NOW(), 'YYYYMMDD') || '-' || substr(gen_random_uuid()::text, 1, 6);

  INSERT INTO public.orders (
    order_number, user_id, status, payment_method, payment_reference,
    subtotal_egp, discount_egp, shipping_egp, total_egp, coupon_code, shipping_address
  ) VALUES (
    v_order_number, p_user_id, 'new', p_payment_method, p_payment_reference,
    v_subtotal, v_discount, v_shipping, v_total, p_coupon_code, p_shipping_address
  ) RETURNING id INTO v_order_id;

  -- Insert order_items and deduct inventory
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
  LOOP
    v_qty := (v_item->>'quantity')::INTEGER;
    SELECT * INTO v_product FROM public.products WHERE id = (v_item->>'product_id')::UUID;

    INSERT INTO public.order_items (
      order_id, product_id, product_name_ar, product_name_en, part_number,
      unit_price_egp, quantity, line_total_egp
    ) VALUES (
      v_order_id, v_product.id, v_product.name_ar, v_product.name_en, v_product.part_number,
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

  -- Clear user cart
  DELETE FROM public.cart_items WHERE user_id = p_user_id;

  -- Notify user
  INSERT INTO public.notifications (user_id, title_ar, title_en, body_ar, body_en, link_url)
  VALUES (
    p_user_id,
    'تم استلام طلبك بنجاح',
    'Order Received',
    'تم تسجيل طلبك رقم ' || v_order_number || ' وجاري مراجعته.',
    'Your order ' || v_order_number || ' has been placed.',
    '/account/orders'
  );

  RETURN v_order_id;
END;
$$;

-- ============================================================================
-- 11. ROW LEVEL SECURITY (RLS)
-- ============================================================================
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.admin_roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.brands ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.car_brands ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.car_models ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_images ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_compatibility ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.services ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.service_bookings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.addresses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cart_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.favorites ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.coupons ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.banners ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inventory_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.site_settings ENABLE ROW LEVEL SECURITY;

-- Public read policies for storefront catalog
CREATE POLICY "Public read categories" ON public.categories FOR SELECT USING (is_active = TRUE OR public.is_admin(auth.uid()));
CREATE POLICY "Public read brands" ON public.brands FOR SELECT USING (TRUE);
CREATE POLICY "Public read car_brands" ON public.car_brands FOR SELECT USING (TRUE);
CREATE POLICY "Public read car_models" ON public.car_models FOR SELECT USING (TRUE);
CREATE POLICY "Public read products" ON public.products FOR SELECT USING (is_published = TRUE OR public.is_admin(auth.uid()));
CREATE POLICY "Public read product_images" ON public.product_images FOR SELECT USING (TRUE);
CREATE POLICY "Public read product_compat" ON public.product_compatibility FOR SELECT USING (TRUE);
CREATE POLICY "Public read services" ON public.services FOR SELECT USING (is_active = TRUE OR public.is_admin(auth.uid()));
CREATE POLICY "Public read banners" ON public.banners FOR SELECT USING (is_active = TRUE OR public.is_admin(auth.uid()));
CREATE POLICY "Public read approved reviews" ON public.reviews FOR SELECT USING (is_approved = TRUE OR auth.uid() = user_id OR public.is_admin(auth.uid()));
CREATE POLICY "Public read site_settings" ON public.site_settings FOR SELECT USING (TRUE);

-- User-owned tables
CREATE POLICY "Users manage own profile" ON public.profiles FOR ALL USING (auth.uid() = id OR public.is_admin(auth.uid()));
CREATE POLICY "Users manage own addresses" ON public.addresses FOR ALL USING (auth.uid() = user_id);
CREATE POLICY "Users manage own cart" ON public.cart_items FOR ALL USING (auth.uid() = user_id);
CREATE POLICY "Users manage own favorites" ON public.favorites FOR ALL USING (auth.uid() = user_id);
CREATE POLICY "Users read own notifications" ON public.notifications FOR ALL USING (auth.uid() = user_id OR public.is_admin(auth.uid()));

-- Orders: users read own orders; admins read/update all
CREATE POLICY "Users read own orders" ON public.orders FOR SELECT USING (auth.uid() = user_id OR public.is_admin(auth.uid()));
CREATE POLICY "Users read own order items" ON public.order_items FOR SELECT USING (
  EXISTS (SELECT 1 FROM public.orders o WHERE o.id = order_id AND (o.user_id = auth.uid() OR public.is_admin(auth.uid())))
);

-- Service bookings: users create & view own; admins manage all
CREATE POLICY "Users manage own bookings" ON public.service_bookings FOR SELECT USING (auth.uid() = user_id OR public.is_admin(auth.uid()));
CREATE POLICY "Users insert own bookings" ON public.service_bookings FOR INSERT WITH CHECK (auth.uid() = user_id);

-- Reviews: only allow insert if user has a 'delivered' order containing that product
CREATE POLICY "Verified buyers can review" ON public.reviews FOR INSERT WITH CHECK (
  auth.uid() = user_id
  AND EXISTS (
    SELECT 1
    FROM public.orders o
    JOIN public.order_items oi ON oi.order_id = o.id
    WHERE o.id = order_id
      AND o.user_id = auth.uid()
      AND o.status = 'delivered'
      AND oi.product_id = reviews.product_id
  )
);
CREATE POLICY "Users can report reviews" ON public.reviews FOR UPDATE USING (auth.uid() = user_id OR public.is_admin(auth.uid()));

-- Admin-only management policies
CREATE POLICY "Admins manage categories" ON public.categories FOR ALL USING (public.get_admin_role(auth.uid()) IN ('super_admin', 'product_manager'));
CREATE POLICY "Admins manage products" ON public.products FOR ALL USING (public.get_admin_role(auth.uid()) IN ('super_admin', 'product_manager', 'inventory_manager'));
CREATE POLICY "Admins manage product_images" ON public.product_images FOR ALL USING (public.get_admin_role(auth.uid()) IN ('super_admin', 'product_manager'));
CREATE POLICY "Admins manage product_compat" ON public.product_compatibility FOR ALL USING (public.get_admin_role(auth.uid()) IN ('super_admin', 'product_manager'));
CREATE POLICY "Admins manage services" ON public.services FOR ALL USING (public.get_admin_role(auth.uid()) IN ('super_admin', 'order_manager'));
CREATE POLICY "Admins manage bookings" ON public.service_bookings FOR UPDATE USING (public.get_admin_role(auth.uid()) IN ('super_admin', 'order_manager', 'customer_service'));
CREATE POLICY "Admins manage orders" ON public.orders FOR UPDATE USING (public.get_admin_role(auth.uid()) IN ('super_admin', 'order_manager', 'customer_service'));
CREATE POLICY "Admins manage coupons" ON public.coupons FOR ALL USING (public.get_admin_role(auth.uid()) IN ('super_admin', 'product_manager'));
CREATE POLICY "Public read active coupons" ON public.coupons FOR SELECT USING (is_active = TRUE);
CREATE POLICY "Admins manage banners" ON public.banners FOR ALL USING (public.get_admin_role(auth.uid()) IN ('super_admin', 'product_manager'));
CREATE POLICY "Admins manage inventory" ON public.inventory_transactions FOR ALL USING (public.get_admin_role(auth.uid()) IN ('super_admin', 'inventory_manager'));
CREATE POLICY "Super admin manages settings" ON public.site_settings FOR ALL USING (public.get_admin_role(auth.uid()) = 'super_admin');
CREATE POLICY "Super admin manages roles" ON public.admin_roles FOR ALL USING (public.get_admin_role(auth.uid()) = 'super_admin');
CREATE POLICY "Admins read own role" ON public.admin_roles FOR SELECT USING (auth.uid() = user_id);
