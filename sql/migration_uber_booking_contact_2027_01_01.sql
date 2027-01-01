-- booking_contact: phone + address only to the assigned provider or an admin.
-- The provider assigned to a booking can get the patient's phone and full address
-- from here; an admin can too. Nobody else, and nothing before assignment.
create or replace function public.booking_contact(p_booking_id uuid)
returns table (phone text, address text)
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;

  return query
    select p.phone, b.patient_address
      from public.bookings b
      join public.profiles p on p.id = b.patient_id
     where b.id = p_booking_id
       and (
         public.is_admin()
         or b.nurse_id in (select np.id from public.nurse_profiles np where np.user_id = v_uid)
         or b.physio_id in (select pp.id from public.physiotherapist_profiles pp where pp.user_id = v_uid)
       );
end;
$$;

revoke all on function public.booking_contact(uuid) from public, anon;
grant execute on function public.booking_contact(uuid) to authenticated;

-- pg_cron: the tick runs every minute, not only when a client is awake.
create extension if not exists pg_cron;
select cron.schedule('tick-requests', '* * * * *', 'select public.tick_booking_requests()');
