-- ════════════════════════════════════════════════════════════════════════════
-- رعاية | الاسترداد + تتبّع الموقع أثناء الزيارة + سياسة الاحتفاظ
-- ════════════════════════════════════════════════════════════════════════════
--
-- اقرأ ده قبل أي تعديل — الجدولين دول مش بديل عن بعض:
--
--   provider_presence  = «متاح للشغل دلوقتي» للعرض في المطابقة.
--                        صف واحد لكل كادر (upsert)، ونافذة 3 دقائق.
--                        بيتكتب من التطبيق مباشرة، ومابيتقرأش كمسار.
--
--   provider_locations = «مكانه إيه وهو في الزيارة» — مسار نقاط أثناء
--                        الرحلة. صف لكل نقطة، مربوط بـ booking_id،
--                        وبيتقرأ من المريض والإدارة.
--
-- الخلط بينهم بيكسر حاجتين: لو كتبت التتبع في provider_presence، الكادر
-- يظهر «متاح» وهو في نص زيارة؛ ولو كتبت الحضور في provider_locations،
-- المطابقة مش هتلاقيه. ممنوع التبادل.
--
-- سياسة الاحتفاظ (retention):
--   provider_locations: النقاط بتتحفظ 24 ساعة بعد اكتمال الزيارة، أو 24 ساعة
--     بعد إلغاء/رفض الحجز. سقف أمان: أي نقطة أقدم من 7 أيام بتتحذف مهما كان.
--     التنظيف: purge_old_locations() كل ساعة (cron: purge-locations).
--   provider_presence: الصفوف اللي ماحدّثتش خلال 24 ساعة بتتحذف؛ الصف بيرجع
--     أول ما الكادر يفتح التطبيق. التنظيف: purge_stale_presence() يوميًا
--     (cron: purge-presence).
--
-- الاسترداد: مفيش فلاج جديد. الحجز عنده refund_owed (فلاج) و refund_note.
--   admin_record_refund بيستخدمهم: refund_owed بيفضل true لحد ما إجمالي
--   المسترد يوصل المبلغ المدفوع، وبعدها بيبقى false. ومفيش استرداد يتكرر
--   على نفس الدفعة: الإجمالي المسترد ما يعديش المدفوع، وطلبين متطابقين
--   في أقل من 10 دقايق بيترفضوا.
-- ════════════════════════════════════════════════════════════════════════════

-- ───────────────────────── 1) الاسترداد: مرة واحدة لكل دفعة ─────────────────
create or replace function public.admin_record_refund(
  p_booking_id uuid,
  p_amount numeric,
  p_method text default null,
  p_reason text default null,
  p_receipt_path text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_b record;
  v_id uuid;
  v_nurse_user uuid;
  v_paid numeric(12,2) := 0;
  v_refunded numeric(12,2) := 0;
  v_new_total numeric(12,2);
  v_owed boolean;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  if not public.is_admin() then raise exception 'not_allowed'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'invalid_amount'; end if;

  select * into v_b from public.bookings where id = p_booking_id for update;
  if not found then raise exception 'booking_not_found'; end if;

  -- المدفوع فعلاً: قيود patient_payment المعتمدة، وإلا حالة دفع الحجز.
  select coalesce(sum(amount), 0) into v_paid
    from public.financial_transactions
   where booking_id = p_booking_id
     and type = 'patient_payment'
     and status in ('approved', 'completed');

  if v_paid <= 0 and v_b.payment_status in ('paid', 'approved') then
    v_paid := coalesce(v_b.total_price, 0);
  end if;
  if v_paid <= 0 then
    raise exception 'no_payment_to_refund';
  end if;

  -- المسترد قبل كده (المعلق بيحسب، المرفوض لأ).
  select coalesce(sum(amount), 0) into v_refunded
    from public.financial_transactions
   where booking_id = p_booking_id
     and type in ('refund', 'patient_refund')
     and status in ('approved', 'completed', 'pending_review');

  if v_refunded + p_amount > v_paid + 0.009 then
    raise exception 'refund_exceeds_paid';
  end if;

  -- ضغط مزدوج على نفس الزرار: نفس المبلغ في أقل من 10 دقايق.
  if exists (
    select 1 from public.financial_transactions
     where booking_id = p_booking_id
       and type in ('refund', 'patient_refund')
       and status in ('approved', 'completed', 'pending_review')
       and amount = p_amount
       and created_at > now() - interval '10 minutes'
  ) then
    raise exception 'duplicate_refund';
  end if;

  -- financial_transactions.nurse_id -> nurse_profiles.id, nurse_user_id -> profiles.id
  if v_b.nurse_id is not null then
    select user_id into v_nurse_user from public.nurse_profiles where id = v_b.nurse_id;
  end if;

  insert into public.financial_transactions
    (booking_id, patient_id, nurse_id, nurse_user_id, type, amount, status,
     payment_method, receipt_path, notes, reviewed_by, reviewed_at)
  values
    (p_booking_id, v_b.patient_id, v_b.nurse_id, v_nurse_user, 'refund', p_amount, 'approved',
     p_method, p_receipt_path, p_reason, auth.uid(), now())
  returning id into v_id;

  v_new_total := round(v_refunded + p_amount, 2);
  v_owed := v_new_total < v_paid - 0.009;

  update public.bookings
     set refund_owed = v_owed,
         refund_note = case
           when v_owed then coalesce(p_reason, refund_note)
           else null
         end
   where id = p_booking_id;

  insert into public.notifications (user_id, title, message, type, link)
  values (v_b.patient_id, 'تم استرداد مبلغ',
    'تم تسجيل استرداد ' || p_amount::text || ' ج.م على حجزك. بيرجع لحسابك حسب وسيلة الدفع.',
    'payment', '/pages/patient-dashboard.html');

  insert into public.admin_audit_logs (admin_id, action, target_user_id, entity_type, entity_id, details, notes)
  values (auth.uid(), 'refund_recorded', v_b.patient_id, 'bookings', p_booking_id::text,
    jsonb_build_object('amount', p_amount, 'method', p_method, 'reason', p_reason,
                       'paid', v_paid, 'refunded_total', v_new_total, 'refund_owed', v_owed),
    'تسجيل استرداد');

  return jsonb_build_object(
    'success', true,
    'transaction_id', v_id,
    'amount', p_amount,
    'paid_total', v_paid,
    'refunded_total', v_new_total,
    'refund_owed', v_owed
  );
end;
$$;

revoke all on function public.admin_record_refund(uuid, numeric, text, text, text) from public, anon;
grant execute on function public.admin_record_refund(uuid, numeric, text, text, text) to authenticated;

-- ─────────────── 2) كاتب الموقع: نقطة كل 10 ثواني كحد أقصى ───────────────
create or replace function public.record_provider_location(
  p_booking_id uuid,
  p_lat double precision,
  p_lng double precision,
  p_accuracy_m double precision default null
) returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_b public.bookings%rowtype;
  v_owns boolean := false;
  v_last_id uuid;
  v_last_at timestamptz;
  v_id uuid;
begin
  if v_uid is null then raise exception 'not_authenticated'; end if;
  if p_lat is null or p_lng is null
     or p_lat < -90 or p_lat > 90 or p_lng < -180 or p_lng > 180 then
    raise exception 'invalid_coordinates';
  end if;

  select * into v_b from public.bookings where id = p_booking_id;
  if not found then raise exception 'booking_not_found'; end if;

  -- صاحب الزيارة: ممرض أو أخصائي علاج طبيعي.
  if v_b.nurse_id is not null and exists (
    select 1 from public.nurse_profiles np
     where np.id = v_b.nurse_id and np.user_id = v_uid
  ) then
    v_owns := true;
  elsif v_b.physio_id is not null and exists (
    select 1 from public.physiotherapist_profiles pp
     where pp.id = v_b.physio_id and pp.user_id = v_uid
  ) then
    v_owns := true;
  end if;

  if not v_owns then
    raise exception 'not_your_booking';
  end if;
  if v_b.status not in ('accepted', 'in_progress') or v_b.visit_completed_at is not null then
    raise exception 'booking_not_active';
  end if;

  -- حد أدنى 10 ثواني بين النقاط: الطلب الأسرع بيرجع آخر نقطة من غير تكرار.
  select id, recorded_at into v_last_id, v_last_at
    from public.provider_locations
   where booking_id = p_booking_id
   order by recorded_at desc
   limit 1;

  if v_last_id is not null and v_last_at > now() - interval '10 seconds' then
    return v_last_id;
  end if;

  insert into public.provider_locations (booking_id, provider_id, lat, lng, accuracy_m, recorded_at)
  values (p_booking_id, v_uid, p_lat, p_lng, p_accuracy_m, now())
  returning id into v_id;

  return v_id;
end;
$$;

revoke all on function public.record_provider_location(uuid, double precision, double precision, double precision) from public, anon;
grant execute on function public.record_provider_location(uuid, double precision, double precision, double precision) to authenticated;

-- ───────────────────────── 3) التنظيف وسياسة الاحتفاظ ─────────────────────────
create or replace function public.purge_old_locations()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_deleted integer;
begin
  delete from public.provider_locations pl
   using public.bookings b
   where b.id = pl.booking_id
     and (
       b.visit_completed_at < now() - interval '24 hours'
       or (b.status in ('cancelled', 'rejected', 'expired') and b.created_at < now() - interval '24 hours')
     );

  get diagnostics v_deleted = row_count;

  -- سقف أمان: مفيش نقطة تعيش أكتر من 7 أيام مهما كان.
  delete from public.provider_locations where recorded_at < now() - interval '7 days';

  return v_deleted;
end;
$$;

revoke all on function public.purge_old_locations() from public, anon, authenticated;

create or replace function public.purge_stale_presence()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_deleted integer;
begin
  delete from public.provider_presence where updated_at < now() - interval '24 hours';
  get diagnostics v_deleted = row_count;
  return v_deleted;
end;
$$;

revoke all on function public.purge_stale_presence() from public, anon, authenticated;

select cron.unschedule(jobid) from cron.job where jobname in ('purge-locations', 'purge-presence');
select cron.schedule('purge-locations', '17 * * * *', 'select public.purge_old_locations();');
select cron.schedule('purge-presence', '41 3 * * *', 'select public.purge_stale_presence();');
