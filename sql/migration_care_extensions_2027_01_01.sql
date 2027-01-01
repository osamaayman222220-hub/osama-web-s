-- ════════════════════════════════════════════════════════════════════════════
-- رعاية | توسيع وصول المفوَّض للخمسة الباقية + الاسترداد لصاحب الدفع
-- إضافة فقط: سياسات إضافية ودوال مساعدة، وتعديل admin_record_refund.
-- ════════════════════════════════════════════════════════════════════════════
--
-- القاعدة المكتوبة: المفوَّض بيوصل بالظبط للحاجة اللي الصلاحية الممنوحة بتغطيها،
-- ومش بيوصل لهوية المريض ولا وسائل الدفع المحفوظة ولا إعدادات الحساب.
-- (ملاحظة: مفيش في القاعدة جدول لوسائل دفع محفوظة أصلاً — لو اتضاف، مابيتوسّعش.)
--
--   can_book            → ترتيب الرعاية: الطلبات، الحجز المتكرر، طلبات المستلزمات
--   can_view_reports    → التقارير، الموقع أثناء الزيارة، الملف الطبيعي
--   can_book + can_view_reports مع بعض → مراسلة الكادر على الحجز
--   can_pay             → الدفع، ومشاهدة اللي دفعه هو بس
--
-- الاسترداد بيرجع للي دفع: payments.paid_by → payments.user_id → bookings.patient_id.
-- مفيش payer على الحجز نفسه، عشان مايبقاش عندنا مصدرين للحقيقة.
-- ════════════════════════════════════════════════════════════════════════════

-- ─────────────────────────── 1) دوال مساعدة إضافية ───────────────────────────
create or replace function public.care_can_pay_for(p_patient_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.care_links cl
     where cl.patient_id = p_patient_id
       and cl.caregiver_id = auth.uid()
       and cl.status = 'active'
       and cl.accepted_at is not null
       and cl.can_pay
  );
$$;

create or replace function public.care_can_view_patient_reports(p_patient_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.care_links cl
     where cl.patient_id = p_patient_id
       and cl.caregiver_id = auth.uid()
       and cl.status = 'active'
       and cl.accepted_at is not null
       and cl.can_view_reports
  );
$$;

-- المراسلة على حجز: الرابط النشط + الصلاحيتين مع بعض + الحجز مش مخفي.
create or replace function public.care_can_message(p_booking_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.care_can_view_booking(p_booking_id)
     and exists (
       select 1 from public.bookings b
         join public.care_links cl on cl.patient_id = b.patient_id
        where b.id = p_booking_id
          and cl.caregiver_id = auth.uid()
          and cl.status = 'active'
          and cl.can_book
          and cl.can_view_reports
     );
$$;

create or replace function public.care_can_view_case(p_case_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.physio_cases c
     where c.id = p_case_id
       and public.care_can_view_patient_reports(c.patient_id)
  );
$$;

revoke all on function public.care_can_pay_for(uuid) from public, anon;
revoke all on function public.care_can_view_patient_reports(uuid) from public, anon;
revoke all on function public.care_can_message(uuid) from public, anon;
revoke all on function public.care_can_view_case(uuid) from public, anon;
grant execute on function public.care_can_pay_for(uuid) to authenticated;
grant execute on function public.care_can_view_patient_reports(uuid) to authenticated;
grant execute on function public.care_can_message(uuid) to authenticated;
grant execute on function public.care_can_view_case(uuid) to authenticated;

-- ───────────────────── 2) الدفع: الصلاحية الصح هي can_pay ─────────────────────
drop policy if exists payments_insert_caregiver on public.payments;
create policy payments_insert_caregiver on public.payments for insert to authenticated with check (
  public.is_admin() or (
    user_id = auth.uid()
    and paid_by = auth.uid()
    and status = 'pending'
    and commission = 0
    and vat = 0
    and exists (
      select 1 from public.bookings b
       where b.id = payments.booking_id
         and public.care_can_pay_for(b.patient_id)
         and payments.amount = coalesce(b.total_price, b.price)
         and (payments.provider_id is null
              or payments.provider_id = b.nurse_id
              or payments.provider_id = b.physio_id)
    )
  )
);

-- ───────────────────── 3) رسائل الحجز: can_book + can_view_reports ─────────────────────
drop policy if exists care_booking_messages_read on public.booking_messages;
create policy care_booking_messages_read on public.booking_messages for select to authenticated
  using (public.care_can_message(booking_id));

drop policy if exists care_booking_messages_insert on public.booking_messages;
create policy care_booking_messages_insert on public.booking_messages for insert to authenticated
  with check (sender_id = auth.uid() and public.care_can_message(booking_id));

-- ───────────────────── 4) الموقع أثناء الزيارة: can_view_reports ─────────────────────
drop policy if exists care_provider_locations_read on public.provider_locations;
create policy care_provider_locations_read on public.provider_locations for select to authenticated
  using (public.care_can_view_reports(booking_id));

-- ───────────────────── 5) المستلزمات: can_book ─────────────────────
drop policy if exists care_supplies_read on public.medical_supplies_requests;
create policy care_supplies_read on public.medical_supplies_requests for select to authenticated
  using (public.care_can_book_for(patient_id));

drop policy if exists care_supplies_update on public.medical_supplies_requests;
create policy care_supplies_update on public.medical_supplies_requests for update to authenticated
  using (public.care_can_book_for(patient_id))
  with check (public.care_can_book_for(patient_id));

-- ───────────────────── 6) الملف الطبيعي: can_view_reports، قراءة بس ─────────────────────
drop policy if exists care_physio_cases_read on public.physio_cases;
create policy care_physio_cases_read on public.physio_cases for select to authenticated
  using (public.care_can_view_patient_reports(patient_id));

drop policy if exists care_physio_plans_read on public.physio_plans;
create policy care_physio_plans_read on public.physio_plans for select to authenticated
  using (public.care_can_view_case(case_id));

drop policy if exists care_physio_sessions_read on public.physio_sessions;
create policy care_physio_sessions_read on public.physio_sessions for select to authenticated
  using (exists (select 1 from public.physio_plans p where p.id = plan_id and public.care_can_view_case(p.case_id)));

drop policy if exists care_physio_exercises_read on public.physio_exercises;
create policy care_physio_exercises_read on public.physio_exercises for select to authenticated
  using (exists (select 1 from public.physio_plans p where p.id = plan_id and public.care_can_view_case(p.case_id)));

drop policy if exists care_physio_exercise_logs_read on public.physio_exercise_logs;
create policy care_physio_exercise_logs_read on public.physio_exercise_logs for select to authenticated
  using (public.care_can_view_patient_reports(patient_id));

drop policy if exists care_physio_case_files_read on public.physio_case_files;
create policy care_physio_case_files_read on public.physio_case_files for select to authenticated
  using (public.care_can_view_case(case_id));

-- ───────────────────── 7) الحجز المتكرر: can_book (يقدر يوقف الجدول) ─────────────────────
drop policy if exists care_recurring_read on public.recurring_bookings;
create policy care_recurring_read on public.recurring_bookings for select to authenticated
  using (public.care_can_book_for(patient_id));

drop policy if exists care_recurring_update on public.recurring_bookings;
create policy care_recurring_update on public.recurring_bookings for update to authenticated
  using (public.care_can_book_for(patient_id))
  with check (public.care_can_book_for(patient_id));

drop policy if exists care_recurring_details_read on public.recurring_booking_details;
create policy care_recurring_details_read on public.recurring_booking_details for select to authenticated
  using (exists (
    select 1 from public.recurring_bookings r
     where r.id = recurring_id and public.care_can_book_for(r.patient_id)
  ));

drop policy if exists care_recurring_occurrences_read on public.recurring_occurrences;
create policy care_recurring_occurrences_read on public.recurring_occurrences for select to authenticated
  using (exists (
    select 1 from public.recurring_bookings r
     where r.id = recurring_id and public.care_can_book_for(r.patient_id)
  ));

-- ───────────────── 8) الاسترداد بيرجع للي دفع ─────────────────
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
  v_payer uuid;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  if not public.is_admin() then raise exception 'not_allowed'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'invalid_amount'; end if;

  select * into v_b from public.bookings where id = p_booking_id for update;
  if not found then raise exception 'booking_not_found'; end if;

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

  select coalesce(sum(amount), 0) into v_refunded
    from public.financial_transactions
   where booking_id = p_booking_id
     and type in ('refund', 'patient_refund')
     and status in ('approved', 'completed', 'pending_review');

  if v_refunded + p_amount > v_paid + 0.009 then
    raise exception 'refund_exceeds_paid';
  end if;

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

  -- صاحب الدفع: paid_by، وإلا اللي رفع الدفع، وإلا المريض نفسه.
  -- payments.status المسموح: pending / awaiting_review / paid / failed / refunded،
  -- فالمدفوع فعلاً هو 'paid' بس.
  select coalesce(p.paid_by, p.user_id)
    into v_payer
    from public.payments p
   where p.booking_id = p_booking_id
     and p.status = 'paid'
   order by p.created_at desc
   limit 1;

  v_payer := coalesce(v_payer, v_b.patient_id);

  if v_b.nurse_id is not null then
    select user_id into v_nurse_user from public.nurse_profiles where id = v_b.nurse_id;
  end if;

  insert into public.financial_transactions
    (booking_id, patient_id, user_id, nurse_id, nurse_user_id, type, amount, status,
     payment_method, receipt_path, notes, reviewed_by, reviewed_at)
  values
    (p_booking_id, v_b.patient_id, v_payer, v_b.nurse_id, v_nurse_user, 'refund', p_amount,
     'approved', p_method, p_receipt_path, p_reason, auth.uid(), now())
  returning id into v_id;

  v_new_total := round(v_refunded + p_amount, 2);
  v_owed := v_new_total < v_paid - 0.009;

  update public.bookings
     set refund_owed = v_owed,
         refund_note = case when v_owed then coalesce(p_reason, refund_note) else null end
   where id = p_booking_id;

  -- اللي دفع هو اللي بيتبلّغ؛ ولو حد تاني، المريض بياخد نسخة.
  insert into public.notifications (user_id, title, message, type, link)
  values (v_payer, 'تم استرداد مبلغ',
    'تم تسجيل استرداد ' || p_amount::text || ' ج.م على الحجز. بيرجع لحسابك حسب وسيلة الدفع.',
    'payment', '/pages/patient-dashboard.html');

  if v_payer <> v_b.patient_id then
    insert into public.notifications (user_id, title, message, type, link)
    values (v_b.patient_id, 'تم استرداد مبلغ على حجزك',
      'اتسجل استرداد ' || p_amount::text || ' ج.م ورجع لصاحب الدفع.',
      'payment', '/pages/patient-dashboard.html');
  end if;

  insert into public.admin_audit_logs (admin_id, action, target_user_id, entity_type, entity_id, details, notes)
  values (auth.uid(), 'refund_recorded', v_b.patient_id, 'bookings', p_booking_id::text,
    jsonb_build_object('amount', p_amount, 'method', p_method, 'reason', p_reason,
                       'paid', v_paid, 'refunded_total', v_new_total, 'refund_owed', v_owed,
                       'payer', v_payer),
    'تسجيل استرداد');

  return jsonb_build_object(
    'success', true, 'transaction_id', v_id, 'amount', p_amount,
    'paid_total', v_paid, 'refunded_total', v_new_total,
    'refund_owed', v_owed, 'payer', v_payer
  );
end;
$$;

revoke all on function public.admin_record_refund(uuid, numeric, text, text, text) from public, anon;
grant execute on function public.admin_record_refund(uuid, numeric, text, text, text) to authenticated;
