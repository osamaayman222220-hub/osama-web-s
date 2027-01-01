-- GPS: tighten the two new tables' policies.
-- 1) Any signed-in user could insert a location ping or a visit report onto any
--    booking id they knew. The insert check now requires the booking to belong
--    to the caller as nurse or physiotherapist.
-- 2) The policies were open to every role, and their admin branch reads
--    public.profiles, which anon cannot select, so an anon request errored
--    instead of returning nothing. Restricted to authenticated + is_admin().

create or replace function public.booking_patient(p_booking uuid)
returns uuid language sql stable security definer set search_path = public as $$
  select patient_id from public.bookings where id = p_booking;
$$;

create or replace function public.provider_owns_booking(p_booking uuid, p_provider uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.bookings b
     where b.id = p_booking
       and (b.nurse_id in (select np.id from public.nurse_profiles np where np.user_id = p_provider)
            or b.physio_id in (select pp.id from public.physiotherapist_profiles pp where pp.user_id = p_provider))
  );
$$;

revoke all on function public.booking_patient(uuid) from public, anon;
revoke all on function public.provider_owns_booking(uuid, uuid) from public, anon;
grant execute on function public.booking_patient(uuid) to authenticated;
grant execute on function public.provider_owns_booking(uuid, uuid) to authenticated;

drop policy if exists provider_locations_read on public.provider_locations;
create policy provider_locations_read on public.provider_locations for select to authenticated using (
  provider_id = auth.uid()
  or public.booking_patient(booking_id) = auth.uid()
  or public.is_admin()
);

drop policy if exists provider_locations_insert on public.provider_locations;
create policy provider_locations_insert on public.provider_locations for insert to authenticated with check (
  provider_id = auth.uid()
  and public.provider_owns_booking(booking_id, auth.uid())
);

drop policy if exists visit_reports_read on public.visit_reports;
create policy visit_reports_read on public.visit_reports for select to authenticated using (
  provider_id = auth.uid()
  or public.booking_patient(booking_id) = auth.uid()
  or public.is_admin()
);

drop policy if exists visit_reports_write on public.visit_reports;
create policy visit_reports_write on public.visit_reports for insert to authenticated with check (
  provider_id = auth.uid()
  and public.provider_owns_booking(booking_id, auth.uid())
);

drop policy if exists push_tokens_own on public.push_tokens;
create policy push_tokens_own on public.push_tokens for all to authenticated using (
  user_id = auth.uid() or public.is_admin()
) with check (
  user_id = auth.uid()
);
