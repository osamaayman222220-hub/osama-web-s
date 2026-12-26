-- ============================================================
-- Reaya: platform_settings read policy
-- Applied to project tfolrgauojmbeofartaq on 2026-12-27 (via Management API).
-- ============================================================
-- Before: policy "platform_settings_public_read" was FOR SELECT TO anon, authenticated
--         USING (key = ANY (ARRAY['payment_methods','payment_incentives','medical_supplies',
--                                   'monthly_packages','service_coverage']))
--         i.e. it ignored the is_public column, so any signed-in account could read
--         rows that are not public (service_coverage) and any visitor could read
--         the supplies catalogue.
--
-- After:  a row is readable only when it is marked public. The supplies catalogue
--         keeps its own explicit grant for signed-in users because the booking page
--         renders it (patients choose supplies before paying). No row was changed.
--
-- Backup taken before the change: full platform_settings dump (11 rows).

BEGIN;

DROP POLICY IF EXISTS "platform_settings_public_read" ON public.platform_settings;

CREATE POLICY "platform_settings_public_read" ON public.platform_settings
  FOR SELECT TO anon, authenticated
  USING (is_public IS TRUE);

CREATE POLICY "platform_settings_patient_catalog_read" ON public.platform_settings
  FOR SELECT TO authenticated
  USING (key = 'medical_supplies'::text);

COMMIT;

-- Kept as they were:
--   "carenest_settings_admin_manage"      FOR ALL TO authenticated (role = 'admin')
--   "Nurses read official contract setting" FOR SELECT TO authenticated (key = 'official_nurse_contract')
