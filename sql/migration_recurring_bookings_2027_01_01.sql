-- ════════════════════════════════════════════════════════════════════════════
-- Recurring bookings (standing weekly visits).
-- Additive: three new tables, three new functions, nothing existing touched.
--
-- Applied with five technical fixes over the file the app agent sent:
--   1) requests are created for the SCHEDULE'S patient, not for auth.uid().
--      Under pg_cron there is no JWT, so the original would have raised
--      not_authenticated on every run and burned every occurrence; called by a
--      client it would have booked the caller as the patient.
--   2) the due window compares Cairo wall-clock to now() (at time zone).
--   3) the window iterates today AND tomorrow, so a 09:00 visit tomorrow is
--      created 24 hours ahead instead of at midnight on the day.
--   4) occurrences carry an attempt counter: a transient failure retries up to
--      three times before the patient is told it failed.
--   5) cancelling a schedule withdraws accepted offers too, and cancels every
--      future visit that has not started, accepted ones included.
--
-- DECISION (product, not accident): recurring requests match on governorate and
-- city, not on distance. They carry no coordinates on purpose — a standing weekly
-- booking is planned in advance, the patient is not asking for whoever is nearest
-- right now, and a nurse taking a regular Tuesday visit commits to a schedule,
-- not to a radius. The one-off flow keeps its radius.
-- ════════════════════════════════════════════════════════════════════════════

create table if not exists public.recurring_bookings (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null references public.profiles(id) on delete cascade,
  service_id uuid references public.services(id) on delete set null,
  service_name text not null,
  days_of_week int[] not null,
  visit_time time not null,
  duration_hours numeric(4,2) not null default 1.0,
  offered_price numeric(10,2) not null,
  governorate text,
  city text,
  district text,
  start_date date not null default current_date,
  end_date date,
  status text not null default 'active'
    check (status in ('active', 'paused', 'cancelled')),
  auto_accept_first boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint recurring_min_price check (offered_price >= 100),
  constraint recurring_days_valid check (
    array_length(days_of_week, 1) between 1 and 7
    and days_of_week <@ array[0,1,2,3,4,5,6]
  )
);
create index if not exists recurring_bookings_patient_idx
  on public.recurring_bookings (patient_id, status);

alter table public.recurring_bookings enable row level security;

drop policy if exists recurring_bookings_own on public.recurring_bookings;
create policy recurring_bookings_own on public.recurring_bookings for all to authenticated
  using (patient_id = auth.uid() or public.is_admin())
  with check (patient_id = auth.uid());

create table if not exists public.recurring_booking_details (
  recurring_id uuid primary key references public.recurring_bookings(id) on delete cascade,
  patient_name text,
  patient_phone text,
  patient_address text not null,
  notes text
);

alter table public.recurring_booking_details enable row level security;

drop policy if exists recurring_booking_details_own on public.recurring_booking_details;
create policy recurring_booking_details_own on public.recurring_booking_details for select to authenticated using (
  public.is_admin()
  or exists (
    select 1 from public.recurring_bookings r
    where r.id = public.recurring_booking_details.recurring_id and r.patient_id = auth.uid()
  )
);

create table if not exists public.recurring_occurrences (
  id uuid primary key default gen_random_uuid(),
  recurring_id uuid not null references public.recurring_bookings(id) on delete cascade,
  visit_date date not null,
  request_id uuid references public.booking_requests(id) on delete set null,
  attempts int not null default 0,
  last_error text,
  created_at timestamptz not null default now(),
  unique (recurring_id, visit_date)
);
alter table public.recurring_occurrences add column if not exists attempts int not null default 0;
alter table public.recurring_occurrences add column if not exists last_error text;
create index if not exists recurring_occurrences_date_idx
  on public.recurring_occurrences (visit_date);

alter table public.recurring_occurrences enable row level security;

drop policy if exists recurring_occurrences_read on public.recurring_occurrences;
create policy recurring_occurrences_read on public.recurring_occurrences for select to authenticated using (
  public.is_admin()
  or exists (
    select 1 from public.recurring_bookings r
    where r.id = public.recurring_occurrences.recurring_id and r.patient_id = auth.uid()
  )
);

-- ─────────────────────────────── the request, for an explicit patient ────────
-- Same body as create_booking_request but the patient is passed in, so the
-- scheduler can act for a patient while running without a JWT.
create or replace function public.create_booking_request_as(
  p_patient_id uuid,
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
  v_service public.services%rowtype;
  v_id uuid;
  v_hours numeric(4,2) := greatest(coalesce(p_duration_hours, 1), 0.5);
  v_reference numeric(10,2);
begin
  if p_patient_id is null then
    raise exception 'not_authenticated';
  end if;
  if p_patient_address is null or length(trim(p_patient_address)) = 0 then
    raise exception 'address_required';
  end if;
  if p_offered_price is null or p_offered_price < 100 then
    raise exception 'price_below_minimum';
  end if;

  select * into v_service from public.services where id = p_service_id;
  if not found then
    raise exception 'service_not_found';
  end if;

  v_reference := round(coalesce(v_service.base_price, 0) * v_hours, 2);
  if v_reference > 0 and p_offered_price > v_reference * 4 then
    raise exception 'price_above_maximum:%', v_reference * 4;
  end if;

  insert into public.booking_requests (
    patient_id, service_id, service_name, visit_date, visit_time,
    duration_hours, total_price, reference_price, auto_accept_first,
    governorate, city, district, lat, lng
  ) values (
    p_patient_id, v_service.id, v_service.name_ar, p_visit_date, p_visit_time,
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

-- internal only: the public entry point passes auth.uid()
revoke all on function public.create_booking_request_as(
  uuid, uuid, date, time, numeric, numeric, text, text, text, text, text, text,
  double precision, double precision, text, boolean) from public, anon, authenticated;

-- ───────────────────────────────── creating a schedule from the app ─────────
create or replace function public.create_recurring_booking(
  p_service_id uuid,
  p_days_of_week int[],
  p_visit_time time,
  p_duration_hours numeric,
  p_offered_price numeric,
  p_patient_name text,
  p_patient_phone text,
  p_patient_address text,
  p_governorate text default null,
  p_city text default null,
  p_district text default null,
  p_start_date date default null,
  p_end_date date default null,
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
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  if p_offered_price is null or p_offered_price < 100 then
    raise exception 'price_below_minimum';
  end if;
  if p_days_of_week is null or array_length(p_days_of_week, 1) is null then
    raise exception 'days_required';
  end if;
  if p_patient_address is null or length(trim(p_patient_address)) = 0 then
    raise exception 'address_required';
  end if;

  select * into v_service from public.services where id = p_service_id;
  if not found then
    raise exception 'service_not_found';
  end if;

  insert into public.recurring_bookings (
    patient_id, service_id, service_name, days_of_week, visit_time, duration_hours,
    offered_price, governorate, city, district, start_date, end_date,
    auto_accept_first
  ) values (
    v_uid, v_service.id, v_service.name_ar, p_days_of_week, p_visit_time,
    greatest(coalesce(p_duration_hours, 1), 0.5), round(p_offered_price, 2),
    p_governorate, p_city, p_district,
    coalesce(p_start_date, current_date), p_end_date,
    coalesce(p_auto_accept_first, false)
  ) returning id into v_id;

  insert into public.recurring_booking_details (
    recurring_id, patient_name, patient_phone, patient_address, notes
  ) values (
    v_id, p_patient_name, p_patient_phone, p_patient_address, p_notes
  );

  return v_id;
end;
$$;

revoke all on function public.create_recurring_booking(
  uuid, int[], time, numeric, numeric, text, text, text, text, text, text, date, date, text, boolean) from public, anon;
grant execute on function public.create_recurring_booking(
  uuid, int[], time, numeric, numeric, text, text, text, text, text, text, date, date, text, boolean) to authenticated;

-- ─────────────────────── turning due visits into matching requests ──────────
create or replace function public.materialize_recurring_bookings()
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  r record;
  v_request_id uuid;
  v_created int := 0;
  v_occ_id uuid;
  v_attempts int;
begin
  for r in
    select rb.*, rd.patient_name, rd.patient_phone, rd.patient_address, rd.notes,
           d::date as due_date
      from public.recurring_bookings rb
      join public.recurring_booking_details rd on rd.recurring_id = rb.id
      cross join generate_series(current_date, current_date + 1, interval '1 day') d
     where rb.status = 'active'
       and (rb.end_date is null or rb.end_date >= d::date)
       and rb.start_date <= d::date
       and extract(dow from d)::int = any(rb.days_of_week)
       -- Cairo wall-clock, not UTC
       and (d::date + rb.visit_time) at time zone 'Africa/Cairo'
             between now() and now() + interval '24 hours'
     order by d::date, rb.id
  loop
    -- claim the occurrence: either new, or a previous failure still under the cap
    insert into public.recurring_occurrences (recurring_id, visit_date)
    values (r.id, r.due_date)
    on conflict (recurring_id, visit_date) do nothing;

    update public.recurring_occurrences o
       set attempts = o.attempts + 1
     where o.recurring_id = r.id
       and o.visit_date = r.due_date
       and o.request_id is null
       and o.attempts < 3
    returning o.id, o.attempts into v_occ_id, v_attempts;

    if v_occ_id is null then
      continue;   -- already done, or out of retries
    end if;

    begin
      v_request_id := public.create_booking_request_as(
        r.patient_id, r.service_id, r.due_date, r.visit_time, r.duration_hours,
        r.offered_price, r.patient_name, r.patient_phone, r.patient_address,
        r.governorate, r.city, r.district, null, null, r.notes, r.auto_accept_first);

      update public.recurring_occurrences
         set request_id = v_request_id, last_error = null
       where id = v_occ_id;

      v_created := v_created + 1;
    exception when others then
      update public.recurring_occurrences
         set last_error = left(sqlerrm, 300)
       where id = v_occ_id;

      -- tell the patient only once we have given up
      if v_attempts >= 3 then
        insert into public.notifications (user_id, title, message, type, link)
        values (r.patient_id, 'زيارة متكررة ماتعملتش',
                'زيارة ' || r.due_date::text || ' من جدولك المتكرر ماتعملتش بعد 3 محاولات. راجع السعر أو الخدمة.',
                'recurring_failed', r.id::text);
      end if;
    end;
  end loop;

  return v_created;
end;
$$;

revoke all on function public.materialize_recurring_bookings() from public, anon;
grant execute on function public.materialize_recurring_bookings() to authenticated;

-- ─────────────────────────── pause / cancel a schedule ──────────────────────
create or replace function public.set_recurring_status(p_recurring_id uuid, p_status text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_patient uuid;
  r record;
begin
  if p_status not in ('active', 'paused', 'cancelled') then
    raise exception 'bad_status';
  end if;

  update public.recurring_bookings
     set status = p_status, updated_at = now()
   where id = p_recurring_id and (patient_id = v_uid or public.is_admin())
   returning patient_id into v_patient;
  if v_patient is null then
    raise exception 'not_your_recurring';
  end if;

  if p_status <> 'cancelled' then
    return;
  end if;

  -- every future visit that has not started, accepted ones included
  for r in
    select q.id as request_id, q.booking_id, q.status as req_status,
           b.id as b_id, b.status as b_status, b.payment_status, b.nurse_id, b.visit_date, b.start_time
      from public.recurring_occurrences o
      join public.booking_requests q on q.id = o.request_id
      left join public.bookings b on b.id = q.booking_id
     where o.recurring_id = p_recurring_id
       and q.status in ('searching', 'assigned')
       and (q.visit_date + q.visit_time) at time zone 'Africa/Cairo' > now()
  loop
    -- the visit itself, if it already became a booking that has not started
    if r.b_id is not null and r.b_status in ('pending', 'accepted') then
      update public.bookings
         set status = 'cancelled',
             updated_at = now(),
             refund_owed = case when payment_status in ('paid', 'approved', 'pending_review')
                                then true else refund_owed end,
             refund_note = case when payment_status in ('paid', 'approved', 'pending_review')
                                then 'الجدول المتكرر اتلغى — المبلغ محتاج رد' else refund_note end
       where id = r.b_id;

      if r.nurse_id is not null then
        insert into public.notifications (user_id, title, message, type, link)
        select np.user_id, 'جدول متكرر اتلغى',
               'المريض لغى الجدول المتكرر، فالزيارة يوم ' || r.visit_date::text || ' اتلغت.',
               'recurring_cancelled', r.b_id::text
          from public.nurse_profiles np where np.id = r.nurse_id;
      end if;
    end if;

    update public.booking_requests
       set status = 'cancelled', updated_at = now()
     where id = r.request_id;

    update public.booking_offers
       set status = 'withdrawn', responded_at = now()
     where request_id = r.request_id and status in ('offered', 'accepted');
  end loop;
end;
$$;

revoke all on function public.set_recurring_status(uuid, text) from public, anon;
grant execute on function public.set_recurring_status(uuid, text) to authenticated;
