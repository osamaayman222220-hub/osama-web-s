-- ════════════════════════════════════════════════════════════════════════════
-- رعاية | دفعة 1: إلغاء الكادر بعد القبول، إسناد الإدارة، إعادة الإسناد
-- إضافة فقط: جدول أحداث الكادر (سجل سمعة) + أربع دوال. مفيش أي عقوبة هنا.
-- ════════════════════════════════════════════════════════════════════════════
--
-- ما تفترضه هذه الهجرة، ولماذا (اقرأه قبل أي تعديل):
--
-- 1) «حجز العمولة» (commission reservation) غير مخزّن في nurse_wallets وقت القبول.
--    المحفظة بتتغيّر فقط عند اكتمال الزيارة (record_booking_commission / record_visit_commission).
--    الحجز المحسوب هو مجموع عمولات الحجوزات status in ('accepted','in_progress')
--    و commission_recorded = false، وبيتحسب لحظياً في protect_booking_updates
--    عند فحص سقف الـ 500 جنيه. يعني: تغيير nurse_id أو إلغاء الحجز بيحرّر
--    الحجز القديم ويثقل الجديد تلقائياً — مفيش مبلغ يتخصم أو يتضاف يدوياً.
--    عشان كده إعادة الإسناد بتعيد فحص سقف الـ 500 على الكادر الجديد بدل ما
--    تكتب أرقام في المحفظة.
--
-- 2) «عدم الحضور» مش هنا. الجدول absence_reports موجود بالفعل مع
--    trg_enforce_absence_rules (المريض صاحب الحجز فقط، الحجز لازم accepted،
--    البلاغ بعد 90 دقيقة من موعد الزيارة) وسياسات RLS. provider_events
--    بيسجل قبول/إلغاء بعد القبول/إعادة إسناد/اكتمال فقط — مش no_show.
--    العدّ للسمعة بيعدّ صفوف absence_reports اللي الإدارة أكدتها
--    (admin_action not null و <> 'dismissed') — مش بلاغات المرضى الخام.
--
-- 3) bookings.nurse_id و absence_reports.nurse_id يشاوروا على nurse_profiles.id،
--    مش على user id. كل دالة هنا بتحوّل الـ user id عبر nurse_profiles.
--
-- 4) bookings.updated_at مش بيتلمس هنا: protect_booking_updates بيرفض تغييره
--    من غير تغيير الحالة، وبيضبطه هو نفسه لما الحالة تتغير.
--
-- أكواد الرفض اللي بترجع للتطبيق (نصوص نظيفة، مش أخطاء قيود):
--   not_authenticated, not_allowed, not_your_booking, reason_required,
--   booking_not_found, request_not_found, details_missing, service_not_found,
--   cannot_cancel_<status>, cannot_reassign_<status>, request_<status>,
--   provider_not_available, provider_debt_limit, booking_not_accepted,
--   too_early_to_report, not_a_nurse_booking, price_below_minimum
-- ════════════════════════════════════════════════════════════════════════════

-- ─────────────────── 1) أحداث الكادر: سجل سمعة، مفيش عقوبة ───────────────────
create table if not exists public.provider_events (
  id uuid primary key default gen_random_uuid(),
  provider_id uuid not null references public.profiles(id) on delete cascade,
  booking_id uuid references public.bookings(id) on delete set null,
  kind text not null check (kind in ('accepted', 'cancelled_after_accept', 'completed', 'reassigned')),
  reason text,
  created_at timestamptz not null default now()
);
create index if not exists provider_events_provider_idx
  on public.provider_events (provider_id, kind, created_at desc);
create index if not exists provider_events_booking_idx
  on public.provider_events (booking_id);

alter table public.provider_events enable row level security;

drop policy if exists provider_events_read on public.provider_events;
create policy provider_events_read on public.provider_events for select
  using (provider_id = auth.uid() or public.is_admin());

-- ─────────── 2) الكادر يلغي بعد القبول: الزيارة بترجع للبحث ───────────
create or replace function public.cancel_booking_as_provider(
  p_booking_id uuid,
  p_reason text
) returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_b public.bookings%rowtype;
  v_np_id uuid;
  v_patient public.profiles%rowtype;
  v_service_id uuid;
  v_district text;
  v_request_id uuid;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  if p_reason is null or length(btrim(p_reason)) < 3 then
    raise exception 'reason_required';
  end if;

  -- bookings.nurse_id references nurse_profiles.id, not the user id.
  select id into v_np_id from public.nurse_profiles where user_id = v_uid;

  select * into v_b from public.bookings where id = p_booking_id for update;
  if not found then
    raise exception 'booking_not_found';
  end if;
  if v_np_id is null or v_b.nurse_id is distinct from v_np_id then
    raise exception 'not_your_booking';
  end if;
  if v_b.status not in ('pending', 'accepted') then
    raise exception 'cannot_cancel_%', v_b.status;
  end if;

  select id into v_service_id
    from public.services
   where name_ar = v_b.service_type and is_active = true
   limit 1;
  if v_service_id is null then
    raise exception 'service_not_found';
  end if;

  select * into v_patient from public.profiles where id = v_b.patient_id;
  select r.district into v_district
    from public.booking_requests r
   where r.booking_id = p_booking_id
   order by r.created_at desc
   limit 1;

  -- updated_at بيتضبط من المشغّل عند تغيير الحالة؛ مش بنكتبه هنا.
  update public.bookings set status = 'cancelled' where id = p_booking_id;

  insert into public.provider_events (provider_id, booking_id, kind, reason)
  values (v_uid, p_booking_id, 'cancelled_after_accept', btrim(p_reason));

  insert into public.notifications (user_id, title, message, type, link)
  values (v_b.patient_id, 'الكادر اعتذر عن الزيارة',
          'بنحاول نجيب لك كادر تاني لنفس الميعاد. لو ملقيناش، فريق رعاية هيتواصل معاك.',
          'provider_cancelled', p_booking_id::text);

  -- الزيارة بترجع لدورة البحث بنفس السعر والميعاد، مش بتضيع.
  insert into public.booking_requests (
    patient_id, service_id, service_name, visit_date, visit_time,
    duration_hours, total_price, reference_price, governorate, city, district,
    lat, lng, status
  ) values (
    v_b.patient_id, v_service_id, v_b.service_type, v_b.visit_date, v_b.start_time,
    coalesce(v_b.duration_hours, 1), coalesce(v_b.total_price, v_b.price),
    coalesce(v_b.total_price, v_b.price), v_b.governorate, v_b.city, v_district,
    v_b.patient_lat, v_b.patient_lng, 'searching'
  ) returning id into v_request_id;

  insert into public.booking_request_details (request_id, patient_name, patient_phone, patient_address, notes)
  values (v_request_id, coalesce(v_patient.full_name, 'مريض'), coalesce(v_patient.phone, ''),
          coalesce(v_b.patient_address, ''), v_b.patient_notes);

  -- الكادر اللي اعتذر مايتعرضش عليه نفس الزيارة تاني في نفس اللحظة:
  -- المطابِق بيستثني أي حد ليه صف عرض على الطلب، فبنكتب له صف مسحوب.
  insert into public.booking_offers (request_id, provider_id, status, responded_at)
  values (v_request_id, v_uid, 'withdrawn', now())
  on conflict (request_id, provider_id) do nothing;

  perform public.offer_booking_request(v_request_id);

  return v_request_id;
end;
$$;

revoke all on function public.cancel_booking_as_provider(uuid, text) from public, anon;
grant execute on function public.cancel_booking_as_provider(uuid, text) to authenticated;

-- ───────────────── 3) الإدارة بتسند طلب لكادر محدّد ─────────────────
create or replace function public.assign_booking_request(
  p_request_id uuid,
  p_provider_id uuid
) returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_req public.booking_requests%rowtype;
  v_det public.booking_request_details%rowtype;
  v_np_id uuid;
  v_base numeric;
  v_booking_id uuid;
  v_end_time time;
begin
  if not public.is_admin() then
    raise exception 'not_allowed';
  end if;

  select * into v_req from public.booking_requests where id = p_request_id for update;
  if not found then
    raise exception 'request_not_found';
  end if;
  if v_req.status not in ('searching', 'escalated') then
    raise exception 'request_%', v_req.status;
  end if;

  -- الإدارة بتمرّر user id؛ الحجز بياخد nurse_profiles.id.
  select np.id into v_np_id
    from public.nurse_profiles np
   where np.user_id = p_provider_id
     and coalesce(np.verified, false) = true
     and coalesce(np.is_active, false) = true;
  if v_np_id is null then
    raise exception 'provider_not_available';
  end if;

  select * into v_det from public.booking_request_details where request_id = p_request_id;
  if not found then
    raise exception 'details_missing';
  end if;

  select base_price into v_base
    from public.services
   where name_ar = v_req.service_name and is_active = true;
  if v_base is null then
    raise exception 'service_not_found';
  end if;

  v_end_time := (v_req.visit_time + (coalesce(v_req.duration_hours, 1) || ' hours')::interval)::time;

  -- الإسناد بيحترم السعر المتفق عليه في الطلب، مش سعر القائمة.
  perform set_config('carenest.booking_rpc', 'on', true);
  perform set_config('carenest.fixed_price', 'on', true);

  insert into public.bookings (
    patient_id, nurse_id, service_type, visit_date, start_time, end_time,
    duration_hours, price, total_price, patient_address, governorate, city,
    patient_notes, status, patient_lat, patient_lng
  ) values (
    v_req.patient_id, v_np_id, v_req.service_name, v_req.visit_date,
    v_req.visit_time, v_end_time, coalesce(v_req.duration_hours, 1),
    coalesce(v_req.total_price, v_base), coalesce(v_req.total_price, v_base),
    v_det.patient_address, v_req.governorate, v_req.city, v_det.notes,
    'accepted', v_req.lat, v_req.lng
  ) returning id into v_booking_id;

  perform set_config('carenest.booking_rpc', 'off', true);
  perform set_config('carenest.fixed_price', 'off', true);

  -- العرض المقبول بيبقى باسم الكادر المسند، عشان شاشة الطلب تعرض الاسم الصح.
  update public.booking_offers
     set status = 'expired', responded_at = now()
   where request_id = p_request_id
     and provider_id <> p_provider_id
     and status in ('offered', 'accepted');

  delete from public.booking_offers
   where request_id = p_request_id
     and provider_id = p_provider_id
     and status <> 'accepted';

  insert into public.booking_offers (request_id, provider_id, status, proposed_price, offered_at, responded_at)
  values (p_request_id, p_provider_id, 'accepted', coalesce(v_req.total_price, v_base), now(), now())
  on conflict (request_id, provider_id) do update
    set status = 'accepted',
        responded_at = now(),
        proposed_price = coalesce(public.booking_offers.proposed_price, excluded.proposed_price);

  update public.booking_requests
     set status = 'assigned', booking_id = v_booking_id,
         final_price = coalesce(v_req.total_price, v_base), updated_at = now()
   where id = p_request_id;

  insert into public.provider_events (provider_id, booking_id, kind, reason)
  values (p_provider_id, v_booking_id, 'accepted', 'إسناد من الإدارة');

  insert into public.notifications (user_id, title, message, type, link)
  values (v_req.patient_id, 'تم تأكيد الزيارة',
          'فريق رعاية رتّب لك كادر للزيارة. تقدر تشوف التفاصيل من الحجز.',
          'booking_accepted', v_booking_id::text);

  insert into public.notifications (user_id, title, message, type, link)
  values (p_provider_id, 'زيارة مسندة لك',
          v_req.service_name || ' — ' || coalesce(v_req.district, v_req.city, 'منطقتك'),
          'booking_assigned', v_booking_id::text);

  return v_booking_id;
end;
$$;

revoke all on function public.assign_booking_request(uuid, uuid) from public, anon;
grant execute on function public.assign_booking_request(uuid, uuid) to authenticated;

-- ───────────── 4) الإدارة بتنقل زيارة لكادر تاني ─────────────
create or replace function public.reassign_booking(
  p_booking_id uuid,
  p_new_provider_id uuid,
  p_reason text default null
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_b public.bookings%rowtype;
  v_new_np_id uuid;
  v_old_user_id uuid;
  v_old_np_id uuid;
  v_rate numeric(5,2) := 15;
  v_debt numeric(12,2) := 0;
  v_reserved numeric(12,2) := 0;
  v_this_commission numeric(12,2) := 0;
  v_request_id uuid;
begin
  if not public.is_admin() then
    raise exception 'not_allowed';
  end if;

  select * into v_b from public.bookings where id = p_booking_id for update;
  if not found then
    raise exception 'booking_not_found';
  end if;
  if v_b.status not in ('pending', 'accepted') then
    raise exception 'cannot_reassign_%', v_b.status;
  end if;
  if coalesce(v_b.commission_recorded, false) then
    raise exception 'cannot_reassign_commissioned';
  end if;

  select np.id into v_new_np_id
    from public.nurse_profiles np
   where np.user_id = p_new_provider_id
     and coalesce(np.verified, false) = true
     and coalesce(np.is_active, false) = true;
  if v_new_np_id is null then
    raise exception 'provider_not_available';
  end if;

  if v_b.nurse_id = v_new_np_id then
    return;
  end if;

  -- سقف الـ 500 جنيه: الحجز المحسوب على الكادر الجديد + عمولة الزيارة دي.
  select (value->>'percent')::numeric into v_rate
    from public.platform_settings where key = 'commission_rate';
  v_rate := coalesce(v_rate, 15);
  if v_rate <= 0 or v_rate > 100 then
    raise exception 'commission_rate_invalid';
  end if;

  select coalesce(commission_debt, 0) into v_debt
    from public.nurse_wallets where nurse_id = v_new_np_id;
  v_debt := coalesce(v_debt, 0);

  select coalesce(sum(
           case when coalesce(b.commission_amount, 0) > 0 then b.commission_amount
                else round(b.price * coalesce(b.commission_rate, v_rate) / 100, 2) end
         ), 0)
    into v_reserved
    from public.bookings b
   where b.nurse_id = v_new_np_id
     and b.id <> p_booking_id
     and b.status in ('accepted', 'in_progress')
     and coalesce(b.commission_recorded, false) = false
     and coalesce(b.price, 0) > 0;

  v_this_commission := round(coalesce(v_b.price, 0) * coalesce(v_b.commission_rate, v_rate) / 100, 2);

  if v_debt + v_reserved + v_this_commission > 500 then
    raise exception 'provider_debt_limit';
  end if;

  v_old_np_id := v_b.nurse_id;
  if v_b.physio_id is not null or v_b.provider_type = 'physiotherapist' then
    select user_id into v_old_user_id
      from public.physiotherapist_profiles
     where id = coalesce(v_b.physio_id, v_b.nurse_id);
  else
    select user_id into v_old_user_id
      from public.nurse_profiles
     where id = v_b.nurse_id;
  end if;

  -- الكادر والأطراف بيتغيروا في جملة واحدة. updated_at مش بيتلمس:
  -- protect_booking_updates بيرفض تغييره والحالة زي ما هي.
  update public.bookings
     set nurse_id = v_new_np_id,
         physio_id = null,
         provider_type = 'nurse'
   where id = p_booking_id;

  -- شاشة الطلب بتقرأ اسم الكادر من العرض المقبول.
  select r.id into v_request_id
    from public.booking_requests r
   where r.booking_id = p_booking_id
   order by r.created_at desc
   limit 1;

  if v_request_id is not null then
    delete from public.booking_offers
     where request_id = v_request_id
       and provider_id = p_new_provider_id
       and status <> 'accepted';

    update public.booking_offers
       set provider_id = p_new_provider_id, responded_at = now()
     where request_id = v_request_id
       and status = 'accepted';
  end if;

  insert into public.provider_events (provider_id, booking_id, kind, reason)
  values (coalesce(v_old_user_id, p_new_provider_id), p_booking_id, 'reassigned',
          coalesce(p_reason, 'نقل من الإدارة'));

  insert into public.provider_events (provider_id, booking_id, kind, reason)
  values (p_new_provider_id, p_booking_id, 'accepted', coalesce(p_reason, 'نقل من الإدارة'));

  insert into public.notifications (user_id, title, message, type, link)
  values (p_new_provider_id, 'زيارة اتنقلت لك',
          'زيارة اتنقلت لحسابك. افتح الحجز وشوف التفاصيل.',
          'booking_reassigned', p_booking_id::text);

  if v_old_user_id is not null then
    insert into public.notifications (user_id, title, message, type, link)
    values (v_old_user_id, 'تم نقل زيارة من حسابك',
            'فريق رعاية نقل زيارة لزميل. لو ده مش متوقع، كلّمنا.',
            'booking_reassigned', p_booking_id::text);
  end if;

  insert into public.notifications (user_id, title, message, type, link)
  values (v_b.patient_id, 'تغيير الكادر',
          'الكادر اللي هيجي لك اتغير. الزيارة في نفس الميعاد.',
          'booking_reassigned', p_booking_id::text);
end;
$$;

revoke all on function public.reassign_booking(uuid, uuid, text) from public, anon;
grant execute on function public.reassign_booking(uuid, uuid, text) to authenticated;

-- ───── 5) عدم الحضور: غلاف رفيع على absence_reports (مفيش جدول جديد) ─────
create or replace function public.record_provider_no_show(
  p_booking_id uuid,
  p_note text default null
) returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_b public.bookings%rowtype;
  v_visit_at timestamptz;
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;

  select * into v_b from public.bookings where id = p_booking_id;
  if not found then
    raise exception 'booking_not_found';
  end if;
  if not (public.is_admin() or v_b.patient_id = v_uid) then
    raise exception 'not_allowed';
  end if;
  if v_b.nurse_id is null then
    raise exception 'not_a_nurse_booking';
  end if;
  if v_b.status <> 'accepted' then
    raise exception 'booking_not_accepted';
  end if;

  v_visit_at := (v_b.visit_date::date + coalesce(v_b.start_time, '00:00'::time))::timestamp
                at time zone 'Africa/Cairo';
  if now() < v_visit_at + interval '90 minutes' then
    raise exception 'too_early_to_report';
  end if;

  insert into public.absence_reports (booking_id, patient_id, nurse_id, report_time, patient_note, status)
  values (p_booking_id, v_b.patient_id, v_b.nurse_id, now(), p_note, 'pending')
  on conflict (booking_id) do update
    set patient_note = coalesce(excluded.patient_note, public.absence_reports.patient_note),
        report_time = now()
  returning id into v_id;

  return v_id;
end;
$$;

revoke all on function public.record_provider_no_show(uuid, text) from public, anon;
grant execute on function public.record_provider_no_show(uuid, text) to authenticated;

-- عدّ السمعة: بلاغات عدم الحضور اللي الإدارة أكدتها فقط.
create or replace function public.provider_confirmed_no_show_count(p_provider_id uuid)
returns integer
language plpgsql
security definer
stable
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_np_id uuid;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;
  if not (public.is_admin() or v_uid = p_provider_id) then
    raise exception 'not_allowed';
  end if;

  select id into v_np_id from public.nurse_profiles where user_id = p_provider_id;
  if v_np_id is null then
    return 0;
  end if;

  return (
    select count(*)::int
      from public.absence_reports ar
      join public.bookings b on b.id = ar.booking_id
     where b.nurse_id = v_np_id
       and ar.admin_action is not null
       and ar.admin_action <> 'dismissed'
  );
end;
$$;

revoke all on function public.provider_confirmed_no_show_count(uuid) from public, anon;
grant execute on function public.provider_confirmed_no_show_count(uuid) to authenticated;
