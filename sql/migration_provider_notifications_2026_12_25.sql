-- ============================================================================
-- REAYA — Provider notifications: new booking + payment outcome (2026-12-25)
-- Additive. Complements notify_booking_status_changes (accept/reject/cancel)
-- and notify_provider_verification_change (approve/reject/suspend).
-- ============================================================================

-- @@ 1. notify the provider when a booking is created for them
create or replace function public.notify_booking_created()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_provider_user uuid;
  v_is_physio boolean;
  v_patient_name text;
  v_when text;
begin
  v_is_physio := (new.provider_type = 'physiotherapist' or new.physio_id is not null);

  if v_is_physio then
    select user_id into v_provider_user from public.physiotherapist_profiles where id = new.physio_id;
  else
    select user_id into v_provider_user from public.nurse_profiles where id = new.nurse_id;
  end if;

  if v_provider_user is null then
    return new;
  end if;

  select full_name into v_patient_name from public.profiles where id = new.patient_id;

  v_when := coalesce(new.visit_date::text, '') ||
            case when new.start_time is not null then ' الساعة ' || new.start_time::text else '' end;

  insert into public.notifications (user_id, title, message, type, link, is_read)
  values (
    v_provider_user,
    'طلب حجز جديد',
    'وصلك طلب حجز من ' || coalesce(v_patient_name, 'مريض') || ' — ' || coalesce(new.service_type, 'خدمة رعاية') ||
    ' بتاريخ ' || v_when || '. افتح لوحتك للقبول أو الاعتذار.',
    'booking',
    case when v_is_physio then '/pages/physiotherapist-dashboard.html' else '/pages/nurse-dashboard.html' end,
    false
  );

  return new;
end;
$fn$;

-- @@ 2. attach the new-booking notification trigger
drop trigger if exists trg_notify_booking_created on public.bookings;
create trigger trg_notify_booking_created
after insert on public.bookings
for each row execute function public.notify_booking_created();

-- @@ 3. notify patient and provider when the payment is approved or rejected
create or replace function public.notify_payment_outcome()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_provider_user uuid;
  v_is_physio boolean;
begin
  if new.payment_status is not distinct from old.payment_status then
    return new;
  end if;

  v_is_physio := (new.provider_type = 'physiotherapist' or new.physio_id is not null);

  if v_is_physio then
    select user_id into v_provider_user from public.physiotherapist_profiles where id = new.physio_id;
  else
    select user_id into v_provider_user from public.nurse_profiles where id = new.nurse_id;
  end if;

  if new.payment_status = 'approved' then
    insert into public.notifications (user_id, title, message, type, link, is_read)
    values (new.patient_id, 'تم تأكيد الدفع',
      'تم اعتماد إيصال الدفع الخاص بحجزك بتاريخ ' || coalesce(new.visit_date::text, '') || '.',
      'payment', '/pages/patient-dashboard.html', false);

    if v_provider_user is not null then
      insert into public.notifications (user_id, title, message, type, link, is_read)
      values (v_provider_user, 'تم تأكيد دفع الحجز',
        'تم تأكيد دفع حجز بتاريخ ' || coalesce(new.visit_date::text, '') || ' — المبلغ ' || coalesce(new.price::text, '') || ' ج.م.',
        'payment',
        case when v_is_physio then '/pages/physiotherapist-dashboard.html' else '/pages/nurse-dashboard.html' end,
        false);
    end if;

  elsif new.payment_status = 'rejected' then
    insert into public.notifications (user_id, title, message, type, link, is_read)
    values (new.patient_id, 'إيصال الدفع مرفوض',
      coalesce('السبب: ' || nullif(new.payment_rejection_reason, ''), 'الإيصال غير واضح. ارفع إيصالاً جديداً من لوحتك.'),
      'warning', '/pages/patient-dashboard.html', false);
  end if;

  return new;
end;
$fn$;

-- @@ 4. attach the payment outcome trigger
drop trigger if exists trg_notify_payment_outcome on public.bookings;
create trigger trg_notify_payment_outcome
after update of payment_status on public.bookings
for each row execute function public.notify_payment_outcome();

-- @@ 5. reload PostgREST
notify pgrst, 'reload schema';
