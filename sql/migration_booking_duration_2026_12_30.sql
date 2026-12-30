-- ============================================================================
-- Reaya | رعايه  —  Booking visit duration
-- Project: tfolrgauojmbeofartaq            Prepared and applied: 2026-12-30
-- ============================================================================
-- The booking page let the patient pick a visit length (1 to 12 hours) and sent it
-- in duration_hours, but the client turned it into minutes only from the service's
-- own duration_minutes, so the RPC never saw the patient's choice: end_time and the
-- hourly price followed the service default instead (45 or 60 minutes), and the
-- booking had nowhere to store the length at all.
--
-- This migration:
--   1. adds bookings.duration_hours (additive, nullable for old rows);
--   2. makes the insert trigger fill it from the visit window whenever it is missing;
--   3. backfills existing bookings from start_time and end_time;
--   4. exposes it to the nurse dashboard through get_nurse_bookings, which already
--      renders b.duration_hours but never received the field.
--
-- The client change (docs/js/supabase.js) now sends the patient's own hours, so the
-- existing price and end_time logic inside create_booking_with_promo does the rest.
-- ============================================================================

begin;

-- 1. the column
alter table public.bookings
  add column if not exists duration_hours numeric(4,1);

-- 2. the insert trigger fills it from the visit window when it is missing
CREATE OR REPLACE FUNCTION public.bookings_before_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_base numeric;
  v_rate numeric;
  v_hours numeric;
  v_original_price numeric;
  v_total_discount numeric;
  v_window_minutes numeric;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT public.is_admin() THEN
    NEW.patient_id := auth.uid();
    NEW.status := 'pending';
  END IF;

  IF auth.uid() IS NOT NULL AND NOT public.is_admin()
     AND coalesce(current_setting('carenest.booking_rpc', true), '') <> 'on' THEN
    RAISE EXCEPTION 'إنشاء الحجز متاح فقط عبر واجهة الحجز المعتمدة.';
  END IF;

  IF NEW.visit_date < (now() AT TIME ZONE 'Africa/Cairo')::date THEN
    RAISE EXCEPTION 'تاريخ الزيارة يجب أن يكون اليوم أو بعده';
  END IF;

  IF NEW.provider_type = 'physiotherapist' THEN
    IF NEW.physio_id IS NULL THEN
      RAISE EXCEPTION 'يجب تحديد أخصائي العلاج الطبيعي';
    END IF;

    IF EXISTS (
      SELECT 1 FROM public.physiotherapist_profiles
      WHERE id = NEW.physio_id AND user_id = NEW.patient_id
    ) THEN
      RAISE EXCEPTION 'لا يمكنك حجز جلسة لنفسك';
    END IF;

    SELECT session_price INTO v_rate
    FROM public.physiotherapist_profiles
    WHERE id = NEW.physio_id
      AND verified = true
      AND verification_status = 'approved'
      AND is_active = true
      AND accepting_bookings = true
      AND contract_status = 'approved';

    IF NOT FOUND THEN
      RAISE EXCEPTION 'أخصائي العلاج الطبيعي غير متاح حالياً';
    END IF;
    IF coalesce(v_rate, 0) <= 0 THEN
      RAISE EXCEPTION 'سعر جلسة العلاج الطبيعي غير محدد';
    END IF;

    NEW.nurse_id := NULL;
    v_original_price := round(v_rate, 2);
  ELSE
    IF NEW.nurse_id = NEW.patient_id THEN
      RAISE EXCEPTION 'لا يمكن حجز زيارة لنفسك';
    END IF;

    SELECT base_price INTO v_base
    FROM public.services
    WHERE name_ar = NEW.service_type
      AND is_active = true;

    IF v_base IS NULL THEN
      RAISE EXCEPTION 'الخدمة المطلوبة غير متاحة';
    END IF;

    SELECT visit_price INTO v_rate
    FROM public.nurse_profiles
    WHERE id = NEW.nurse_id
      AND is_active = true;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'الممرض غير متاح حالياً';
    END IF;

    v_hours := CASE
      WHEN NEW.end_time IS NOT NULL AND NEW.end_time > NEW.start_time
      THEN extract(epoch FROM (NEW.end_time - NEW.start_time)) / 3600.0
      ELSE 1
    END;

    v_original_price := round(
      CASE
        WHEN coalesce(v_rate, 0) > 0
        THEN greatest(v_base, v_hours * v_rate)
        ELSE v_base
      END,
      2
    );
  END IF;

  IF coalesce(NEW.promo_discount, 0) < 0
     OR coalesce(NEW.payment_discount, 0) < 0 THEN
    RAISE EXCEPTION 'قيمة الخصم غير صحيحة';
  END IF;

  v_total_discount := coalesce(NEW.promo_discount, 0) + coalesce(NEW.payment_discount, 0);
  v_total_discount := least(v_total_discount, v_original_price);

  NEW.price := greatest(0, round(v_original_price - v_total_discount, 2));
  NEW.supplies_cost := greatest(0, coalesce(NEW.supplies_cost, 0));
  NEW.total_price := round(NEW.price + NEW.supplies_cost, 2);

  -- مدة الزيارة تُحفظ على الحجز نفسها عشان تظهر للكادر زي ما المريض اختارها
  IF NEW.duration_hours IS NULL
     AND NEW.start_time IS NOT NULL
     AND NEW.end_time IS NOT NULL THEN
    v_window_minutes := extract(epoch FROM (NEW.end_time - NEW.start_time)) / 60.0;
    IF v_window_minutes < 0 THEN
      v_window_minutes := v_window_minutes + 1440;
    END IF;
    IF v_window_minutes > 0 THEN
      NEW.duration_hours := round((v_window_minutes / 60.0)::numeric, 1);
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

-- 3. backfill the rows that already exist
update public.bookings
   set duration_hours = round((
         extract(epoch FROM (
           case
             when end_time >= start_time then end_time - start_time
             else (end_time - start_time) + interval '24 hours'
           end
         )) / 3600.0
       )::numeric, 1)
 where duration_hours is null
   and start_time is not null
   and end_time is not null;

-- 4. the nurse dashboard needs the field: the return type changes, so the function
--    is recreated. It keeps every guard and the masking exactly as it was.
drop function if exists public.get_nurse_bookings(text);

CREATE OR REPLACE FUNCTION public.get_nurse_bookings(p_status text DEFAULT NULL::text)
 RETURNS TABLE(id uuid, patient_id uuid, nurse_id uuid, service_type text, visit_date date, start_time time without time zone, end_time time without time zone, patient_address text, patient_notes text, price numeric, status text, created_at timestamp with time zone, updated_at timestamp with time zone, patient_name text, patient_phone text, governorate text, city text, latitude numeric, longitude numeric, is_patient_masked boolean, duration_hours numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_user_id uuid := auth.uid();
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'يجب تسجيل الدخول.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.nurse_profiles np
        WHERE np.user_id = v_user_id
    ) THEN
        RAISE EXCEPTION 'هذه الوظيفة للممرضين فقط.';
    END IF;

    RETURN QUERY
    SELECT
        b.id,
        b.patient_id,
        b.nurse_id,
        b.service_type,
        b.visit_date,
        b.start_time,
        b.end_time,
        NULL::text,
        NULL::text,
        b.price,
        b.status,
        b.created_at,
        b.updated_at,
        CASE
            WHEN b.status IN ('accepted', 'in_progress', 'completed')
            THEN COALESCE(p.full_name, 'المريض')
            ELSE 'مريض'
        END,
        NULL::text,
        NULL::text,
        NULL::text,
        NULL::numeric,
        NULL::numeric,
        (b.status NOT IN ('accepted', 'in_progress', 'completed')),
        b.duration_hours
    FROM public.bookings b
    JOIN public.nurse_profiles np
        ON np.id = b.nurse_id
       AND np.user_id = v_user_id
    LEFT JOIN public.profiles p
        ON p.id = b.patient_id
    WHERE
        COALESCE(b.hidden_by_provider, false) = false
        AND (
            p_status IS NULL
            OR p_status = 'all'
            OR b.status = p_status
        )
    ORDER BY b.visit_date ASC, b.start_time ASC;
END;
$function$;

grant execute on function public.get_nurse_bookings(text) to authenticated;

commit;

-- ============================================================================
-- VERIFICATION (read only)
-- ============================================================================
-- a) the column exists and the old rows are filled
select count(*) filter (where duration_hours is null) as without_duration,
       count(*) as total
  from public.bookings;

-- b) the trigger still fires and fills the new field
select proname, pg_get_functiondef(p.oid) ilike '%NEW.duration_hours%' as fills_duration
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and proname = 'bookings_before_insert';

-- c) the nurse RPC returns it
select pg_get_functiondef(p.oid) ilike '%duration_hours numeric%' as rpc_returns_duration
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and proname = 'get_nurse_bookings';


-- ============================================================================
-- ROLLBACK — restores the two functions exactly as they were, then drops the column
-- ============================================================================
begin;

drop function if exists public.get_nurse_bookings(text);

CREATE OR REPLACE FUNCTION public.get_nurse_bookings(p_status text DEFAULT NULL::text)
 RETURNS TABLE(id uuid, patient_id uuid, nurse_id uuid, service_type text, visit_date date, start_time time without time zone, end_time time without time zone, patient_address text, patient_notes text, price numeric, status text, created_at timestamp with time zone, updated_at timestamp with time zone, patient_name text, patient_phone text, governorate text, city text, latitude numeric, longitude numeric, is_patient_masked boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_user_id uuid := auth.uid();
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'يجب تسجيل الدخول.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.nurse_profiles np
        WHERE np.user_id = v_user_id
    ) THEN
        RAISE EXCEPTION 'هذه الوظيفة للممرضين فقط.';
    END IF;

    RETURN QUERY
    SELECT
        b.id,
        b.patient_id,
        b.nurse_id,
        b.service_type,
        b.visit_date,
        b.start_time,
        b.end_time,
        NULL::text,
        NULL::text,
        b.price,
        b.status,
        b.created_at,
        b.updated_at,
        CASE
            WHEN b.status IN ('accepted', 'in_progress', 'completed')
            THEN COALESCE(p.full_name, 'المريض')
            ELSE 'مريض'
        END,
        NULL::text,
        NULL::text,
        NULL::text,
        NULL::numeric,
        NULL::numeric,
        (b.status NOT IN ('accepted', 'in_progress', 'completed'))
    FROM public.bookings b
    JOIN public.nurse_profiles np
        ON np.id = b.nurse_id
       AND np.user_id = v_user_id
    LEFT JOIN public.profiles p
        ON p.id = b.patient_id
    WHERE
        COALESCE(b.hidden_by_provider, false) = false
        AND (
            p_status IS NULL
            OR p_status = 'all'
            OR b.status = p_status
        )
    ORDER BY b.visit_date ASC, b.start_time ASC;
END;
$function$;

grant execute on function public.get_nurse_bookings(text) to authenticated;

CREATE OR REPLACE FUNCTION public.bookings_before_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_base numeric;
  v_rate numeric;
  v_hours numeric;
  v_original_price numeric;
  v_total_discount numeric;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT public.is_admin() THEN
    NEW.patient_id := auth.uid();
    NEW.status := 'pending';
  END IF;

  IF auth.uid() IS NOT NULL AND NOT public.is_admin()
     AND coalesce(current_setting('carenest.booking_rpc', true), '') <> 'on' THEN
    RAISE EXCEPTION 'إنشاء الحجز متاح فقط عبر واجهة الحجز المعتمدة.';
  END IF;

  IF NEW.visit_date < (now() AT TIME ZONE 'Africa/Cairo')::date THEN
    RAISE EXCEPTION 'تاريخ الزيارة يجب أن يكون اليوم أو بعده';
  END IF;

  IF NEW.provider_type = 'physiotherapist' THEN
    IF NEW.physio_id IS NULL THEN
      RAISE EXCEPTION 'يجب تحديد أخصائي العلاج الطبيعي';
    END IF;

    IF EXISTS (
      SELECT 1 FROM public.physiotherapist_profiles
      WHERE id = NEW.physio_id AND user_id = NEW.patient_id
    ) THEN
      RAISE EXCEPTION 'لا يمكنك حجز جلسة لنفسك';
    END IF;

    SELECT session_price INTO v_rate
    FROM public.physiotherapist_profiles
    WHERE id = NEW.physio_id
      AND verified = true
      AND verification_status = 'approved'
      AND is_active = true
      AND accepting_bookings = true
      AND contract_status = 'approved';

    IF NOT FOUND THEN
      RAISE EXCEPTION 'أخصائي العلاج الطبيعي غير متاح حالياً';
    END IF;
    IF coalesce(v_rate, 0) <= 0 THEN
      RAISE EXCEPTION 'سعر جلسة العلاج الطبيعي غير محدد';
    END IF;

    NEW.nurse_id := NULL;
    v_original_price := round(v_rate, 2);
  ELSE
    IF NEW.nurse_id = NEW.patient_id THEN
      RAISE EXCEPTION 'لا يمكن حجز زيارة لنفسك';
    END IF;

    SELECT base_price INTO v_base
    FROM public.services
    WHERE name_ar = NEW.service_type
      AND is_active = true;

    IF v_base IS NULL THEN
      RAISE EXCEPTION 'الخدمة المطلوبة غير متاحة';
    END IF;

    SELECT visit_price INTO v_rate
    FROM public.nurse_profiles
    WHERE id = NEW.nurse_id
      AND is_active = true;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'الممرض غير متاح حالياً';
    END IF;

    v_hours := CASE
      WHEN NEW.end_time IS NOT NULL AND NEW.end_time > NEW.start_time
      THEN extract(epoch FROM (NEW.end_time - NEW.start_time)) / 3600.0
      ELSE 1
    END;

    v_original_price := round(
      CASE
        WHEN coalesce(v_rate, 0) > 0
        THEN greatest(v_base, v_hours * v_rate)
        ELSE v_base
      END,
      2
    );
  END IF;

  IF coalesce(NEW.promo_discount, 0) < 0
     OR coalesce(NEW.payment_discount, 0) < 0 THEN
    RAISE EXCEPTION 'قيمة الخصم غير صحيحة';
  END IF;

  v_total_discount := coalesce(NEW.promo_discount, 0) + coalesce(NEW.payment_discount, 0);
  v_total_discount := least(v_total_discount, v_original_price);

  NEW.price := greatest(0, round(v_original_price - v_total_discount, 2));
  NEW.supplies_cost := greatest(0, coalesce(NEW.supplies_cost, 0));
  NEW.total_price := round(NEW.price + NEW.supplies_cost, 2);

  RETURN NEW;
END;
$function$;

alter table public.bookings drop column if exists duration_hours;

commit;
