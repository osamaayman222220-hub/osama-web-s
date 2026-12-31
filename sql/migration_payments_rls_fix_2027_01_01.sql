-- Fix on the brand-new payments table only (nothing existing touched):
-- the policies were open to every role, and their inline admin check reads
-- public.profiles, which anon has no SELECT grant on, so an anonymous call
-- returned 401 "permission denied for table profiles" instead of an empty list.
-- Restrict to authenticated and use the existing security-definer is_admin().
drop policy if exists payments_select_own on public.payments;
create policy payments_select_own on public.payments for select to authenticated using (
  user_id = auth.uid() or provider_id = auth.uid() or public.is_admin()
);
drop policy if exists payments_insert_own on public.payments;
create policy payments_insert_own on public.payments for insert to authenticated with check (
  user_id = auth.uid() or public.is_admin()
);
drop policy if exists payments_update_admin on public.payments;
create policy payments_update_admin on public.payments for update to authenticated using (
  public.is_admin()
) with check (
  public.is_admin()
);
