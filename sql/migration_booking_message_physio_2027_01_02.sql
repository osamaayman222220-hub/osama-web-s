-- =====================================================================
-- The booking-message notification resolved only a nurse, so on a
-- physiotherapist booking it returned early and the other party was never
-- told. Same resolution across the two id spaces that the completion
-- trigger already does:
--   bookings.nurse_id  -> nurse_profiles.id          -> nurse_profiles.user_id
--   bookings.physio_id -> physiotherapist_profiles.id -> physiotherapist_profiles.user_id
--
-- Body only. The trigger `on_booking_message_insert` already points here,
-- and the exception handler is kept so a failed notification can never roll
-- back a message.
-- =====================================================================
create or replace function public.trg_notify_booking_message()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_patient_id    uuid;
  v_provider_user uuid;
  v_recipient_id  uuid;
  v_sender_name   text;
begin
  select b.patient_id,
         case when b.provider_type = 'physiotherapist'
              then (select p.user_id from public.physiotherapist_profiles p where p.id = b.physio_id)
              else (select p.user_id from public.nurse_profiles p where p.id = b.nurse_id)
         end
    into v_patient_id, v_provider_user
    from public.bookings b
   where b.id = new.booking_id;

  if v_patient_id is null or v_provider_user is null then
    return new;
  end if;

  if new.sender_id = v_patient_id then
    v_recipient_id := v_provider_user;
  elsif new.sender_id = v_provider_user then
    v_recipient_id := v_patient_id;
  else
    return new;
  end if;

  select full_name into v_sender_name from public.profiles where id = new.sender_id;

  insert into public.notifications (user_id, title, message, type, is_read)
  values (v_recipient_id,
          'رسالة جديدة',
          coalesce(v_sender_name, 'مستخدم') || ' أرسل لك رسالة جديدة',
          'message',
          false);

  return new;
exception
  when others then
    raise warning 'Booking message notification failed: %', sqlerrm;
    return new;
end $$;
