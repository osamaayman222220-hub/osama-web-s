-- WHAT THE BOOKING GUARD NOW TRUSTS (read before changing it)
-- bookings_before_insert used to clamp patient_id := auth.uid() and status := 'pending'
-- for every non-admin caller, unconditionally. That made the Uber accept path
-- impossible: the caller there is the provider, and the row has to carry the
-- requesting patient and status 'accepted'.
-- It now skips that clamp when the session has carenest.booking_rpc = 'on' — the same
-- marker the trigger already used to mean "this insert comes from an approved
-- database function, not from a client". So the guard is NOT tamper-proof against a
-- function that sets the marker: anything that can set that GUC can write any
-- patient_id and status it likes. Only two functions set it — create_booking_with_promo
-- (which sets patient_id = auth.uid() and status = 'pending' itself, so its behaviour
-- is unchanged) and accept_booking_offer (which derives both from the locked request).
-- Do not expose a way for a client to set that GUC.
--
-- accept path: the booking guard must trust the approved interface for patient_id/status,
-- accept must lock the request before the offer (no deadlock), and the four new tables
-- are restricted to authenticated so anon gets an empty list, not a helper permission error.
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
$function$


-- accept_booking_offer must mark the insert as coming from the approved interface,
-- otherwise bookings_before_insert clamps patient_id to the caller and refuses it.
create or replace function public.accept_booking_offer(p_offer_id uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_offer public.booking_offers%rowtype;
  v_req public.booking_requests%rowtype;
  v_det public.booking_request_details%rowtype;
  v_nurse_profile_id uuid;
  v_end_time time;
  v_booking_id uuid;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;

  -- Lock the request first: that single row is the serialisation point, so the
  -- second acceptor waits here and then sees request_taken instead of deadlocking
  -- with the first one over the other offer rows.
  select * into v_offer from public.booking_offers where id = p_offer_id;
  if not found then raise exception 'offer_not_found'; end if;
  if v_offer.provider_id <> v_uid then raise exception 'not_your_offer'; end if;

  select * into v_req from public.booking_requests where id = v_offer.request_id for update;
  if not found or v_req.status <> 'searching' then raise exception 'request_taken'; end if;

  select * into v_offer from public.booking_offers where id = p_offer_id for update;
  if v_offer.status <> 'offered' then raise exception 'offer_%', v_offer.status; end if;
  if v_req.accept_window_ends_at < now() then raise exception 'window_closed'; end if;

  select * into v_det from public.booking_request_details where request_id = v_req.id;
  if not found then raise exception 'details_missing'; end if;

  select id into v_nurse_profile_id from public.nurse_profiles where user_id = v_uid;
  if v_nurse_profile_id is null then raise exception 'not_a_nurse'; end if;

  v_end_time := (v_req.visit_time + (v_req.duration_hours || ' hours')::interval)::time;

  perform set_config('carenest.booking_rpc', 'on', true);

  insert into public.bookings (
    patient_id, nurse_id, service_type, visit_date, start_time, end_time,
    duration_hours, price, total_price, patient_address, governorate, city,
    patient_notes, status, patient_lat, patient_lng
  ) values (
    v_req.patient_id, v_nurse_profile_id, v_req.service_name, v_req.visit_date, v_req.visit_time, v_end_time,
    v_req.duration_hours, v_req.total_price, v_req.total_price, v_det.patient_address,
    v_req.governorate, v_req.city, v_det.notes, 'accepted', v_req.lat, v_req.lng
  ) returning id into v_booking_id;

  perform set_config('carenest.booking_rpc', 'off', true);

  update public.booking_offers set status = 'accepted', responded_at = now() where id = p_offer_id;
  update public.booking_offers set status = 'expired', responded_at = now()
   where request_id = v_req.id and id <> p_offer_id and status = 'offered';
  update public.booking_requests set status = 'assigned', booking_id = v_booking_id, updated_at = now()
   where id = v_req.id;

  insert into public.notifications (user_id, title, message, type, link)
  values (v_req.patient_id, 'تم قبول طلبك', 'الكادر قبل الزيارة. تقدر تشوف بياناته وتتابع وصوله من الحجز.',
          'booking_accepted', v_booking_id::text);

  return v_booking_id;
end;
$$;

revoke all on function public.accept_booking_offer(uuid) from public, anon;
grant execute on function public.accept_booking_offer(uuid) to authenticated;

-- Same class as payments and gps: policies open to every role make an anon read
-- evaluate an authenticated-only helper and error instead of returning nothing.
drop policy if exists provider_presence_own on public.provider_presence;
create policy provider_presence_own on public.provider_presence for all to authenticated
  using (provider_id = auth.uid() or public.is_admin())
  with check (provider_id = auth.uid());

drop policy if exists booking_requests_read on public.booking_requests;
create policy booking_requests_read on public.booking_requests for select to authenticated using (
  patient_id = auth.uid() or public.is_admin() or public.has_offer_on_request(id)
);

drop policy if exists booking_request_details_own on public.booking_request_details;
create policy booking_request_details_own on public.booking_request_details for select to authenticated using (
  public.is_admin() or public.is_request_patient(request_id)
);

drop policy if exists booking_offers_read on public.booking_offers;
create policy booking_offers_read on public.booking_offers for select to authenticated using (
  provider_id = auth.uid() or public.is_admin() or public.is_request_patient(request_id)
);
