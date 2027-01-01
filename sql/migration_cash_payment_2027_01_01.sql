-- ════════════════════════════════════════════════════════════════════════════
-- رعاية | الكاش: تأكيد فوري، عمولة على المحفظة، وسقف المديونية وقت الحجز
-- ════════════════════════════════════════════════════════════════════════════
--
-- 1) الكاش مالوش أي خطوة إدارية: الحجز بيتأكد فورًا، وحالة الدفع 'cash_on_visit'
--    — مش 'paid' أبدًا. الفرق مش شكلي: admin_record_refund بيرجع لسعر الحجز
--    لما payment_status تكون paid/approved، فلو الكاش اتسجل paid كان أي أدمن
--    يقدر يرجّع فلوس المنصة مادفعتش. مع cash_on_visit الدالة بترفض من نفسها
--    بـ no_payment_to_refund. الاسترداد في الكاش مالهوش معنى: المريض دفع
--    للممرض مباشرة، والنزاع بلاغ عدم حضور مش استرداد.
--
-- 2) العمولة: مسار واحد بس. المشغّل (trg_record_booking_commission) والـ RPC
--    (record_visit_commission) كانوا بيتناقضوا: المشغّل بيحط مديونية على الكل،
--    والـ RPC بيفرّق بين كاش وتحويل — بس المشغّل بيسبق فبيتكتب commission_recorded
--    والـ RPC بيرجع من غير ما يعمل حاجة. النتيجة إن حجز التحويل كان بيتحوّل
--    لمديونية على الممرض بدل مستحقات، يعني المنصة بتاخد عمولتها قرض على شغل
--    الممرض وهي ماسكة فلوس المريض. اتصلح: الاتنين بينادوا record_commission_internal.
--      كاش     → commission_debt (الممرض ماسك الفلوس وعلينا عمولة)
--      تحويل   → pending_payouts (المنصة ماسكة الفلوس وبندفع للممرض)
--
-- 3) حالة قيد العمولة: كاش = completed من لحظة الاكتمال (مفيش موافقة مستنية)،
--    تحويل = completed لو الدفع متأكد، وإلا pending_review.
--
-- 4) سقف 500 ج.م: بقى بيتفحص وقت إنشاء حجز كاش، مش وقت القبول — لأن الكاش
--    بيتأكد فورًا وممكن خطوة القبول متحصلش أصلاً. الرسالة بتقول المديونية
--    والزيارة والزيادة بالجنيه.
--
-- 5) الحجوزات الكاش القديمة (54 صف) سايبها زي ما هي — تغيير حالة دفع تاريخية
--    قرار منفصل. أي حجز كاش جديد بيتسجل cash_on_visit من هنا ورايح.
-- ════════════════════════════════════════════════════════════════════════════

-- ───────────────────── 1) التنفيذ الوحيد لتسجيل العمولة ─────────────────────
create or replace function public.record_commission_internal(p_booking_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_b public.bookings%rowtype;
  v_nurse public.nurse_profiles%rowtype;
  v_physio_user uuid;
  v_is_physio boolean := false;
  v_provider_user uuid;
  v_rate numeric(5,2) := 15;
  v_setting jsonb;
  v_comm numeric(10,2);
  v_net numeric(10,2);
  v_service numeric(10,2);
  v_supplies numeric(10,2);
  v_tx_status text;
  v_cash boolean;
  v_is_nurse_booking boolean;
begin
  select * into v_b from public.bookings where id = p_booking_id for update;
  if not found then
    return jsonb_build_object('success', false, 'error', 'booking_not_found');
  end if;
  if v_b.status <> 'completed' then
    return jsonb_build_object('success', false, 'error', 'not_completed');
  end if;
  if coalesce(v_b.commission_recorded, false) then
    return jsonb_build_object('success', true, 'message', 'already_recorded');
  end if;

  v_is_physio := (v_b.provider_type = 'physiotherapist'
                  or (v_b.nurse_id is null and v_b.physio_id is not null));

  if v_is_physio then
    select user_id into v_physio_user from public.physiotherapist_profiles
     where id = coalesce(v_b.physio_id, v_b.nurse_id);
    if v_physio_user is null then
      return jsonb_build_object('success', false, 'error', 'provider_profile_missing');
    end if;
    v_provider_user := v_physio_user;
  else
    select * into v_nurse from public.nurse_profiles where id = v_b.nurse_id;
    if not found then
      return jsonb_build_object('success', false, 'error', 'provider_profile_missing');
    end if;
    v_provider_user := v_nurse.user_id;
  end if;

  select value into v_setting from public.platform_settings
   where key in ('commission_rate', 'platform_commission')
   order by key = 'commission_rate' desc limit 1;
  if v_setting is not null then
    v_rate := coalesce(nullif(v_setting->>'percent','')::numeric,
                       nullif(v_setting->>'rate','')::numeric, 15);
  end if;
  if v_rate is null or v_rate < 0 or v_rate > 100 then
    v_rate := 15;
  end if;

  v_supplies := greatest(coalesce(v_b.supplies_cost, 0), 0);

  if v_b.price is not null and v_b.price > 0 then
    if v_b.total_price is not null and v_b.total_price > v_b.price then
      v_service := v_b.price;
    elsif v_b.total_price is not null and v_b.total_price > 0 and v_supplies > 0
          and v_b.price = v_b.total_price then
      v_service := greatest(0, v_b.total_price - v_supplies);
    else
      v_service := v_b.price;
    end if;
  elsif v_b.total_price is not null and v_b.total_price > 0 then
    v_service := greatest(0, v_b.total_price - v_supplies);
  else
    v_service := 0;
  end if;

  v_comm := round(v_service * v_rate / 100.0, 2);
  v_net  := round((v_service - v_comm) + v_supplies, 2);

  v_cash := coalesce(v_b.payment_method, 'cash') = 'cash';

  v_tx_status := case
    when v_cash then 'completed'
    when v_b.payment_status in ('verified', 'approved', 'paid') then 'completed'
    else 'pending_review'
  end;

  update public.bookings
     set price = v_service,
         total_price = v_service + v_supplies,
         commission_rate = v_rate,
         commission_amount = v_comm,
         nurse_net_amount = v_net,
         commission_recorded = true
   where id = p_booking_id;

  if not v_is_physio then
    insert into public.nurse_wallets (nurse_id, nurse_user_id, commission_debt, pending_payouts,
                                      total_visits_revenue, total_commissions_due, updated_at)
    values (v_nurse.id, v_nurse.user_id,
            case when v_cash then v_comm else 0 end,
            case when v_cash then 0 else v_net end,
            v_service + v_supplies, v_comm, now())
    on conflict (nurse_id) do update
      set commission_debt = public.nurse_wallets.commission_debt
                            + case when v_cash then v_comm else 0 end,
          pending_payouts = public.nurse_wallets.pending_payouts
                            + case when v_cash then 0 else v_net end,
          total_visits_revenue = public.nurse_wallets.total_visits_revenue + v_service + v_supplies,
          total_commissions_due = public.nurse_wallets.total_commissions_due + v_comm,
          updated_at = now();
  end if;

  if v_comm > 0 then
    insert into public.financial_transactions
      (booking_id, patient_id, nurse_id, nurse_user_id, user_id, type, amount, status,
       payment_method, notes)
    values
      (p_booking_id, v_b.patient_id,
       case when v_is_physio then null else v_nurse.id end,
       v_provider_user, v_provider_user,
       'platform_commission', v_comm, v_tx_status,
       coalesce(v_b.payment_method, 'cash'),
       format('عمولة رعاية عن %s رقم %s (سعر الخدمة: %s، مستلزمات: %s، %s%%: %s، صافي الكادر: %s)',
              case when v_is_physio then 'جلسة علاج طبيعي' else 'زيارة تمريضية' end,
              substring(p_booking_id::text, 1, 8), v_service, v_supplies, v_rate, v_comm, v_net))
    on conflict (booking_id) where (type = 'platform_commission' and booking_id is not null) do nothing;
  end if;

  return jsonb_build_object(
    'success', true,
    'booking_id', p_booking_id,
    'provider_type', case when v_is_physio then 'physiotherapist' else 'nurse' end,
    'service_price', v_service,
    'supplies_cost', v_supplies,
    'commission_rate', v_rate,
    'commission_amount', v_comm,
    'nurse_net_amount', v_net,
    'wallet_side', case when v_is_physio then 'none' when v_cash then 'commission_debt' else 'pending_payouts' end,
    'commission_status', v_tx_status
  );
end;
$$;

revoke all on function public.record_commission_internal(uuid) from public, anon, authenticated;

-- ───────────────── 2) المشغّل بينادي التنفيذ الوحيد ─────────────────
create or replace function public.record_booking_commission()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.status = 'completed' and old.status is distinct from 'completed'
     and not coalesce(new.commission_recorded, false) then
    perform public.record_commission_internal(new.id);
  end if;
  return new;
end;
$$;

-- ───────────────── 3) الـ RPC بيبقى فحص صلاحية + نفس التنفيذ ─────────────────
create or replace function public.record_visit_commission(p_booking_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_b public.bookings%rowtype;
  v_is_admin boolean := false;
  v_allowed boolean := false;
begin
  if v_uid is null then
    return jsonb_build_object('success', false, 'error', 'not_authenticated');
  end if;

  select * into v_b from public.bookings where id = p_booking_id;
  if not found then
    return jsonb_build_object('success', false, 'error', 'booking_not_found');
  end if;

  select (role = 'admin') into v_is_admin from public.profiles where id = v_uid;

  if v_b.provider_type = 'physiotherapist' or (v_b.nurse_id is null and v_b.physio_id is not null) then
    v_allowed := exists (select 1 from public.physiotherapist_profiles pp
                          where pp.id = coalesce(v_b.physio_id, v_b.nurse_id) and pp.user_id = v_uid);
  else
    v_allowed := exists (select 1 from public.nurse_profiles np
                          where np.id = v_b.nurse_id and np.user_id = v_uid);
  end if;

  if not (coalesce(v_is_admin, false) or v_allowed) then
    return jsonb_build_object('success', false, 'error', 'not_allowed');
  end if;

  return public.record_commission_internal(p_booking_id);
end;
$$;

revoke all on function public.record_visit_commission(uuid) from public, anon;
grant execute on function public.record_visit_commission(uuid) to authenticated;

-- ───────────────── 4) الكاش بيتأكد فورًا: cash_on_visit ─────────────────
create or replace function public.bookings_cash_payment_status()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if coalesce(new.payment_method, '') = 'cash' then
    new.payment_status := 'cash_on_visit';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_bookings_cash_payment_status on public.bookings;
create trigger trg_bookings_cash_payment_status
  before insert or update of payment_method on public.bookings
  for each row execute function public.bookings_cash_payment_status();

-- ───────────────── 5) سقف المديونية وقت إنشاء حجز كاش ─────────────────
create or replace function public.bookings_cash_debt_ceiling()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_debt numeric(12,2) := 0;
  v_reserved numeric(12,2) := 0;
  v_rate numeric(5,2) := 15;
  v_this numeric(12,2) := 0;
  v_total numeric(12,2) := 0;
begin
  if coalesce(new.payment_method, '') <> 'cash' or new.nurse_id is null then
    return new;
  end if;

  select coalesce(commission_debt, 0) into v_debt
    from public.nurse_wallets where nurse_id = new.nurse_id;
  v_debt := coalesce(v_debt, 0);

  select (value->>'percent')::numeric into v_rate
    from public.platform_settings where key = 'commission_rate';
  v_rate := coalesce(v_rate, 15);
  if v_rate <= 0 or v_rate > 100 then v_rate := 15; end if;

  select coalesce(sum(case when coalesce(b.commission_amount, 0) > 0 then b.commission_amount
                           else round(b.price * coalesce(b.commission_rate, v_rate) / 100, 2) end), 0)
    into v_reserved
    from public.bookings b
   where b.nurse_id = new.nurse_id
     and b.status in ('accepted', 'in_progress')
     and coalesce(b.commission_recorded, false) = false
     and coalesce(b.price, 0) > 0;

  v_this := round(coalesce(new.price, 0) * v_rate / 100.0, 2);
  v_total := v_debt + v_reserved + v_this;

  if v_total > 500 then
    raise exception 'provider_debt_limit: الممرض عليه % ج.م، الزيارة دي بتضيف % ج.م، الإجمالي % ج.م، والسقف 500 ج.م (زيادة % ج.م). لازم يسدد قبل حجوزات كاش جديدة.',
      round(v_debt, 2), v_this, round(v_total, 2), round(v_total - 500, 2);
  end if;

  return new;
end;
$$;

drop trigger if exists trg_bookings_cash_debt_ceiling on public.bookings;
create trigger trg_bookings_cash_debt_ceiling
  before insert on public.bookings
  for each row execute function public.bookings_cash_debt_ceiling();

-- ───────────────── 6) ترحيل بيانات: كل حجوزات الكاش القديمة ─────────────────
-- ده تغيير مقصود على بيانات موجودة (54 صف: 46 pending و8 paid). السبب إن
-- حجز كاش مكتوب عليه pending بيدعو الأدمن يعلّمه paid، وده بيفتح نفس ثغرة
-- الاسترداد من باب تاني — مش بس الـ8 اللي مكتوب عليهم paid. الحجوزات دي قبل
-- الإطلاق، وخطر إن الثغرة تفضل في البيانات أكبر من قيمة الحالات القديمة.
-- الشرط بيخلي إعادة تشغيل السطر آمنة (idempotent).
update public.bookings
   set payment_status = 'cash_on_visit'
 where payment_method = 'cash'
   and payment_status is distinct from 'cash_on_visit';
