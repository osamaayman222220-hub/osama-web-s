-- =====================================================================
-- Notification senders for four events that had no path.
-- Every one inserts into public.notifications and lets
-- trg_push_on_notification fan out. No second push path.
--
-- Each function is wrapped so that a failed notification can never roll
-- back the real event (signup, arrival, completion, report). Same shape
-- as raise_emergency: exception when others then return new.
--
-- No new columns, no new tables, no existing function touched.
-- =====================================================================

-- 1) Welcome on signup -------------------------------------------------
create or replace function public.notify_profile_welcome()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_title text;
  v_msg   text;
  v_link  text;
begin
  if coalesce(new.role, 'patient') = 'patient' then
    v_title := 'أهلاً بيك في رعاية';
    v_msg   := 'حسابك جاهز. تقدر تحجز ممرض أو أخصائي علاج طبيعي من الصفحة الرئيسية، وتتابع كل زياراتك من لوحة التحكم.';
    v_link  := 'pages/patient-dashboard.html';
  else
    v_title := 'أهلاً بيك في رعاية';
    v_msg   := 'حسابك اتعمل. قبل ما تستقبل حجوزات، ارفع شهاداتك وكارنيه النقابة من صفحتك الشخصية لحد ما نراجعهم.';
    v_link  := 'pages/profile.html';
  end if;

  insert into public.notifications (user_id, title, message, type, link)
  values (new.id, v_title, v_msg, 'welcome', v_link);

  return new;
exception
  when others then
    raise warning 'welcome notification failed for %: %', new.id, sqlerrm;
    return new;
end $$;

drop trigger if exists trg_notify_profile_welcome on public.profiles;
create trigger trg_notify_profile_welcome
  after insert on public.profiles
  for each row execute function public.notify_profile_welcome();

-- 2) Arrival reaches the patient ---------------------------------------
create or replace function public.notify_patient_arrival()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_patient uuid;
  v_name    text;
begin
  select b.patient_id into v_patient
    from public.bookings b where b.id = new.booking_id;

  if v_patient is null then
    return new;
  end if;

  select full_name into v_name from public.profiles where id = new.nurse_user_id;

  insert into public.notifications (user_id, title, message, type, link)
  values (v_patient,
          'فريق رعاية وصل',
          coalesce(v_name, 'الكادر') || ' وصل للعنوان والزيارة هتبدأ حالاً.',
          'visit_arrived',
          'pages/patient-dashboard.html');

  return new;
exception
  when others then
    raise warning 'arrival notification failed for booking %: %', new.booking_id, sqlerrm;
    return new;
end $$;

drop trigger if exists trg_notify_patient_arrival on public.booking_arrival_checks;
create trigger trg_notify_patient_arrival
  after insert on public.booking_arrival_checks
  for each row execute function public.notify_patient_arrival();

-- 3a) Visit completed reaches patient and provider ---------------------
create or replace function public.notify_visit_completed()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_provider_user uuid;
begin
  if new.status <> 'completed' or old.status = 'completed' then
    return new;
  end if;

  insert into public.notifications (user_id, title, message, type, link)
  values (new.patient_id,
          'الزيارة خلصت',
          'الزيارة اتقفلت. تقدر تشوف تقرير الزيارة وتقيّم الخدمة من لوحة التحكم.',
          'visit_completed',
          'pages/patient-dashboard.html');

  if new.provider_type = 'physiotherapist' then
    select p.user_id into v_provider_user
      from public.physiotherapist_profiles p where p.id = new.physio_id;
  else
    select p.user_id into v_provider_user
      from public.nurse_profiles p where p.id = new.nurse_id;
  end if;

  if v_provider_user is not null then
    insert into public.notifications (user_id, title, message, type, link)
    values (v_provider_user,
            'الزيارة اتقفلت',
            'الزيارة اتسجلت كمكتملة. راجع أرباحك من لوحتك.',
            'visit_completed',
            case when new.provider_type = 'physiotherapist'
                 then 'pages/physiotherapist-dashboard.html'
                 else 'pages/nurse-dashboard.html' end);
  end if;

  return new;
exception
  when others then
    raise warning 'visit completed notification failed for booking %: %', new.id, sqlerrm;
    return new;
end $$;

drop trigger if exists trg_notify_visit_completed on public.bookings;
create trigger trg_notify_visit_completed
  after update on public.bookings
  for each row execute function public.notify_visit_completed();

-- 3b) Visit report reaches the patient ---------------------------------
create or replace function public.notify_visit_report()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_patient uuid;
begin
  select b.patient_id into v_patient
    from public.bookings b where b.id = new.booking_id;

  if v_patient is null then
    return new;
  end if;

  insert into public.notifications (user_id, title, message, type, link)
  values (v_patient,
          'تقرير الزيارة جاهز',
          'تقرير الزيارة اتعمل. تقدر تقراه من صفحة حجوزاتك.',
          'visit_report',
          'pages/patient-dashboard.html');

  return new;
exception
  when others then
    raise warning 'visit report notification failed for booking %: %', new.booking_id, sqlerrm;
    return new;
end $$;

drop trigger if exists trg_notify_visit_report on public.visit_reports;
create trigger trg_notify_visit_report
  after insert on public.visit_reports
  for each row execute function public.notify_visit_report();

-- Trigger functions are not RPCs.
revoke all on function public.notify_profile_welcome()   from public, anon, authenticated;
revoke all on function public.notify_patient_arrival()   from public, anon, authenticated;
revoke all on function public.notify_visit_completed()   from public, anon, authenticated;
revoke all on function public.notify_visit_report()      from public, anon, authenticated;
