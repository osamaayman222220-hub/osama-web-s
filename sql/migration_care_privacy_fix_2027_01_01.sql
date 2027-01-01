-- ════════════════════════════════════════════════════════════════════════════
-- رعاية | إغلاق تسريب العنوان للمفوَّض + دعوة برقم الموبايل
-- ════════════════════════════════════════════════════════════════════════════
--
-- المشكلة: RLS على مستوى الصف مش العمود. صف الحجز فيه patient_address
-- و patient_lat/lng و patient_notes، والدور authenticated واحد للمريض
-- والكادر والمفوَّض، فمفيش grant على العمود يقدر يمنع المفوَّض ويسمح للممرض.
-- يعني سياسة care_bookings_read كانت بتدّي المفوَّض العنوان كامل.
--
-- الحل: المفوَّض مالوش أي سياسة على bookings خالص. بيقرأ من view
-- care_visible_bookings بأعمدة محددة (مفيش عنوان ولا إحداثيات ولا ملاحظات).
-- والـ view مالوش insert/update/delete لأي حد — grant select بس.
--
-- نفس المشكلة كانت في مكانين تانيين، واتصلحوا هنا:
--   • recurring_booking_details: فيه patient_name و patient_phone و patient_address.
--     سياسة القراءة للمفوَّض اتشالت. الجدول recurring_bookings نفسه مفيهوش PII،
--     فالمفوَّض لسه بيشوف الجدول والمواعيد من recurring_occurrences.
--   • booking_requests: فيه lat/lng (إحداثيات البيت). سياسة القراءة اتشالت
--     وبقى فيه view care_visible_requests بدون إحداثيات.
--
-- ملاحظة للصيانة: أي عمود جديد على bookings بيتحط في care_visible_bookings
-- بالعمد، مش تلقائياً. وأي جدول جديد فيه عنوان أو تليفون مايتوسّعش للمفوَّض
-- بسياسة على الجدول — بيتعمل له view.
-- ════════════════════════════════════════════════════════════════════════════

-- ─────────────────────── 1) الحجوزات: view بدل الصفوف ───────────────────────
drop policy if exists care_bookings_read on public.bookings;

drop view if exists public.care_visible_bookings;
create view public.care_visible_bookings as
select b.id, b.patient_id, b.nurse_id, b.physio_id, b.created_at,
       b.visit_date, b.start_time, b.end_time, b.duration_hours,
       b.status, b.service_type, b.total_price, b.governorate, b.city
  from public.bookings b
 where public.care_can_view_booking(b.id);

revoke all on public.care_visible_bookings from public, anon, authenticated;
grant select on public.care_visible_bookings to authenticated;

-- ─────────────────────── 2) الحجز المتكرر: تفاصيل من غير PII ───────────────────────
drop policy if exists care_recurring_details_read on public.recurring_booking_details;

-- ─────────────────────── 3) الطلبات: view بدون إحداثيات ───────────────────────
drop policy if exists care_booking_requests_read on public.booking_requests;

drop view if exists public.care_visible_requests;
create view public.care_visible_requests as
select r.id, r.service_name, r.visit_date, r.visit_time, r.duration_hours,
       r.total_price, r.currency, r.governorate, r.city, r.district,
       r.status, r.created_at
  from public.booking_requests r
 where exists (
   select 1 from public.care_links cl
    where cl.patient_id = r.patient_id
      and cl.caregiver_id = auth.uid()
      and cl.status = 'active'
      and cl.can_book
      and cl.accepted_at is not null
      and r.visit_date >= (cl.accepted_at at time zone 'Africa/Cairo')::date
 );

revoke all on public.care_visible_requests from public, anon, authenticated;
grant select on public.care_visible_requests to authenticated;

-- ═══════════════════════ 4) دعوة المفوَّض برقم الموبايل ═══════════════════════
-- محاولات الدعوة: بتتحفظ عشان نمنع تخمين أرقام لمعرفة مين عنده حساب.
create table if not exists public.care_invite_attempts (
  id bigserial primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  phone text not null,
  created_at timestamptz not null default now()
);
create index if not exists care_invite_attempts_idx on public.care_invite_attempts (user_id, created_at desc);
alter table public.care_invite_attempts enable row level security;
revoke all on public.care_invite_attempts from public, anon, authenticated;

drop function if exists public.care_invite(text);
create function public.care_invite(p_phone text)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_caregiver uuid;
  v_id uuid;
  v_clean text;
  v_attempts int;
  v_existing record;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'not_authenticated');
  end if;

  -- بنقبل 01xxxxxxxxx أو +201xxxxxxxxx أو 201xxxxxxxxx — ونوحّدهم لصيغة واحدة.
  v_clean := regexp_replace(coalesce(p_phone, ''), '[^0-9+]', '', 'g');
  if v_clean like '+20%' then v_clean := '0' || substr(v_clean, 4);
  elsif v_clean like '20%' and length(v_clean) = 12 then v_clean := '0' || substr(v_clean, 3);
  end if;
  if v_clean !~ '^01[0125][0-9]{8}$' then
    return jsonb_build_object('ok', false, 'error', 'invalid_phone');
  end if;

  -- حد للمحاولات: الدالة بترجع caregiver_not_found، فمن غير حد أي حد يقدر
  -- يجرّب أرقام ويعرف مين عنده حساب في رعاية. 10 محاولات في الساعة كفاية.
  -- مهم: الدالة بترجّع الأخطاء في الحقل error ومش بترمي exception، لأن الـ
  -- exception بيرجع ترانزاكشن كامل — يعني صف المحاولة نفسه بيتمسح ومحدش
  -- بيتحاسب. من غير كده الحد مش شغال أصلاً.
  delete from public.care_invite_attempts where created_at < now() - interval '7 days';
  select count(*) into v_attempts
    from public.care_invite_attempts
   where user_id = v_uid and created_at > now() - interval '1 hour';
  if v_attempts >= 10 then
    return jsonb_build_object('ok', false, 'error', 'too_many_invites');
  end if;

  insert into public.care_invite_attempts (user_id, phone) values (v_uid, v_clean);

  select id into v_caregiver from public.profiles where phone = v_clean limit 1;
  if v_caregiver is null then
    return jsonb_build_object('ok', false, 'error', 'caregiver_not_found');
  end if;
  if v_caregiver = v_uid then
    return jsonb_build_object('ok', false, 'error', 'self_invite');
  end if;

  select id, status into v_existing
    from public.care_links
   where patient_id = v_uid and caregiver_id = v_caregiver;

  if found then
    if v_existing.status in ('invited', 'active') then
      return jsonb_build_object('ok', false, 'error', 'already_linked');
    end if;
    -- رابط قديم ملغي أو مقفول: بنعيد الدعوة على نفس الصف بدل ما نرفض للأبد.
    update public.care_links
       set status = 'invited', invited_at = now(), accepted_at = null,
           revoked_at = null, can_book = false, can_pay = false, can_view_reports = false
     where id = v_existing.id
     returning id into v_id;
  else
    -- الحارس (care_links_guard) هو اللي بيثبّت status='invited' وcreated_by.
    insert into public.care_links (patient_id, caregiver_id)
    values (v_uid, v_caregiver)
    returning id into v_id;
  end if;

  insert into public.notifications (user_id, title, message, type, link)
  values (v_caregiver, 'دعوة رعاية',
          'حد دعاك تكون مفوَّض عنه في رعاية. افتح «العيلة والمفوَّضين» عشان تقبل.',
          'care_invite', v_id::text);

  return jsonb_build_object('ok', true, 'link_id', v_id);
end;
$$;

revoke all on function public.care_invite(text) from public, anon;
grant execute on function public.care_invite(text) to authenticated;

-- ─────────── 5) قوايم الاسم للطرفين (زي ما هي، بس مفيهاش تليفون للغريب) ───────────
create or replace function public.care_caregivers()
returns table (
  link_id uuid, caregiver_id uuid, full_name text, phone text, status text,
  can_book boolean, can_pay boolean, can_view_reports boolean,
  invited_at timestamptz, accepted_at timestamptz
)
language sql stable security definer set search_path = public
as $$
  select cl.id, cl.caregiver_id, p.full_name, p.phone, cl.status,
         cl.can_book, cl.can_pay, cl.can_view_reports, cl.invited_at, cl.accepted_at
    from public.care_links cl
    join public.profiles p on p.id = cl.caregiver_id
   where cl.patient_id = auth.uid()
     and cl.status <> 'closed'
   order by (cl.status = 'active') desc, cl.invited_at desc;
$$;

revoke all on function public.care_caregivers() from public, anon;
grant execute on function public.care_caregivers() to authenticated;

create or replace function public.care_pending_invites()
returns table (link_id uuid, patient_name text, city text, governorate text, invited_at timestamptz)
language sql stable security definer set search_path = public
as $$
  select cl.id, p.full_name, p.city, p.governorate, cl.invited_at
    from public.care_links cl
    join public.profiles p on p.id = cl.patient_id
   where cl.caregiver_id = auth.uid()
     and cl.status = 'invited'
   order by cl.invited_at desc;
$$;

revoke all on function public.care_pending_invites() from public, anon;
grant execute on function public.care_pending_invites() to authenticated;
