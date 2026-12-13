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
