# CARAK website — before the link goes to anyone

## Must do, in this order

1. **Purge the demo data.** Everything seeded on 2026-12-30 is prefixed «(تجريبي)».
   Run `/downloads/CARAK-demo-data-cleanup.sql` (also kept at
   `carak-backend/demo-data-cleanup.sql`), then delete the two demo auth users:
   - `DELETE /auth/v1/admin/users/abb05765-f6e9-4984-90c1-320b6d6c2e18` (workshop)
   - `DELETE /auth/v1/admin/users/512f2626-5954-4bac-b497-6c59a12502d0` (parts shop)
   Verify: `select count(*) from products where name_ar like '(تجريبي)%';` must be 0,
   and the same for provider_profiles, faqs, subscription_plans, service_offerings.
   Do this **before** the link is shared, not after.

2. **Real contact details.** `site_settings.phone` and `site_settings.whatsapp` still hold
   +20 100 000 0000 and +201000000000. They render in the header of every page.
   Also `address_ar` / `address_en`. Owner's values only.

3. **Lift the noindex.** Every page under `docs/carak/` carries
   `<meta name="robots" content="noindex, nofollow">`, and `docs/robots.txt` disallows
   `/carak/`. Remove both when the site is ready to be found.

4. **Real content.** Products, providers, services, packages and FAQ entries beyond the demo
   set. The storefront only shows products from approved providers.
