-- ════════════════════════════════════════════════════════════════════════════
-- رعاية | طلب زيارة زي أوبر (matching layer) — النسخة 2
-- إضافة فقط. مفيش أي تغيير على جدول موجود.
--
-- تصحيحات النسخة 2:
--   • الأعمدة بقت مطابقة للمخطط الحقيقي على السيرفر (اللي اتأكدت منه بالفحص
--     المباشر مش من ملفات المخطط): bookings فيه service_type / start_time /
--     end_time / price / total_price / patient_notes / patient_address،
--     ومفيش service_id ولا visit_time ولا currency ولا patient_name/phone.
--     وnurse_profiles فيه governorate و city كأعمدة مفردة و is_active،
--     ومفيش accepting_bookings ولا governorates[] ولا service_areas[].
--   • السياسات مابقتش بتقرا جداول بعضها: بقى فيه دالتين مساعدتين
--     (is_request_patient / has_offer_on_request) بتشتغل security definer،
--     فمفيش استدعاء دائري بين سياسة الطلبات وسياسة العروض.
--   • الترتيب بقى: الجداول كلها، بعدها الدوال المساعدة، بعدها السياسات،
--     بعدها دوال التشغيل — عشان مفيش حاجة تشاور على حاجة لسه ماتعملتش.
-- ════════════════════════════════════════════════════════════════════════════

-- ─────────────────────────────────────────────────────── 1) الجداول الجديدة

-- تواجد الكادر: مفتاح "متاح" اللي معناه حاجة، ومصدر البحث القريب.
create table if not exists public.provider_presence (
  provider_id uuid primary key references public.profiles(id) on delete cascade,
  is_online boolean not null default false,
  lat double precision,
  lng double precision,
  accuracy_m double precision,
  updated_at timestamptz not null default now()
);
create index if not exists provider_presence_online_idx
  on public.provider_presence (is_online, updated_at desc);

-- الطلب: بلا اسم ولا موبايل ولا عنوان.
create table if not exists public.booking_requests (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null references public.profiles(id) on delete cascade,
  service_id uuid references public.services(id) on delete set null,
  service_name text not null,
  visit_date date not null,
  visit_time time not null,
  duration_hours numeric(4,2) not null default 1.0,
  total_price numeric(10,2) not null default 0.00,
  governorate text,
  city text,
  district text,
  lat double precision,
  lng double precision,
  status text not null default 'searching'
    check (status in ('searching', 'assigned', 'escalated', 'expired', 'cancelled')),
  radius_m int not null default 5000,
  escalation_level int not null default 0,
  accept_window_ends_at timestamptz not null default (now() + interval '2 minutes'),
  booking_id uuid references public.bookings(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists booking_requests_status_idx
  on public.booking_requests (status, accept_window_ends_at);
create index if not exists booking_requests_patient_idx
  on public.booking_requests (patient_id, created_at desc);

-- تفاصيل خاصة بالمريض وحده: الاسم والموبايل والعنوان والملاحظات.
create table if not exists public.booking_request_details (
  request_id uuid primary key references public.booking_requests(id) on delete cascade,
  patient_name text,
  patient_phone text,
  patient_address text not null,
  notes text
);

-- العروض: صف لكل كادر في كل جولة.
create table if not exists public.booking_offers (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.booking_requests(id) on delete cascade,
  provider_id uuid not null references public.profiles(id) on delete cascade,
  distance_km numeric(6,2),
  status text not null default 'offered'
    check (status in ('offered', 'accepted', 'declined', 'expired', 'withdrawn')),
  round int not null default 1,
  offered_at timestamptz not null default now(),
  responded_at timestamptz,
  unique (request_id, provider_id)
);
create index if not exists booking_offers_provider_idx
  on public.booking_offers (provider_id, status, offered_at desc);

alter table public.provider_presence enable row level security;
alter table public.booking_requests enable row level security;
alter table public.booking_request_details enable row level security;
alter table public.booking_offers enable row level security;

-- ─────────────────────────────────── 2) الدوال المساعدة (بتمنع النداء الدائري)
-- بتشتغل بصلاحية المالك (security definer) فبتتخطى RLS جوه جسمها، وده اللي
-- بيمنع إن سياسة جدول تقرا جدول تاني وسياسة التاني تقرا الأول.

create or replace function public.is_request_patient(p_request_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.booking_requests r
    where r.id = p_request_id and r.patient_id = auth.uid()
  );
$$;

create or replace function public.has_offer_on_request(p_request_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.booking_offers o
    where o.request_id = p_request_id and o.provider_id = auth.uid()
  );
$$;

revoke all on function public.is_request_patient(uuid) from public, anon;
revoke all on function public.has_offer_on_request(uuid) from public, anon;
grant execute on function public.is_request_patient(uuid) to authenticated;
grant execute on function public.has_offer_on_request(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────── 3) السياسات

drop policy if exists provider_presence_own on public.provider_presence;
create policy provider_presence_own on public.provider_presence for all
  using (provider_id = auth.uid() or public.is_admin())
  with check (provider_id = auth.uid());

-- المريض بيقرا طلبه، والكادر بيقرا الطلب اللي جاله عرض عليه، والإدارة الكل.
drop policy if exists booking_requests_read on public.booking_requests;
create policy booking_requests_read on public.booking_requests for select using (
  patient_id = auth.uid()
  or public.is_admin()
  or public.has_offer_on_request(id)
);

-- العنوان والموبايل: المريض والإدارة بس. الكادر مالوش أي وصول للجدول ده.
drop policy if exists booking_request_details_own on public.booking_request_details;
create policy booking_request_details_own on public.booking_request_details for select using (
  public.is_admin()
  or public.is_request_patient(request_id)
);

drop policy if exists booking_offers_read on public.booking_offers;
create policy booking_offers_read on public.booking_offers for select using (
  provider_id = auth.uid()
  or public.is_admin()
  or public.is_request_patient(request_id)
);

-- الكتابة كلها من الدوال (security definer)، مفيش policy للكتابة المباشرة.

-- ───────────────────────────────────────────────────── 4) مسافة بالكيلومتر
create or replace function public.haversine_km(
  lat1 double precision, lng1 double precision,
  lat2 double precision, lng2 double precision
) returns double precision
language sql immutable
as $$
  select 6371.0 * acos(
    least(1.0, greatest(-1.0,
      sin(radians(lat1)) * sin(radians(lat2)) +
      cos(radians(lat1)) * cos(radians(lat2)) * cos(radians(lng2 - lng1))
    ))
  );
$$;

-- ─────────────────────────────────────────── 5) توزيع الطلب على الكادر
create or replace function public.offer_booking_request(p_request_id uuid)
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  v_req public.booking_requests%rowtype;
  v_offered int := 0;
begin
  select * into v_req from public.booking_requests where id = p_request_id for update;
  if not found or v_req.status <> 'searching' then
    return 0;
  end if;

  insert into public.booking_offers (request_id, provider_id, distance_km, round)
  select
    v_req.id,
    np.user_id,
    case
      when pp.lat is not null and v_req.lat is not null
        then round(public.haversine_km(v_req.lat, v_req.lng, pp.lat, pp.lng)::numeric, 2)
      else null
    end,
    v_req.escalation_level + 1
  from public.nurse_profiles np
  join public.provider_presence pp on pp.provider_id = np.user_id
  where coalesce(np.verified, false) = true
    and coalesce(np.is_active, false) = true
    and pp.is_online = true
    -- نبضة كل دقيقة من التطبيق. 3 دقايق سماحية: لو التطبيق اتقفل، الكادر
    -- بيخرج من التوزيع خلال 3 دقايق بدل ما يوصله شغل مش شايفه.
    and pp.updated_at > now() - interval '3 minutes'
    -- النطاق الجغرافي
    and (
      v_req.lat is null or v_req.lng is null or pp.lat is null or pp.lng is null
      or public.haversine_km(v_req.lat, v_req.lng, pp.lat, pp.lng) * 1000 <= v_req.radius_m
    )
    -- المنطقة: محافظة الكادر أو مدينته (أعمدة مفردة في المخطط الحقيقي)
    and (
      v_req.governorate is null
      or np.governorate is null
      or np.governorate = v_req.governorate
      or (v_req.city is not null and np.city = v_req.city)
    )
    -- مش متعرض عليه قبل كده في أي جولة
    and not exists (
      select 1 from public.booking_offers o
      where o.request_id = v_req.id and o.provider_id = np.user_id
    )
    -- فاضي في اليوم ده
    and not exists (
      select 1 from public.bookings b
      where b.nurse_id = np.user_id
        and b.visit_date = v_req.visit_date
        and b.status in ('pending', 'accepted', 'in_progress')
    )
  on conflict (request_id, provider_id) do nothing;

  get diagnostics v_offered = row_count;

  update public.booking_requests
     set accept_window_ends_at = now() + interval '2 minutes',
         updated_at = now()
   where id = v_req.id;

  insert into public.notifications (user_id, title, message, type, link)
  select o.provider_id,
         'طلب زيارة جديد',
         v_req.service_name || ' — ' || coalesce(v_req.district, v_req.city, v_req.governorate, 'منطقتك')
           || ' — ' || to_char(v_req.visit_time, 'HH24:MI'),
         'booking_request',
         v_req.id::text
  from public.booking_offers o
  where o.request_id = v_req.id and o.round = v_req.escalation_level + 1;

  return v_offered;
end;
$$;

revoke all on function public.offer_booking_request(uuid) from public, anon;
grant execute on function public.offer_booking_request(uuid) to authenticated;

-- ─────────────────────────────────────────────────── 6) المريض بيعمل طلب
create or replace function public.create_booking_request(
  p_service_id uuid,
  p_visit_date date,
  p_visit_time time,
  p_duration_hours numeric,
  p_patient_name text,
  p_patient_phone text,
  p_patient_address text,
  p_governorate text default null,
  p_city text default null,
  p_district text default null,
  p_lat double precision default null,
  p_lng double precision default null,
  p_notes text default null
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
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  if p_patient_address is null or length(trim(p_patient_address)) = 0 then
    raise exception 'address_required';
  end if;

  select * into v_service from public.services where id = p_service_id;
  if not found then
    raise exception 'service_not_found';
  end if;

  insert into public.booking_requests (
    patient_id, service_id, service_name, visit_date, visit_time,
    duration_hours, total_price, governorate, city, district, lat, lng
  ) values (
    v_uid, v_service.id, v_service.name_ar, p_visit_date, p_visit_time,
    v_hours, round(coalesce(v_service.base_price, 0) * v_hours, 2),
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

revoke all on function public.create_booking_request(uuid, date, time, numeric, text, text, text, text, text, text, double precision, double precision, text) from public, anon;
grant execute on function public.create_booking_request(uuid, date, time, numeric, text, text, text, text, text, text, double precision, double precision, text) to authenticated;

-- ─────────────────────────────────────────── 7) أول واحد يقبل بيكسب
-- الحجز بيتعمل بأعمدة bookings الحقيقية: service_type / start_time / end_time /
-- price / total_price / patient_notes. مفيش أي عمود جديد على bookings.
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
  v_booking_id uuid;
  v_end_time time;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;

  -- القفل على العرض ده هو اللي بيخلي أول واحد بس يكسب.
  select * into v_offer from public.booking_offers where id = p_offer_id for update;
  if not found then
    raise exception 'offer_not_found';
  end if;
  if v_offer.provider_id <> v_uid then
    raise exception 'not_your_offer';
  end if;
  if v_offer.status <> 'offered' then
    raise exception 'offer_%', v_offer.status;
  end if;

  select * into v_req from public.booking_requests where id = v_offer.request_id for update;
  if not found or v_req.status <> 'searching' then
    raise exception 'request_taken';
  end if;
  if v_req.accept_window_ends_at < now() then
    raise exception 'window_closed';
  end if;

  select * into v_det from public.booking_request_details where request_id = v_req.id;
  if not found then
    raise exception 'details_missing';
  end if;

  v_end_time := (v_req.visit_time + (v_req.duration_hours || ' hours')::interval)::time;

  insert into public.bookings (
    patient_id, nurse_id, service_type, visit_date, start_time, end_time,
    duration_hours, price, total_price, patient_address, governorate, city,
    patient_notes, status, patient_lat, patient_lng
  ) values (
    v_req.patient_id, v_uid, v_req.service_name, v_req.visit_date, v_req.visit_time, v_end_time,
    v_req.duration_hours, v_req.total_price, v_req.total_price, v_det.patient_address,
    v_req.governorate, v_req.city, v_det.notes, 'accepted', v_req.lat, v_req.lng
  ) returning id into v_booking_id;

  update public.booking_offers
     set status = 'accepted', responded_at = now()
   where id = p_offer_id;

  -- باقي العروض بتختفي فوراً.
  update public.booking_offers
     set status = 'expired', responded_at = now()
   where request_id = v_req.id and id <> p_offer_id and status = 'offered';

  update public.booking_requests
     set status = 'assigned', booking_id = v_booking_id, updated_at = now()
   where id = v_req.id;

  insert into public.notifications (user_id, title, message, type, link)
  values (
    v_req.patient_id,
    'تم قبول طلبك',
    'الكادر قبل الزيارة. تقدر تشوف بياناته وتتابع وصوله من الحجز.',
    'booking_accepted',
    v_booking_id::text
  );

  return v_booking_id;
end;
$$;

revoke all on function public.accept_booking_offer(uuid) from public, anon;
grant execute on function public.accept_booking_offer(uuid) to authenticated;

-- ─────────────────────────────────────────────────── 8) رفض العرض
create or replace function public.decline_booking_offer(p_offer_id uuid, p_reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_offer public.booking_offers%rowtype;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;

  select * into v_offer from public.booking_offers where id = p_offer_id for update;
  if not found then
    raise exception 'offer_not_found';
  end if;
  if v_offer.provider_id <> v_uid then
    raise exception 'not_your_offer';
  end if;
  if v_offer.status <> 'offered' then
    return;
  end if;

  update public.booking_offers
     set status = 'declined', responded_at = now()
   where id = p_offer_id;
end;
$$;

revoke all on function public.decline_booking_offer(uuid, text) from public, anon;
grant execute on function public.decline_booking_offer(uuid, text) to authenticated;

-- ─────────────────────── 9) النفض: توسيع الدايرة ثم الرفع للإدارة
-- idempotent. pg_cron بيناديها كل دقيقة، والتطبيق بيناديها كمان كاحتياط.
create or replace function public.tick_booking_requests()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  r record;
begin
  update public.booking_offers o
     set status = 'expired', responded_at = now()
   from public.booking_requests q
   where o.request_id = q.id
     and o.status = 'offered'
     and q.status = 'searching'
     and q.accept_window_ends_at < now();

  for r in
    select * from public.booking_requests
     where status = 'searching' and accept_window_ends_at < now()
     for update skip locked
  loop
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
     and (visit_date + visit_time) < now() - interval '30 minutes';
end;
$$;

revoke all on function public.tick_booking_requests() from public, anon;
grant execute on function public.tick_booking_requests() to authenticated;

-- ───────────────────────────────── 10) المريض يلغي طلبه قبل ما حد يقبل
create or replace function public.cancel_booking_request(p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  update public.booking_requests
     set status = 'cancelled', updated_at = now()
   where id = p_request_id and patient_id = v_uid and status = 'searching';
  if not found then
    raise exception 'cannot_cancel';
  end if;

  update public.booking_offers
     set status = 'withdrawn', responded_at = now()
   where request_id = p_request_id and status = 'offered';
end;
$$;

revoke all on function public.cancel_booking_request(uuid) from public, anon;
grant execute on function public.cancel_booking_request(uuid) to authenticated;

-- ملاحظات تشغيل:
-- • الطلب بيتوزع على الكادر اللي مسجل تواجد خلال آخر 3 دقايق (نبضة كل دقيقة). لو محدش متاح
--   بيدخل في جولات التوسيع، وبعدها بيترفع للإدارة — مش بيضيع.
-- • العنوان والموبايل في booking_request_details: المريض والإدارة بس. الكادر
--   بيشوف الحي والمحافظة، والعنوان الكامل بيوصله بعد القبول لأنه بقى في bookings،
--   والموبايل بيجي من booking_contact(p_booking_id) اللي بيسمح للكادر المسند بس.
-- • pg_cron: select cron.schedule('tick-requests', '* * * * *', 'select public.tick_booking_requests()');
