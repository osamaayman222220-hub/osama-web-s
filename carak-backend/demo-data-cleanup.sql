-- CARAK — remove the demo data seeded on 2026-12-30.
-- Everything created is prefixed «(تجريبي)» in its name; these statements also match by id.
-- Run against project zgadatffggaolxpezpme. Safe to run twice.

begin;

delete from public.service_offerings where provider_id in (select id from public.provider_profiles where business_name like '(تجريبي)%');
delete from public.product_images where product_id in (select id from public.products where name_ar like '(تجريبي)%');
delete from public.products where name_ar like '(تجريبي)%';
delete from public.provider_profiles where business_name like '(تجريبي)%';
delete from public.faqs where question_ar like '(تجريبي)%';
delete from public.subscription_plans where slug in ('demo-partner-monthly','demo-partner-quarterly');

-- the one contact-form test row
delete from public.support_tickets where name = 'اختبار' and phone = '01000000000' and message = 'test';

commit;

-- Then delete the two demo auth users (they have no other rows after the above):
--   DELETE https://zgadatffggaolxpezpme.supabase.co/auth/v1/admin/users/abb05765-f6e9-4984-90c1-320b6d6c2e18
--   DELETE https://zgadatffggaolxpezpme.supabase.co/auth/v1/admin/users/512f2626-5954-4bac-b497-6c59a12502d0
-- uids: abb05765-f6e9-4984-90c1-320b6d6c2e18  512f2626-5954-4bac-b497-6c59a12502d0
