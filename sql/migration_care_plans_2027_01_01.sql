-- ════════════════════════════════════════════════════════════════════════════
-- رعاية | خطط الرعاية والباقات — النسخة المعدّلة بعد المراجعة
-- إضافة فقط. الخطة بتولّد زيارات عادية عبر create_booking_request_as.
-- ════════════════════════════════════════════════════════════════════════════
--
-- قرارات مثبتة هنا (اقرأها قبل أي تعديل):
--
-- 1) التقريب في المبالغ: بنقرّب لتحت (floor) لخانتين عشريتين. الباقي أقل من
--    قرش واحد لكل خطة ويفضل للمنصة. السبب إن التقريب لفوق ممكن يخلّي مجموع
--    الاسترداد يتعدى المدفوع، وساعتها admin_record_plan_refund هيرفض — يعني
--    رقم يتقال للمريض ومش قابل للدفع. floor يضمن إن الرقم اللي بيتقال هو
--    الرقم اللي ممكن يتدفع.
--
-- 2) الخطة مش بتتفعّل بالإنشاء. create_care_plan بتعملها 'draft' بـ paid_total = 0،
--    والتفعيل بيحصل بـ activate_care_plan بعد ما الدفع يتأكد، وهي اللي بتكتب
--    paid_total و payer_id. قبل كده materialize_care_plans مش بتلمسها،
--    فالخطة اللي محدش دفعها مش بتولّد زيارات.
--
-- 3) المريض مابيعدّلش صف الخطة بنفسه خالص (مفيش سياسة UPDATE للمريض).
--    الإلغاء بس من cancel_care_plan، عشان paid_total و visits_total
--    ميقدروش يتغيّروا قبل حساب الاسترداد.
--
-- 4) الاسترداد بيتكتب في مكان واحد: admin_record_plan_refund بنفس حراسات
--    admin_record_refund (سقف المدفوع، منع التكرار، 10 دقايق). cancel_care_plan
--    بتحسب refund_due وتخزّنه؛ الرقم اللي بيتقال للمريض هو نفسه اللي الدالة
--    هتقبله.
-- ════════════════════════════════════════════════════════════════════════════

-- ─────────────────────────── 1) إعدادات الخصم ───────────────────────────
create table if not exists public.care_plan_settings (
  id int primary key default 1 check (id = 1),
  free_visit_every int not null default 8 check (free_visit_every >= 0 and free_visit_every <= 50),
  discount_percent numeric(5,2) not null default 0 check (discount_percent >= 0 and discount_percent <= 50),
  updated_at timestamptz not null default now()
);
insert into public.care_plan_settings (id) values (1) on conflict (id) do nothing;

alter table public.care_plan_settings enable row level security;

drop policy if exists care_plan_settings_read on public.care_plan_settings;
create policy care_plan_settings_read on public.care_plan_settings for select to authenticated using (true);

drop policy if exists care_plan_settings_admin on public.care_plan_settings;
create policy care_plan_settings_admin on public.care_plan_settings for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

revoke all on public.care_plan_settings from anon;
grant select on public.care_plan_settings to authenticated;

-- ─────────────────────────────────── 2) الخطة ───────────────────────────────────
create table if not exists public.care_plans (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null references public.profiles(id) on delete cascade,
  created_by uuid references public.profiles(id) on delete set null,
  payer_id uuid references public.profiles(id) on delete set null,
  service_id uuid references public.services(id) on delete set null,
  service_name text not null,
  visits_total int not null check (visits_total between 2 and 60),
  price_per_visit numeric(10,2) not null check (price_per_visit >= 100),
  paid_total numeric(10,2) not null default 0 check (paid_total >= 0),
  refund_due numeric(10,2) not null default 0 check (refund_due >= 0),
  refunded_total numeric(10,2) not null default 0 check (refunded_total >= 0),
  currency text not null default 'EGP',
  duration_hours numeric(4,2) not null default 1.0,
  status text not null default 'draft'
    check (status in ('draft', 'active', 'completed', 'cancelled', 'expired')),
  start_date date not null,
  end_date date not null,
  extended_until date,
  governorate text,
  city text,
  district text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists care_plans_patient_idx on public.care_plans (patient_id, status);

alter table public.care_plans enable row level security;

drop policy if exists care_plans_read on public.care_plans;
create policy care_plans_read on public.care_plans for select to authenticated using (
  patient_id = auth.uid()
  or public.is_admin()
  or patient_id = any(public.care_patient_ids())
);

-- مفيش سياسة UPDATE للمريض: التعديل بس من الدوال (cancel) أو الإدارة.
drop policy if exists care_plans_write on public.care_plans;
create policy care_plans_admin_write on public.care_plans for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

revoke all on public.care_plans from anon;

create table if not exists public.care_plan_visits (
  id uuid primary key default gen_random_uuid(),
  plan_id uuid not null references public.care_plans(id) on delete cascade,
  visit_date date not null,
  visit_time time not null,
  request_id uuid references public.booking_requests(id) on delete set null,
  booking_id uuid references public.bookings(id) on delete set null,
  status text not null default 'planned'
    check (status in ('planned', 'requested', 'booked', 'done', 'cancelled', 'missed')),
  last_error text,
  attempts int not null default 0,
  created_at timestamptz not null default now(),
  unique (plan_id, visit_date, visit_time)
);
create index if not exists care_plan_visits_due_idx on public.care_plan_visits (status, visit_date);

alter table public.care_plan_visits enable row level security;

drop policy if exists care_plan_visits_read on public.care_plan_visits;
create policy care_plan_visits_read on public.care_plan_visits for select to authenticated using (
  public.is_admin()
  or exists (
    select 1 from public.care_plans p
    where p.id = plan_id
      and (p.patient_id = auth.uid() or p.patient_id = any(public.care_patient_ids()))
  )
);

revoke all on public.care_plan_visits from anon;

-- ─────────────────────────── 3) سعر الباقة ───────────────────────────
create or replace function public.care_plan_price(p_visits int, p_price_per_visit numeric)
returns table (total numeric, free_visits int)
language plpgsql stable security definer set search_path = public
as $$
declare
  v_free int := 0;
  v_pct numeric := 0;
  v_by_free numeric;
  v_by_pct numeric;
begin
  select free_visit_every, discount_percent into v_free, v_pct
  from public.care_plan_settings where id = 1;

  if v_free is null or v_free = 0 then
    v_by_free := p_price_per_visit * p_visits;
  else
    v_by_free := p_price_per_visit * greatest(p_visits - (p_visits / v_free), 0);
  end if;

  v_by_pct := p_price_per_visit * p_visits * (1 - coalesce(v_pct, 0) / 100.0);

  return query
    select round(least(v_by_free, v_by_pct), 2),
           (case when v_free is null or v_free = 0 then 0 else p_visits / v_free end);
end;
$$;

revoke all on function public.care_plan_price(int, numeric) from public, anon;
grant execute on function public.care_plan_price(int, numeric) to authenticated;

-- ─────────────────────── 4) إنشاء خطة (draft، من غير فلوس) ───────────────────────
create or replace function public.create_care_plan(
  p_service_id uuid,
  p_visits_total int,
  p_price_per_visit numeric,
  p_duration_hours numeric,
  p_start_date date,
  p_dates date[],
  p_times time[],
  p_governorate text default null,
  p_city text default null,
  p_district text default null
) returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_service public.services%rowtype;
  v_id uuid;
  v_price record;
  i int;
begin
  if v_uid is null then raise exception 'not_authenticated'; end if;
  if p_price_per_visit is null or p_price_per_visit < 100 then raise exception 'price_below_minimum'; end if;
  if p_visits_total is null or p_visits_total < 2 then raise exception 'invalid_visits'; end if;
  if array_length(p_dates, 1) is null or array_length(p_dates, 1) <> p_visits_total then
    raise exception 'dates_count_mismatch';
  end if;
  if p_start_date < (now() at time zone 'Africa/Cairo')::date then
    raise exception 'start_date_in_past';
  end if;

  select * into v_service from public.services where id = p_service_id;
  if not found then raise exception 'service_not_found'; end if;

  select * into v_price from public.care_plan_price(p_visits_total, p_price_per_visit);

  insert into public.care_plans (
    patient_id, created_by, service_id, service_name, visits_total, price_per_visit,
    paid_total, duration_hours, status, start_date, end_date,
    governorate, city, district
  ) values (
    v_uid, v_uid, v_service.id, v_service.name_ar, p_visits_total, p_price_per_visit,
    0, greatest(coalesce(p_duration_hours, 1), 0.5), 'draft',
    p_start_date, (select max(d) from unnest(p_dates) d),
    p_governorate, p_city, p_district
  ) returning id into v_id;

  for i in 1..p_visits_total loop
    insert into public.care_plan_visits (plan_id, visit_date, visit_time)
    values (v_id, p_dates[i], coalesce(p_times[i], p_times[1], time '10:00'));
  end loop;

  return v_id;
end;
$$;

revoke all on function public.create_care_plan(uuid, int, numeric, numeric, date, date[], time[], text, text, text) from public, anon;
grant execute on function public.create_care_plan(uuid, int, numeric, numeric, date, date[], time[], text, text, text) to authenticated;

-- ─────────── 5) التفعيل بعد تأكيد الدفع: هنا بس بتتكتب الفلوس ───────────
create or replace function public.activate_care_plan(
  p_plan_id uuid,
  p_paid_total numeric,
  p_payer_id uuid default null
) returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_plan public.care_plans%rowtype;
  v_expected numeric;
begin
  if not public.is_admin() then raise exception 'not_allowed'; end if;
  if p_paid_total is null or p_paid_total <= 0 then raise exception 'invalid_amount'; end if;

  select * into v_plan from public.care_plans where id = p_plan_id for update;
  if not found then raise exception 'plan_not_found'; end if;
  if v_plan.status <> 'draft' then raise exception 'plan_%', v_plan.status; end if;

  select total into v_expected from public.care_plan_price(v_plan.visits_total, v_plan.price_per_visit);
  if p_paid_total > coalesce(v_expected, 0) + 0.009 then
    raise exception 'amount_above_plan_price';
  end if;

  update public.care_plans
     set paid_total = round(p_paid_total, 2),
         payer_id = coalesce(p_payer_id, created_by, patient_id),
         status = 'active',
         updated_at = now()
   where id = p_plan_id;
end;
$$;

revoke all on function public.activate_care_plan(uuid, numeric, uuid) from public, anon;
grant execute on function public.activate_care_plan(uuid, numeric, uuid) to authenticated;

-- ─────────── 6) توليد الطلبات: 24 ساعة قبل كل زيارة (pg_cron) ───────────
create or replace function public.materialize_care_plans()
returns int
language plpgsql security definer set search_path = public
as $$
declare
  r record;
  v_det record;
  v_request uuid;
  v_created int := 0;
begin
  for r in
    select v.id, v.plan_id, v.visit_date, v.visit_time,
           p.patient_id, p.service_id, p.price_per_visit, p.duration_hours,
           p.governorate, p.city, p.paid_total
    from public.care_plan_visits v
    join public.care_plans p on p.id = v.plan_id
    where v.status = 'planned'
      and p.status = 'active'
      and p.paid_total > 0
      and (v.visit_date + v.visit_time) between now() and now() + interval '24 hours'
    for update of v skip locked
  loop
    select full_name, phone, address into v_det
    from public.profiles where id = r.patient_id;

    begin
      -- المريض بيتمرر صريح: الدالة دي بتشتغل من cron من غير JWT.
      v_request := public.create_booking_request_as(
        r.patient_id, r.service_id, r.visit_date, r.visit_time, r.duration_hours,
        r.price_per_visit, coalesce(v_det.full_name, 'مريض'), coalesce(v_det.phone, ''),
        coalesce(v_det.address, '—'), r.governorate, r.city, null, null, null, null, false);

      update public.care_plan_visits
         set request_id = v_request, status = 'requested', last_error = null,
             attempts = attempts + 1
       where id = r.id;

      v_created := v_created + 1;
    exception when others then
      -- مش بنبلع الخطأ: بنسجّله على الزيارة ونحاول تاني في الدورة الجاية.
      update public.care_plan_visits
         set last_error = left(sqlerrm, 500), attempts = attempts + 1,
             status = case when attempts >= 3 then 'missed' else 'planned' end
       where id = r.id;
    end;
  end loop;

  return v_created;
end;
$$;

revoke all on function public.materialize_care_plans() from public, anon, authenticated;

-- ─────────── 7) إلغاء الخطة: refund_due بنسبة المدفوع (floor) ───────────
create or replace function public.cancel_care_plan(p_plan_id uuid, p_reason text default null)
returns numeric
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_plan public.care_plans%rowtype;
  v_done int;
  v_refund numeric;
begin
  if v_uid is null then raise exception 'not_authenticated'; end if;

  select * into v_plan from public.care_plans where id = p_plan_id for update;
  if not found then raise exception 'plan_not_found'; end if;
  if v_plan.patient_id <> v_uid and not public.is_admin() then raise exception 'not_allowed'; end if;
  if v_plan.status <> 'active' then raise exception 'plan_%', v_plan.status; end if;

  select count(*) into v_done from public.care_plan_visits
   where plan_id = p_plan_id and status = 'done';

  -- floor: الباقي أقل من قرش ويفضل للمنصة، عشان مجموع الاسترداد ما يعديش المدفوع.
  v_refund := floor(v_plan.paid_total * (v_plan.visits_total - v_done) / v_plan.visits_total * 100) / 100;

  update public.care_plan_visits
     set status = 'cancelled'
   where plan_id = p_plan_id and status in ('planned', 'requested');

  update public.care_plans
     set status = 'cancelled', refund_due = v_refund, updated_at = now()
   where id = p_plan_id;

  if v_refund > 0 then
    insert into public.notifications (user_id, title, message, type, link)
    values (v_plan.patient_id, 'تم إلغاء الخطة',
            'المتبقي ' || v_refund::text || ' ج.م هيرجع لك خلال 48 ساعة.',
            'plan_cancelled', p_plan_id::text);
  end if;

  return v_refund;
end;
$$;

revoke all on function public.cancel_care_plan(uuid, text) from public, anon;
grant execute on function public.cancel_care_plan(uuid, text) to authenticated;

-- ─────── 8) الزيارات غير المستخدمة: تمديد 30 يوم، وبعدها استرداد ───────
create or replace function public.expire_unused_care_plans()
returns int
language plpgsql security definer set search_path = public
as $$
declare
  r record;
  v_remaining int;
  v_refund numeric;
  v_n int := 0;
begin
  for r in
    select * from public.care_plans
     where status = 'active'
       and end_date < current_date
       and (extended_until is null or extended_until < current_date)
     for update skip locked
  loop
    select count(*) into v_remaining from public.care_plan_visits
     where plan_id = r.id and status = 'planned';

    if v_remaining = 0 then
      update public.care_plans set status = 'completed', updated_at = now() where id = r.id;
      continue;
    end if;

    if r.extended_until is null then
      update public.care_plans
         set extended_until = current_date + 30, updated_at = now()
       where id = r.id;
      insert into public.notifications (user_id, title, message, type, link)
      values (r.patient_id, 'عندك زيارات متبقية في خطتك',
              'مدّدنا الخطة 30 يوم عشان تستخدم ' || v_remaining || ' زيارة متبقية.',
              'plan_extended', r.id::text);
      continue;
    end if;

    v_refund := floor(r.paid_total * v_remaining / r.visits_total * 100) / 100;
    update public.care_plans
       set status = 'expired', refund_due = v_refund, updated_at = now()
     where id = r.id;
    update public.care_plan_visits set status = 'cancelled'
      where plan_id = r.id and status = 'planned';

    insert into public.notifications (user_id, title, message, type, link)
    values (r.patient_id, 'خطتك خلصت',
            'الزيارات المتبقية اتحولت لاسترداد ' || v_refund::text || ' ج.م.',
            'plan_expired', r.id::text);
    v_n := v_n + 1;
  end loop;

  return v_n;
end;
$$;

revoke all on function public.expire_unused_care_plans() from public, anon, authenticated;

-- ─────── 9) الاسترداد: نفس حراسات admin_record_refund، بس للخطة ───────
create or replace function public.admin_record_plan_refund(
  p_plan_id uuid,
  p_amount numeric,
  p_method text default null,
  p_reason text default null,
  p_receipt_path text default null
) returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_plan public.care_plans%rowtype;
  v_id uuid;
  v_payer uuid;
  v_new_total numeric;
  v_due numeric;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  if not public.is_admin() then raise exception 'not_allowed'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'invalid_amount'; end if;

  select * into v_plan from public.care_plans where id = p_plan_id for update;
  if not found then raise exception 'plan_not_found'; end if;
  if v_plan.paid_total <= 0 then raise exception 'no_payment_to_refund'; end if;

  if v_plan.refunded_total + p_amount > v_plan.paid_total + 0.009 then
    raise exception 'refund_exceeds_paid';
  end if;

  if exists (
    select 1 from public.financial_transactions
     where type in ('refund', 'patient_refund')
       and status in ('approved', 'completed', 'pending_review')
       and patient_id = v_plan.patient_id
       and amount = p_amount
       and notes like '%plan:' || p_plan_id::text || '%'
       and created_at > now() - interval '10 minutes'
  ) then
    raise exception 'duplicate_refund';
  end if;

  v_payer := coalesce(v_plan.payer_id, v_plan.patient_id);
  v_new_total := round(v_plan.refunded_total + p_amount, 2);
  v_due := greatest(round(v_plan.refund_due - p_amount, 2), 0);

  insert into public.financial_transactions
    (booking_id, patient_id, user_id, type, amount, status, payment_method, receipt_path, notes, reviewed_by, reviewed_at)
  values
    (null, v_plan.patient_id, v_payer, 'refund', p_amount, 'approved', p_method, p_receipt_path,
     'plan:' || p_plan_id::text || coalesce(' — ' || p_reason, ''), auth.uid(), now())
  returning id into v_id;

  update public.care_plans
     set refunded_total = v_new_total, refund_due = v_due, updated_at = now()
   where id = p_plan_id;

  insert into public.notifications (user_id, title, message, type, link)
  values (v_payer, 'تم استرداد مبلغ',
    'تم تسجيل استرداد ' || p_amount::text || ' ج.م على خطتك. بيرجع لحسابك حسب وسيلة الدفع.',
    'payment', '/pages/patient-dashboard.html');

  insert into public.admin_audit_logs (admin_id, action, target_user_id, entity_type, entity_id, details, notes)
  values (auth.uid(), 'plan_refund_recorded', v_plan.patient_id, 'care_plans', p_plan_id::text,
    jsonb_build_object('amount', p_amount, 'method', p_method, 'reason', p_reason,
                       'paid_total', v_plan.paid_total, 'refunded_total', v_new_total, 'refund_due', v_due),
    'تسجيل استرداد خطة');

  return jsonb_build_object(
    'success', true, 'transaction_id', v_id, 'amount', p_amount,
    'paid_total', v_plan.paid_total, 'refunded_total', v_new_total, 'refund_due', v_due
  );
end;
$$;

revoke all on function public.admin_record_plan_refund(uuid, numeric, text, text, text) from public, anon;
grant execute on function public.admin_record_plan_refund(uuid, numeric, text, text, text) to authenticated;

-- ─────────────────────────────── 10) الجدولة ───────────────────────────────
select cron.unschedule(jobid) from cron.job where jobname in ('care-plan-tick', 'care-plan-expiry');
select cron.schedule('care-plan-tick', '* * * * *', 'select public.materialize_care_plans();');
select cron.schedule('care-plan-expiry', '0 2 * * *', 'select public.expire_unused_care_plans();');
