-- =====================================================================
-- Transfer reference for a patient's bank / wallet transfer.
--
-- Where the payment flow actually lives: submit_patient_payment writes
-- public.financial_transactions (type patient_payment, status
-- pending_review) and updates public.bookings.payment_status. It does not
-- write public.payments.
--
-- public.payments is a leftover from an abandoned design: it has policies
-- and grants, no function writes to it, no app code reads it, and it holds
-- zero rows. Do not put new logic there. It is left alone on purpose.
-- =====================================================================
alter table public.financial_transactions
  add column if not exists reference text;

comment on column public.financial_transactions.reference is
  'Transfer reference the patient typed at checkout (InstaPay / Vodafone Cash). Written by submit_patient_payment and corrected by set_payment_reference while the row is still pending_review. The live payment record is this table, not public.payments.';

-- The added parameter carries a default, so every existing three-argument
-- caller keeps working. The old signature is dropped so there is exactly one
-- submit_patient_payment and no ambiguity about which one runs.
drop function if exists public.submit_patient_payment(uuid, text, text);

CREATE OR REPLACE FUNCTION public.submit_patient_payment(p_booking_id uuid, p_payment_method text, p_receipt_path text, p_reference text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_patient_id UUID;
    v_nurse_id UUID;
    v_nurse_user_id UUID;
    v_total_price NUMERIC;
    v_booking_status TEXT;
    v_payment_status TEXT;
    v_transaction_id UUID;
    v_transaction_status TEXT;
    v_ref TEXT;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.';
    END IF;

    IF p_payment_method NOT IN ('vodafone_cash', 'instapay') THEN
        RAISE EXCEPTION 'طريقة الدفع غير مدعومة.';
    END IF;

    IF p_receipt_path IS NULL
       OR p_receipt_path !~ (
           '^receipts/' || p_booking_id::TEXT || '/[^/]+$'
       ) THEN
        RAISE EXCEPTION 'مسار ملف الإيصال غير صالح.';
    END IF;

    -- رقم عملية التحويل: اختياري، لكن لو اتبعت لازم يكون له معنى.
    IF p_reference IS NOT NULL THEN
        v_ref := btrim(p_reference);
        IF v_ref = '' THEN
            v_ref := NULL;
        END IF;
    END IF;

    IF v_ref IS NOT NULL THEN
        IF length(v_ref) < 4 OR length(v_ref) > 64 THEN
            RAISE EXCEPTION 'رقم عملية التحويل غير صالح.';
        END IF;
        IF v_ref !~ '^[A-Za-z0-9._/-]+$' THEN
            RAISE EXCEPTION 'رقم عملية التحويل غير صالح.';
        END IF;
    END IF;

    SELECT
        b.patient_id,
        b.nurse_id,
        b.total_price,
        b.status,
        b.payment_status
    INTO
        v_patient_id,
        v_nurse_id,
        v_total_price,
        v_booking_status,
        v_payment_status
    FROM public.bookings b
    WHERE b.id = p_booking_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'الحجز غير موجود.';
    END IF;

    IF v_patient_id <> auth.uid() THEN
        RAISE EXCEPTION 'غير مسموح لك بتعديل هذا الحجز.';
    END IF;

    IF v_booking_status IN ('cancelled', 'rejected') THEN
        RAISE EXCEPTION 'لا يمكن دفع حجز ملغي أو مرفوض.';
    END IF;

    IF v_payment_status IN ('approved', 'paid') THEN
        RAISE EXCEPTION 'تم اعتماد دفع هذا الحجز بالفعل.';
    END IF;

    IF v_total_price IS NULL OR v_total_price <= 0 THEN
        RAISE EXCEPTION 'إجمالي الحجز غير صالح.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM storage.objects o
        WHERE o.bucket_id = 'private-docs'
          AND o.name = p_receipt_path
    ) THEN
        RAISE EXCEPTION 'ملف الإيصال غير موجود في التخزين.';
    END IF;

    IF v_nurse_id IS NOT NULL THEN
        SELECT np.user_id
        INTO v_nurse_user_id
        FROM public.nurse_profiles np
        WHERE np.id = v_nurse_id;
    ELSE
        SELECT pp.user_id
        INTO v_nurse_user_id
        FROM public.physiotherapist_profiles pp
        JOIN public.bookings b ON b.physio_id = pp.id
        WHERE b.id = p_booking_id;
    END IF;

    SELECT ft.id, ft.status
    INTO v_transaction_id, v_transaction_status
    FROM public.financial_transactions ft
    WHERE ft.booking_id = p_booking_id
      AND ft.type = 'patient_payment'
    FOR UPDATE;

    IF v_transaction_id IS NOT NULL THEN

        IF v_transaction_status IN ('approved', 'completed') THEN
            RAISE EXCEPTION 'تم تسجيل الدفع بالفعل.';
        END IF;

        UPDATE public.financial_transactions
        SET
            amount = v_total_price,
            status = 'pending_review',
            payment_method = p_payment_method,
            receipt_path = p_receipt_path,
            reference = COALESCE(v_ref, reference),
            reviewed_by = NULL,
            reviewed_at = NULL,
            rejection_reason = NULL,
            notes = 'إيصال دفع جديد مقدم من المريض',
            updated_at = pg_catalog.now()
        WHERE id = v_transaction_id;

    ELSE

        INSERT INTO public.financial_transactions (
            booking_id,
            nurse_id,
            nurse_user_id,
            user_id,
            patient_id,
            type,
            amount,
            status,
            payment_method,
            receipt_path,
            reference,
            notes
        )
        VALUES (
            p_booking_id,
            v_nurse_id,
            v_nurse_user_id,
            v_patient_id,
            v_patient_id,
            'patient_payment',
            v_total_price,
            'pending_review',
            p_payment_method,
            p_receipt_path,
            v_ref,
            'إيصال دفع مقدم من المريض'
        );

    END IF;

    UPDATE public.bookings
    SET
        payment_method = p_payment_method,
        payment_status = 'pending_review',
        payment_receipt_path = p_receipt_path,
        payment_reviewed_by = NULL,
        payment_reviewed_at = NULL,
        payment_rejection_reason = NULL
    WHERE id = p_booking_id;

    RETURN pg_catalog.jsonb_build_object(
        'success', TRUE,
        'message', 'تم تسجيل إيصال الدفع بنجاح وهو قيد المراجعة.',
        'total_price', v_total_price
    );
END;
$function$;

revoke all on function public.submit_patient_payment(uuid, text, text, text) from public, anon;
grant execute on function public.submit_patient_payment(uuid, text, text, text) to authenticated;

-- ---------------------------------------------------------------------
-- Correcting a reference, narrowly.
-- Ownership and pending status are checked, a blank reference is refused
-- rather than stored, the length is bounded, and once the transaction is no
-- longer pending_review the reference cannot move at all: a reference that
-- changes under a confirmed payment is worse than one that is wrong.
-- ---------------------------------------------------------------------
create or replace function public.set_payment_reference(
  p_transaction_id uuid,
  p_reference      text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_ref text;
  v_row record;
begin
  if v_uid is null then return jsonb_build_object('ok', false, 'error', 'not_authenticated'); end if;

  v_ref := btrim(coalesce(p_reference, ''));
  if v_ref = '' then return jsonb_build_object('ok', false, 'error', 'reference_required'); end if;
  if length(v_ref) < 4 or length(v_ref) > 64 then return jsonb_build_object('ok', false, 'error', 'reference_invalid_length'); end if;
  if v_ref !~ '^[A-Za-z0-9._/-]+$' then return jsonb_build_object('ok', false, 'error', 'reference_invalid_characters'); end if;

  select * into v_row from public.financial_transactions where id = p_transaction_id for update;
  if not found then return jsonb_build_object('ok', false, 'error', 'transaction_not_found'); end if;
  if v_row.type <> 'patient_payment' then return jsonb_build_object('ok', false, 'error', 'not_a_patient_payment'); end if;
  if v_row.user_id <> v_uid and v_row.patient_id <> v_uid then
    return jsonb_build_object('ok', false, 'error', 'not_your_payment');
  end if;
  if v_row.status <> 'pending_review' then
    return jsonb_build_object('ok', false, 'error', 'not_pending', 'status', v_row.status);
  end if;

  update public.financial_transactions
     set reference = v_ref, updated_at = pg_catalog.now()
   where id = p_transaction_id;

  return jsonb_build_object('ok', true, 'reference', v_ref);
end $$;

revoke all on function public.set_payment_reference(uuid, text) from public, anon;
grant execute on function public.set_payment_reference(uuid, text) to authenticated;
