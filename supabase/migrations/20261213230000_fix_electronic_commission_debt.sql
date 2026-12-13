ALTER TABLE public.bookings ADD COLUMN IF NOT EXISTS commission_reserved_at timestamptz;

-- CareNest: prevent electronic payments from creating nurse commission debt.
-- Commission remains calculated on service price only; supplies remain 100% for provider.
-- Cash bookings create commission_debt. Electronic bookings do not create debt.
-- The unique partial index idx_unique_booking_commission keeps one commission row per booking.

CREATE OR REPLACE FUNCTION public.record_booking_commission()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $function$
DECLARE
    v_provider_user_id uuid;
    v_rate numeric(5,2) := 15.00;
    v_setting jsonb;
    v_service_price numeric(10,2);
    v_supplies numeric(10,2);
    v_total numeric(10,2);
    v_commission numeric(10,2);
    v_provider_net numeric(10,2);
    v_inserted_id uuid;
    v_is_physio boolean := false;
BEGIN
    -- Record once, when a booking first becomes completed.
    IF NEW.status IS DISTINCT FROM 'completed'
       OR OLD.status = 'completed'
       OR COALESCE(NEW.commission_recorded, false) THEN
        RETURN NEW;
    END IF;

    v_service_price := GREATEST(COALESCE(NEW.price, 0), 0);
    v_supplies := GREATEST(COALESCE(NEW.supplies_cost, 0), 0);
    v_total := v_service_price + v_supplies;

    -- Resolve the provider account.
    IF NEW.provider_type = 'physiotherapist' OR NEW.physio_id IS NOT NULL THEN
        v_is_physio := true;
        SELECT user_id INTO v_provider_user_id
        FROM public.physiotherapist_profiles
        WHERE id = NEW.physio_id;

        IF v_provider_user_id IS NULL THEN
            RAISE EXCEPTION 'ملف أخصائي العلاج الطبيعي المرتبط بالحجز غير موجود';
        END IF;
    ELSE
        SELECT user_id INTO v_provider_user_id
        FROM public.nurse_profiles
        WHERE id = NEW.nurse_id;

        IF v_provider_user_id IS NULL THEN
            RAISE EXCEPTION 'ملف الممرض المرتبط بالحجز غير موجود';
        END IF;
    END IF;

    -- Read the current platform commission setting.
    SELECT value INTO v_setting
    FROM public.platform_settings
    WHERE key = 'commission_rate'
    LIMIT 1;

    IF v_setting IS NOT NULL THEN
        v_rate := COALESCE(
            NULLIF(v_setting->>'percent', '')::numeric,
            NULLIF(v_setting->>'rate', '')::numeric,
            15.00
        );
    END IF;

    IF v_rate < 0 OR v_rate > 100 THEN
        RAISE EXCEPTION 'نسبة العمولة غير صحيحة: %', v_rate;
    END IF;

    -- Commission applies to service price only; supplies are passed through in full.
    v_commission := ROUND(v_service_price * v_rate / 100.0, 2);
    v_provider_net := ROUND(v_service_price - v_commission + v_supplies, 2);

    IF v_commission > 0 THEN
        INSERT INTO public.financial_transactions (
            booking_id, nurse_id, nurse_user_id, user_id, patient_id,
            type, amount, status, payment_method, notes
        )
        VALUES (
            NEW.id,
            CASE WHEN v_is_physio THEN NULL ELSE NEW.nurse_id END,
            v_provider_user_id,
            v_provider_user_id,
            NEW.patient_id,
            'platform_commission',
            v_commission,
            'completed',
            COALESCE(NEW.payment_method, 'cash'),
            format(
                'عمولة رعاية عن زيارة مكتملة. الخدمة: %s، المستلزمات: %s، النسبة: %s%%، العمولة: %s، صافي مقدم الخدمة: %s',
                v_service_price, v_supplies, v_rate, v_commission, v_provider_net
            )
        )
        ON CONFLICT (booking_id)
          WHERE type = 'platform_commission' AND booking_id IS NOT NULL
        DO NOTHING
        RETURNING id INTO v_inserted_id;

        -- Update nurse wallet only when this transaction was newly inserted.
        IF v_inserted_id IS NOT NULL AND NOT v_is_physio THEN
            INSERT INTO public.nurse_wallets (
                nurse_id, nurse_user_id, commission_debt,
                total_visits_revenue, total_commissions_due, updated_at
            )
            VALUES (
                NEW.nurse_id,
                v_provider_user_id,
                CASE WHEN COALESCE(NEW.payment_method, 'cash') = 'cash'
                          AND NEW.commission_reserved_at IS NULL
                     THEN v_commission ELSE 0 END,
                v_total,
                v_commission,
                now()
            )
            ON CONFLICT (nurse_id) DO UPDATE
            SET
                -- Only cash bookings create a provider debt.
                commission_debt = public.nurse_wallets.commission_debt
                    + CASE WHEN COALESCE(NEW.payment_method, 'cash') = 'cash'
                          AND NEW.commission_reserved_at IS NULL
                           THEN EXCLUDED.total_commissions_due ELSE 0 END,
                total_visits_revenue = public.nurse_wallets.total_visits_revenue
                    + EXCLUDED.total_visits_revenue,
                -- Keep this cumulative commission metric for all payment methods.
                total_commissions_due = public.nurse_wallets.total_commissions_due
                    + EXCLUDED.total_commissions_due,
                updated_at = now();
        END IF;
    END IF;

    -- Persist the calculated split on the booking.
    UPDATE public.bookings
    SET
        total_price = v_total,
        commission_rate = v_rate,
        commission_amount = v_commission,
        nurse_net_amount = v_provider_net,
        commission_recorded = true
    WHERE id = NEW.id;

    RETURN NEW;
END;
$function$;

ALTER FUNCTION public.record_booking_commission() OWNER TO postgres;


-- Reserve cash commission at acceptance, and release it on cancellation.
-- Existing accepted bookings without a reservation marker remain included in the
-- legacy reserved-commission calculation until they are completed/cancelled.
CREATE OR REPLACE FUNCTION public.protect_booking_updates()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions, pg_temp
AS $function$
DECLARE
    v_has_valid_code boolean := false;
    v_nurse_user_id uuid;
    v_rate numeric(5,2);
    v_current_debt numeric(12,2);
    v_reserved_commission numeric(12,2);
    v_new_commission numeric(12,2);
BEGIN
    IF NEW.status IS NOT DISTINCT FROM OLD.status THEN
        IF NEW.updated_at IS DISTINCT FROM OLD.updated_at THEN
            RAISE EXCEPTION 'لا يمكن تعديل وقت الحجز دون تغيير حالته.';
        END IF;
        RETURN NEW;
    END IF;

    NEW.updated_at := transaction_timestamp();

    IF NEW.status = 'in_progress' THEN
        IF OLD.status IS DISTINCT FROM 'accepted' THEN
            RAISE EXCEPTION 'لا يمكن بدء الزيارة إلا من حالة مقبول.';
        END IF;
        SELECT EXISTS (
            SELECT 1 FROM public.visit_codes
            WHERE booking_id = NEW.id
              AND code_type = 'start'
              AND is_used = true
              AND used_at = transaction_timestamp()
        ) INTO v_has_valid_code;
        IF NOT v_has_valid_code THEN
            RAISE EXCEPTION 'يجب تأكيد كود بداية الزيارة الصحيح.';
        END IF;
        RETURN NEW;
    END IF;

    IF NEW.status = 'completed' THEN
        IF OLD.status IS DISTINCT FROM 'in_progress' THEN
            RAISE EXCEPTION 'لا يمكن إنهاء الزيارة إلا إذا كانت جارية.';
        END IF;
        SELECT EXISTS (
            SELECT 1 FROM public.visit_codes
            WHERE booking_id = NEW.id
              AND code_type = 'end'
              AND is_used = true
              AND used_at = transaction_timestamp()
        ) INTO v_has_valid_code;
        IF NOT v_has_valid_code THEN
            RAISE EXCEPTION 'يجب تأكيد كود إنهاء الزيارة الصحيح.';
        END IF;
        RETURN NEW;
    END IF;

    -- Reserve cash commission once on nurse acceptance. Electronic bookings
    -- and physiotherapy bookings do not use the nurse commission-debt wallet.
    IF OLD.status = 'pending'
       AND NEW.status = 'accepted'
       AND NOT public.is_admin()
       AND NEW.provider_type IS DISTINCT FROM 'physiotherapist'
       AND NEW.physio_id IS NULL
       AND COALESCE(NEW.payment_method, 'cash') = 'cash'
    THEN
        IF NEW.nurse_id IS NULL OR NEW.price IS NULL OR NEW.price <= 0 THEN
            RAISE EXCEPTION 'بيانات الممرض أو سعر الزيارة غير صحيحة.';
        END IF;

        SELECT user_id INTO v_nurse_user_id
        FROM public.nurse_profiles
        WHERE id = NEW.nurse_id;
        IF v_nurse_user_id IS NULL THEN
            RAISE EXCEPTION 'لم يتم العثور على حساب الممرض.';
        END IF;

        SELECT COALESCE((value->>'percent')::numeric, 15)
        INTO v_rate
        FROM public.platform_settings
        WHERE key = 'commission_rate';
        v_rate := COALESCE(v_rate, 15);
        IF v_rate < 0 OR v_rate > 100 THEN
            RAISE EXCEPTION 'نسبة العمولة غير صحيحة.';
        END IF;

        INSERT INTO public.nurse_wallets (nurse_id, nurse_user_id)
        VALUES (NEW.nurse_id, v_nurse_user_id)
        ON CONFLICT (nurse_id) DO NOTHING;

        SELECT commission_debt
        INTO v_current_debt
        FROM public.nurse_wallets
        WHERE nurse_id = NEW.nurse_id
        FOR UPDATE;
        v_current_debt := COALESCE(v_current_debt, 0);

        -- Only legacy accepted/in-progress bookings without a reservation
        -- marker are added here; newly accepted cash bookings are in wallet debt.
        SELECT COALESCE(SUM(
            CASE WHEN COALESCE(b.commission_amount, 0) > 0
                 THEN b.commission_amount
                 ELSE ROUND(b.price * COALESCE(b.commission_rate, v_rate) / 100, 2)
            END
        ), 0)
        INTO v_reserved_commission
        FROM public.bookings b
        WHERE b.nurse_id = NEW.nurse_id
          AND b.id <> NEW.id
          AND b.status IN ('accepted', 'in_progress')
          AND COALESCE(b.commission_recorded, false) = false
          AND b.commission_reserved_at IS NULL
          AND COALESCE(b.payment_method, 'cash') = 'cash'
          AND b.price > 0;

        v_new_commission := ROUND(NEW.price * v_rate / 100, 2);
        IF v_current_debt + v_reserved_commission + v_new_commission > 500 THEN
            RAISE EXCEPTION 'لا يمكن قبول الزيارة. الحد الأقصى لمديونية الممرض 500 جنيه.';
        END IF;

        UPDATE public.nurse_wallets
        SET commission_debt = commission_debt + v_new_commission,
            updated_at = now()
        WHERE nurse_id = NEW.nurse_id;

        NEW.commission_reserved_at := transaction_timestamp();
        NEW.commission_rate := v_rate;
        NEW.commission_amount := v_new_commission;
    END IF;

    -- Release a cash reservation exactly once when an accepted booking is cancelled.
    IF OLD.status = 'accepted'
       AND NEW.status = 'cancelled'
       AND OLD.commission_reserved_at IS NOT NULL
       AND COALESCE(OLD.payment_method, 'cash') = 'cash'
       AND OLD.nurse_id IS NOT NULL
    THEN
        UPDATE public.nurse_wallets
        SET commission_debt = GREATEST(0, commission_debt - COALESCE(OLD.commission_amount, 0)),
            updated_at = now()
        WHERE nurse_id = OLD.nurse_id;
        NEW.commission_reserved_at := NULL;
    END IF;

    IF public.is_admin() THEN
        RETURN NEW;
    END IF;

    IF OLD.status = 'pending'
       AND NEW.status IN ('accepted', 'rejected', 'cancelled') THEN
        RETURN NEW;
    END IF;

    IF OLD.status = 'accepted' AND NEW.status = 'cancelled' THEN
        RETURN NEW;
    END IF;

    RAISE EXCEPTION 'انتقال حالة الحجز غير مسموح من % إلى %', OLD.status, NEW.status;
END;
$function$;

ALTER FUNCTION public.protect_booking_updates() OWNER TO postgres;


-- The current completion trigger already records platform_commission and
-- flips commission_recorded. Do not call record_visit_commission() afterward:
-- that RPC is a second ledger path and its legacy payout flag is not present
-- in the current bookings schema.
--
-- Add a narrowly-scoped helper for electronic payouts. It can only be invoked
-- by an authenticated provider/admin after the patient payment is approved.
CREATE OR REPLACE FUNCTION public.credit_verified_electronic_provider_payout(p_booking_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
    v_booking public.bookings%ROWTYPE;
    v_user_id uuid := auth.uid();
    v_nurse_user_id uuid;
    v_nurse_profile_id uuid;
    v_net numeric(12,2);
    v_is_admin boolean := false;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.';
    END IF;

    SELECT * INTO v_booking
    FROM public.bookings
    WHERE id = p_booking_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'الحجز غير موجود.';
    END IF;

    IF v_booking.status <> 'completed' OR NOT COALESCE(v_booking.commission_recorded, false) THEN
        RAISE EXCEPTION 'لا يمكن صرف مستحقات زيارة غير مكتملة أو غير مسجلة العمولة.';
    END IF;

    IF v_booking.payment_method NOT IN ('vodafone_cash','instapay')
       OR v_booking.payment_status NOT IN ('approved','verified') THEN
        RAISE EXCEPTION 'الدفع الإلكتروني لم يتم اعتماده.';
    END IF;

    v_is_admin := public.is_admin();

    IF v_booking.provider_type = 'physiotherapist' OR
       (v_booking.nurse_id IS NULL AND v_booking.physio_id IS NOT NULL) THEN
        SELECT pp.user_id INTO v_nurse_user_id
        FROM public.physiotherapist_profiles pp
        WHERE pp.id = v_booking.physio_id OR pp.user_id = v_booking.physio_id
        LIMIT 1;
    ELSE
        SELECT np.id,np.user_id INTO v_nurse_profile_id,v_nurse_user_id
        FROM public.nurse_profiles np
        WHERE np.id = v_booking.nurse_id OR np.user_id = v_booking.nurse_id
        LIMIT 1;
    END IF;

    IF v_nurse_user_id IS NULL THEN
        RAISE EXCEPTION 'تعذر تحديد مقدم الخدمة.';
    END IF;

    IF NOT v_is_admin AND v_nurse_user_id <> v_user_id THEN
        RAISE EXCEPTION 'غير مصرح لك بصرف مستحقات هذا الحجز.';
    END IF;

    v_net := COALESCE(v_booking.nurse_net_amount,
        GREATEST(0, COALESCE(v_booking.price,0) - COALESCE(v_booking.commission_amount,0))
        + COALESCE(v_booking.supplies_cost,0));

    IF v_booking.provider_type = 'physiotherapist' OR
       (v_booking.nurse_id IS NULL AND v_booking.physio_id IS NOT NULL) THEN
        -- This schema has no physiotherapist wallet table in this migration;
        -- do not route physio funds into nurse wallets.
        RAISE EXCEPTION 'صرف مستحقات العلاج الطبيعي يحتاج محفظة الأخصائي المخصصة.';
    END IF;

    INSERT INTO public.nurse_wallets(nurse_id,nurse_user_id,pending_payouts)
    VALUES (v_nurse_profile_id,v_nurse_user_id,v_net)
    ON CONFLICT (nurse_id) DO UPDATE
    SET pending_payouts = public.nurse_wallets.pending_payouts + EXCLUDED.pending_payouts,
        updated_at = now();

    RETURN jsonb_build_object('success',true,'amount',v_net,'message','تم إضافة مستحقات مقدم الخدمة مرة واحدة.');
END;
$function$;

REVOKE ALL ON FUNCTION public.credit_verified_electronic_provider_payout(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.credit_verified_electronic_provider_payout(uuid) TO authenticated;
