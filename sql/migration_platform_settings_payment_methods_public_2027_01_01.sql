-- payment_methods is how a customer pays: make the numbers readable before sign-in.
-- Everything else stays closed. The dead payment_incentives grant is dropped.
update public.platform_settings set is_public = true where key = 'payment_methods';

drop policy if exists platform_settings_authenticated_read on public.platform_settings;
create policy platform_settings_authenticated_read on public.platform_settings
  for select to authenticated using (key = 'payment_methods');
