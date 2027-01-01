-- Negotiated prices must survive booking creation.
-- bookings_before_insert recomputed price and total_price from the service list price on
-- every insert, which silently reverted an agreed 200 to the 250 list price at the moment
-- of booking, and the commission was then computed on 250.
-- The guard now skips ONLY that recompute when carenest.fixed_price = 'on', and still
-- refuses anything below 100 or above 4x the usual price.
--
-- WHAT THE FLAG MUST NEVER BE EXPOSED TO: only finalize_booking_offer sets it, around the
-- single insert, and clears it immediately. It must never be settable from a client, an
-- RPC argument or a request parameter — anything that can set it can choose the price the
-- platform records. The floor and ceiling still run on that path, so the worst a stray
-- flag can do is pick a number inside the allowed band.
--
-- The site's own path sets no flag and keeps recomputing exactly as before.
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
  -- The approved booking interface (carenest.booking_rpc) sets patient_id and
  -- status itself; the Uber accept path needs patient_id = the requesting patient
  -- and status = 'accepted'. Anything else still gets clamped to the caller.
  IF auth.uid() IS NOT NULL AND NOT public.is_admin()
     AND coalesce(current_setting('carenest.booking_rpc', true), '') <> 'on' THEN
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

  NEW.supplies_cost := greatest(0, coalesce(NEW.supplies_cost, 0));

  -- A negotiated price (patient offer / counter, agreed before the booking exists)
  -- must survive: recomputing it here would silently revert it to the list price.
  -- The flag is set only by finalize_booking_offer; the bounds below still apply.
  IF coalesce(current_setting('carenest.fixed_price', true), '') = 'on' THEN
    IF coalesce(NEW.price, 0) < 100 THEN
      RAISE EXCEPTION 'price_below_minimum';
    END IF;
    IF v_original_price > 0 AND NEW.price > v_original_price * 4 THEN
      RAISE EXCEPTION 'price_above_maximum:%', v_original_price * 4;
    END IF;
    NEW.price := round(NEW.price, 2);
    NEW.total_price := round(NEW.price + NEW.supplies_cost, 2);
  ELSE
    NEW.price := greatest(0, round(v_original_price - v_total_discount, 2));
    NEW.total_price := round(NEW.price + NEW.supplies_cost, 2);
  END IF;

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
$function$


CREATE OR REPLACE FUNCTION public.finalize_booking_offer(p_offer_id uuid, p_price numeric)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_offer public.booking_offers%rowtype;
  v_req public.booking_requests%rowtype;
  v_det public.booking_request_details%rowtype;
  v_booking_id uuid;
  v_end_time time;
  v_price numeric(10,2);
  v_nurse_profile_id uuid;
begin
  -- Request row first: it is the single serialisation point, so a second acceptor
  -- waits here instead of deadlocking over the other offer rows.
  select * into v_offer from public.booking_offers where id = p_offer_id;
  if not found then
    raise exception 'offer_not_found';
  end if;

  select * into v_req from public.booking_requests where id = v_offer.request_id for update;
  if not found or v_req.status <> 'searching' then
    raise exception 'request_taken';
  end if;

  select * into v_det from public.booking_request_details where request_id = v_req.id;
  if not found then
    raise exception 'details_missing';
  end if;

  v_price := round(coalesce(p_price, v_req.total_price), 2);
  v_end_time := (v_req.visit_time + (v_req.duration_hours || ' hours')::interval)::time;

  -- bookings.nurse_id references nurse_profiles.id, not the provider's user id.
  select id into v_nurse_profile_id from public.nurse_profiles where user_id = v_offer.provider_id;
  if v_nurse_profile_id is null then
    raise exception 'not_a_nurse';
  end if;

  -- The booking guard only lets the approved interface set patient_id and status.
  perform set_config('carenest.booking_rpc', 'on', true);
  -- the agreed price must not be recomputed from the list price
  perform set_config('carenest.fixed_price', 'on', true);

  insert into public.bookings (
    patient_id, nurse_id, service_type, visit_date, start_time, end_time,
    duration_hours, price, total_price, patient_address, governorate, city,
    patient_notes, status, patient_lat, patient_lng
  ) values (
    v_req.patient_id, v_nurse_profile_id, v_req.service_name, v_req.visit_date,
    v_req.visit_time, v_end_time, v_req.duration_hours, v_price, v_price,
    v_det.patient_address, v_req.governorate, v_req.city, v_det.notes,
    'accepted', v_req.lat, v_req.lng
  ) returning id into v_booking_id;

  perform set_config('carenest.booking_rpc', 'off', true);
  perform set_config('carenest.fixed_price', 'off', true);

  update public.booking_offers
     set status = 'accepted', responded_at = coalesce(responded_at, now())
   where id = p_offer_id;

  update public.booking_offers
     set status = 'expired', responded_at = now()
   where request_id = v_req.id and id <> p_offer_id and status in ('offered', 'accepted');

  update public.booking_requests
     set status = 'assigned', booking_id = v_booking_id, final_price = v_price, updated_at = now()
   where id = v_req.id;

  insert into public.notifications (user_id, title, message, type, link)
  values (
    v_req.patient_id,
    'تم تأكيد الزيارة',
    'اتفقتم على ' || v_price::text || ' ج.م. تقدر تشوف الكادر وتتابع الوصول من الحجز.',
    'booking_accepted',
    v_booking_id::text
  );

  return v_booking_id;
end;
$function$

