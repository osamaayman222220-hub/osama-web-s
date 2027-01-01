-- The two read policies referenced each other's tables, so every select on
-- booking_requests or booking_offers died with
-- 42P17 infinite recursion detected in policy. Cross-table checks moved into
-- security-definer helpers, which is also what keeps the address table closed.
create or replace function public.request_patient(p_request uuid)
returns uuid language sql stable security definer set search_path = public as $$
  select patient_id from public.booking_requests where id = p_request;
$$;

create or replace function public.provider_has_offer(p_request uuid, p_provider uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.booking_offers o
                  where o.request_id = p_request and o.provider_id = p_provider);
$$;

revoke all on function public.request_patient(uuid) from public, anon;
revoke all on function public.provider_has_offer(uuid, uuid) from public, anon;
grant execute on function public.request_patient(uuid) to authenticated;
grant execute on function public.provider_has_offer(uuid, uuid) to authenticated;

drop policy if exists booking_requests_read on public.booking_requests;
create policy booking_requests_read on public.booking_requests for select to authenticated using (
  patient_id = auth.uid()
  or public.is_admin()
  or public.provider_has_offer(id, auth.uid())
);

drop policy if exists booking_offers_read on public.booking_offers;
create policy booking_offers_read on public.booking_offers for select to authenticated using (
  provider_id = auth.uid()
  or public.is_admin()
  or public.request_patient(request_id) = auth.uid()
);

drop policy if exists booking_request_details_own on public.booking_request_details;
create policy booking_request_details_own on public.booking_request_details for select to authenticated using (
  public.is_admin()
  or public.request_patient(request_id) = auth.uid()
);

drop policy if exists provider_presence_own on public.provider_presence;
create policy provider_presence_own on public.provider_presence for all to authenticated
  using (provider_id = auth.uid() or public.is_admin())
  with check (provider_id = auth.uid());
