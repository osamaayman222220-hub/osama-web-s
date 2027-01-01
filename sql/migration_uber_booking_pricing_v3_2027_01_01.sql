-- Patient-set pricing, final version from the app agent (price bounds + provider_rating
-- + patient_reliability), applied 2027-01-01 with the same five fixes as the previous
-- copy, all needed before it could work:
--   1) finalize_booking_offer sets carenest.booking_rpc around its insert.
--   2) it maps the provider's user id to nurse_profiles.id before writing bookings.nurse_id.
--   3) request-row-first lock order in finalize/accept/counter/choose (offer-first
--      deadlocks when two providers accept at the same instant).
--   4) finalize_booking_offer is internal only, revoked from authenticated.
--   5) visit-time and expiry checks compare Cairo wall-clock to now() (AT TIME ZONE).
-- provider_rating also accepts either the nurse_profiles id or the provider's user id,
-- and drops the previous patient_cancel_count it replaces.
-- ════════════════════════════════════════════════════════════════════════════
-- رعاية | المريض هو اللي يحدد السعر (زي inDrive) — دلتا على uber_booking.sql
-- إضافة فقط: أعمدة جديدة على جدولي الطلبات والعروض (الاتنين جداد بتوعي)،
-- ودوال جديدة. مفيش أي تغيير على bookings ولا على أي جدول قديم.
--
-- المنطق:
--   المريض بيقترح سعر → الطلب بيوصل للكادر بالسعر ده → الكادر يقبل بالسعر،
--   أو يعمل عرض مضاد بسعر تاني (proposed_price) من غير ما يغيّر سعر الطلب.
--   المريض بيشوف القبولات والعروض مع بعض ويختار واحد. الاختيار هو اللي بيثبّت
--   السعر النهائي على الحجز، والعمولة بتتحسب من السعر النهائي ده.
--   إعداد auto_accept_first (افتراضي false = المريض يختار) بيسمح بالقبول الفوري.
-- ════════════════════════════════════════════════════════════════════════════

-- ─────────────────────────────────────────────────────────────── 1) الأعمدة
alter table public.booking_requests
  -- السعر اللي المريض كتبه (هو نفسه total_price، بنستخدمه زي ما هو)
  add column if not exists reference_price numeric(10,2),
  add column if not exists auto_accept_first boolean not null default false,
  add column if not exists final_price numeric(10,2);

comment on column public.booking_requests.total_price is 'السعر اللي المريض اقترحه';
comment on column public.booking_requests.reference_price is 'السعر المعتاد للخدمة (base_price × المدة) — للمرجع والتحذير بس';
comment on column public.booking_requests.final_price is 'السعر النهائي بعد اختيار المريض';
comment on column public.booking_requests.auto_accept_first is 'true = أول واحد يقبل بالسعر يكسب فوراً، false = المريض يختار';

alter table public.booking_offers
  add column if not exists proposed_price numeric(10,2),
  add column if not exists countered_at timestamptz;

comment on column public.booking_offers.proposed_price is 'سعر الكادر لو عمل عرض مضاد؛ null معناه قبول بسعر المريض';

-- حدود السعر في قاعدة البيانات نفسها، مش في الشاشة بس.
-- الأدنى 100 ج.م (15% منه = 15 ج.م للمنصة)، والأقصى 4 أضعاف السعر المعتاد
-- كحماية من غلطة كتابة، مش كسياسة تسعير.
alter table public.booking_requests
  drop constraint if exists booking_requests_price_floor;
alter table public.booking_requests
  add constraint booking_requests_price_floor check (total_price >= 100);

alter table public.booking_requests
  drop constraint if exists booking_requests_price_ceiling;
alter table public.booking_requests
  add constraint booking_requests_price_ceiling
  check (reference_price is null or total_price <= reference_price * 4);

alter table public.booking_offers
  drop constraint if exists booking_offers_price_floor;
alter table public.booking_offers
  add constraint booking_offers_price_floor
  check (proposed_price is null or proposed_price >= 100);

-- ─────────────────────────────────────────── 2) إنشاء الطلب بسعر المريض
-- بنشيل النسخة القديمة (نفس الاسم بمعامل زيادة = overload ملخبط).
drop function if exists public.create_booking_request(
  uuid, date, time, numeric, text, text, text, text, text, text, double precision, double precision, text);

create or replace function public.create_booking_request(
  p_service_id uuid,
  p_visit_date date,
  p_visit_time time,
  p_duration_hours numeric,
  p_offered_price numeric,
  p_patient_name text,
  p_patient_phone text,
  p_patient_address text,
  p_governorate text default null,
  p_city text default null,
  p_district text default null,
  p_lat double precision default null,
  p_lng double precision default null,
  p_notes text default null,
  p_auto_accept_first boolean default false
) returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_service public.services%rowtype;
  v_id uuid;
  v_hours numeric(4,2) := greatest(coalesce(p_duration_hours, 1), 0.5);
  v_reference numeric(10,2);
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  if p_patient_address is null or length(trim(p_patient_address)) = 0 then
    raise exception 'address_required';
  end if;
  if p_offered_price is null or p_offered_price <= 0 then
    raise exception 'price_required';
  end if;
  if p_offered_price < 100 then
    raise exception 'price_below_minimum';
  end if;

  select * into v_service from public.services where id = p_service_id;
  if not found then
    raise exception 'service_not_found';
  end if;

  v_reference := round(coalesce(v_service.base_price, 0) * v_hours, 2);

  -- سقف 4 أضعاف السعر المعتاد: حماية من غلطة كتابة (480 بدل 48)، مش سياسة.
  if v_reference > 0 and p_offered_price > v_reference * 4 then
    raise exception 'price_above_maximum:%', v_reference * 4;
  end if;

  -- ميعاد في الماضي أو قريب جداً: الطلب كان هيتلغي بعد نص ساعة على الفاضي.
  -- The visit time is Cairo wall-clock; now() is UTC. Without AT TIME ZONE the
  -- comparison is two hours out and a visit 90 minutes in the past passes.
  if (p_visit_date + p_visit_time) at time zone 'Africa/Cairo' < (now() + interval '30 minutes') then
    raise exception 'visit_time_too_soon';
  end if;

  insert into public.booking_requests (
    patient_id, service_id, service_name, visit_date, visit_time,
    duration_hours, total_price, reference_price, auto_accept_first,
    governorate, city, district, lat, lng
  ) values (
    v_uid, v_service.id, v_service.name_ar, p_visit_date, p_visit_time,
    v_hours, round(p_offered_price, 2), v_reference, coalesce(p_auto_accept_first, false),
    p_governorate, p_city, p_district, p_lat, p_lng
  ) returning id into v_id;

  insert into public.booking_request_details (
    request_id, patient_name, patient_phone, patient_address, notes
  ) values (
    v_id, p_patient_name, p_patient_phone, p_patient_address, p_notes
  );

  perform public.offer_booking_request(v_id);
  return v_id;
end;
$$;

revoke all on function public.create_booking_request(
  uuid, date, time, numeric, numeric, text, text, text, text, text, text, double precision, double precision, text, boolean) from public, anon;
grant execute on function public.create_booking_request(
  uuid, date, time, numeric, numeric, text, text, text, text, text, text, double precision, double precision, text, boolean) to authenticated;

-- ─────────────────────────────── 3) تثبيت العرض: إنشاء الحجز بالسعر النهائي
-- داخلي: بيتنادى من accept (وضع القبول الفوري) ومن choose (اختيار المريض).
create or replace function public.finalize_booking_offer(p_offer_id uuid, p_price numeric)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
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
$$;

-- Internal only: called by accept (auto-accept mode) and by choose. A client that
-- could call this directly could finalise any offer at any price.
revoke all on function public.finalize_booking_offer(uuid, numeric) from public, anon, authenticated;

-- ────────────────────────── 4) الكادر بيقبل بسعر المريض (أو يستنى اختياره)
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
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;

  select * into v_offer from public.booking_offers where id = p_offer_id;
  if not found then
    raise exception 'offer_not_found';
  end if;
  if v_offer.provider_id <> v_uid then
    raise exception 'not_your_offer';
  end if;

  select * into v_req from public.booking_requests where id = v_offer.request_id for update;
  if not found or v_req.status <> 'searching' then
    raise exception 'request_taken';
  end if;

  select * into v_offer from public.booking_offers where id = p_offer_id for update;
  if v_offer.status <> 'offered' then
    raise exception 'offer_%', v_offer.status;
  end if;
  if v_req.accept_window_ends_at < now() then
    raise exception 'window_closed';
  end if;

  -- الوضع الافتراضي: المريض بيختار. بنسجل موافقة الكادر وبنسيبه يختار.
  if not coalesce(v_req.auto_accept_first, false) then
    update public.booking_offers
       set status = 'accepted',
           proposed_price = coalesce(proposed_price, v_req.total_price),
           responded_at = now()
     where id = p_offer_id;

    -- المريض محتاج وقت يختار، فبنمدد نافذة الطلب.
    update public.booking_requests
       set accept_window_ends_at = greatest(accept_window_ends_at, now() + interval '5 minutes'),
           updated_at = now()
     where id = v_req.id;

    insert into public.notifications (user_id, title, message, type, link)
    values (
      v_req.patient_id,
      'كادر قبل طلبك',
      'فيه كادر قبل السعر اللي عرضته. افتح الطلب وشوف مين قبل واختار.',
      'offer_accepted',
      v_req.id::text
    );

    return null;
  end if;

  -- وضع "اقبل أول واحد": أول قبول بيثبّت الحجز فوراً.
  return public.finalize_booking_offer(p_offer_id, v_req.total_price);
end;
$$;

revoke all on function public.accept_booking_offer(uuid) from public, anon;
grant execute on function public.accept_booking_offer(uuid) to authenticated;

-- ────────────────────────────────────── 5) الكادر يعمل عرض مضاد بسعره
create or replace function public.counter_booking_offer(p_offer_id uuid, p_price numeric)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_offer public.booking_offers%rowtype;
  v_req public.booking_requests%rowtype;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  if p_price is null or p_price <= 0 then
    raise exception 'price_required';
  end if;
  if p_price < 100 then
    raise exception 'price_below_minimum';
  end if;

  select * into v_offer from public.booking_offers where id = p_offer_id;
  if not found then
    raise exception 'offer_not_found';
  end if;
  if v_offer.provider_id <> v_uid then
    raise exception 'not_your_offer';
  end if;

  select * into v_req from public.booking_requests where id = v_offer.request_id for update;
  if not found or v_req.status <> 'searching' then
    raise exception 'request_taken';
  end if;

  select * into v_offer from public.booking_offers where id = p_offer_id for update;
  if v_offer.status not in ('offered') then
    raise exception 'offer_%', v_offer.status;
  end if;

  update public.booking_offers
     set proposed_price = round(p_price, 2),
         countered_at = now(),
         responded_at = now()
   where id = p_offer_id;

  update public.booking_requests
     set accept_window_ends_at = greatest(accept_window_ends_at, now() + interval '5 minutes'),
         updated_at = now()
   where id = v_req.id;

  insert into public.notifications (user_id, title, message, type, link)
  values (
    v_req.patient_id,
    'عرض سعر من كادر',
    'فيه كادر عرض ' || round(p_price, 2)::text || ' ج.م على طلبك. افتح الطلب وشوف العروض.',
    'offer_countered',
    v_req.id::text
  );
end;
$$;

revoke all on function public.counter_booking_offer(uuid, numeric) from public, anon;
grant execute on function public.counter_booking_offer(uuid, numeric) to authenticated;

-- ───────────────────────────── 6) المريض بيختار العرض اللي يقبله
create or replace function public.choose_booking_offer(p_offer_id uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_offer public.booking_offers%rowtype;
  v_req public.booking_requests%rowtype;
  v_price numeric(10,2);
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;

  select * into v_offer from public.booking_offers where id = p_offer_id;
  if not found then
    raise exception 'offer_not_found';
  end if;

  select * into v_req from public.booking_requests where id = v_offer.request_id for update;
  if not found or v_req.patient_id <> v_uid then
    raise exception 'not_your_request';
  end if;

  select * into v_offer from public.booking_offers where id = p_offer_id for update;
  if v_req.status <> 'searching' then
    raise exception 'request_taken';
  end if;

  -- بنختار قبول (status accepted) أو عرض سعر (proposed_price موجود).
  if v_offer.status not in ('offered', 'accepted') then
    raise exception 'offer_%', v_offer.status;
  end if;

  v_price := coalesce(v_offer.proposed_price, v_req.total_price);
  return public.finalize_booking_offer(p_offer_id, v_price);
end;
$$;

revoke all on function public.choose_booking_offer(uuid) from public, anon;
grant execute on function public.choose_booking_offer(uuid) to authenticated;

-- ────────────── 7) النفض: ميعملش توسيع لطلب فيه قبول أو عرض مستني اختيار
create or replace function public.tick_booking_requests()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  r record;
begin
  -- العروض المفتوحة اللي نافذتها خلصت (القبولات المستنية اختيار المريض مش بتتمسح)
  update public.booking_offers o
     set status = 'expired', responded_at = now()
   from public.booking_requests q
   where o.request_id = q.id
     and o.status = 'offered'
     and q.status = 'searching'
     and q.accept_window_ends_at < now()
     and not exists (
       select 1 from public.booking_offers a
       where a.request_id = q.id and a.status = 'accepted'
     );

  for r in
    select * from public.booking_requests
     where status = 'searching' and accept_window_ends_at < now()
     for update skip locked
  loop
    -- لو فيه حد قبل أو عمل عرض، الطلب مستني قرار المريض: مش بنوسّع ولا بنرفع.
    if exists (
      select 1 from public.booking_offers o
      where o.request_id = r.id and (o.status = 'accepted' or o.proposed_price is not null)
    ) then
      continue;
    end if;

    if r.escalation_level < 2 then
      update public.booking_requests
         set escalation_level = r.escalation_level + 1,
             radius_m = r.radius_m * 2,
             updated_at = now()
       where id = r.id;
      perform public.offer_booking_request(r.id);
    else
      update public.booking_requests
         set status = 'escalated', updated_at = now()
       where id = r.id;

      insert into public.notifications (user_id, title, message, type, link)
      select p.id, 'طلب محتاج تدخل',
             'طلب زيارة من غير قبول بعد 3 جولات: ' || r.service_name,
             'request_escalated', r.id::text
      from public.profiles p where p.role = 'admin';
    end if;
  end loop;

  update public.booking_requests
     set status = 'expired', updated_at = now()
   where status = 'searching'
     and (visit_date + visit_time) at time zone 'Africa/Cairo' < now() - interval '30 minutes';
end;
$$;

revoke all on function public.tick_booking_requests() from public, anon;
grant execute on function public.tick_booking_requests() to authenticated;

drop function if exists public.provider_rating(uuid);
drop function if exists public.patient_cancel_count(uuid);

-- ─────────────────────────────── 8) تقييم الكادر، وسمعة المريض للكادر
-- متوسط التقييم وعدد التقييمات بس، من غير أي تعليق أو اسم.
create or replace function public.provider_rating(p_provider_id uuid)
returns table (avg_rating numeric, ratings_count int)
language sql stable security definer set search_path = public
as $$
  select round(coalesce(avg(r.rating), 0)::numeric, 1), count(*)::int
  from public.reviews r
  where r.is_hidden is not true
    and (r.nurse_id = p_provider_id
         or r.nurse_id in (select np.id from public.nurse_profiles np where np.user_id = p_provider_id));
$$;

revoke all on function public.provider_rating(uuid) from public, anon;
grant execute on function public.provider_rating(uuid) to authenticated;

-- سمعة المريض: المكتمل والملغي. مقصورة على كادر عنده عرض على طلب المريض ده.
create or replace function public.patient_reliability(p_patient_id uuid)
returns table (completed_count int, cancelled_count int)
language plpgsql stable security definer set search_path = public
as $$
begin
  if not exists (
    select 1
    from public.booking_offers o
    join public.booking_requests q on q.id = o.request_id
    where q.patient_id = p_patient_id and o.provider_id = auth.uid()
  ) then
    raise exception 'not_allowed';
  end if;

  return query
    select
      count(*) filter (where b.status = 'completed')::int,
      count(*) filter (where b.status = 'cancelled')::int
    from public.bookings b
    where b.patient_id = p_patient_id;
end;
$$;

revoke all on function public.patient_reliability(uuid) from public, anon;
grant execute on function public.patient_reliability(uuid) to authenticated;

-- ملاحظات:
-- • التقييم: provider_rating بيرجع المتوسط والعدد بس. patient_reliability
--   بيرجع المكتمل والملغي، ومتاح بس للكادر اللي عنده عرض على طلب المريض ده.
--   مفيش تتبع لعدم الحضور (no-show) لأن مفيش حقل بيسجله لحد دلوقتي.
-- • العمولة ونصيب الكادر بيتحسبوا من bookings.total_price، وهو هنا السعر النهائي
--   اللي المريض اختاره — مش من base_price ولا من سعر الخدمة المعتاد.
-- • reference_price بيتبعت للمريض في الشاشة كمرجع وتحذير بس. مفيش حد أقصى ولا
--   حد أدنى مفروض على السعر، ولا أي منطق بيشجّع التخفيض.
-- • حدود السعر: 100 ج.م أدنى (في الشاشة وفي CHECK على الجدول وفي الدالة)،
--   و4 أضعاف السعر المعتاد أقصى (حماية من غلطة كتابة). السقف مش سياسة تسعير.
-- • الميعاد لازم يكون بعد نص ساعة على الأقل، وإلا الطلب بيتلغي على الفاضي.
-- • لو المريض مختارش والعروض كلها انتهت، الطلب بيرجع لدورة توسيع جديدة زي الأول.
