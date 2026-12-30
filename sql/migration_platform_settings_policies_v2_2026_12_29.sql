-- ============================================================================
-- Reaya | رعايه  —  platform_settings read policies, v2
-- Project: tfolrgauojmbeofartaq            Prepared: 2026-12-29
-- STATUS: NOT APPLIED. Prepared for review only.
-- ============================================================================
-- Builds on sql/migration_platform_settings_rls_2026_12_27.sql (applied), which
-- replaced the old key-list policy with "is_public IS TRUE" and gave
-- medical_supplies its own authenticated grant.
--
-- Five database changes here:
--   1. public.is_provider() helper, same shape as the existing is_admin().
--   2. Named SELECT policy: privacy_policy + platform_guidelines readable by visitors.
--   3. Storage SELECT policy for the two legal PDFs, so the buttons on
--      privacy.html and terms.html actually open a document.
--   4. payment_methods + payment_incentives: signed-in users only.
--   5. commission_rate + official_nurse_contract: providers and admin only,
--      and the nurse-contract storage policy narrowed the same way.
--
-- No setting value is changed. The only row-level change is the is_public flag on
-- four keys, and it is set so the flag keeps meaning exactly one thing:
-- "an anonymous visitor can read this row". Every flip is reversed in ROLLBACK.
--
-- Not covered here (needs his decision, not a policy):
--   * official_physio_contract does not exist, so physios are shown the nursing
--     contract. Creating it needs a row, an admin upload form and a storage policy.
--   * smart_promotions_config is read by nothing but the admin screen.
--
-- Before running: pg_dump public.platform_settings (11 rows) + the current policy list.
-- After running: section 7, then check the three roles from the live site.
-- ============================================================================


begin;

-- ---------------------------------------------------------------------------
-- 1. Provider helper
--    True for a signed-in nurse or physiotherapist. SECURITY DEFINER with a
--    pinned search_path, exactly like is_admin(), so it can read profiles
--    without tripping profile RLS and without exposing anything else.
-- ---------------------------------------------------------------------------
create or replace function public.is_provider()
returns boolean
language sql
stable
security definer
set search_path to 'pg_catalog'
as $function$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role in ('nurse', 'physiotherapist')
  );
$function$;

grant execute on function public.is_provider() to authenticated, service_role;


-- ---------------------------------------------------------------------------
-- 2. Legal documents: named policy for the two keys the public pages read.
--    privacy.html reads privacy_policy, terms.html reads platform_guidelines.
--    The is_public flag is set true as well so the flag and the policy agree
--    (the catch-all policy then covers the same two rows; harmless overlap,
--    and the named policy keeps working if the flag is ever flipped back).
-- ---------------------------------------------------------------------------
drop policy if exists platform_settings_public_legal_read on public.platform_settings;

create policy platform_settings_public_legal_read on public.platform_settings
  for select to anon, authenticated
  using (key = any (array['privacy_policy', 'platform_guidelines']::text[]));

update public.platform_settings
   set is_public = true
 where key in ('privacy_policy', 'platform_guidelines')
   and is_public is distinct from true;

-- ---------------------------------------------------------------------------
-- 3. Storage: the two legal PDFs readable by anyone, so createSignedUrl works
--    for a visitor. Only these two object names; the rest of the bucket stays
--    as it is. The admin ALL policy already covers admins.
--    Creating a policy takes a short ACCESS EXCLUSIVE lock on storage.objects,
--    so run this when nobody is uploading (a few seconds, but a lock is a lock).
-- ---------------------------------------------------------------------------
drop policy if exists "Public read platform legal documents" on storage.objects;

create policy "Public read platform legal documents" on storage.objects
  for select to anon, authenticated
  using (
    bucket_id = 'private-docs'
    and name in (
      'platform_docs/privacy_policy.pdf',
      'platform_docs/platform_guidelines.pdf'
    )
  );

-- ---------------------------------------------------------------------------
-- 4. Payment settings: signed-in users only.
--    book.html and payment.html are the only readers and both sit behind login.
--    payment_incentives has no row yet; the policy is key-based so it is already
--    in place the first time he saves it from the admin screen.
-- ---------------------------------------------------------------------------
update public.platform_settings
   set is_public = false
 where key = 'payment_methods'
   and is_public is distinct from false;

drop policy if exists platform_settings_authenticated_read on public.platform_settings;

create policy platform_settings_authenticated_read on public.platform_settings
  for select to authenticated
  using (key = any (array['payment_methods', 'payment_incentives']::text[]));

-- ---------------------------------------------------------------------------
-- 5. Commission rate and the nurse contract: providers and admin only.
--    commission_rate is used by the physio wallet and the admin reports.
--    official_nurse_contract is used by the nurse dashboard and, as a fallback,
--    by the physio dashboard. Admin is listed explicitly for readability; the
--    existing carenest_settings_admin_manage policy already grants it.
-- ---------------------------------------------------------------------------
update public.platform_settings
   set is_public = false
 where key = 'commission_rate'
   and is_public is distinct from false;

drop policy if exists "Nurses read official contract setting" on public.platform_settings;
drop policy if exists platform_settings_provider_read on public.platform_settings;

create policy platform_settings_provider_read on public.platform_settings
  for select to authenticated
  using (
    key = any (array['commission_rate', 'official_nurse_contract']::text[])
    and (public.is_admin() or public.is_provider())
  );

-- ---------------------------------------------------------------------------
-- 6. The nurse-contract PDF: same audience as the key above. Without this, any
--    signed-in patient can still download the contract by name.
-- ---------------------------------------------------------------------------
drop policy if exists "Authenticated read official nurse contract" on storage.objects;
drop policy if exists "Providers read official nurse contract" on storage.objects;

create policy "Providers read official nurse contract" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'private-docs'
    and name = 'platform_docs/official_nurse_contract.pdf'
    and (public.is_admin() or public.is_provider())
  );

commit;


-- ---------------------------------------------------------------------------
-- 7. Verification (read-only; run after COMMIT)
-- ---------------------------------------------------------------------------
-- a) the policies that should exist on the settings table
--    expect: carenest_settings_admin_manage, platform_settings_public_read,
--            platform_settings_patient_catalog_read (medical_supplies),
--            platform_settings_public_legal_read,
--            platform_settings_authenticated_read,
--            platform_settings_provider_read
select policyname, cmd, roles::text, qual
  from pg_policies
 where schemaname = 'public' and tablename = 'platform_settings'
 order by policyname;

-- b) the storage policies for the platform documents
--    expect: "Admins manage platform documents",
--            "Public read platform legal documents",
--            "Providers read official nurse contract"
select policyname, cmd, roles::text, qual
  from pg_policies
 where schemaname = 'storage' and tablename = 'objects' and qual like '%platform_docs%'
 order by policyname;

-- c) the flags: only the two legal documents should be public
select key, is_public from public.platform_settings order by is_public desc, key;

-- d) then check the live site as three roles:
--    anonymous    -> privacy.html and terms.html download buttons open a PDF
--    patient      -> booking page shows the supplies list and the payment methods
--    nurse/physio -> dashboard opens the contract and the wallet shows the rate
--    admin        -> settings screen loads all 11 rows and the new visibility panel


-- ============================================================================
-- ROLLBACK — returns the database to the state after the 2026-12-27 migration.
-- Safe to run as one block.
-- ============================================================================
begin;

drop policy if exists platform_settings_public_legal_read on public.platform_settings;
drop policy if exists platform_settings_authenticated_read on public.platform_settings;
drop policy if exists platform_settings_provider_read on public.platform_settings;
drop policy if exists "Public read platform legal documents" on storage.objects;
drop policy if exists "Providers read official nurse contract" on storage.objects;

create policy "Nurses read official contract setting" on public.platform_settings
  for select to authenticated
  using (key = 'official_nurse_contract'::text);

create policy "Authenticated read official nurse contract" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'private-docs'
    and name = 'platform_docs/official_nurse_contract.pdf'
  );

update public.platform_settings
   set is_public = true
 where key in ('payment_methods', 'commission_rate')
   and is_public is distinct from true;

update public.platform_settings
   set is_public = false
 where key in ('privacy_policy', 'platform_guidelines')
   and is_public is distinct from false;

drop function if exists public.is_provider();

commit;
