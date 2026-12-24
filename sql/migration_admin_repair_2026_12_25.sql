-- ============================================================================
-- REAYA — Admin repair migration (2026-12-25)
-- Additive only. No DROP of tables/columns/rows. Safe to re-run.
--
-- Purpose: bring the live database up to what docs/js/supabase.js and the
-- admin dashboard already expect, and add the pieces the week-one admin
-- features need (patient suspension, booking reassignment, refunds,
-- review moderation, wider audit log, provider status notifications).
-- ============================================================================

-- @@ 1. promotions (offers/campaigns) — missing live, referenced by the admin panel
create table if not exists public.promotions (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text,
  discount_type text not null check (discount_type in ('percentage','fixed')),
  discount_value numeric(10,2) not null check (discount_value > 0),
  start_date timestamptz not null default now(),
  end_date timestamptz not null,
  applicable_services text[] default null,
  min_booking_amount numeric(10,2) default 0.00,
  max_uses integer,
  current_uses integer default 0,
  bearer text not null default 'platform',
  shared_platform_ratio numeric(5,2) default 0.50,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- @@ 2. promotions indexes
create index if not exists idx_promotions_active_dates on public.promotions (is_active, start_date, end_date);

-- @@ 3. promo_codes: columns the coupon form already writes
alter table public.promo_codes add column if not exists once_per_customer boolean default true;
alter table public.promo_codes add column if not exists target_customer_ids uuid[] default null;
alter table public.promo_codes add column if not exists bearer text default 'platform';
alter table public.promo_codes add column if not exists shared_platform_ratio numeric(5,2) default 0.50;

-- @@ 4. promo_code_redemptions: columns the promotion/redeem flow reads
alter table public.promo_code_redemptions add column if not exists promotion_id uuid references public.promotions(id) on delete set null;
alter table public.promo_code_redemptions add column if not exists code text;
alter table public.promo_code_redemptions add column if not exists discount_applied numeric(10,2);
alter table public.promo_code_redemptions add column if not exists original_amount numeric(10,2);
alter table public.promo_code_redemptions add column if not exists final_amount numeric(10,2);
alter table public.promo_code_redemptions add column if not exists bearer text default 'platform';
alter table public.promo_code_redemptions add column if not exists platform_borne_amount numeric(10,2) default 0.00;
alter table public.promo_code_redemptions add column if not exists nurse_borne_amount numeric(10,2) default 0.00;
alter table public.promo_code_redemptions add column if not exists redeemed_at timestamptz default now();

-- @@ 5. nurse_profiles: verification status + rejection reason (were dropped silently)
alter table public.nurse_profiles add column if not exists verification_status text;
alter table public.nurse_profiles add column if not exists rejection_reason text;

-- @@ 6. backfill the new nurse verification_status column from verified/is_active
update public.nurse_profiles
set verification_status = case
      when verified is true and coalesce(is_active,true) then 'approved'
      when verified is true and is_active is false then 'suspended'
      else 'pending'
    end
where verification_status is null;

-- @@ 7. profiles: account suspension fields for patient account management
alter table public.profiles add column if not exists is_active boolean not null default true;
alter table public.profiles add column if not exists suspended_at timestamptz;
alter table public.profiles add column if not exists suspension_reason text;

-- @@ 8. only an admin may change a profile's suspension fields
create or replace function public.guard_profile_suspension()
returns trigger
language plpgsql
security definer
set search_path = public
as $fn$
begin
  if auth.uid() is null or public.is_admin() then
    return new;
  end if;
  if new.is_active is distinct from old.is_active
     or new.suspended_at is distinct from old.suspended_at
     or new.suspension_reason is distinct from old.suspension_reason then
    new.is_active := old.is_active;
    new.suspended_at := old.suspended_at;
    new.suspension_reason := old.suspension_reason;
  end if;
  return new;
end;
$fn$;

-- @@ 9. attach the suspension guard to profiles
drop trigger if exists trg_guard_profile_suspension on public.profiles;
create trigger trg_guard_profile_suspension
before update on public.profiles
for each row execute function public.guard_profile_suspension();

-- @@ 10. reviews: moderation fields
alter table public.reviews add column if not exists is_hidden boolean not null default false;
alter table public.reviews add column if not exists moderation_note text;
alter table public.reviews add column if not exists moderated_by uuid;
alter table public.reviews add column if not exists moderated_at timestamptz;

-- @@ 11. public_reviews must not expose hidden reviews
create or replace view public.public_reviews as
select id, rating, comment, created_at, nurse_id, physio_id
from public.reviews
where is_hidden = false;

-- @@ 12. public_nurses rating must ignore hidden reviews
create or replace view public.public_nurses as
select np.id, np.user_id, p.full_name, p.avatar_url, np.specialization, np.qualifications,
       np.experience_years, np.visit_price, np.bio, np.governorate, np.city, np.verified,
       np.is_active, np.created_at,
       coalesce(avg_r.avg_rating, 0.0) as avg_rating,
       coalesce(avg_r.review_count, 0::bigint) as review_count
from public.nurse_profiles np
join public.profiles p on p.id = np.user_id
left join (
  select nurse_id, round(avg(rating),1) as avg_rating, count(*) as review_count
  from public.reviews where is_hidden = false group by nurse_id
) avg_r on avg_r.nurse_id = np.user_id
where np.verified = true and np.is_active = true;

-- @@ 13. financial_transactions: allow refund rows
do $do$
declare v_name text;
begin
  select conname into v_name
  from pg_constraint
  where conrelid = 'public.financial_transactions'::regclass
    and contype = 'c'
    and pg_get_constraintdef(oid) like '%commission_settlement%';
  if v_name is not null then
    execute format('alter table public.financial_transactions drop constraint %I', v_name);
  end if;
  alter table public.financial_transactions
    add constraint financial_transactions_type_check
    check (type = any (array['platform_commission','commission_settlement','patient_payment','nurse_payout','refund','patient_refund']));
end;
$do$;

-- @@ 14. settlement approval wrappers (code calls these names)
create or replace function public.admin_approve_commission_settlement(p_transaction_id uuid)
returns boolean language sql security invoker set search_path = public
as $fn$ select public.admin_review_commission_settlement(p_transaction_id, 'approved', null); $fn$;

-- @@ 15. settlement approval wrapper (alternate name the code falls back to)
create or replace function public.approve_commission_settlement(p_transaction_id uuid)
returns boolean language sql security invoker set search_path = public
as $fn$ select public.admin_review_commission_settlement(p_transaction_id, 'approved', null); $fn$;

-- @@ 16. settlement rejection wrapper
create or replace function public.admin_reject_commission_settlement(p_transaction_id uuid, p_reason text default null)
returns boolean language sql security invoker set search_path = public
as $fn$ select public.admin_review_commission_settlement(p_transaction_id, 'rejected', p_reason); $fn$;

-- @@ 17. settlement rejection wrapper (alternate name)
create or replace function public.reject_commission_settlement(p_transaction_id uuid, p_reason text default null)
returns boolean language sql security invoker set search_path = public
as $fn$ select public.admin_review_commission_settlement(p_transaction_id, 'rejected', p_reason); $fn$;

-- @@ 18. booking payment details (patient, provider or admin)
create or replace function public.get_booking_payment_details(p_booking_id uuid)
returns jsonb language plpgsql security definer set search_path = public
as $fn$
declare v_b record; v_allowed boolean;
begin
  if auth.uid() is null then raise exception 'يجب تسجيل الدخول أولاً'; end if;
  select * into v_b from public.bookings where id = p_booking_id;
  if not found then raise exception 'الحجز غير موجود'; end if;
  v_allowed := public.is_admin()
    or v_b.patient_id = auth.uid()
    or v_b.nurse_id = auth.uid()
    or v_b.physio_id = auth.uid();
  if not v_allowed then raise exception 'غير مصرح لك بعرض بيانات هذا الحجز'; end if;
  return jsonb_build_object(
    'booking_id', v_b.id,
    'price', v_b.price,
    'total_price', v_b.total_price,
    'payment_method', v_b.payment_method,
    'payment_status', v_b.payment_status,
    'payment_receipt_path', v_b.payment_receipt_path,
    'payment_reviewed_at', v_b.payment_reviewed_at,
    'payment_rejection_reason', v_b.payment_rejection_reason,
    'commission_rate', v_b.commission_rate,
    'commission_amount', v_b.commission_amount,
    'nurse_net_amount', v_b.nurse_net_amount,
    'status', v_b.status
  );
end;
$fn$;

-- @@ 19. reassign a booking to another provider (admin only)
-- NOTE: bookings.nurse_id stores nurse_profiles.id and bookings.physio_id stores
-- physiotherapist_profiles.id (verified against live data), so p_provider_id is
-- a profile-row id, not an auth user id.
create or replace function public.admin_reassign_booking(
  p_booking_id uuid,
  p_provider_type text,
  p_provider_id uuid,
  p_reason text default null
) returns jsonb language plpgsql security definer set search_path = public
as $fn$
declare
  v_b record; v_old_profile uuid; v_old_user uuid; v_new_user uuid; v_name text; v_patient uuid;
begin
  if auth.uid() is null then raise exception 'يجب تسجيل الدخول أولاً'; end if;
  if not public.is_admin() then raise exception 'غير مصرح لك بتنفيذ هذا الإجراء'; end if;

  select * into v_b from public.bookings where id = p_booking_id for update;
  if not found then raise exception 'الحجز غير موجود'; end if;
  if v_b.status in ('completed','cancelled','rejected') then
    raise exception 'لا يمكن إعادة تعيين حجز منتهٍ أو ملغى';
  end if;
  if p_provider_type not in ('nurse','physiotherapist') then
    raise exception 'نوع الكادر غير صحيح';
  end if;

  if p_provider_type = 'nurse' then
    v_old_profile := v_b.nurse_id;
    select np.user_id into v_new_user
    from public.nurse_profiles np
    where np.id = p_provider_id and np.verified = true and coalesce(np.is_active,true) = true;
    if v_new_user is null then raise exception 'الممرضة المختارة غير معتمدة أو غير مفعّلة'; end if;
    select full_name into v_name from public.profiles where id = v_new_user;
    update public.bookings
      set nurse_id = p_provider_id, physio_id = null, provider_type = 'nurse'
      where id = p_booking_id;
  else
    v_old_profile := v_b.physio_id;
    select pp.user_id into v_new_user
    from public.physiotherapist_profiles pp
    where pp.id = p_provider_id and pp.verified = true and coalesce(pp.is_active,true) = true;
    if v_new_user is null then raise exception 'الأخصائي المختار غير معتمد أو غير مفعّل'; end if;
    select full_name into v_name from public.profiles where id = v_new_user;
    update public.bookings
      set physio_id = p_provider_id, nurse_id = null, provider_type = 'physiotherapist'
      where id = p_booking_id;
  end if;

  v_patient := v_b.patient_id;

  if v_old_profile is not null and v_old_profile <> p_provider_id then
    select user_id into v_old_user from public.nurse_profiles where id = v_old_profile;
    if v_old_user is null then
      select user_id into v_old_user from public.physiotherapist_profiles where id = v_old_profile;
    end if;
    if v_old_user is not null then
      insert into public.notifications (user_id, title, message, type, link)
      values (v_old_user, 'تم إعادة تعيين حجز',
        'تم تحويل حجز بتاريخ ' || coalesce(v_b.visit_date::text,'') || ' إلى كادر آخر. لو عندك ملاحظات كلّم خدمة العملاء.',
        'booking', '/pages/nurse-dashboard.html');
    end if;
  end if;

  insert into public.notifications (user_id, title, message, type, link)
  values (v_new_user, 'حجز جديد مسند إليك',
    'تم إسناد حجز بتاريخ ' || coalesce(v_b.visit_date::text,'') || ' الساعة ' || coalesce(v_b.start_time::text,'') || ' إليك.',
    'booking', '/pages/nurse-dashboard.html');

  insert into public.notifications (user_id, title, message, type, link)
  values (v_patient, 'تم تغيير الكادر الطبي لحجزك',
    'تم تعيين ' || coalesce(v_name,'كادر جديد') || ' لحجزك بتاريخ ' || coalesce(v_b.visit_date::text,'') || '.',
    'booking', '/pages/patient-dashboard.html');

  insert into public.admin_audit_logs (admin_id, action, target_user_id, entity_type, entity_id, details, notes)
  values (auth.uid(), 'booking_reassigned', v_patient, 'bookings', p_booking_id::text,
    jsonb_build_object('from', v_old_profile, 'to', p_provider_id, 'provider_type', p_provider_type, 'reason', p_reason),
    'إعادة تعيين حجز لكادر آخر');

  return jsonb_build_object('success', true, 'booking_id', p_booking_id, 'provider_id', p_provider_id);
end;
$fn$;

-- @@ 20. record a refund against a booking (admin only)
create or replace function public.admin_record_refund(
  p_booking_id uuid,
  p_amount numeric,
  p_method text default null,
  p_reason text default null,
  p_receipt_path text default null
) returns jsonb language plpgsql security definer set search_path = public
as $fn$
declare v_b record; v_id uuid; v_nurse_user uuid;
begin
  if auth.uid() is null then raise exception 'يجب تسجيل الدخول أولاً'; end if;
  if not public.is_admin() then raise exception 'غير مصرح لك بتنفيذ هذا الإجراء'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'مبلغ الاسترداد غير صحيح'; end if;

  select * into v_b from public.bookings where id = p_booking_id;
  if not found then raise exception 'الحجز غير موجود'; end if;

  -- financial_transactions.nurse_id -> nurse_profiles.id, nurse_user_id -> profiles.id
  if v_b.nurse_id is not null then
    select user_id into v_nurse_user from public.nurse_profiles where id = v_b.nurse_id;
  end if;

  insert into public.financial_transactions
    (booking_id, patient_id, nurse_id, nurse_user_id, type, amount, status, payment_method, receipt_path, notes, reviewed_by, reviewed_at)
  values
    (p_booking_id, v_b.patient_id, v_b.nurse_id, v_nurse_user, 'refund', p_amount, 'approved',
     p_method, p_receipt_path, p_reason, auth.uid(), now())
  returning id into v_id;

  insert into public.notifications (user_id, title, message, type, link)
  values (v_b.patient_id, 'تم استرداد مبلغ',
    'تم تسجيل استرداد ' || p_amount::text || ' ج.م على حجزك. بيرجع لحسابك حسب وسيلة الدفع.',
    'payment', '/pages/patient-dashboard.html');

  insert into public.admin_audit_logs (admin_id, action, target_user_id, entity_type, entity_id, details, notes)
  values (auth.uid(), 'refund_recorded', v_b.patient_id, 'bookings', p_booking_id::text,
    jsonb_build_object('amount', p_amount, 'method', p_method, 'reason', p_reason), 'تسجيل استرداد');

  return jsonb_build_object('success', true, 'transaction_id', v_id);
end;
$fn$;

-- @@ 21. audit trigger: cover bookings, physio profiles, nurse contracts
create or replace function public.capture_admin_audit_log()
returns trigger language plpgsql security definer set search_path = public
as $fn$
declare
  admin_user_id uuid;
  target_id uuid;
  action_name text;
begin
  admin_user_id := auth.uid();
  if admin_user_id is null or not public.is_admin() then
    return new;
  end if;

  target_id := nullif(coalesce(
      to_jsonb(new)->>'user_id',
      to_jsonb(new)->>'nurse_user_id',
      to_jsonb(new)->>'patient_id'
    ), '')::uuid;

  action_name := case tg_table_name
    when 'nurse_profiles' then 'nurse_profile_updated'
    when 'physiotherapist_profiles' then 'physiotherapist_profile_updated'
    when 'nurse_contracts' then 'nurse_contract_reviewed'
    when 'financial_transactions' then 'financial_transaction_reviewed'
    when 'services' then 'service_updated'
    when 'platform_settings' then 'platform_setting_updated'
    when 'bookings' then case
        when to_jsonb(new)->>'status' is distinct from to_jsonb(old)->>'status' then 'booking_status_changed'
        else 'booking_updated' end
    else 'admin_update'
  end;

  insert into public.admin_audit_logs (admin_id, target_user_id, action, entity_type, entity_id, details, notes)
  values (admin_user_id, target_id, action_name, tg_table_name, to_jsonb(new)->>'id',
    jsonb_build_object('old_data', to_jsonb(old), 'new_data', to_jsonb(new)),
    'تم تسجيل التعديل الإداري تلقائيًا');

  return new;
end;
$fn$;

-- @@ 22. attach the audit trigger to bookings
drop trigger if exists audit_bookings on public.bookings;
create trigger audit_bookings after update on public.bookings
for each row execute function public.capture_admin_audit_log();

-- @@ 23. attach the audit trigger to physiotherapist_profiles
drop trigger if exists audit_physiotherapist_profiles on public.physiotherapist_profiles;
create trigger audit_physiotherapist_profiles after update on public.physiotherapist_profiles
for each row execute function public.capture_admin_audit_log();

-- @@ 24. attach the audit trigger to nurse_contracts
drop trigger if exists audit_nurse_contracts on public.nurse_contracts;
create trigger audit_nurse_contracts after update on public.nurse_contracts
for each row execute function public.capture_admin_audit_log();

-- @@ 25. notify a provider when their account is approved, rejected or suspended
create or replace function public.notify_provider_verification_change()
returns trigger language plpgsql security definer set search_path = public
as $fn$
declare v_title text; v_msg text; v_reason text; v_type text;
begin
  if new.verified is not distinct from old.verified
     and new.is_active is not distinct from old.is_active then
    return new;
  end if;

  v_reason := nullif(to_jsonb(new)->>'rejection_reason', '');

  if new.verified is true and coalesce(new.is_active,true) is true then
    v_title := 'تم اعتماد حسابك في رعايه';
    v_msg := 'أهلاً بيك. حسابك اتفعّل، وتقدر تستقبل حجوزات من دلوقتي. كمّل بياناتك وسعرك عشان تظهر في نتايج البحث.';
    v_type := 'account';
  elsif new.verified is false then
    v_title := 'طلب الانضمام محتاج تعديل';
    v_msg := coalesce('سبب الرفض: ' || v_reason, 'راجع بياناتك ومستنداتك وقدّم الطلب تاني، أو كلّم خدمة العملاء.');
    v_type := 'account';
  else
    v_title := 'تم إيقاف حسابك مؤقتاً';
    v_msg := coalesce('السبب: ' || v_reason, 'كلّم خدمة العملاء لمراجعة حالة حسابك.');
    v_type := 'account';
  end if;

  insert into public.notifications (user_id, title, message, type, link)
  values (new.user_id, v_title, v_msg, v_type, '/pages/profile.html');

  return new;
end;
$fn$;

-- @@ 26. attach the provider notification trigger to nurse_profiles
drop trigger if exists trg_notify_nurse_verification on public.nurse_profiles;
create trigger trg_notify_nurse_verification
after update of verified, is_active on public.nurse_profiles
for each row execute function public.notify_provider_verification_change();

-- @@ 27. attach the provider notification trigger to physiotherapist_profiles
drop trigger if exists trg_notify_physio_verification on public.physiotherapist_profiles;
create trigger trg_notify_physio_verification
after update of verified, is_active on public.physiotherapist_profiles
for each row execute function public.notify_provider_verification_change();

-- @@ 28. RLS: promotions — admins manage
alter table public.promotions enable row level security;

-- @@ 29. RLS: promotions — public reads active offers
drop policy if exists "Admins full access on promotions" on public.promotions;
create policy "Admins full access on promotions" on public.promotions
for all to authenticated
using (public.is_admin()) with check (public.is_admin());

-- @@ 30. RLS: promotions — anon reads active offers only
drop policy if exists "Public read active promotions" on public.promotions;
create policy "Public read active promotions" on public.promotions
for select to anon, authenticated
using (is_active = true and now() >= start_date and now() <= end_date);

-- @@ 31. RLS: promo_codes — admins manage
drop policy if exists "Admins full access on promo_codes" on public.promo_codes;
create policy "Admins full access on promo_codes" on public.promo_codes
for all to authenticated
using (public.is_admin()) with check (public.is_admin());

-- @@ 32. RLS: profiles — admins can update any profile
drop policy if exists "Admins can update all profiles" on public.profiles;
create policy "Admins can update all profiles" on public.profiles
for update to authenticated
using (public.is_admin()) with check (public.is_admin());

-- @@ 33. RLS: reviews — admins moderate
drop policy if exists "Admins can moderate reviews" on public.reviews;
create policy "Admins can moderate reviews" on public.reviews
for all to authenticated
using (public.is_admin()) with check (public.is_admin());

-- @@ 34. grants for the new table and functions
grant select on public.promotions to anon, authenticated;
grant all on public.promotions to authenticated;
grant execute on function public.admin_approve_commission_settlement(uuid) to authenticated;
grant execute on function public.approve_commission_settlement(uuid) to authenticated;
grant execute on function public.admin_reject_commission_settlement(uuid, text) to authenticated;
grant execute on function public.reject_commission_settlement(uuid, text) to authenticated;
grant execute on function public.get_booking_payment_details(uuid) to authenticated;
grant execute on function public.admin_reassign_booking(uuid, text, uuid, text) to authenticated;
grant execute on function public.admin_record_refund(uuid, numeric, text, text, text) to authenticated;

-- @@ 35. make PostgREST see the new objects
notify pgrst, 'reload schema';
