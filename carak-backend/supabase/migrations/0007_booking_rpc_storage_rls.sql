-- ============================================================================
-- CARAK – كارك | Migration 0007: Secure Service Bookings, Notifications & Storage RLS
-- Project ID: zgadatffggaolxpezpme
-- Non-destructive & idempotent.
-- ============================================================================

-- 1. Extend enums with accepted, rejected, under_review
ALTER TYPE booking_status_enum ADD VALUE IF NOT EXISTS 'accepted';
ALTER TYPE booking_status_enum ADD VALUE IF NOT EXISTS 'rejected';
ALTER TYPE verification_status_enum ADD VALUE IF NOT EXISTS 'under_review';

-- Ensure approved providers can read only bookings assigned to them
DO $$ BEGIN
  CREATE POLICY "Providers read own assigned bookings" ON public.service_bookings
    FOR SELECT USING (
      EXISTS (
        SELECT 1 FROM public.provider_profiles pp
        WHERE pp.id = provider_id AND pp.user_id = auth.uid() AND pp.verification_status = 'approved'
      )
    );
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

-- 2. Booking Status History Table
CREATE TABLE IF NOT EXISTS public.booking_status_history (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  booking_id UUID NOT NULL REFERENCES public.service_bookings(id) ON DELETE CASCADE,
  old_status TEXT,
  new_status TEXT NOT NULL,
  changed_by UUID REFERENCES public.profiles(id),
  note TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_booking_history_booking ON public.booking_status_history(booking_id);
ALTER TABLE public.booking_status_history ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users and providers read booking history" ON public.booking_status_history
  FOR SELECT USING (
    public.is_admin(auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.service_bookings b
      LEFT JOIN public.provider_profiles pp ON pp.id = b.provider_id
      WHERE b.id = booking_id AND (b.user_id = auth.uid() OR pp.user_id = auth.uid())
    )
  );

-- 3. Allow reviews on completed service bookings as well
ALTER TABLE public.reviews
  ADD COLUMN IF NOT EXISTS booking_id UUID REFERENCES public.service_bookings(id) ON DELETE CASCADE,
  ADD COLUMN IF NOT EXISTS provider_id UUID REFERENCES public.provider_profiles(id) ON DELETE CASCADE;

ALTER TABLE public.reviews ALTER COLUMN product_id DROP NOT NULL;
ALTER TABLE public.reviews ALTER COLUMN order_id DROP NOT NULL;

CREATE POLICY "Customers can review completed bookings" ON public.reviews
  FOR INSERT WITH CHECK (
    auth.uid() = user_id
    AND booking_id IS NOT NULL
    AND EXISTS (
      SELECT 1 FROM public.service_bookings b
      WHERE b.id = booking_id
        AND b.user_id = auth.uid()
        AND b.status = 'completed'
    )
  );

-- 4. Secure Service Booking RPC (Authoritative Price + Overlap Check + Notifications)
CREATE OR REPLACE FUNCTION public.book_service_secure(
  p_service_id UUID,
  p_provider_id UUID DEFAULT NULL,
  p_location_type TEXT DEFAULT 'workshop',
  p_car_info JSONB DEFAULT '{}'::jsonb,
  p_booking_date DATE DEFAULT CURRENT_DATE,
  p_booking_time TEXT DEFAULT '10:00',
  p_governorate TEXT DEFAULT 'القاهرة',
  p_address_details TEXT DEFAULT '',
  p_phone TEXT DEFAULT '',
  p_notes TEXT DEFAULT '',
  p_problem_images TEXT[] DEFAULT '{}'
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_srv RECORD;
  v_prov RECORD;
  v_price NUMERIC(12,2) := 0;
  v_booking_id UUID;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  IF p_booking_date < CURRENT_DATE THEN
    RAISE EXCEPTION 'Cannot book a date in the past';
  END IF;

  SELECT * INTO v_srv FROM public.services WHERE id = p_service_id AND is_active = TRUE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Service not found or inactive';
  END IF;
  v_price := v_srv.price_egp;

  IF p_provider_id IS NOT NULL THEN
    SELECT * INTO v_prov FROM public.provider_profiles
    WHERE id = p_provider_id AND verification_status = 'approved' AND is_active = TRUE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Provider is not approved or inactive';
    END IF;

    -- Prevent overlapping bookings for the same provider at the exact same date & time
    IF EXISTS (
      SELECT 1 FROM public.service_bookings
      WHERE provider_id = p_provider_id
        AND booking_date = p_booking_date
        AND booking_time = p_booking_time
        AND status NOT IN ('cancelled', 'rejected')
    ) THEN
      RAISE EXCEPTION 'هذا الموعد محجوز بالفعل لدى مقدم الخدمة، يرجى اختيار وقت آخر';
    END IF;
  END IF;

  INSERT INTO public.service_bookings (
    user_id, service_id, provider_id, location_type, car_info,
    booking_date, booking_time, governorate, address_details, phone,
    notes, problem_images, price_egp, status
  ) VALUES (
    v_uid, p_service_id, p_provider_id, p_location_type, p_car_info,
    p_booking_date, p_booking_time, p_governorate, p_address_details, p_phone,
    p_notes, p_problem_images, v_price, 'pending'
  ) RETURNING id INTO v_booking_id;

  INSERT INTO public.booking_status_history (booking_id, old_status, new_status, changed_by, note)
  VALUES (v_booking_id, NULL, 'pending', v_uid, 'تم إنشاء حجز الخدمة');

  -- Notify customer
  INSERT INTO public.notifications (user_id, type, title_ar, title_en, body_ar, body_en, message, link_url)
  VALUES (
    v_uid, 'order', 'تم استلام حجز الخدمة', 'Booking Received',
    'تم تسجيل حجز خدمة ' || v_srv.name_ar || ' بتاريخ ' || p_booking_date::text,
    'Your booking for ' || v_srv.name_en || ' has been received.',
    'تم استلام حجز خدمة ' || v_srv.name_ar,
    'account.html'
  );

  -- Notify provider if assigned
  IF v_prov.user_id IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, type, title_ar, title_en, body_ar, body_en, message, link_url)
    VALUES (
      v_prov.user_id, 'order', 'حجز خدمة جديد 🔔', 'New Service Booking',
      'لديك طلب حجز جديد لخدمة ' || v_srv.name_ar || ' بتاريخ ' || p_booking_date::text,
      'You have a new booking for ' || v_srv.name_en,
      'حجز خدمة جديد: ' || v_srv.name_ar,
      'provider-portal.html'
    );
  END IF;

  RETURN v_booking_id;
END;
$$;

-- 5. Provider / Admin Update Booking Status RPC
CREATE OR REPLACE FUNCTION public.provider_update_booking_status(
  p_booking_id UUID,
  p_new_status booking_status_enum,
  p_note TEXT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_bk RECORD;
  v_prov RECORD;
  v_is_admin BOOLEAN;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;
  v_is_admin := public.is_admin(v_uid);

  SELECT * INTO v_bk FROM public.service_bookings WHERE id = p_booking_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Booking not found'; END IF;

  IF NOT v_is_admin THEN
    SELECT * INTO v_prov FROM public.provider_profiles
    WHERE user_id = v_uid AND verification_status = 'approved' AND is_active = TRUE
    LIMIT 1;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Only approved providers can update bookings';
    END IF;
    IF v_bk.provider_id IS NOT NULL AND v_bk.provider_id <> v_prov.id THEN
      RAISE EXCEPTION 'Forbidden: booking belongs to another provider';
    END IF;
    IF v_bk.provider_id IS NULL THEN
      UPDATE public.service_bookings SET provider_id = v_prov.id WHERE id = p_booking_id;
    END IF;
  END IF;

  UPDATE public.service_bookings
  SET status = p_new_status, updated_at = NOW()
  WHERE id = p_booking_id;

  INSERT INTO public.booking_status_history (booking_id, old_status, new_status, changed_by, note)
  VALUES (p_booking_id, v_bk.status::text, p_new_status::text, v_uid, p_note);

  INSERT INTO public.notifications (user_id, type, title_ar, title_en, body_ar, body_en, message, link_url)
  VALUES (
    v_bk.user_id,
    'order',
    'تحديث حالة حجز الصيانة',
    'Booking Status Update',
    'تم تحديث حالة حجز الصيانة إلى: ' || p_new_status::text,
    'Your service booking status is now: ' || p_new_status::text,
    'تحديث حجز الصيانة: ' || p_new_status::text,
    'account.html'
  );
END;
$$;

-- 6. Customer Cancel Own Booking RPC
CREATE OR REPLACE FUNCTION public.cancel_own_booking(p_booking_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_bk RECORD;
BEGIN
  SELECT * INTO v_bk FROM public.service_bookings WHERE id = p_booking_id AND user_id = v_uid FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Booking not found'; END IF;
  IF v_bk.status IN ('in_progress', 'completed', 'cancelled') THEN
    RAISE EXCEPTION 'Cannot cancel booking in current status';
  END IF;

  UPDATE public.service_bookings SET status = 'cancelled', updated_at = NOW() WHERE id = p_booking_id;
  INSERT INTO public.booking_status_history (booking_id, old_status, new_status, changed_by, note)
  VALUES (p_booking_id, v_bk.status::text, 'cancelled', v_uid, 'ألغى العميل الحجز');
END;
$$;

-- 7. Storage Policies for Private Buckets (payment-proofs, provider-docs, booking-images)
DO $$ BEGIN
  CREATE POLICY "Users upload own payment proofs" ON storage.objects
    FOR INSERT WITH CHECK (bucket_id = 'payment-proofs' AND auth.uid()::text = (storage.foldername(name))[1]);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE POLICY "Users or admins read payment proofs" ON storage.objects
    FOR SELECT USING (bucket_id = 'payment-proofs' AND (auth.uid()::text = (storage.foldername(name))[1] OR public.is_admin(auth.uid())));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE POLICY "Users upload own provider docs" ON storage.objects
    FOR INSERT WITH CHECK (bucket_id = 'provider-docs' AND auth.uid()::text = (storage.foldername(name))[1]);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE POLICY "Users or admins read provider docs" ON storage.objects
    FOR SELECT USING (bucket_id = 'provider-docs' AND (auth.uid()::text = (storage.foldername(name))[1] OR public.is_admin(auth.uid())));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE POLICY "Users upload own booking images" ON storage.objects
    FOR INSERT WITH CHECK (bucket_id = 'booking-images' AND auth.uid()::text = (storage.foldername(name))[1]);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
  CREATE POLICY "Users or admins read booking images" ON storage.objects
    FOR SELECT USING (bucket_id = 'booking-images' AND (auth.uid()::text = (storage.foldername(name))[1] OR public.is_admin(auth.uid())));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
