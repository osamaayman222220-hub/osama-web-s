-- ═══════════════════════════════════════════════════════════════════════════
--  رعاية — تعريفات موجودة في القاعدة الحية ومش موجودة في المستودع
--
--  المصدر: pg_get_functiondef / pg_get_triggerdef / pg_get_viewdef / pg_policies
--  من المشروع tfolrgauojmbeofartaq بتاريخ 2027-01-02. مفيش حاجة هنا مكتوبة
--  بإيد حد — دي نسخة من اللي شغال فعلاً.
--
--  إزاي اتحددت: كل دالة في القاعدة اتقارنت بآخر تعريف ليها في المستودع (بترتيب
--  الكوميتات). اللي ملقيناش لها تعريف خالص في القسم (أ)، واللي لقيناه بس بجسم
--  مختلف في القسم (ب) — والنسخة الحية هي الصح في الحالتين لأنها اللي بتخدم
--  المستخدمين دلوقتي.
--
--  مفيهاش أسرار: أي مفتاح بيتقري من Vault وقت التشغيل، مش مكتوب هنا.
-- ═══════════════════════════════════════════════════════════════════════════

-- (أ) دوال مش موجودة في المستودع خالص: 43

-- ─── admin_adjust_user_points(p_user_id uuid, p_points integer, p_description text) ───
CREATE OR REPLACE FUNCTION public.admin_adjust_user_points(p_user_id uuid, p_points integer, p_description text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
    IF auth.uid() IS NULL OR NOT public.is_admin() THEN
        RAISE EXCEPTION 'Admin access required';
    END IF;

    IF p_user_id IS NULL OR p_points = 0 THEN
        RAISE EXCEPTION 'Invalid adjustment';
    END IF;

    INSERT INTO public.loyalty_transactions (
        user_id,
        points,
        transaction_type,
        description,
        created_by
    )
    VALUES (
        p_user_id,
        p_points,
        'admin_adjustment',
        COALESCE(p_description, 'تعديل إداري للنقاط'),
        auth.uid()
    );

    RETURN TRUE;
END;
$function$;

-- ─── admin_delete_loyalty_reward(p_id uuid) ───
CREATE OR REPLACE FUNCTION public.admin_delete_loyalty_reward(p_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
    IF auth.uid() IS NULL OR NOT public.is_admin() THEN
        RAISE EXCEPTION 'Admin access required';
    END IF;

    DELETE FROM public.loyalty_rewards
    WHERE id = p_id;

    RETURN FOUND;
END;
$function$;

-- ─── admin_delete_promo_code(p_id uuid) ───
CREATE OR REPLACE FUNCTION public.admin_delete_promo_code(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_row public.promo_codes%ROWTYPE;
BEGIN
    IF auth.uid() IS NULL OR NOT public.is_admin() THEN
        RAISE EXCEPTION 'غير مصرح لك بتنفيذ هذه العملية';
    END IF;

    UPDATE public.promo_codes
    SET
        is_active = false,
        updated_at = NOW()
    WHERE id = p_id
    RETURNING * INTO v_row;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'الكوبون غير موجود';
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'softDeleted', true,
        'message', 'تم إيقاف الكوبون بأمان مع الاحتفاظ بسجلاته.'
    );
END;
$function$;

-- ─── admin_hide_payment_receipt(p_booking_id uuid) ───
CREATE OR REPLACE FUNCTION public.admin_hide_payment_receipt(p_booking_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_user_id uuid;
    v_updated integer;
BEGIN
    v_user_id := auth.uid();

    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'يجب تسجيل الدخول أولاً';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.profiles
        WHERE id = v_user_id
          AND role = 'admin'
    ) THEN
        RAISE EXCEPTION 'غير مصرح: هذه الوظيفة للأدمن فقط';
    END IF;

    UPDATE public.bookings
    SET payment_receipt_hidden = true
    WHERE id = p_booking_id
      AND payment_receipt_hidden = false;

    GET DIAGNOSTICS v_updated = ROW_COUNT;

    IF v_updated = 0 THEN
        IF NOT EXISTS (
            SELECT 1
            FROM public.bookings
            WHERE id = p_booking_id
        ) THEN
            RAISE EXCEPTION 'الحجز غير موجود';
        END IF;

        RETURN jsonb_build_object(
            'success', true,
            'message', 'الإيصال مخفي بالفعل'
        );
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'message', 'تم إخفاء الإيصال من قائمة المراجعة'
    );
END;
$function$;

-- ─── admin_review_commission_settlement(p_transaction_id uuid, p_decision text, p_notes text) ───
CREATE OR REPLACE FUNCTION public.admin_review_commission_settlement(p_transaction_id uuid, p_decision text, p_notes text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_transaction RECORD;
    v_nurse_user_id UUID;
    v_decision TEXT;
BEGIN
    -- 1. التحقق من جلسة المستخدم
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'يجب تسجيل الدخول أولاً';
    END IF;

    -- 2. التحقق من صلاحية الأدمن
    IF NOT EXISTS (
        SELECT 1
        FROM public.profiles
        WHERE id = auth.uid()
          AND role = 'admin'
    ) THEN
        RAISE EXCEPTION 'غير مصرح لك بتنفيذ هذا الإجراء';
    END IF;

    -- 3. التحقق من القرار
    v_decision := LOWER(TRIM(COALESCE(p_decision, '')));

    IF v_decision NOT IN ('approved', 'rejected') THEN
        RAISE EXCEPTION 'قرار المراجعة غير صحيح';
    END IF;

    -- 4. قراءة صاحب الطلب
    SELECT nurse_user_id
    INTO v_nurse_user_id
    FROM public.financial_transactions
    WHERE id = p_transaction_id
      AND type = 'commission_settlement';

    IF NOT FOUND OR v_nurse_user_id IS NULL THEN
        RAISE EXCEPTION 'طلب السداد غير موجود أو غير مرتبط بممرض';
    END IF;

    -- 5. قفل المحفظة أولاً
    PERFORM 1
    FROM public.nurse_wallets
    WHERE nurse_user_id = v_nurse_user_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'محفظة الممرض غير موجودة';
    END IF;

    -- 6. قفل طلب التسوية
    SELECT *
    INTO v_transaction
    FROM public.financial_transactions
    WHERE id = p_transaction_id
      AND type = 'commission_settlement'
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'طلب السداد غير موجود';
    END IF;

    IF v_transaction.status <> 'pending_review' THEN
        RAISE EXCEPTION 'تمت مراجعة هذا الطلب من قبل';
    END IF;

    IF v_transaction.nurse_user_id <> v_nurse_user_id THEN
        RAISE EXCEPTION 'بيانات صاحب طلب السداد تغيرت';
    END IF;

    -- 7. التحقق من المبلغ
    IF v_transaction.amount IS NULL OR v_transaction.amount <= 0 THEN
        RAISE EXCEPTION 'مبلغ التسوية غير صحيح';
    END IF;

    -- 8. الاعتماد
    IF v_decision = 'approved' THEN

        UPDATE public.nurse_wallets
        SET
            commission_debt = commission_debt - v_transaction.amount,
            total_settled_commissions =
                total_settled_commissions + v_transaction.amount,
            updated_at = NOW()
        WHERE nurse_user_id = v_nurse_user_id
          AND commission_debt >= v_transaction.amount;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'رصيد العمولة المستحقة غير كافٍ';
        END IF;

        UPDATE public.financial_transactions
        SET
            status = 'approved',
            reviewed_by = auth.uid(),
            reviewed_at = NOW(),
            notes = COALESCE(p_notes, notes),
            updated_at = NOW()
        WHERE id = p_transaction_id;

    -- 9. الرفض
    ELSE

        UPDATE public.financial_transactions
        SET
            status = 'rejected',
            reviewed_by = auth.uid(),
            reviewed_at = NOW(),
            rejection_reason = p_notes,
            updated_at = NOW()
        WHERE id = p_transaction_id;

    END IF;

    RETURN TRUE;
END;
$function$;

-- ─── admin_save_loyalty_reward(p_id uuid, p_title text, p_description text, p_points_cost integer, p_reward_type text, p_reward_value numeric, p_is_active boolean) ───
CREATE OR REPLACE FUNCTION public.admin_save_loyalty_reward(p_id uuid, p_title text, p_description text, p_points_cost integer, p_reward_type text, p_reward_value numeric, p_is_active boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_id UUID;
BEGIN
    IF auth.uid() IS NULL OR NOT public.is_admin() THEN
        RAISE EXCEPTION 'Admin access required';
    END IF;

    IF p_title IS NULL OR LENGTH(TRIM(p_title)) = 0
       OR p_points_cost <= 0
       OR p_reward_value < 0 THEN
        RAISE EXCEPTION 'Invalid reward data';
    END IF;

    IF p_id IS NULL THEN
        INSERT INTO public.loyalty_rewards (
            title, description, points_cost,
            reward_type, reward_value, is_active
        )
        VALUES (
            p_title, p_description, p_points_cost,
            p_reward_type, p_reward_value, p_is_active
        )
        RETURNING id INTO v_id;
    ELSE
        UPDATE public.loyalty_rewards
        SET
            title = p_title,
            description = p_description,
            points_cost = p_points_cost,
            reward_type = p_reward_type,
            reward_value = p_reward_value,
            is_active = p_is_active,
            updated_at = now()
        WHERE id = p_id
        RETURNING id INTO v_id;

        IF v_id IS NULL THEN
            RAISE EXCEPTION 'Reward not found';
        END IF;
    END IF;

    RETURN v_id;
END;
$function$;

-- ─── admin_save_promo_code(p_id uuid, p_code text, p_title text, p_description text, p_discount_type text, p_discount_value numeric, p_max_discount_cap numeric, p_min_booking_amount numeric, p_start_date timestamp with time zone, p_end_date timestamp with time zone, p_max_uses integer, p_applicable_services text[], p_is_active boolean) ───
CREATE OR REPLACE FUNCTION public.admin_save_promo_code(p_id uuid, p_code text, p_title text, p_description text, p_discount_type text, p_discount_value numeric, p_max_discount_cap numeric, p_min_booking_amount numeric, p_start_date timestamp with time zone, p_end_date timestamp with time zone, p_max_uses integer, p_applicable_services text[], p_is_active boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_row public.promo_codes%ROWTYPE;
    v_code TEXT;
BEGIN
    IF auth.uid() IS NULL OR NOT public.is_admin() THEN
        RAISE EXCEPTION 'Admin access required';
    END IF;

    v_code := UPPER(TRIM(p_code));

    IF v_code IS NULL OR v_code = '' THEN
        RAISE EXCEPTION 'Promo code is required';
    END IF;

    IF p_discount_type NOT IN ('percentage', 'fixed') THEN
        RAISE EXCEPTION 'Invalid discount type';
    END IF;

    IF p_discount_value IS NULL OR p_discount_value <= 0 THEN
        RAISE EXCEPTION 'Invalid discount value';
    END IF;

    IF p_discount_type = 'percentage'
       AND p_discount_value > 100 THEN
        RAISE EXCEPTION 'Percentage cannot exceed 100';
    END IF;

    IF p_min_booking_amount IS NOT NULL
       AND p_min_booking_amount < 0 THEN
        RAISE EXCEPTION 'Invalid minimum booking amount';
    END IF;

    IF p_max_uses IS NOT NULL AND p_max_uses <= 0 THEN
        RAISE EXCEPTION 'Invalid maximum uses';
    END IF;

    IF p_start_date IS NOT NULL
       AND p_end_date IS NOT NULL
       AND p_end_date <= p_start_date THEN
        RAISE EXCEPTION 'End date must be after start date';
    END IF;

    IF p_id IS NULL THEN

        INSERT INTO public.promo_codes (
            code,
            title,
            description,
            discount_type,
            discount_value,
            max_discount_cap,
            min_booking_amount,
            start_date,
            end_date,
            max_uses,
            applicable_services,
            is_active
        )
        VALUES (
            v_code,
            COALESCE(NULLIF(TRIM(p_title), ''), v_code),
            p_description,
            p_discount_type,
            p_discount_value,
            p_max_discount_cap,
            COALESCE(p_min_booking_amount, 0),
            COALESCE(p_start_date, now()),
            p_end_date,
            p_max_uses,
            p_applicable_services,
            COALESCE(p_is_active, true)
        )
        RETURNING * INTO v_row;

    ELSE

        SELECT *
        INTO v_row
        FROM public.promo_codes
        WHERE id = p_id
        FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Promo code not found';
        END IF;

        IF p_max_uses IS NOT NULL
           AND p_max_uses < COALESCE(v_row.current_uses, 0) THEN
            RAISE EXCEPTION 'Maximum uses cannot be less than current uses';
        END IF;

        UPDATE public.promo_codes
        SET
            code = v_code,
            title = COALESCE(NULLIF(TRIM(p_title), ''), v_code),
            description = p_description,
            discount_type = p_discount_type,
            discount_value = p_discount_value,
            max_discount_cap = p_max_discount_cap,
            min_booking_amount = COALESCE(p_min_booking_amount, 0),
            start_date = COALESCE(p_start_date, start_date),
            end_date = p_end_date,
            max_uses = p_max_uses,
            applicable_services = p_applicable_services,
            is_active = COALESCE(p_is_active, true),
            updated_at = now()
        WHERE id = p_id
        RETURNING * INTO v_row;

    END IF;

    RETURN to_jsonb(v_row);
END;
$function$;

-- ─── admin_toggle_promo_code(p_id uuid, p_is_active boolean) ───
CREATE OR REPLACE FUNCTION public.admin_toggle_promo_code(p_id uuid, p_is_active boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_row public.promo_codes%ROWTYPE;
BEGIN
    IF auth.uid() IS NULL OR NOT public.is_admin() THEN
        RAISE EXCEPTION 'Admin access required';
    END IF;

    IF p_id IS NULL OR p_is_active IS NULL THEN
        RAISE EXCEPTION 'Invalid parameters';
    END IF;

    UPDATE public.promo_codes
    SET
        is_active = p_is_active,
        updated_at = now()
    WHERE id = p_id
    RETURNING * INTO v_row;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Promo code not found';
    END IF;

    RETURN to_jsonb(v_row);
END;
$function$;

-- ─── award_loyalty_points_for_completed_booking(p_booking_id uuid) ───
CREATE OR REPLACE FUNCTION public.award_loyalty_points_for_completed_booking(p_booking_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_booking RECORD;
    v_settings JSONB;
    v_points INTEGER;
    v_authorized BOOLEAN := false;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required';
    END IF;

    SELECT *
    INTO v_booking
    FROM public.bookings
    WHERE id = p_booking_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Booking not found';
    END IF;

    IF v_booking.status <> 'completed' THEN
        RAISE EXCEPTION 'Booking is not completed';
    END IF;

    -- المريض أو الأدمن
    IF auth.uid() = v_booking.patient_id
       OR public.is_admin() THEN
        v_authorized := true;
    END IF;

    -- الممرض المسؤول عن الحجز
    IF NOT v_authorized AND v_booking.nurse_id IS NOT NULL THEN
        SELECT EXISTS (
            SELECT 1
            FROM public.nurse_profiles np
            WHERE np.id = v_booking.nurse_id
              AND np.user_id = auth.uid()
        )
        INTO v_authorized;
    END IF;

    -- أخصائي العلاج الطبيعي المسؤول عن الحجز
    IF NOT v_authorized
       AND v_booking.physio_id IS NOT NULL THEN
        SELECT EXISTS (
            SELECT 1
            FROM public.physiotherapist_profiles pp
            WHERE pp.id = v_booking.physio_id
              AND pp.user_id = auth.uid()
        )
        INTO v_authorized;
    END IF;

    IF NOT v_authorized THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    SELECT value
    INTO v_settings
    FROM public.platform_settings
    WHERE key = 'loyalty_settings';

    IF COALESCE((v_settings->>'enabled')::boolean, false) = false THEN
        RETURN 0;
    END IF;

    v_points :=
        COALESCE((v_settings->>'points_per_visit')::integer, 10)
        +
        FLOOR(COALESCE(v_booking.price, 0) / 10)::integer
        *
        COALESCE((v_settings->>'points_per_10egp')::integer, 1);

    IF v_points <= 0 THEN
        RETURN 0;
    END IF;

    INSERT INTO public.loyalty_transactions (
        user_id,
        booking_id,
        points,
        transaction_type,
        description
    )
    VALUES (
        v_booking.patient_id,
        p_booking_id,
        v_points,
        'earned',
        'نقاط زيارة مكتملة'
    )
    ON CONFLICT DO NOTHING;

    IF NOT FOUND THEN
        RETURN 0;
    END IF;

    RETURN v_points;
END;
$function$;

-- ─── can_nurse_read_booking_receipt(p_object_name text) ───
CREATE OR REPLACE FUNCTION public.can_nurse_read_booking_receipt(p_object_name text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
    v_booking_id uuid;
BEGIN
    IF auth.uid() IS NULL OR p_object_name IS NULL THEN
        RETURN false;
    END IF;

    IF split_part(p_object_name, '/', 1) <> 'receipts'
       OR split_part(p_object_name, '/', 2)
          !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       OR split_part(p_object_name, '/', 3) = ''
       OR split_part(p_object_name, '/', 4) <> '' THEN
        RETURN false;
    END IF;

    v_booking_id := split_part(p_object_name, '/', 2)::uuid;

    RETURN EXISTS (
        SELECT 1
        FROM public.bookings b
        JOIN public.nurse_profiles np
          ON np.id = b.nurse_id
        WHERE b.id = v_booking_id
          AND np.user_id = auth.uid()
    );
END;
$function$;

-- ─── create_booking_with_verified_supplies(p_provider_type text, p_provider_id uuid, p_service_type text, p_visit_date date, p_start_time time without time zone, p_duration_hours numeric, p_patient_address text, p_patient_notes text, p_payment_method text, p_medical_supplies_choice text, p_governorate text, p_city text, p_promo_code text, p_supplies_items jsonb) ───
CREATE OR REPLACE FUNCTION public.create_booking_with_verified_supplies(p_provider_type text, p_provider_id uuid, p_service_type text, p_visit_date date, p_start_time time without time zone, p_duration_hours numeric, p_patient_address text, p_patient_notes text, p_payment_method text, p_medical_supplies_choice text, p_governorate text, p_city text, p_promo_code text, p_supplies_items jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_uid uuid;
    v_catalog jsonb;
    v_item jsonb;
    v_item_id text;
    v_quantity integer;
    v_unit_price numeric;
    v_supplies_cost numeric := 0;
    v_choice text;
    v_result jsonb;
BEGIN
    v_uid := auth.uid();

    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.';
    END IF;

    v_choice := CASE
        WHEN p_medical_supplies_choice IN (
            'provider_brings',
            'provider_brings_supplies'
        ) THEN 'provider_brings'
        ELSE 'patient_provides'
    END;

    IF p_supplies_items IS NULL
       OR jsonb_typeof(p_supplies_items) <> 'array' THEN
        RAISE EXCEPTION 'بيانات المستلزمات غير صحيحة.';
    END IF;

    IF v_choice = 'patient_provides'
       AND jsonb_array_length(p_supplies_items) > 0 THEN
        RAISE EXCEPTION 'لا يمكن إضافة مستلزمات عندما يوفرها المريض.';
    END IF;

    IF v_choice = 'provider_brings'
       AND jsonb_array_length(p_supplies_items) = 0 THEN
        RAISE EXCEPTION 'يرجى اختيار المستلزمات المطلوبة.';
    END IF;

    SELECT value
    INTO v_catalog
    FROM public.platform_settings
    WHERE key = 'medical_supplies'
    LIMIT 1;

    IF v_catalog IS NULL OR jsonb_typeof(v_catalog) <> 'array' THEN
        RAISE EXCEPTION 'قائمة أسعار المستلزمات غير متاحة.';
    END IF;

    FOR v_item IN
        SELECT value
        FROM jsonb_array_elements(p_supplies_items)
    LOOP
        IF jsonb_typeof(v_item) <> 'object'
           OR coalesce(v_item->>'id', '') = ''
           OR coalesce(v_item->>'quantity', '') !~ '^[1-9][0-9]*$' THEN
            RAISE EXCEPTION 'بيانات أحد المستلزمات غير صحيحة.';
        END IF;

        v_item_id := v_item->>'id';
        v_quantity := (v_item->>'quantity')::integer;

        IF v_quantity > 20 THEN
            RAISE EXCEPTION 'الحد الأقصى لكمية المستلزم الواحد هو 20.';
        END IF;

        IF (
            SELECT count(*)
            FROM jsonb_array_elements(p_supplies_items) x
            WHERE x->>'id' = v_item_id
        ) > 1 THEN
            RAISE EXCEPTION 'تم إرسال نفس المستلزم أكثر من مرة.';
        END IF;

        SELECT (s->>'price')::numeric
        INTO v_unit_price
        FROM jsonb_array_elements(v_catalog) s
        WHERE s->>'id' = v_item_id
          AND s->>'is_active' = 'true'
          AND coalesce(s->>'price', '') ~ '^[0-9]+(\.[0-9]+)?$'
        LIMIT 1;

        IF NOT FOUND OR v_unit_price < 0 THEN
            RAISE EXCEPTION 'أحد المستلزمات غير موجود أو غير متاح.';
        END IF;

        v_supplies_cost := v_supplies_cost
            + (v_unit_price * v_quantity);
    END LOOP;

    IF p_provider_type = 'physiotherapist'
       AND v_supplies_cost > 0 THEN
        RAISE EXCEPTION 'المستلزمات غير متاحة لحجوزات العلاج الطبيعي.';
    END IF;

    SELECT public.create_booking_with_promo(
        p_provider_type,
        p_provider_id,
        p_service_type,
        p_visit_date,
        p_start_time,
        p_duration_hours,
        p_patient_address,
        p_patient_notes,
        p_payment_method,
        v_supplies_cost,
        v_choice,
        p_governorate,
        p_city,
        p_promo_code
    )
    INTO v_result;

    RETURN v_result;
END;
$function$;

-- ─── crm_staff_any(perms text[]) ───
CREATE OR REPLACE FUNCTION public.crm_staff_any(perms text[])
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
    select 1 from public.crm_staff s
    where s.user_id = auth.uid()
      and s.is_active
      and s.permissions ?| perms
  );
$function$;

-- ─── crm_staff_has(perm text) ───
CREATE OR REPLACE FUNCTION public.crm_staff_has(perm text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
    select 1 from public.crm_staff s
    where s.user_id = auth.uid()
      and s.is_active
      and (s.permissions ? perm)
  );
$function$;

-- ─── get_physiotherapist_bookings(p_status text) ───
CREATE OR REPLACE FUNCTION public.get_physiotherapist_bookings(p_status text DEFAULT NULL::text)
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_user_id uuid;
BEGIN
    v_user_id := auth.uid();

    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'يجب تسجيل الدخول أولاً';
    END IF;

    RETURN QUERY
    SELECT
        (
            to_jsonb(b)
            - ARRAY[
                'patient_phone',
                'phone',
                'patient_address',
                'patient_notes',
                'notes',
                'latitude',
                'longitude'
            ]::text[]
        )
        ||
        jsonb_build_object(
            'patient_address',
            CASE
                WHEN b.status IN ('accepted', 'in_progress', 'completed')
                THEN b.patient_address
                ELSE NULL
            END,
            'patient_notes',
            CASE
                WHEN b.status IN ('accepted', 'in_progress', 'completed')
                THEN b.patient_notes
                ELSE NULL
            END
        )
    FROM public.bookings b
    INNER JOIN public.physiotherapist_profiles pp
        ON pp.id = b.physio_id
    WHERE pp.user_id = v_user_id
      AND b.provider_type = 'physiotherapist'
      AND (
          p_status IS NULL
          OR p_status = 'all'
          OR b.status = p_status
      )
      AND COALESCE(b.hidden_by_provider, false) = false
    ORDER BY b.visit_date DESC, b.start_time DESC;
END;
$function$;

-- ─── get_public_physio_names() ───
CREATE OR REPLACE FUNCTION public.get_public_physio_names()
 RETURNS TABLE(user_id uuid, full_name text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
    SELECT
        pp.user_id,
        p.full_name
    FROM public.physiotherapist_profiles pp
    JOIN public.profiles p
        ON p.id = pp.user_id
    WHERE pp.verified = true
      AND pp.is_active = true
      AND pp.accepting_bookings = true
      AND pp.verification_status = 'approved'
      AND p.full_name IS NOT NULL
      AND auth.uid() IS NOT NULL;
$function$;

-- ─── get_verified_physio_public_info() ───
CREATE OR REPLACE FUNCTION public.get_verified_physio_public_info()
 RETURNS TABLE(user_id uuid, full_name text, avatar_url text)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT pp.user_id, p.full_name, p.avatar_url
  FROM public.physiotherapist_profiles pp
  JOIN public.profiles p ON p.id = pp.user_id
  WHERE pp.verified = true
    AND pp.is_active = true
    AND pp.accepting_bookings = true
    AND pp.verification_status = 'approved';
$function$;

-- ─── guard_nurse_profiles() ───
CREATE OR REPLACE FUNCTION public.guard_nurse_profiles()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or public.is_admin() then
    return new;
  end if;

  if tg_op = 'INSERT' then
    new.verified := false;
  else
    new.verified := old.verified;
  end if;
  return new;
end;
$function$;

-- ─── guard_physiotherapist_document() ───
CREATE OR REPLACE FUNCTION public.guard_physiotherapist_document()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF public.is_admin() THEN
    RETURN NEW;
  END IF;

  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'غير مصرح: يجب تسجيل الدخول لإدارة مستندات العلاج الطبيعي.';
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF NOT EXISTS (
      SELECT 1
      FROM public.physiotherapist_profiles pp
      WHERE pp.id = NEW.physio_id
        AND pp.user_id = v_uid
    ) THEN
      RAISE EXCEPTION 'غير مصرح: لا يمكنك إضافة مستند لملف أخصائي آخر.';
    END IF;

    IF split_part(NEW.storage_path, '/', 1) <> v_uid::text THEN
      RAISE EXCEPTION 'مسار المستند يجب أن يكون داخل مجلد حسابك الشخصي.';
    END IF;

    NEW.review_status := 'pending';
    NEW.rejection_reason := NULL;
    NEW.reviewed_by := NULL;
    NEW.reviewed_at := NULL;
    NEW.created_at := now();
    NEW.updated_at := now();
    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE' THEN
    IF NOT EXISTS (
      SELECT 1
      FROM public.physiotherapist_profiles pp
      WHERE pp.id = OLD.physio_id
        AND pp.user_id = v_uid
    ) THEN
      RAISE EXCEPTION 'غير مصرح: لا يمكنك تعديل مستند أخصائي آخر.';
    END IF;

    IF NEW.physio_id IS DISTINCT FROM OLD.physio_id
       OR NEW.document_type IS DISTINCT FROM OLD.document_type THEN
      RAISE EXCEPTION 'لا يمكن تغيير مالك المستند أو نوعه.';
    END IF;

    IF split_part(NEW.storage_path, '/', 1) <> v_uid::text THEN
      RAISE EXCEPTION 'مسار المستند يجب أن يكون داخل مجلد حسابك الشخصي.';
    END IF;

    -- Replacing a file sends it back to the admin review queue.
    NEW.review_status := 'pending';
    NEW.rejection_reason := NULL;
    NEW.reviewed_by := NULL;
    NEW.reviewed_at := NULL;
    NEW.created_at := now();
    NEW.updated_at := now();
    RETURN NEW;
  END IF;

  RETURN NEW;
END;
$function$;

-- ─── notify_booking_status_changes() ───
CREATE OR REPLACE FUNCTION public.notify_booking_status_changes()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
    v_uid uuid;
    v_provider_user_id uuid;
    v_provider_name text;
    v_title text;
    v_message text;
    v_target_user_id uuid;
    v_type text;
    v_link text;
    v_is_physio boolean;
BEGIN
    v_uid := auth.uid();

    -- لا نرسل إشعاراً إذا لم تتغير الحالة
    IF OLD.status IS NOT DISTINCT FROM NEW.status THEN
        RETURN NEW;
    END IF;

    v_is_physio :=
        NEW.provider_type = 'physiotherapist'
        OR NEW.physio_id IS NOT NULL;

    -- تحديد حساب مقدم الخدمة
    IF v_is_physio THEN
        SELECT user_id
        INTO v_provider_user_id
        FROM public.physiotherapist_profiles
        WHERE id = NEW.physio_id;

        v_provider_name := 'أخصائي العلاج الطبيعي';
    ELSE
        SELECT user_id
        INTO v_provider_user_id
        FROM public.nurse_profiles
        WHERE id = NEW.nurse_id;

        v_provider_name := 'الممرض';
    END IF;

    -- 1) قبول الحجز بواسطة مقدم الخدمة
    IF OLD.status = 'pending'
       AND NEW.status = 'accepted'
       AND v_uid IS NOT NULL
       AND v_uid = v_provider_user_id
    THEN
        v_target_user_id := NEW.patient_id;
        v_title := 'تم قبول حجزك';
        v_message := 'تم قبول حجزك بواسطة ' || v_provider_name ||
                     '. يمكنك متابعة تفاصيل الزيارة من حسابك.';
        v_type := 'success';
        v_link := 'pages/patient-dashboard.html';

    -- 2) اعتذار مقدم الخدمة عن الحجز
    ELSIF OLD.status = 'pending'
       AND NEW.status = 'rejected'
       AND v_uid IS NOT NULL
       AND v_uid = v_provider_user_id
    THEN
        v_target_user_id := NEW.patient_id;
        v_title := 'اعتذار عن تنفيذ الحجز';
        v_message := 'نعتذر لك، ' || v_provider_name ||
                     ' اعتذر عن تنفيذ طلبك. يمكنك اختيار مقدم خدمة آخر.';
        v_type := 'warning';
        v_link := 'pages/patient-dashboard.html';

    -- 3) إلغاء مقدم الخدمة للحجز
    ELSIF OLD.status IN ('pending', 'accepted')
       AND NEW.status = 'cancelled'
       AND v_uid IS NOT NULL
       AND v_uid = v_provider_user_id
    THEN
        v_target_user_id := NEW.patient_id;
        v_title := 'إلغاء الزيارة';
        v_message := 'نعتذر لك، قام ' || v_provider_name ||
                     ' بإلغاء الزيارة. يمكنك متابعة حسابك لإعادة الحجز.';
        v_type := 'warning';
        v_link := 'pages/patient-dashboard.html';

    -- 4) إلغاء المريض للحجز
    ELSIF OLD.status IN ('pending', 'accepted')
       AND NEW.status = 'cancelled'
       AND v_uid IS NOT NULL
       AND v_uid = NEW.patient_id
    THEN
        v_target_user_id := v_provider_user_id;
        v_title := 'إلغاء حجز من المريض';
        v_message := 'قام المريض بإلغاء الحجز المسند إليك.';
        v_type := 'warning';

        IF v_is_physio THEN
            v_link := 'pages/physiotherapist-dashboard.html';
        ELSE
            v_link := 'pages/nurse-dashboard.html';
        END IF;

    ELSE
        RETURN NEW;
    END IF;

    -- إنشاء الإشعار
    IF v_target_user_id IS NOT NULL THEN
        INSERT INTO public.notifications (
            user_id,
            title,
            message,
            type,
            link,
            is_read
        )
        VALUES (
            v_target_user_id,
            v_title,
            v_message,
            v_type,
            v_link,
            false
        );
    END IF;

    RETURN NEW;
END;
$function$;

-- ─── notify_patient_when_nurse_cancels() ───
CREATE OR REPLACE FUNCTION public.notify_patient_when_nurse_cancels()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
    v_uid uuid;
    v_nurse_user_id uuid;
    v_title text;
    v_message text;
BEGIN
    v_uid := auth.uid();

    -- لا نرسل إشعاراً إلا عند انتقال حالة الحجز
    IF OLD.status IS NOT DISTINCT FROM NEW.status THEN
        RETURN NEW;
    END IF;

    -- التأكد أن التغيير صادر من الممرض صاحب الحجز
    SELECT np.user_id
    INTO v_nurse_user_id
    FROM public.nurse_profiles np
    WHERE np.id = NEW.nurse_id;

    IF v_uid IS NULL OR v_uid IS DISTINCT FROM v_nurse_user_id THEN
        RETURN NEW;
    END IF;

    -- تحديد سبب الإشعار
    IF OLD.status = 'pending' AND NEW.status = 'rejected' THEN
        v_title := 'اعتذار الممرض عن الزيارة';
        v_message := 'نعتذر لك، الممرض اعتذر عن تنفيذ طلب الزيارة. يمكنك اختيار مقدم خدمة آخر.';

    ELSIF OLD.status = 'pending' AND NEW.status = 'cancelled' THEN
        v_title := 'إلغاء طلب الزيارة';
        v_message := 'قام الممرض بإلغاء طلب الزيارة قبل قبولها. يمكنك إعادة الحجز.';

    ELSIF OLD.status = 'accepted' AND NEW.status = 'cancelled' THEN
        v_title := 'إلغاء الزيارة';
        v_message := 'نعتذر لك، قام الممرض بإلغاء الزيارة بعد قبولها. يرجى اختيار مقدم خدمة آخر.';

    ELSE
        RETURN NEW;
    END IF;

    IF NEW.patient_id IS NOT NULL THEN
        INSERT INTO public.notifications (
            user_id,
            title,
            message,
            type,
            link,
            is_read
        )
        VALUES (
            NEW.patient_id,
            v_title,
            v_message,
            'warning',
            'pages/patient-dashboard.html',
            false
        );
    END IF;

    RETURN NEW;
END;
$function$;

-- ─── nurse_update_booking_status(p_booking_id uuid, p_status text) ───
CREATE OR REPLACE FUNCTION public.nurse_update_booking_status(p_booking_id uuid, p_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
    v_uid uuid;
    v_nurse_id uuid;
    v_current_status text;
    v_new_status text;
    v_updated_status text;
BEGIN
    v_uid := auth.uid();

    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.';
    END IF;

    v_new_status := lower(trim(coalesce(p_status, '')));

    IF v_new_status NOT IN ('accepted', 'rejected', 'cancelled') THEN
        RAISE EXCEPTION 'حالة الحجز المطلوبة غير مسموح بها.';
    END IF;

    SELECT id
    INTO v_nurse_id
    FROM public.nurse_profiles
    WHERE user_id = v_uid
      AND is_active = true;

    IF v_nurse_id IS NULL THEN
        RAISE EXCEPTION 'حساب الممرض غير نشط أو غير موجود.';
    END IF;

    SELECT status
    INTO v_current_status
    FROM public.bookings
    WHERE id = p_booking_id
      AND nurse_id = v_nurse_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'الحجز غير موجود أو غير مسند إلى حسابك.';
    END IF;

    IF NOT (
        (v_current_status = 'pending'
         AND v_new_status IN ('accepted', 'rejected', 'cancelled'))
        OR
        (v_current_status = 'accepted'
         AND v_new_status = 'cancelled')
    ) THEN
        RAISE EXCEPTION 'انتقال الحالة غير مسموح من % إلى %.',
            v_current_status, v_new_status;
    END IF;

    UPDATE public.bookings
    SET status = v_new_status,
        updated_at = transaction_timestamp()
    WHERE id = p_booking_id
      AND nurse_id = v_nurse_id
    RETURNING status INTO v_updated_status;

    IF NOT FOUND OR v_updated_status IS DISTINCT FROM v_new_status THEN
        RAISE EXCEPTION 'فشل تحديث الحجز فعلياً. لم يتم تغيير الحالة.';
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'booking_id', p_booking_id,
        'status', v_updated_status
    );
END;
$function$;

-- ─── physiotherapist_update_booking_status(p_booking_id uuid, p_status text) ───
CREATE OR REPLACE FUNCTION public.physiotherapist_update_booking_status(p_booking_id uuid, p_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_physio_id uuid;
    v_current_status text;
    v_updated_id uuid;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'يجب تسجيل الدخول أولاً';
    END IF;

    IF p_status NOT IN ('accepted', 'rejected', 'cancelled') THEN
        RAISE EXCEPTION 'الحالة المطلوبة غير مسموح بها';
    END IF;

    SELECT id INTO v_physio_id
    FROM public.physiotherapist_profiles
    WHERE user_id = auth.uid();

    IF v_physio_id IS NULL THEN
        RAISE EXCEPTION 'حساب أخصائي العلاج الطبيعي غير موجود';
    END IF;

    SELECT status INTO v_current_status
    FROM public.bookings
    WHERE id = p_booking_id
      AND physio_id = v_physio_id
      AND provider_type = 'physiotherapist'
    FOR UPDATE;

    IF v_current_status IS NULL THEN
        RAISE EXCEPTION 'الحجز غير موجود أو لا يتبع حسابك';
    END IF;

    IF v_current_status = 'pending'
       AND p_status IN ('accepted', 'rejected') THEN
        NULL;
    ELSIF v_current_status = 'accepted'
       AND p_status = 'cancelled' THEN
        NULL;
    ELSE
        RAISE EXCEPTION 'انتقال حالة الحجز غير مسموح';
    END IF;

    UPDATE public.bookings
    SET status = p_status,
        updated_at = now()
    WHERE id = p_booking_id
      AND physio_id = v_physio_id
      AND provider_type = 'physiotherapist'
    RETURNING id INTO v_updated_id;

    RETURN jsonb_build_object(
        'success', true,
        'id', v_updated_id,
        'status', p_status
    );
END;
$function$;

-- ─── prevent_audit_log_changes() ───
CREATE OR REPLACE FUNCTION public.prevent_audit_log_changes()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
BEGIN
    RAISE EXCEPTION 'سجل التدقيق الإداري غير قابل للتعديل أو الحذف';
END;
$function$;

-- ─── prevent_physiotherapist_double_booking() ───
CREATE OR REPLACE FUNCTION public.prevent_physiotherapist_double_booking()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_lock_keys bigint[];
  v_lock_key bigint;
  v_conflict record;
  v_active_ongoing record;
  v_dispatch_spacing interval := interval '60 minutes';
  v_new_start_time time;
  v_new_start_ts timestamp;
  v_new_end_ts timestamp;
  v_current_id uuid;
BEGIN
  IF NEW.provider_type <> 'physiotherapist' OR NEW.physio_id IS NULL THEN
    RETURN NEW;
  END IF;

  IF NEW.status IN ('cancelled', 'rejected', 'completed') THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE' THEN
    v_current_id := OLD.id;

    IF NEW.physio_id IS NOT DISTINCT FROM OLD.physio_id
       AND NEW.visit_date IS NOT DISTINCT FROM OLD.visit_date
       AND NEW.start_time IS NOT DISTINCT FROM OLD.start_time
       AND NEW.end_time IS NOT DISTINCT FROM OLD.end_time
       AND NEW.status IS NOT DISTINCT FROM OLD.status
       AND NEW.actual_start_time IS NOT DISTINCT FROM OLD.actual_start_time
       AND NEW.actual_end_time IS NOT DISTINCT FROM OLD.actual_end_time THEN
      RETURN NEW;
    END IF;
  ELSE
    v_current_id := NULL;
  END IF;

  v_new_start_time := NEW.start_time;

  IF NEW.visit_date IS NULL OR v_new_start_time IS NULL THEN
    RAISE EXCEPTION 'يرجى تحديد تاريخ وتوقيت الزيارة لإتمام حجز جلسة العلاج الطبيعي.';
  END IF;

  IF EXTRACT(SECOND FROM v_new_start_time) <> 0 THEN
    RAISE EXCEPTION 'وقت بدء الزيارة غير صحيح: يجب أن يكون الوقت بالدقائق وبدون ثوانٍ.';
  END IF;

  v_lock_keys := ARRAY[
    hashtextextended('carenest_physio_' || NEW.physio_id::text || '_' || (NEW.visit_date - 1)::text, 0),
    hashtextextended('carenest_physio_' || NEW.physio_id::text || '_' || NEW.visit_date::text, 0),
    hashtextextended('carenest_physio_' || NEW.physio_id::text || '_' || (NEW.visit_date + 1)::text, 0)
  ];

  IF TG_OP = 'UPDATE' AND (OLD.physio_id IS DISTINCT FROM NEW.physio_id OR OLD.visit_date IS DISTINCT FROM NEW.visit_date) THEN
    IF OLD.physio_id IS NOT NULL AND OLD.visit_date IS NOT NULL THEN
      v_lock_keys := v_lock_keys || ARRAY[
        hashtextextended('carenest_physio_' || OLD.physio_id::text || '_' || (OLD.visit_date - 1)::text, 0),
        hashtextextended('carenest_physio_' || OLD.physio_id::text || '_' || OLD.visit_date::text, 0),
        hashtextextended('carenest_physio_' || OLD.physio_id::text || '_' || (OLD.visit_date + 1)::text, 0)
      ];
    END IF;
  END IF;

  FOR v_lock_key IN
    SELECT DISTINCT k FROM unnest(v_lock_keys) AS k ORDER BY k ASC
  LOOP
    PERFORM pg_advisory_xact_lock(v_lock_key);
  END LOOP;

  IF NOT EXISTS (
    SELECT 1 FROM public.physiotherapist_profiles
    WHERE id = NEW.physio_id
      AND verified = true
      AND is_active = true
      AND verification_status = 'approved'
      AND contract_status = 'approved'
      AND accepting_bookings = true
  ) THEN
    RAISE EXCEPTION 'أخصائي العلاج الطبيعي المحدد غير متاح حالياً لاستقبال الحجوزات أو لم يستوفِ شروط الاعتماد والتفعيل والعقد.';
  END IF;

  IF NEW.status = 'in_progress' AND NEW.actual_end_time IS NULL THEN
    SELECT b.id, b.visit_date, b.start_time
    INTO v_active_ongoing
    FROM public.bookings b
    WHERE b.physio_id = NEW.physio_id
      AND b.status = 'in_progress'
      AND b.actual_end_time IS NULL
      AND (v_current_id IS NULL OR b.id <> v_current_id)
    LIMIT 1;

    IF FOUND THEN
      RAISE EXCEPTION 'لا يمكن بدء هذه الزيارة: لدى الأخصائي زيارة أخرى قيد التنفيذ حالياً (تاريخ % في تمام الساعة %) لم يتم تسجيل انتهائها الفعلي بعد. يجب إنهاء الزيارة الحالية أولاً.',
        v_active_ongoing.visit_date, v_active_ongoing.start_time;
    END IF;
  END IF;

  v_new_start_ts := NEW.visit_date + v_new_start_time;

  IF NEW.end_time IS NOT NULL THEN
    IF EXTRACT(SECOND FROM NEW.end_time) <> 0 THEN
      RAISE EXCEPTION 'وقت انتهاء الزيارة غير صحيح: يجب أن يكون الوقت بالدقائق وبدون ثوانٍ.';
    END IF;
    IF NEW.end_time <= v_new_start_time THEN
      v_new_end_ts := (NEW.visit_date + 1) + NEW.end_time;
    ELSE
      v_new_end_ts := NEW.visit_date + NEW.end_time;
    END IF;
  ELSE
    v_new_end_ts := v_new_start_ts + v_dispatch_spacing;
  END IF;

  SELECT b.id, b.visit_date, b.start_time, b.end_time, b.status
  INTO v_conflict
  FROM public.bookings b
  WHERE b.physio_id = NEW.physio_id
    AND b.status NOT IN ('cancelled', 'rejected', 'completed')
    AND b.visit_date BETWEEN (NEW.visit_date - 1) AND (NEW.visit_date + 1)
    AND (v_current_id IS NULL OR b.id <> v_current_id)
    AND b.start_time IS NOT NULL
    AND (
      (b.visit_date = NEW.visit_date AND b.start_time = v_new_start_time)
      OR
      (
        v_new_start_ts < (
          CASE
            WHEN b.actual_end_time IS NOT NULL THEN
              (CASE WHEN b.actual_end_time <= COALESCE(b.actual_start_time, b.start_time) THEN (b.visit_date + 1) + b.actual_end_time ELSE b.visit_date + b.actual_end_time END)
            WHEN b.end_time IS NOT NULL THEN
              (CASE WHEN b.end_time <= b.start_time THEN (b.visit_date + 1) + b.end_time ELSE b.visit_date + b.end_time END)
            ELSE
              (b.visit_date + b.start_time) + v_dispatch_spacing
          END
        )
        AND
        v_new_end_ts > (b.visit_date + b.start_time)
      )
    )
  LIMIT 1;

  IF FOUND THEN
    RAISE EXCEPTION 'يوجد حجز جلسة علاج طبيعي آخر متعارض مع هذا التوقيت (تاريخ % في تمام الساعة %). يرجى اختيار موعد مختلف لتجنب التضارب.',
      v_conflict.visit_date, v_conflict.start_time;
  END IF;

  RETURN NEW;
END;
$function$;

-- ─── prevent_profile_role_change() ───
CREATE OR REPLACE FUNCTION public.prevent_profile_role_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
IF NEW.role IS DISTINCT FROM OLD.role
AND COALESCE(auth.role(), '') <> 'service_role'
THEN
RAISE EXCEPTION 'Changing account role is not allowed';
END IF;

RETURN NEW;
END;
$function$;

-- ─── prevent_role_change() ───
CREATE OR REPLACE FUNCTION public.prevent_role_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.role is distinct from old.role and auth.uid() is not null then
    raise exception 'غير مسموح بتغيير الدور';
  end if;
  return new;
end; $function$;

-- ─── protect_medical_supplies_requests() ───
CREATE OR REPLACE FUNCTION public.protect_medical_supplies_requests()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_booking record;
  v_log_entry jsonb;
BEGIN
  IF TG_OP = 'INSERT' THEN
    SELECT id, patient_id, nurse_id, physio_id, provider_type, medical_supplies_choice
    INTO v_booking
    FROM public.bookings
    WHERE id = NEW.booking_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'تعذر إنشاء طلب المستلزمات: الحجز المرتبط غير موجود.';
    END IF;

    IF v_booking.medical_supplies_choice IS DISTINCT FROM 'provider_brings' THEN
      RAISE EXCEPTION 'تعذر إنشاء طلب المستلزمات: خيار المستلزمات لهذا الحجز هو توفيرها بواسطة المريض. لا يمكن إنشاء طلب إلا إذا اختار المريض أن يحضرها مقدم الخدمة (provider_brings).';
    END IF;

    IF v_booking.patient_id <> NEW.patient_id THEN
      RAISE EXCEPTION 'تعذر إنشاء طلب المستلزمات: معرف المريض غير مطابق لبيانات الحجز.';
    END IF;

    IF v_booking.provider_type <> NEW.provider_type THEN
      RAISE EXCEPTION 'تعذر إنشاء طلب المستلزمات: نوع مقدم الخدمة غير مطابق للحجز.';
    END IF;

    IF NEW.provider_type = 'nurse' THEN
      IF NOT (
        v_booking.nurse_id = NEW.provider_id
        OR EXISTS (SELECT 1 FROM public.nurse_profiles np WHERE np.id = v_booking.nurse_id AND np.user_id = NEW.provider_id)
      ) THEN
        RAISE EXCEPTION 'تعذر إنشاء طلب المستلزمات: الممرض المحدد غير مسند إليه هذا الحجز التمريضي.';
      END IF;
    ELSIF NEW.provider_type = 'physiotherapist' THEN
      IF NOT (
        EXISTS (SELECT 1 FROM public.physiotherapist_profiles pp WHERE pp.id = v_booking.physio_id AND pp.user_id = NEW.provider_id)
      ) THEN
        RAISE EXCEPTION 'تعذر إنشاء طلب المستلزمات: أخصائي العلاج الطبيعي المحدد غير مسند إليه هذا الحجز.';
      END IF;
    END IF;

    IF NOT public.is_admin() THEN
      IF auth.uid() <> NEW.provider_id THEN
        RAISE EXCEPTION 'غير مصرح: يجب أن يكون مقدم الخدمة المنشئ للطلب هو صاحب الحساب الحالي.';
      END IF;
    END IF;

    NEW.patient_approval_status := 'pending';
    NEW.patient_approval_note := NULL;
    NEW.patient_approved_by := NULL;
    NEW.patient_approved_at := NULL;
    NEW.actual_cost := NULL;
    NEW.receipt_image_url := NULL;
    NEW.receipt_uploaded_at := NULL;
    NEW.admin_review_status := 'pending';
    NEW.admin_notes := NULL;
    NEW.created_at := now();
    NEW.updated_at := now();

    v_log_entry := jsonb_build_object(
      'action', 'created',
      'by', auth.uid(),
      'at', now(),
      'estimated_cost', NEW.estimated_cost,
      'items', NEW.items_description
    );
    NEW.history_log := jsonb_build_array(v_log_entry);

    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE' THEN
    IF NEW.booking_id IS DISTINCT FROM OLD.booking_id OR
       NEW.patient_id IS DISTINCT FROM OLD.patient_id OR
       NEW.provider_id IS DISTINCT FROM OLD.provider_id OR
       NEW.provider_type IS DISTINCT FROM OLD.provider_type THEN
      RAISE EXCEPTION 'غير مصرح: لا يمكن تعديل ارتباط طلب المستلزمات بالحجز أو المريض أو مقدم الخدمة بعد إنشائه.';
    END IF;

    NEW.created_at := OLD.created_at;

    IF public.is_admin() THEN
      IF NEW.admin_review_status IS DISTINCT FROM OLD.admin_review_status OR NEW.admin_notes IS DISTINCT FROM OLD.admin_notes THEN
        v_log_entry := jsonb_build_object(
          'action', 'admin_review',
          'by', auth.uid(),
          'at', now(),
          'status', NEW.admin_review_status,
          'notes', NEW.admin_notes
        );
        NEW.history_log := COALESCE(OLD.history_log, '[]'::jsonb) || v_log_entry;
      ELSE
        NEW.history_log := OLD.history_log;
      END IF;
      NEW.updated_at := now();
      RETURN NEW;
    END IF;

    NEW.history_log := OLD.history_log;

    IF auth.uid() = OLD.patient_id THEN
      IF NEW.items_description IS DISTINCT FROM OLD.items_description OR
         NEW.estimated_cost IS DISTINCT FROM OLD.estimated_cost OR
         NEW.actual_cost IS DISTINCT FROM OLD.actual_cost OR
         NEW.receipt_image_url IS DISTINCT FROM OLD.receipt_image_url OR
         NEW.receipt_uploaded_at IS DISTINCT FROM OLD.receipt_uploaded_at OR
         NEW.admin_review_status IS DISTINCT FROM OLD.admin_review_status THEN
        RAISE EXCEPTION 'غير مصرح للمريض بتعديل بنود المستلزمات أو التكلفة أو إيصال الشراء.';
      END IF;

      IF NEW.patient_approval_status IS DISTINCT FROM OLD.patient_approval_status THEN
        IF NEW.patient_approval_status IN ('approved', 'rejected') THEN
          NEW.patient_approved_by := auth.uid();
          NEW.patient_approved_at := now();
          v_log_entry := jsonb_build_object(
            'action', 'patient_' || NEW.patient_approval_status,
            'by', auth.uid(),
            'at', now(),
            'note', NEW.patient_approval_note
          );
          NEW.history_log := COALESCE(OLD.history_log, '[]'::jsonb) || v_log_entry;
        ELSE
          NEW.patient_approved_by := NULL;
          NEW.patient_approved_at := NULL;
        END IF;
      ELSE
        NEW.patient_approved_by := OLD.patient_approved_by;
        NEW.patient_approved_at := OLD.patient_approved_at;
      END IF;

    ELSIF auth.uid() = OLD.provider_id THEN
      IF NEW.patient_approval_status IS DISTINCT FROM OLD.patient_approval_status OR
         NEW.patient_approved_by IS DISTINCT FROM OLD.patient_approved_by OR
         NEW.patient_approved_at IS DISTINCT FROM OLD.patient_approved_at THEN
        RAISE EXCEPTION 'غير مصرح لمقدم الخدمة بتعديل موافقة المريض أو بيانات اعتمادها.';
      END IF;

      IF OLD.patient_approval_status = 'approved' THEN
        IF NEW.items_description IS DISTINCT FROM OLD.items_description OR
           NEW.estimated_cost IS DISTINCT FROM OLD.estimated_cost THEN
          RAISE EXCEPTION 'لا يمكن تعديل بنود أو تكلفة المستلزمات بعد موافقة المريض. يرجى إنشاء طلب جديد.';
        END IF;
      END IF;

      IF NEW.actual_cost IS NOT NULL OR NEW.receipt_image_url IS NOT NULL THEN
        IF OLD.patient_approval_status <> 'approved' THEN
          RAISE EXCEPTION 'لا يجوز تسجيل التكلفة الفعلية أو رفع إيصال الشراء قبل موافقة المريض على الطلب.';
        END IF;

        IF NEW.actual_cost IS NOT NULL AND NEW.actual_cost > OLD.estimated_cost THEN
          RAISE EXCEPTION 'التكلفة الفعلية (% ج.م) تتجاوز التكلفة التقديرية المعتمدة (% ج.م). يلزم إنشاء طلب جديد وموافقة المريض عليه.',
            NEW.actual_cost, OLD.estimated_cost;
        END IF;

        IF NEW.receipt_image_url IS DISTINCT FROM OLD.receipt_image_url AND NEW.receipt_image_url IS NOT NULL THEN
          NEW.receipt_uploaded_at := now();
          v_log_entry := jsonb_build_object(
            'action', 'receipt_uploaded',
            'by', auth.uid(),
            'at', now(),
            'actual_cost', NEW.actual_cost,
            'receipt', NEW.receipt_image_url
          );
          NEW.history_log := COALESCE(OLD.history_log, '[]'::jsonb) || v_log_entry;
        ELSE
          NEW.receipt_uploaded_at := OLD.receipt_uploaded_at;
        END IF;
      END IF;

      NEW.admin_review_status := OLD.admin_review_status;
      NEW.admin_notes := OLD.admin_notes;

    ELSE
      RAISE EXCEPTION 'غير مصرح بتعديل طلب المستلزمات الطبية.';
    END IF;

    NEW.updated_at := now();
    RETURN NEW;
  END IF;

  RETURN NEW;
END;
$function$;

-- ─── protect_physiotherapist_documents() ───
CREATE OR REPLACE FUNCTION public.protect_physiotherapist_documents()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
BEGIN
  IF NOT public.is_admin() THEN
    IF TG_OP = 'INSERT' THEN
      IF NOT EXISTS (
        SELECT 1 FROM public.physiotherapist_profiles pp
        WHERE pp.id = NEW.physio_id AND pp.user_id = auth.uid()
      ) THEN
        RAISE EXCEPTION 'غير مصرح: لا يمكنك رفع مستندات لملف مهني آخر.';
      END IF;

      NEW.review_status := 'pending';
      NEW.rejection_reason := NULL;
      NEW.reviewed_by := NULL;
      NEW.reviewed_at := NULL;

    ELSIF TG_OP = 'UPDATE' THEN
      IF NEW.physio_id IS DISTINCT FROM OLD.physio_id THEN
        RAISE EXCEPTION 'غير مصرح: لا يمكن نقل ملكية المستند إلى ملف أخصائي آخر.';
      END IF;

      IF NOT EXISTS (
        SELECT 1 FROM public.physiotherapist_profiles pp
        WHERE pp.id = OLD.physio_id AND pp.user_id = auth.uid()
      ) THEN
        RAISE EXCEPTION 'غير مصرح: لا تملك صلاحية تعديل هذا المستند.';
      END IF;

      NEW.review_status := OLD.review_status;
      NEW.rejection_reason := OLD.rejection_reason;
      NEW.reviewed_by := OLD.reviewed_by;
      NEW.reviewed_at := OLD.reviewed_at;

      IF NEW.storage_path IS DISTINCT FROM OLD.storage_path THEN
        NEW.review_status := 'pending';
        NEW.rejection_reason := NULL;
      END IF;
    END IF;
  ELSE
    IF TG_OP = 'UPDATE' AND (NEW.review_status IS DISTINCT FROM OLD.review_status) THEN
      NEW.reviewed_by := auth.uid();
      NEW.reviewed_at := now();
    END IF;
  END IF;

  NEW.updated_at := now();
  RETURN NEW;
END;
$function$;

-- ─── provider_hide_completed_booking(p_booking_id uuid) ───
CREATE OR REPLACE FUNCTION public.provider_hide_completed_booking(p_booking_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_uid uuid;
    v_status text;
    v_owned boolean := false;
BEGIN
    v_uid := auth.uid();

    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.';
    END IF;

    IF p_booking_id IS NULL THEN
        RAISE EXCEPTION 'معرّف الحجز غير محدد.';
    END IF;

    SELECT status
    INTO v_status
    FROM public.bookings
    WHERE id = p_booking_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'الحجز غير موجود.';
    END IF;

    -- السماح بالمكتمل والملغى فقط
    IF v_status NOT IN ('completed', 'cancelled') THEN
        RAISE EXCEPTION 'يمكن إخفاء الحجوزات المكتملة أو الملغاة فقط.';
    END IF;

    -- التحقق من ملكية الحجز كممرض
    SELECT EXISTS (
        SELECT 1
        FROM public.bookings b
        JOIN public.nurse_profiles n ON n.id = b.nurse_id
        WHERE b.id = p_booking_id
          AND n.user_id = v_uid
    ) INTO v_owned;

    -- التحقق من ملكية الحجز كأخصائي علاج طبيعي
    IF NOT v_owned THEN
        SELECT EXISTS (
            SELECT 1
            FROM public.bookings b
            JOIN public.physiotherapist_profiles p
              ON p.id = b.physio_id
            WHERE b.id = p_booking_id
              AND p.user_id = v_uid
        ) INTO v_owned;
    END IF;

    IF NOT v_owned THEN
        RAISE EXCEPTION 'غير مصرح لك بإخفاء هذا الحجز.';
    END IF;

    UPDATE public.bookings
    SET hidden_by_provider = true
    WHERE id = p_booking_id;

    RETURN jsonb_build_object(
        'success', true,
        'id', p_booking_id,
        'hidden_by_provider', true
    );
END;
$function$;

-- ─── redeem_loyalty_points(p_points integer) ───
CREATE OR REPLACE FUNCTION public.redeem_loyalty_points(p_points integer)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_user UUID;
    v_balance INTEGER;
    v_settings JSONB;
    v_discount NUMERIC;
    v_minimum INTEGER;
    v_code TEXT;
    v_expiry INTEGER;
BEGIN
    v_user := auth.uid();

    IF v_user IS NULL THEN
        RAISE EXCEPTION 'Authentication required';
    END IF;

    IF p_points IS NULL OR p_points <= 0 THEN
        RAISE EXCEPTION 'Invalid points amount';
    END IF;

    -- قفل سجل المستخدم لمنع عمليتي استبدال متزامنتين
    PERFORM id
    FROM public.profiles
    WHERE id = v_user
    FOR UPDATE;

    SELECT value
    INTO v_settings
    FROM public.platform_settings
    WHERE key = 'loyalty_settings';

    IF COALESCE((v_settings->>'enabled')::boolean, false) = false THEN
        RAISE EXCEPTION 'Loyalty program is disabled';
    END IF;

    v_minimum := COALESCE(
        (v_settings->>'min_points_to_redeem')::integer,
        50
    );

    IF p_points < v_minimum THEN
        RAISE EXCEPTION 'Minimum redemption is % points', v_minimum;
    END IF;

    SELECT COALESCE(SUM(points), 0)
    INTO v_balance
    FROM public.loyalty_transactions
    WHERE user_id = v_user;

    IF p_points > v_balance THEN
        RAISE EXCEPTION 'Insufficient points balance';
    END IF;

    v_discount :=
        p_points *
        COALESCE((v_settings->>'point_value_egp')::numeric, 0.2);

    v_expiry := COALESCE(
        (v_settings->>'expiry_days')::integer,
        180
    );

    v_code := 'CARE-' || UPPER(
        SUBSTRING(REPLACE(gen_random_uuid()::text, '-', '') FROM 1 FOR 12)
    );

    -- إنشاء الكوبون الخاص بالمستخدم (استخدام واحد فقط)
    INSERT INTO public.promo_codes (
        code,
        user_id,
        title,
        description,
        discount_type,
        discount_value,
        end_date,
        is_active,
        max_uses
    )
    VALUES (
        v_code,
        v_user,
        'كوبون مكافأة الولاء',
        'كوبون ناتج عن استبدال نقاط الولاء',
        'fixed',
        v_discount,
        now() + make_interval(days => v_expiry),
        true,
        1
    );

    -- خصم النقاط في نفس العملية
    INSERT INTO public.loyalty_transactions (
        user_id,
        points,
        transaction_type,
        description
    )
    VALUES (
        v_user,
        -p_points,
        'redeemed',
        'استبدال نقاط الولاء بكوبون خصم'
    );

    RETURN v_code;
END;
$function$;

-- ─── rls_auto_enable() ───
CREATE OR REPLACE FUNCTION public.rls_auto_enable()
 RETURNS event_trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE
  cmd record;
  tbl name;
BEGIN
  FOR cmd IN
    SELECT *
    FROM pg_event_trigger_ddl_commands()
    WHERE command_tag IN ('CREATE TABLE', 'CREATE TABLE AS', 'SELECT INTO')
      AND object_type IN ('table','partitioned table')
  LOOP
     IF cmd.schema_name IS NOT NULL AND cmd.schema_name IN ('public') AND cmd.schema_name NOT IN ('pg_catalog','information_schema') AND cmd.schema_name NOT LIKE 'pg_toast%' AND cmd.schema_name NOT LIKE 'pg_temp%' THEN
      BEGIN
        SELECT c.relname INTO tbl FROM pg_catalog.pg_class c WHERE c.oid = cmd.objid;
        EXECUTE format('alter table if exists %I.%I enable row level security', cmd.schema_name, tbl);
        RAISE LOG 'rls_auto_enable: enabled RLS on %', cmd.object_identity;
      EXCEPTION
        WHEN OTHERS THEN
          RAISE LOG 'rls_auto_enable: failed to enable RLS on %', cmd.object_identity;
      END;
     ELSE
        RAISE LOG 'rls_auto_enable: skip % (either system schema or not in enforced list: %.)', cmd.object_identity, cmd.schema_name;
     END IF;
  END LOOP;
END;
$function$;

-- ─── support_ticket_rate_limit() ───
CREATE OR REPLACE FUNCTION public.support_ticket_rate_limit()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE cnt int;
BEGIN
  IF NEW.user_phone IS NOT NULL THEN
    SELECT count(*) INTO cnt FROM support_tickets
      WHERE user_phone = NEW.user_phone AND created_at > now() - interval '1 hour';
    IF cnt >= 3 THEN
      RAISE EXCEPTION 'تم استلام 3 رسائل من نفس الرقم خلال ساعة. جرّب بعد شوية أو كلّمنا على واتساب.' USING ERRCODE = 'P0001';
    END IF;
  END IF;
  RETURN NEW;
END $function$;

-- ─── wheel_admin_set_open(p_open boolean) ───
CREATE OR REPLACE FUNCTION public.wheel_admin_set_open(p_open boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  if not exists (select 1 from public.profiles
                  where id = auth.uid() and role = 'admin') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden');
  end if;

  insert into public.wheel_settings (id, is_open, updated_at, updated_by)
  values (1, coalesce(p_open, true), now(), auth.uid())
  on conflict (id) do update
     set is_open    = excluded.is_open,
         updated_at = now(),
         updated_by = excluded.updated_by;

  return public.wheel_admin_status();
end;
$function$;

-- ─── wheel_admin_set_window(p_opens_at timestamp with time zone, p_closes_at timestamp with time zone) ───
CREATE OR REPLACE FUNCTION public.wheel_admin_set_window(p_opens_at timestamp with time zone, p_closes_at timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  if not exists (select 1 from public.profiles
                  where id = auth.uid() and role = 'admin') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden');
  end if;

  if p_opens_at is not null and p_closes_at is not null and p_closes_at <= p_opens_at then
    return jsonb_build_object('ok', false, 'reason', 'bad_window');
  end if;

  insert into public.wheel_settings (id, opens_at, closes_at, updated_at, updated_by)
  values (1, p_opens_at, p_closes_at, now(), auth.uid())
  on conflict (id) do update
     set opens_at   = excluded.opens_at,
         closes_at = excluded.closes_at,
         updated_at = now(),
         updated_by = excluded.updated_by;

  return public.wheel_admin_status();
end;
$function$;

-- ─── wheel_admin_status() ───
CREATE OR REPLACE FUNCTION public.wheel_admin_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_row     public.wheel_settings%rowtype;
  v_total   int;
  v_claimed int;
begin
  if not exists (select 1 from public.profiles
                  where id = auth.uid() and role = 'admin') then
    return jsonb_build_object('ok', false, 'reason', 'forbidden');
  end if;

  select * into v_row from public.wheel_settings where id = 1;

  select count(*) into v_total   from public.wheel_codes where status <> 'void';
  select count(*) into v_claimed from public.wheel_codes
    where status in ('assigned','linked','used');

  return jsonb_build_object(
           'ok',         true,
           'is_open',    coalesce(v_row.is_open, true),
           'opens_at',   v_row.opens_at,
           'closes_at',  v_row.closes_at,
           'total',      v_total,
           'claimed',    v_claimed,
           'remaining',  greatest(v_total - v_claimed, 0),
           'sold_out',   v_claimed >= v_total,
           'active',     public.wheel_is_open() and v_claimed < v_total,
           'updated_at', v_row.updated_at
         );
end;
$function$;

-- ─── wheel_claim(p_phone text, p_name text) ───
CREATE OR REPLACE FUNCTION public.wheel_claim(p_phone text, p_name text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_phone   text := public.wheel_norm_phone(p_phone);
  v_name    text := nullif(btrim(coalesce(p_name,'')), '');
  v_total   int;
  v_claimed int;
  v_sum     numeric;
  v_roll    numeric;
  v_acc     numeric := 0;
  v_prize   public.wheel_prizes%rowtype;
  v_pick    public.wheel_codes%rowtype;
  v_spin    public.wheel_spins%rowtype;
  v_repeat  boolean := false;
begin
  if v_phone is null then
    return jsonb_build_object('ok', false, 'result', 'invalid_phone');
  end if;

  -- قفل على الرقم نفسه: لو حد داس مرتين في نفس اللحظة، الطلب التاني بيستنى
  perform pg_advisory_xact_lock(hashtext('reaya-wheel:' || v_phone)::bigint);

  -- لفة سابقة لنفس الرقم؟ نفس النتيجة زي ما هي
  select * into v_spin from public.wheel_spins where phone = v_phone;
  if found then
    v_repeat := true;
  else
    select count(*) into v_total   from public.wheel_codes where status <> 'void';
    select count(*) into v_claimed from public.wheel_codes
      where status in ('assigned','linked','used');

    -- الحملة قفلت؟
    -- الحملة مقفولة بمفتاح الأدمن أو بره الميعاد المحدد؟
    if not public.wheel_is_open() then
      return jsonb_build_object('ok', true, 'result', 'closed', 'reason', 'paused',
                                'total', v_total, 'claimed', v_claimed);
    end if;

    -- الـ50 كود خلصوا؟
    if v_claimed >= v_total then
      return jsonb_build_object('ok', true, 'result', 'closed',
                                'total', v_total, 'claimed', v_claimed);
    end if;

    -- اختيار الشريحة بالوزن
    select coalesce(sum(weight), 0) into v_sum
      from public.wheel_prizes where is_active;
    if v_sum <= 0 then
      return jsonb_build_object('ok', false, 'result', 'not_configured');
    end if;

    v_roll := random() * v_sum;
    for v_prize in
      select * from public.wheel_prizes where is_active order by sort_order, tier
    loop
      v_acc := v_acc + v_prize.weight;
      exit when v_roll < v_acc;
    end loop;

    if v_prize.is_winning then
      -- كود متاح من نفس الشريحة
      select c.* into v_pick
        from public.wheel_codes c
       where c.status = 'available' and c.tier = v_prize.tier
       order by c.code
       for update skip locked
       limit 1;

      -- الشريحة خلصت؟ خد أقرب شريحة فيها كود (الأقل الأول عند التساوي)
      if not found then
        select c.* into v_pick
          from public.wheel_codes c
          join public.wheel_prizes p2 on p2.tier = c.tier
         where c.status = 'available'
           and p2.is_winning and p2.is_active
         order by abs(p2.discount_value - v_prize.discount_value),
                  p2.discount_value, c.code
         limit 1
         for update of c skip locked;
      end if;

      -- مفيش ولا كود فاضل
      if not found then
        return jsonb_build_object('ok', true, 'result', 'closed',
                                  'total', v_total, 'claimed', v_claimed);
      end if;

      update public.wheel_codes
         set status        = 'assigned',
             assigned_phone = v_phone,
             assigned_name  = v_name,
             assigned_at    = now()
       where code = v_pick.code
       returning * into v_pick;
    end if;

    insert into public.wheel_spins (phone, name, tier, code)
    values (v_phone, v_name, coalesce(v_pick.tier, v_prize.tier), v_pick.code)
    returning * into v_spin;
  end if;

  return public.wheel_spin_json(v_phone) || jsonb_build_object('repeat', v_repeat);
end;
$function$;

-- ─── wheel_is_open() ───
CREATE OR REPLACE FUNCTION public.wheel_is_open()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select coalesce((
           select s.is_open
                  and (s.opens_at  is null or now() >= s.opens_at)
                  and (s.closes_at is null or now() <  s.closes_at)
             from public.wheel_settings s
            where s.id = 1
         ), true);
$function$;

-- ─── wheel_link_claim(p_profile_id uuid, p_phone text) ───
CREATE OR REPLACE FUNCTION public.wheel_link_claim(p_profile_id uuid DEFAULT NULL::uuid, p_phone text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_caller  uuid := auth.uid();
  v_profile uuid := coalesce(p_profile_id, v_caller);
  v_phone   text;
  v_role    text;
  v_row     public.wheel_codes%rowtype;
begin
  if v_profile is null then
    return jsonb_build_object('ok', false, 'reason', 'no_profile');
  end if;

  -- حد تاني غير صاحب الحساب؟ لازم يبقى أدمن
  if v_caller is not null and v_caller <> v_profile then
    select role into v_role from public.profiles where id = v_caller;
    if coalesce(v_role,'') <> 'admin' then
      return jsonb_build_object('ok', false, 'reason', 'forbidden');
    end if;
  end if;

  if p_phone is not null then
    v_phone := public.wheel_norm_phone(p_phone);
  else
    select public.wheel_norm_phone(phone) into v_phone
      from public.profiles where id = v_profile;
  end if;

  if v_phone is null then
    return jsonb_build_object('ok', false, 'reason', 'phone_missing');
  end if;

  update public.wheel_codes
     set profile_id = v_profile,
         status     = case when status = 'used' then 'used' else 'linked' end,
         linked_at  = coalesce(linked_at, now())
   where assigned_phone = v_phone
   returning * into v_row;

  if not found then
    return jsonb_build_object('ok', false, 'reason', 'no_claim', 'phone', v_phone);
  end if;

  return jsonb_build_object('ok', true, 'code', v_row.code, 'tier', v_row.tier,
                            'status', v_row.status, 'profile_id', v_profile);
end;
$function$;

-- ─── wheel_lookup(p_phone text) ───
CREATE OR REPLACE FUNCTION public.wheel_lookup(p_phone text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_phone text := public.wheel_norm_phone(p_phone);
  v_json  jsonb;
begin
  if v_phone is null then
    return jsonb_build_object('ok', false, 'result', 'invalid_phone');
  end if;
  v_json := public.wheel_spin_json(v_phone);
  return coalesce(v_json, jsonb_build_object('ok', true, 'result', 'none'));
end;
$function$;

-- ─── wheel_my_code() ───
CREATE OR REPLACE FUNCTION public.wheel_my_code()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_uid  uuid := auth.uid();
  v_row  public.wheel_codes%rowtype;
  v_prize public.wheel_prizes%rowtype;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'reason', 'no_profile');
  end if;

  select c.* into v_row
    from public.wheel_codes c
   where c.profile_id = v_uid
     and c.status in ('assigned', 'linked')
   order by c.linked_at desc nulls last, c.assigned_at desc
   limit 1;

  if not found then
    return jsonb_build_object('ok', true, 'code', null);
  end if;

  select * into v_prize from public.wheel_prizes where tier = v_row.tier;

  return jsonb_build_object(
           'ok', true,
           'code', v_row.code,
           'tier', v_row.tier,
           'discount_type', coalesce(v_prize.discount_type, 'percentage'),
           'discount_value', v_prize.discount_value,
           'max_discount_cap', v_prize.max_discount_cap,
           'dedication', v_row.dedication
         );
end;
$function$;

-- ─── wheel_norm_phone(p_phone text) ───
CREATE OR REPLACE FUNCTION public.wheel_norm_phone(p_phone text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select case
           when digits ~ '^1[0125][0-9]{8}$' then digits
           else null
         end
  from (
    select right(regexp_replace(coalesce(p_phone,''), '[^0-9]', '', 'g'), 10) as digits
  ) d;
$function$;

-- ─── wheel_spin_json(p_phone text) ───
CREATE OR REPLACE FUNCTION public.wheel_spin_json(p_phone text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select jsonb_build_object(
           'ok',        true,
           'result',    case when s.code is null then 'lose' else 'win' end,
           'tier',      s.tier,
           'label',     p.label_ar,
           'discount',  p.discount_value,
           'cap',       p.max_discount_cap,
           'code',      s.code,
           'dedication', c.dedication,
           'total',     (select count(*) from public.wheel_codes where status <> 'void'),
           'claimed',   (select count(*) from public.wheel_codes
                          where status in ('assigned','linked','used'))
         )
  from public.wheel_spins s
  left join public.wheel_prizes p on p.tier = s.tier
  left join public.wheel_codes  c on c.code = s.code
  where s.phone = p_phone
  limit 1;
$function$;

-- ─── wheel_status() ───
CREATE OR REPLACE FUNCTION public.wheel_status()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select jsonb_build_object(
           'total',   (select count(*) from public.wheel_codes where status <> 'void'),
           'claimed', (select count(*) from public.wheel_codes
                        where status in ('assigned','linked','used')),
           'open',    public.wheel_is_open()
                      and (select count(*) from public.wheel_codes
                             where status in ('assigned','linked','used'))
                        < (select count(*) from public.wheel_codes where status <> 'void'),
           'is_open',   public.wheel_is_open(),
           'opens_at',  (select opens_at  from public.wheel_settings where id = 1),
           'closes_at', (select closes_at from public.wheel_settings where id = 1),
           'reason',    case
                          when (select count(*) from public.wheel_codes
                                  where status in ('assigned','linked','used'))
                             >= (select count(*) from public.wheel_codes where status <> 'void')
                            then 'sold_out'
                          when not public.wheel_is_open() then 'paused'
                          else 'open'
                        end,
           'prizes',  coalesce((
                        select jsonb_agg(jsonb_build_object(
                                 'tier',     tier,
                                 'label',    label_ar,
                                 'weight',   weight,
                                 'winning',  is_winning,
                                 'discount', discount_value)
                               order by sort_order, tier)
                        from public.wheel_prizes where is_active
                      ), '[]'::jsonb)
         );
$function$;


-- (ب) دوال موجودة في المستودع بجسم أقدم: 30 — النسخة الحية هي اللي تحت

-- ─── _generate_and_store_code(p_booking_id uuid, p_code_type text, p_expires_at timestamp with time zone) ───
CREATE OR REPLACE FUNCTION public._generate_and_store_code(p_booking_id uuid, p_code_type text, p_expires_at timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
DECLARE
  v_raw_int      bigint;
  v_random_bytes bytea;
  v_code         text;
  v_salt         text;
  v_hash         text;
  v_enc          text;
  v_enc_key      text;
BEGIN
  v_random_bytes := gen_random_bytes(4);

  v_raw_int :=
      get_byte(v_random_bytes, 0)::bigint * 16777216::bigint
    + get_byte(v_random_bytes, 1)::bigint * 65536::bigint
    + get_byte(v_random_bytes, 2)::bigint * 256::bigint
    + get_byte(v_random_bytes, 3)::bigint;

  v_code := (mod(v_raw_int, 900000::bigint) + 100000::bigint)::text;

  v_salt := encode(gen_random_bytes(16), 'hex');

  v_hash := encode(
    digest(v_code || v_salt, 'sha256'),
    'hex'
  );

  v_enc_key := public._get_visit_encryption_key();

  v_enc := encode(
    pgp_sym_encrypt(v_code, v_enc_key),
    'base64'
  );

  INSERT INTO public.visit_codes (
    booking_id,
    code_type,
    code_hash,
    salt,
    encrypted_code,
    expires_at
  )
  VALUES (
    p_booking_id,
    p_code_type,
    v_hash,
    v_salt,
    v_enc,
    p_expires_at
  )
  ON CONFLICT (booking_id, code_type)
  DO UPDATE SET
    code_hash = EXCLUDED.code_hash,
    salt = EXCLUDED.salt,
    encrypted_code = EXCLUDED.encrypted_code,
    expires_at = EXCLUDED.expires_at,
    is_used = false,
    used_at = NULL,
    attempts = 0,
    is_locked = false;
END;
$function$;

-- ─── _get_visit_encryption_key() ───
CREATE OR REPLACE FUNCTION public._get_visit_encryption_key()
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_key text;
BEGIN
  SELECT ds.decrypted_secret
  INTO v_key
  FROM vault.decrypted_secrets AS ds
  WHERE ds.name = 'carenest_visit_encryption_key'
  LIMIT 1;

  IF v_key IS NULL OR length(v_key) < 32 THEN
    RAISE EXCEPTION
      'مفتاح تشفير الزيارات غير موجود أو غير صالح داخل Supabase Vault.';
  END IF;

  RETURN v_key;
END;
$function$;

-- ─── admin_approve_commission_settlement(p_transaction_id uuid) ───
CREATE OR REPLACE FUNCTION public.admin_approve_commission_settlement(p_transaction_id uuid)
 RETURNS boolean
 LANGUAGE sql
 SET search_path TO 'public'
AS $function$ select public.admin_review_commission_settlement(p_transaction_id, 'approved', null); $function$;

-- ─── admin_approve_patient_payment(p_booking_id uuid) ───
CREATE OR REPLACE FUNCTION public.admin_approve_patient_payment(p_booking_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_payment_status TEXT;
    v_receipt_path TEXT;
    v_transaction_id UUID;
BEGIN
    IF auth.uid() IS NULL OR NOT public.is_admin() THEN
        RAISE EXCEPTION 'غير مسموح لك بتنفيذ هذا الإجراء.';
    END IF;

    SELECT payment_status, payment_receipt_path
    INTO v_payment_status, v_receipt_path
    FROM public.bookings
    WHERE id = p_booking_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'الحجز غير موجود.';
    END IF;

    IF v_payment_status <> 'pending_review' THEN
        RAISE EXCEPTION 'الإيصال ليس في انتظار المراجعة.';
    END IF;

    IF v_receipt_path IS NULL OR NOT EXISTS (
        SELECT 1
        FROM storage.objects
        WHERE bucket_id = 'private-docs'
          AND name = v_receipt_path
    ) THEN
        RAISE EXCEPTION 'ملف الإيصال غير موجود.';
    END IF;

    UPDATE public.financial_transactions
    SET
        status = 'approved',
        reviewed_by = auth.uid(),
        reviewed_at = pg_catalog.now(),
        rejection_reason = NULL,
        updated_at = pg_catalog.now()
    WHERE booking_id = p_booking_id
      AND type = 'patient_payment'
      AND status = 'pending_review'
    RETURNING id INTO v_transaction_id;

    IF v_transaction_id IS NULL THEN
        RAISE EXCEPTION 'لم يتم العثور على معاملة الدفع المعلقة.';
    END IF;

    UPDATE public.bookings
    SET
        payment_status = 'approved',
        payment_reviewed_by = auth.uid(),
        payment_reviewed_at = pg_catalog.now(),
        payment_rejection_reason = NULL
    WHERE id = p_booking_id;

    RETURN pg_catalog.jsonb_build_object(
        'success', TRUE,
        'message', 'تم اعتماد إيصال الدفع بنجاح.'
    );
END;
$function$;

-- ─── admin_record_nurse_payout(p_nurse_id uuid, p_amount numeric, p_payment_method text, p_receipt_path text, p_notes text) ───
CREATE OR REPLACE FUNCTION public.admin_record_nurse_payout(p_nurse_id uuid, p_amount numeric, p_payment_method text, p_receipt_path text DEFAULT NULL::text, p_notes text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_nurse_user_id UUID;
    v_pending NUMERIC(12,2);
    v_transaction_id UUID;
BEGIN
    -- 1. التحقق من وجود جلسة مستخدم
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'يجب تسجيل الدخول أولاً';
    END IF;

    -- 2. التحقق من صلاحية الأدمن
    IF NOT EXISTS (
        SELECT 1
        FROM public.profiles
        WHERE id = auth.uid()
          AND role = 'admin'
    ) THEN
        RAISE EXCEPTION 'غير مصرح لك بتنفيذ هذا الإجراء';
    END IF;

    -- 3. التحقق من المبلغ
    IF p_amount IS NULL OR p_amount <= 0 THEN
        RAISE EXCEPTION 'أدخل مبلغاً صحيحاً أكبر من صفر';
    END IF;

    -- 4. التحقق من طريقة الدفع
    IF p_payment_method IS NULL
       OR p_payment_method NOT IN (
           'cash',
           'vodafone_cash',
           'instapay'
       ) THEN
        RAISE EXCEPTION 'طريقة الدفع غير صحيحة';
    END IF;

    -- 5. التحقق من وجود الممرض
    IF p_nurse_id IS NULL THEN
        RAISE EXCEPTION 'يجب تحديد الممرض';
    END IF;

    SELECT user_id
    INTO v_nurse_user_id
    FROM public.nurse_profiles
    WHERE id = p_nurse_id;

    IF v_nurse_user_id IS NULL THEN
        RAISE EXCEPTION 'الممرض غير موجود';
    END IF;

    -- 6. قفل المحفظة والتحقق من المستحقات
    SELECT pending_payouts
    INTO v_pending
    FROM public.nurse_wallets
    WHERE nurse_id = p_nurse_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'محفظة الممرض غير موجودة';
    END IF;

    IF p_amount > COALESCE(v_pending, 0) THEN
        RAISE EXCEPTION 'المبلغ أكبر من مستحقات الممرض المتاحة';
    END IF;

    -- 7. تحديث المحفظة
    UPDATE public.nurse_wallets
    SET
        pending_payouts = pending_payouts - p_amount,
        total_paid_payouts = total_paid_payouts + p_amount,
        updated_at = NOW()
    WHERE nurse_id = p_nurse_id;

    -- 8. تسجيل عملية الصرف
    INSERT INTO public.financial_transactions (
        nurse_id,
        nurse_user_id,
        user_id,
        type,
        amount,
        status,
        payment_method,
        receipt_path,
        reviewed_by,
        reviewed_at,
        notes
    )
    VALUES (
        p_nurse_id,
        v_nurse_user_id,
        v_nurse_user_id,
        'nurse_payout',
        p_amount,
        'completed',
        p_payment_method,
        p_receipt_path,
        auth.uid(),
        NOW(),
        p_notes
    )
    RETURNING id INTO v_transaction_id;

    RETURN v_transaction_id;
END;
$function$;

-- ─── admin_reject_commission_settlement(p_transaction_id uuid, p_reason text) ───
CREATE OR REPLACE FUNCTION public.admin_reject_commission_settlement(p_transaction_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE sql
 SET search_path TO 'public'
AS $function$ select public.admin_review_commission_settlement(p_transaction_id, 'rejected', p_reason); $function$;

-- ─── admin_reject_patient_payment(p_booking_id uuid, p_reason text) ───
CREATE OR REPLACE FUNCTION public.admin_reject_patient_payment(p_booking_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    v_payment_status TEXT;
    v_transaction_id UUID;
BEGIN
    IF auth.uid() IS NULL OR NOT public.is_admin() THEN
        RAISE EXCEPTION 'غير مسموح لك بتنفيذ هذا الإجراء.';
    END IF;

    IF p_reason IS NULL OR pg_catalog.btrim(p_reason) = '' THEN
        RAISE EXCEPTION 'يرجى كتابة سبب رفض الإيصال.';
    END IF;

    SELECT payment_status
    INTO v_payment_status
    FROM public.bookings
    WHERE id = p_booking_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'الحجز غير موجود.';
    END IF;

    IF v_payment_status <> 'pending_review' THEN
        RAISE EXCEPTION 'الإيصال ليس في انتظار المراجعة.';
    END IF;

    UPDATE public.financial_transactions
    SET
        status = 'rejected',
        reviewed_by = auth.uid(),
        reviewed_at = pg_catalog.now(),
        rejection_reason = pg_catalog.btrim(p_reason),
        updated_at = pg_catalog.now()
    WHERE booking_id = p_booking_id
      AND type = 'patient_payment'
      AND status = 'pending_review'
    RETURNING id INTO v_transaction_id;

    IF v_transaction_id IS NULL THEN
        RAISE EXCEPTION 'لم يتم العثور على معاملة الدفع المعلقة.';
    END IF;

    UPDATE public.bookings
    SET
        payment_status = 'rejected',
        payment_reviewed_by = auth.uid(),
        payment_reviewed_at = pg_catalog.now(),
        payment_rejection_reason = pg_catalog.btrim(p_reason)
    WHERE id = p_booking_id;

    RETURN pg_catalog.jsonb_build_object(
        'success', TRUE,
        'message', 'تم رفض إيصال الدفع.'
    );
END;
$function$;

-- ─── admin_review_nurse_contract(p_contract_id uuid, p_new_status text, p_rejection_reason text) ───
CREATE OR REPLACE FUNCTION public.admin_review_nurse_contract(p_contract_id uuid, p_new_status text, p_rejection_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
    v_contract public.nurse_contracts%ROWTYPE;
    v_admin_id uuid;
    v_reason text;
BEGIN
    -- التحقق من صلاحية الأدمن
    v_admin_id := auth.uid();

    IF v_admin_id IS NULL OR NOT public.is_admin() THEN
        RAISE EXCEPTION 'غير مصرح لك بمراجعة عقود الممرضين';
    END IF;

    -- التحقق من الحالة المطلوبة
    IF p_new_status NOT IN ('approved', 'rejected') THEN
        RAISE EXCEPTION 'حالة مراجعة العقد غير صحيحة';
    END IF;

    -- سبب الرفض إجباري
    v_reason := NULLIF(TRIM(p_rejection_reason), '');

    IF p_new_status = 'rejected' AND v_reason IS NULL THEN
        RAISE EXCEPTION 'يرجى كتابة سبب رفض العقد';
    END IF;

    -- جلب العقد وقفل سجله أثناء المراجعة
    SELECT *
    INTO v_contract
    FROM public.nurse_contracts
    WHERE id = p_contract_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'العقد المطلوب غير موجود';
    END IF;

    -- منع مراجعة العقد أكثر من مرة
    IF v_contract.status <> 'pending_review' THEN
        RAISE EXCEPTION 'هذا العقد تمت مراجعته بالفعل';
    END IF;

    -- تحديث العقد
    UPDATE public.nurse_contracts
    SET
        status = p_new_status,
        rejection_reason = CASE
            WHEN p_new_status = 'rejected' THEN v_reason
            ELSE NULL
        END,
        reviewed_by = v_admin_id,
        reviewed_at = NOW(),
        updated_at = NOW()
    WHERE id = p_contract_id;

    -- تحديث حالة العقد في ملف الممرض
    UPDATE public.nurse_profiles
    SET
        contract_status = p_new_status,
        contract_reviewed_by = v_admin_id,
        contract_reviewed_at = NOW(),
        contract_rejection_reason = CASE
            WHEN p_new_status = 'rejected' THEN v_reason
            ELSE NULL
        END
    WHERE id = v_contract.nurse_id
      AND user_id = v_contract.nurse_user_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'لم يتم العثور على ملف الممرض المرتبط بالعقد';
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'contract_id', p_contract_id,
        'status', p_new_status,
        'message', 'تمت مراجعة العقد بنجاح'
    );
END;
$function$;

-- ─── admin_update_physiotherapist_status(p_physio_user_id uuid, p_action text, p_reason text) ───
CREATE OR REPLACE FUNCTION public.admin_update_physiotherapist_status(p_physio_user_id uuid, p_action text, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_admin_id uuid := auth.uid();
    v_physio record;
    v_unapproved_mandatory_count integer;
    v_contract_approved boolean;
BEGIN
    IF v_admin_id IS NULL OR NOT public.is_admin() THEN
        RETURN jsonb_build_object(
            'success', false,
            'error', 'غير مصرح: العملية تتطلب صلاحية مدير'
        );
    END IF;

    IF p_action NOT IN ('approved', 'rejected', 'suspended', 'pending') THEN
        RETURN jsonb_build_object('success', false, 'error', 'إجراء غير صالح');
    END IF;

    SELECT * INTO v_physio
    FROM public.physiotherapist_profiles
    WHERE user_id = p_physio_user_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'error', 'الملف المهني غير موجود');
    END IF;

    IF p_action = 'approved' THEN

        SELECT count(*) INTO v_unapproved_mandatory_count
        FROM (VALUES
            ('national_id'),
            ('syndicate_card'),
            ('practice_license'),
            ('graduation_cert')
        ) AS m(doc_type)
        WHERE NOT EXISTS (
            SELECT 1
            FROM public.physiotherapist_documents pd
            WHERE pd.physio_id = v_physio.id
              AND pd.document_type = m.doc_type
              AND pd.review_status = 'approved'
        );

        IF v_unapproved_mandatory_count > 0 THEN
            RETURN jsonb_build_object(
                'success', false,
                'error', 'لا يمكن اعتماد الأخصائي قبل اعتماد المستندات الإلزامية.'
            );
        END IF;

        v_contract_approved := (v_physio.contract_status = 'approved');

        IF NOT v_contract_approved THEN
            RETURN jsonb_build_object(
                'success', false,
                'error', 'يجب اعتماد عقد حماية المنصة أولاً.'
            );
        END IF;

        UPDATE public.physiotherapist_profiles
        SET
            verified = true,
            is_active = true,
            accepting_bookings = true,
            verification_status = 'approved',
            rejection_reason = NULL,
            reviewed_by = v_admin_id,
            reviewed_at = now(),
            updated_at = now()
        WHERE id = v_physio.id;

    ELSIF p_action = 'rejected' THEN

        IF p_reason IS NULL OR trim(p_reason) = '' THEN
            RETURN jsonb_build_object(
                'success', false,
                'error', 'سبب الرفض إلزامي'
            );
        END IF;

        UPDATE public.physiotherapist_profiles
        SET
            verified = false,
            is_active = false,
            accepting_bookings = false,
            verification_status = 'rejected',
            rejection_reason = p_reason,
            reviewed_by = v_admin_id,
            reviewed_at = now(),
            updated_at = now()
        WHERE id = v_physio.id;

    ELSIF p_action = 'suspended' THEN

        UPDATE public.physiotherapist_profiles
        SET
            is_active = false,
            accepting_bookings = false,
            verification_status = 'suspended',
            updated_at = now()
        WHERE id = v_physio.id;

    ELSIF p_action = 'pending' THEN

        UPDATE public.physiotherapist_profiles
        SET
            verified = false,
            is_active = false,
            accepting_bookings = false,
            verification_status = 'pending',
            updated_at = now()
        WHERE id = v_physio.id;

    END IF;

    RETURN jsonb_build_object('success', true, 'action', p_action);
END;
$function$;

-- ─── approve_commission_settlement(p_transaction_id uuid) ───
CREATE OR REPLACE FUNCTION public.approve_commission_settlement(p_transaction_id uuid)
 RETURNS boolean
 LANGUAGE sql
 SET search_path TO 'public'
AS $function$ select public.admin_review_commission_settlement(p_transaction_id, 'approved', null); $function$;

-- ─── enforce_booking_same_governorate() ───
CREATE OR REPLACE FUNCTION public.enforce_booking_same_governorate()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog', 'pg_temp'
AS $function$
DECLARE
  v_patient_gov text;
  v_provider_gov text;
  v_is_physio boolean;
BEGIN
  v_is_physio := (NEW.provider_type = 'physiotherapist' OR NEW.physio_id IS NOT NULL);

  SELECT NULLIF(TRIM(governorate), '') INTO v_patient_gov
  FROM public.profiles
  WHERE id = NEW.patient_id;

  IF v_patient_gov IS NULL THEN
    IF v_is_physio THEN
      RAISE EXCEPTION 'لا يمكن إتمام الحجز: محافظة المريض غير مسجلة في حسابه. يرجى استكمال بيانات المحافظة أولاً.';
    END IF;
    RETURN NEW;
  END IF;

  IF v_is_physio THEN
    SELECT NULLIF(TRIM(COALESCE(pp.governorate, p.governorate)), '') INTO v_provider_gov
    FROM public.physiotherapist_profiles pp
    JOIN public.profiles p ON p.id = pp.user_id
    WHERE pp.id = NEW.physio_id;
  ELSE
    SELECT NULLIF(TRIM(COALESCE(np.governorate, p.governorate)), '') INTO v_provider_gov
    FROM public.profiles p
    LEFT JOIN public.nurse_profiles np ON np.user_id = p.id
    WHERE p.id = NEW.nurse_id;

    IF v_provider_gov IS NULL THEN
      SELECT NULLIF(TRIM(COALESCE(np.governorate, p.governorate)), '') INTO v_provider_gov
      FROM public.nurse_profiles np
      JOIN public.profiles p ON p.id = np.user_id
      WHERE np.id = NEW.nurse_id;
    END IF;
  END IF;

  IF v_provider_gov IS NULL THEN
    IF v_is_physio THEN
      RAISE EXCEPTION 'لا يمكن إتمام الحجز: لم يتم العثور على محافظة مسجلة لمقدم الخدمة المختار.';
    END IF;
    NEW.governorate := v_patient_gov;
    RETURN NEW;
  END IF;

  IF LOWER(v_patient_gov) <> LOWER(v_provider_gov) THEN
    RAISE EXCEPTION 'لا يمكن حجز الخدمة: محافظة المريض (%) تختلف عن محافظة مقدم الخدمة (%). الحجز متاح فقط داخل نفس المحافظة.',
      v_patient_gov, v_provider_gov;
  END IF;

  NEW.governorate := v_patient_gov;
  RETURN NEW;
END;
$function$;

-- ─── get_bookings_with_messages() ───
CREATE OR REPLACE FUNCTION public.get_bookings_with_messages()
 RETURNS TABLE(booking_id uuid, patient_name text, nurse_name text, service_name text, visit_date date, status text, message_count bigint, last_message_at timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NOT public.is_admin()
     AND COALESCE(auth.role(), '') <> 'service_role' THEN
    RAISE EXCEPTION 'غير مصرح لك بهذه العملية: مخصصة لإدارة النظام فقط';
  END IF;

  RETURN QUERY
  SELECT
    b.id,
    COALESCE(NULLIF(BTRIM(patient.full_name), ''), 'مريض')::text,
    COALESCE(
      NULLIF(BTRIM(nurse_user.full_name), ''),
      NULLIF(BTRIM(physio_user.full_name), ''),
      'مقدم الخدمة'
    )::text,
    b.service_type::text,
    b.visit_date,
    b.status::text,
    COUNT(bm.id)::bigint,
    MAX(bm.created_at)
  FROM public.bookings b
  LEFT JOIN public.profiles patient
    ON patient.id = b.patient_id
  LEFT JOIN public.nurse_profiles np
    ON np.id = b.nurse_id
  LEFT JOIN public.profiles nurse_user
    ON nurse_user.id = np.user_id
  LEFT JOIN public.physiotherapist_profiles pp
    ON pp.id = b.physio_id
  LEFT JOIN public.profiles physio_user
    ON physio_user.id = pp.user_id
  LEFT JOIN public.booking_messages bm
    ON bm.booking_id = b.id
  GROUP BY
    b.id, patient.full_name, nurse_user.full_name,
    physio_user.full_name, b.service_type, b.visit_date, b.status
  ORDER BY MAX(bm.created_at) DESC NULLS LAST, b.visit_date DESC;
END;
$function$;

-- ─── get_nurse_bookings(p_status text) ───
CREATE OR REPLACE FUNCTION public.get_nurse_bookings(p_status text DEFAULT NULL::text)
 RETURNS TABLE(id uuid, patient_id uuid, nurse_id uuid, service_type text, visit_date date, start_time time without time zone, end_time time without time zone, patient_address text, patient_notes text, price numeric, status text, created_at timestamp with time zone, updated_at timestamp with time zone, patient_name text, patient_phone text, governorate text, city text, latitude numeric, longitude numeric, is_patient_masked boolean, duration_hours numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_user_id uuid := auth.uid();
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'يجب تسجيل الدخول.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.nurse_profiles np
        WHERE np.user_id = v_user_id
    ) THEN
        RAISE EXCEPTION 'هذه الوظيفة للممرضين فقط.';
    END IF;

    RETURN QUERY
    SELECT
        b.id,
        b.patient_id,
        b.nurse_id,
        b.service_type,
        b.visit_date,
        b.start_time,
        b.end_time,
        NULL::text,
        NULL::text,
        b.price,
        b.status,
        b.created_at,
        b.updated_at,
        CASE
            WHEN b.status IN ('accepted', 'in_progress', 'completed')
            THEN COALESCE(p.full_name, 'المريض')
            ELSE 'مريض'
        END,
        NULL::text,
        NULL::text,
        NULL::text,
        NULL::numeric,
        NULL::numeric,
        (b.status NOT IN ('accepted', 'in_progress', 'completed')),
        b.duration_hours
    FROM public.bookings b
    JOIN public.nurse_profiles np
        ON np.id = b.nurse_id
       AND np.user_id = v_user_id
    LEFT JOIN public.profiles p
        ON p.id = b.patient_id
    WHERE
        COALESCE(b.hidden_by_provider, false) = false
        AND (
            p_status IS NULL
            OR p_status = 'all'
            OR b.status = p_status
        )
    ORDER BY b.visit_date ASC, b.start_time ASC;
END;
$function$;

-- ─── get_nurse_patient_profiles() ───
CREATE OR REPLACE FUNCTION public.get_nurse_patient_profiles()
 RETURNS TABLE(booking_id uuid, patient_id uuid, full_name text, phone text, patient_address text, governorate text, city text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
    SELECT
        b.id,
        b.patient_id,
        COALESCE(NULLIF(TRIM(p.full_name), ''), 'مريض مسجل'),
        NULL::text,
        NULL::text,
        NULL::text,
        NULL::text
    FROM public.bookings b
    JOIN public.nurse_profiles np
        ON np.id = b.nurse_id
    LEFT JOIN public.profiles p
        ON p.id = b.patient_id
    WHERE
        auth.uid() IS NOT NULL
        AND np.user_id = auth.uid();
$function$;

-- ─── get_patient_visit_code(p_booking_id uuid) ───
CREATE OR REPLACE FUNCTION public.get_patient_visit_code(p_booking_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
DECLARE
  v_booking     public.bookings%ROWTYPE;
  v_code_rec    public.visit_codes%ROWTYPE;
  v_target_type text;
  v_plain_code  text;
  v_enc_key     text;
BEGIN
  SELECT *
  INTO v_booking
  FROM public.bookings
  WHERE id = p_booking_id;

  IF NOT FOUND THEN
    RETURN json_build_object(
      'available', false,
      'error', 'الحجز غير موجود.'
    );
  END IF;

  IF auth.uid() IS NULL
     OR (
       v_booking.patient_id <> auth.uid()
       AND NOT public.is_admin()
     )
  THEN
    RETURN json_build_object(
      'available', false,
      'error', 'غير مصرح لك بالاطلاع على هذا الكود.'
    );
  END IF;

  IF v_booking.status = 'accepted' THEN
    v_target_type := 'start';

  ELSIF v_booking.status = 'in_progress' THEN
    v_target_type := 'end';

  ELSE
    RETURN json_build_object(
      'available', false,
      'reason', 'لا توجد أكواد نشطة لهذه الحالة.'
    );
  END IF;

  SELECT *
  INTO v_code_rec
  FROM public.visit_codes
  WHERE booking_id = p_booking_id
    AND code_type = v_target_type;

  IF NOT FOUND THEN
    RETURN json_build_object(
      'available', false,
      'reason', 'الكود قيد التجهيز.'
    );
  END IF;

  IF v_code_rec.is_locked THEN
    RETURN json_build_object(
      'available', false,
      'is_locked', true,
      'reason', 'تم إيقاف الكود لتجاوز عدد المحاولات.'
    );
  END IF;

  IF v_code_rec.is_used THEN
    RETURN json_build_object(
      'available', false,
      'is_used', true,
      'reason', 'تم استخدام الكود مسبقاً.'
    );
  END IF;

  IF now() > v_code_rec.expires_at THEN
    RETURN json_build_object(
      'available', false,
      'expired', true,
      'reason', 'انتهت صلاحية الكود.'
    );
  END IF;

  v_enc_key := public._get_visit_encryption_key();

  v_plain_code := pgp_sym_decrypt(
    decode(v_code_rec.encrypted_code, 'base64'),
    v_enc_key
  );

  RETURN json_build_object(
    'available', true,
    'code_type', v_target_type,
    'code', v_plain_code,
    'expires_at', v_code_rec.expires_at
  );
END;
$function$;

-- ─── get_user_loyalty_balance(p_user_id uuid) ───
CREATE OR REPLACE FUNCTION public.get_user_loyalty_balance(p_user_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_balance INTEGER;
BEGIN
    -- منع الزائر غير المسجل
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required';
    END IF;

    -- منع المستخدم من قراءة رصيد شخص آخر
    IF auth.uid() <> p_user_id
       AND NOT public.is_admin() THEN
        RAISE EXCEPTION 'Not authorized';
    END IF;

    SELECT COALESCE(SUM(points), 0)
    INTO v_balance
    FROM public.loyalty_transactions
    WHERE user_id = p_user_id;

    RETURN v_balance;
END;
$function$;

-- ─── guard_profiles() ───
CREATE OR REPLACE FUNCTION public.guard_profiles()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR public.is_admin() THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'INSERT' THEN
    NEW.role := CASE
      WHEN NEW.role IN ('nurse', 'physiotherapist') THEN NEW.role
      ELSE 'patient'
    END;
  ELSE
    NEW.role := OLD.role;
  END IF;

  RETURN NEW;
END;
$function$;

-- ─── prevent_nurse_double_booking() ───
CREATE OR REPLACE FUNCTION public.prevent_nurse_double_booking()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_new_lock_key bigint;
  v_old_lock_key bigint;
  v_duration_minutes integer;
  v_start_minutes integer;
  v_end_minutes integer;
  v_expected_end_time time;
  v_conflict record;
BEGIN
  -- 1. تنفيذ فحص منع التداخل فقط للحالات النشطة (pending, accepted, in_progress)
  --    أي حالة أخرى (completed, cancelled, rejected, ...) تتجاوز الفحص فوراً
  IF NEW.status NOT IN ('pending', 'accepted', 'in_progress') THEN
    RETURN NEW;
  END IF;

  -- 2. في حالة UPDATE: تجاوز الفحص إذا لم تتغير أي من بيانات الموعد أو الممرض أو الحالة
  --    (حماية التحديثات المالية أو الإدارية من إعادة فحص الجدولة، بما فيها الحجوزات القديمة)
  IF TG_OP = 'UPDATE' THEN
    IF NEW.nurse_id IS NOT DISTINCT FROM OLD.nurse_id
       AND NEW.visit_date IS NOT DISTINCT FROM OLD.visit_date
       AND NEW.start_time IS NOT DISTINCT FROM OLD.start_time
       AND NEW.end_time IS NOT DISTINCT FROM OLD.end_time
       AND NEW.service_type IS NOT DISTINCT FROM OLD.service_type
       AND NEW.status IS NOT DISTINCT FROM OLD.status THEN
      RETURN NEW;
    END IF;
  END IF;

  -- 3. التحقق من وجود الممرض وتاريخ ووقت الزيارة
  IF NEW.nurse_id IS NULL THEN
    RETURN NEW; -- إذا لم يُحدد ممرض (حجز عام تحت التوزيع)، نتجاوز فحص الممرض
  END IF;

  IF NEW.visit_date IS NULL OR NEW.start_time IS NULL THEN
    RAISE EXCEPTION 'يرجى تحديد تاريخ ووقت الزيارة لإتمام الحجز.';
  END IF;

  -- 4. توحيد حساب الوقت مع الواجهة ورفض الثواني غير الصفرية برسالة واضحة
  IF EXTRACT(SECOND FROM NEW.start_time) <> 0 THEN
    RAISE EXCEPTION 'وقت بدء الزيارة غير صحيح: يجب أن يكون الوقت بالدقائق وبدون ثوانٍ.';
  END IF;

  -- 5. فرض قفل المعاملة (Advisory Lock) باستخدام hashtextextended
  --    المفتاح مرتبط بمعرف الممرض (nurse_profiles.id) وتاريخ الزيارة (visit_date)
  --    القفل يستمر حتى نهاية المعاملة (COMMIT أو ROLLBACK) تلقائياً
  v_new_lock_key := hashtextextended('carenest_lock_' || NEW.nurse_id::text || '_' || NEW.visit_date::text, 0);

  IF TG_OP = 'UPDATE' AND (OLD.nurse_id IS DISTINCT FROM NEW.nurse_id OR OLD.visit_date IS DISTINCT FROM NEW.visit_date) THEN
    -- عند تعديل الممرض أو التاريخ، نقفل الموعد القديم والجديد بترتيب ثابت تصاعدياً منعاً للـ Deadlocks
    v_old_lock_key := hashtextextended('carenest_lock_' || OLD.nurse_id::text || '_' || OLD.visit_date::text, 0);
    IF v_old_lock_key < v_new_lock_key THEN
      PERFORM pg_advisory_xact_lock(v_old_lock_key);
      PERFORM pg_advisory_xact_lock(v_new_lock_key);
    ELSIF v_old_lock_key > v_new_lock_key THEN
      PERFORM pg_advisory_xact_lock(v_new_lock_key);
      PERFORM pg_advisory_xact_lock(v_old_lock_key);
    ELSE
      PERFORM pg_advisory_xact_lock(v_new_lock_key);
    END IF;
  ELSE
    PERFORM pg_advisory_xact_lock(v_new_lock_key);
  END IF;

  -- 6. حساب وقت الانتهاء والتحقق من صحته:
  --    - فصل كامل بين INSERT و UPDATE لضمان عدم قراءة OLD نهائياً أثناء INSERT.
  --    - عند INSERT: حساب end_time تلقائياً من مدة الخدمة الفعلية.
  --    - عند UPDATE:
  --        * إذا تغيّر start_time أو service_type: إعادة حساب end_time تلقائياً.
  --        * إذا تغيّر end_time وحده: التحقق الصارم من مطابقته للمدة الفعلية ورفض أي قيمة مخالفة.
  --        * تحديثات الحالة والبيانات المالية دون تغيير بيانات الموعد: الحفاظ على end_time دون استعلام إضافي.
  --    - السماح بانتهاء الزيارة عند منتصف الليل تمامًا (1440 دقيقة) ومنع تجاوزه.
  IF TG_OP = 'INSERT' THEN
    -- مسار الحجز المعتمد (create_booking_with_promo) بيحسب end_time من المدة اللي المريض اختارها،
    -- فمنسيبوش الـ trigger يكتب فوقه بمدة الخدمة الافتراضية.
    IF coalesce(current_setting('carenest.booking_rpc', true), '') = 'on'
       AND NEW.end_time IS NOT NULL THEN
      v_start_minutes := (EXTRACT(HOUR FROM NEW.start_time)::integer * 60) + EXTRACT(MINUTE FROM NEW.start_time)::integer;
      v_end_minutes := (EXTRACT(HOUR FROM NEW.end_time)::integer * 60) + EXTRACT(MINUTE FROM NEW.end_time)::integer;
      IF v_end_minutes <= v_start_minutes THEN
        v_end_minutes := v_end_minutes + 1440;
      END IF;
      IF v_end_minutes - v_start_minutes > 1440 THEN
        RAISE EXCEPTION 'وقت انتهاء الزيارة غير صحيح.';
      END IF;
    ELSE
      -- جلب مدة الخدمة الفعلية من جدول services مع اشتراط is_active = true
      SELECT duration_minutes INTO v_duration_minutes
      FROM public.services
      WHERE name_ar = NEW.service_type AND is_active = true
      LIMIT 1;

      IF v_duration_minutes IS NULL OR v_duration_minutes <= 0 THEN
        RAISE EXCEPTION 'لم يتم العثور على مدة صالحة للخدمة المحددة (%) أو أن الخدمة غير نشطة.', COALESCE(NEW.service_type, 'غير محددة');
      END IF;

      v_start_minutes := (EXTRACT(HOUR FROM NEW.start_time)::integer * 60) + EXTRACT(MINUTE FROM NEW.start_time)::integer;
      v_end_minutes := v_start_minutes + v_duration_minutes;

      IF v_end_minutes > 1440 THEN
        RAISE EXCEPTION 'وقت انتهاء الزيارة يتجاوز نهاية اليوم. يرجى اختيار موعد أبكر.';
      END IF;

      NEW.end_time := make_time((v_end_minutes % 1440) / 60, (v_end_minutes % 1440) % 60, 0.0);
    END IF;

  ELSIF TG_OP = 'UPDATE' THEN
    -- إذا تغيّر وقت البداية أو نوع الخدمة فعلياً: يُعاد حساب وقت الانتهاء
    IF OLD.start_time IS DISTINCT FROM NEW.start_time
       OR OLD.service_type IS DISTINCT FROM NEW.service_type THEN

      SELECT duration_minutes INTO v_duration_minutes
      FROM public.services
      WHERE name_ar = NEW.service_type AND is_active = true
      LIMIT 1;

      IF v_duration_minutes IS NULL OR v_duration_minutes <= 0 THEN
        RAISE EXCEPTION 'لم يتم العثور على مدة صالحة للخدمة المحددة (%) أو أن الخدمة غير نشطة.', COALESCE(NEW.service_type, 'غير محددة');
      END IF;

      v_start_minutes := (EXTRACT(HOUR FROM NEW.start_time)::integer * 60) + EXTRACT(MINUTE FROM NEW.start_time)::integer;
      v_end_minutes := v_start_minutes + v_duration_minutes;

      IF v_end_minutes > 1440 THEN
        RAISE EXCEPTION 'وقت انتهاء الزيارة يتجاوز نهاية اليوم. يرجى اختيار موعد أبكر.';
      END IF;

      NEW.end_time := make_time((v_end_minutes % 1440) / 60, (v_end_minutes % 1440) % 60, 0.0);

    -- إذا تغيّر وقت الانتهاء وحده صراحةً: نتحقق من مطابقته التامة للمدة الفعلية
    ELSIF OLD.end_time IS DISTINCT FROM NEW.end_time THEN

      SELECT duration_minutes INTO v_duration_minutes
      FROM public.services
      WHERE name_ar = NEW.service_type AND is_active = true
      LIMIT 1;

      IF v_duration_minutes IS NULL OR v_duration_minutes <= 0 THEN
        RAISE EXCEPTION 'لم يتم العثور على مدة صالحة للخدمة المحددة (%) أو أن الخدمة غير نشطة.', COALESCE(NEW.service_type, 'غير محددة');
      END IF;

      v_start_minutes := (EXTRACT(HOUR FROM NEW.start_time)::integer * 60) + EXTRACT(MINUTE FROM NEW.start_time)::integer;
      v_end_minutes := v_start_minutes + v_duration_minutes;

      IF v_end_minutes > 1440 THEN
        RAISE EXCEPTION 'وقت انتهاء الزيارة يتجاوز نهاية اليوم. يرجى اختيار موعد أبكر.';
      END IF;

      v_expected_end_time := make_time((v_end_minutes % 1440) / 60, (v_end_minutes % 1440) % 60, 0.0);

      IF NEW.end_time IS DISTINCT FROM v_expected_end_time THEN
        RAISE EXCEPTION 'وقت انتهاء الزيارة المحدد (%) لا يطابق مدة الخدمة الفعلية (% دقيقة). الوقت المتوقع هو %.', NEW.end_time, v_duration_minutes, v_expected_end_time;
      END IF;

    -- في حال كانت التحديثات للحالة أو للبيانات المالية دون مساس ببيانات الموعد:
    -- يتم الحفاظ على NEW.end_time دون أي استعلام إضافي
    END IF;
  END IF;

  -- التحقق من وجود وقت انتهاء الزيارة للحجوزات النشطة وصحة الثواني
  IF NEW.end_time IS NULL THEN
    IF NEW.status IN ('pending', 'accepted', 'in_progress') AND NEW.nurse_id IS NOT NULL THEN
      RAISE EXCEPTION 'لا يمكن تحديث الحجز النشط بدون وقت انتهاء الزيارة. يرجى تصحيح وقت انتهاء الزيارة.';
    END IF;
  ELSIF EXTRACT(SECOND FROM NEW.end_time) <> 0 THEN
    RAISE EXCEPTION 'وقت انتهاء الزيارة غير صحيح: يجب أن يكون الوقت بالدقائق وبدون ثوانٍ.';
  END IF;

  -- حالة خاصة: إذا كان وقت الانتهاء 00:00:00 (منتصف الليل) فهو نهاية اليوم وليس بدايته
  -- لذا نتجاوز فحص end_time <= start_time في هذه الحالة فقط
  IF NEW.end_time = '00:00:00'::time THEN
    -- منتصف الليل تمامًا: مقبول فقط إذا كان وقت البداية قبله (أي start_time > 00:00:00)
    IF NEW.start_time = '00:00:00'::time THEN
      RAISE EXCEPTION 'وقت الزيارة غير صحيح: لا يمكن أن يكون وقت البداية والانتهاء منتصف الليل معًا.';
    END IF;
  ELSIF NEW.end_time <= NEW.start_time THEN
    RAISE EXCEPTION 'وقت الزيارة غير صحيح: وقت الانتهاء يجب أن يكون بعد وقت البداية.';
  END IF;

  -- 7. إعادة فحص الحجوزات النشطة بعد حيازة القفل لمنع التسابق (Race Conditions)
  --    الحالات المانعة: pending, accepted, in_progress
  --    يتم استثناء الحجز نفسه عند الـ UPDATE باستخدام id
  SELECT b.id, b.start_time, b.end_time, b.status
  INTO v_conflict
  FROM public.bookings b
  WHERE b.nurse_id = NEW.nurse_id
    AND b.visit_date = NEW.visit_date
    AND b.status IN ('pending', 'accepted', 'in_progress')
    AND (NEW.id IS NULL OR b.id <> NEW.id)
    AND (
      -- أ) إذا وُجد حجز نشط قديم بلا وقت انتهاء أو بأوقات غير صحيحة (بما في ذلك ثوانٍ غير صفرية)، نمنع الحجز الجديد احتياطياً
      b.end_time IS NULL 
      OR b.start_time IS NULL 
      OR EXTRACT(SECOND FROM b.start_time) <> 0
      OR EXTRACT(SECOND FROM b.end_time) <> 0
      OR (b.end_time <= b.start_time AND b.end_time <> '00:00:00'::time)
      OR (b.end_time = '00:00:00'::time AND b.start_time = '00:00:00'::time)
      -- ب) فحص التداخل بنظام الفترات [start, end) بعد تحويل الأوقات إلى دقائق منذ منتصف الليل
      --    اعتبار end_time = 00:00:00 مساوياً لـ 1440 دقيقة (نهاية اليوم) للحجز الجديد أو القائم
      OR (
        ((EXTRACT(HOUR FROM NEW.start_time)::integer * 60) + EXTRACT(MINUTE FROM NEW.start_time)::integer)
        <
        (CASE WHEN b.end_time = '00:00:00'::time THEN 1440 ELSE ((EXTRACT(HOUR FROM b.end_time)::integer * 60) + EXTRACT(MINUTE FROM b.end_time)::integer) END)
        AND
        (CASE WHEN NEW.end_time = '00:00:00'::time THEN 1440 ELSE ((EXTRACT(HOUR FROM NEW.end_time)::integer * 60) + EXTRACT(MINUTE FROM NEW.end_time)::integer) END)
        >
        ((EXTRACT(HOUR FROM b.start_time)::integer * 60) + EXTRACT(MINUTE FROM b.start_time)::integer)
      )
    )
  LIMIT 1;

  IF FOUND THEN
    RAISE EXCEPTION 'هذا الممرض لديه حجز آخر في هذا الموعد، يرجى اختيار موعد مختلف أو ممرض آخر.';
  END IF;

  RETURN NEW;
END;
$function$;

-- ─── protect_booking_updates() ───
CREATE OR REPLACE FUNCTION public.protect_booking_updates()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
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

    -- فحص مديونية 500 جنيه للممرض فقط، وليس أخصائي العلاج الطبيعي
    IF OLD.status = 'pending'
       AND NEW.status = 'accepted'
       AND NOT public.is_admin()
       AND NEW.provider_type IS DISTINCT FROM 'physiotherapist'
       AND NEW.physio_id IS NULL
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

        SELECT (value->>'percent')::numeric
        INTO v_rate
        FROM public.platform_settings
        WHERE key = 'commission_rate';

        v_rate := COALESCE(v_rate, 15);

        IF v_rate < 0 OR v_rate > 100 THEN
            RAISE EXCEPTION 'نسبة العمولة غير صحيحة.';
        END IF;

        INSERT INTO public.nurse_wallets (
            nurse_id, nurse_user_id
        )
        VALUES (
            NEW.nurse_id, v_nurse_user_id
        )
        ON CONFLICT (nurse_id) DO NOTHING;

        SELECT commission_debt
        INTO v_current_debt
        FROM public.nurse_wallets
        WHERE nurse_id = NEW.nurse_id
        FOR UPDATE;

        v_current_debt := COALESCE(v_current_debt, 0);

        SELECT COALESCE(
            SUM(
                CASE
                    WHEN COALESCE(b.commission_amount, 0) > 0
                    THEN b.commission_amount
                    ELSE ROUND(
                        b.price * COALESCE(b.commission_rate, v_rate) / 100,
                        2
                    )
                END
            ), 0
        )
        INTO v_reserved_commission
        FROM public.bookings b
        WHERE b.nurse_id = NEW.nurse_id
          AND b.id <> NEW.id
          AND b.status IN ('accepted', 'in_progress')
          AND COALESCE(b.commission_recorded, false) = false
          AND b.price > 0;

        v_new_commission := ROUND(
            NEW.price * COALESCE(NEW.commission_rate, v_rate) / 100,
            2
        );

        IF v_current_debt
           + v_reserved_commission
           + v_new_commission > 500
        THEN
            RAISE EXCEPTION
            'لا يمكن قبول الزيارة. الحد الأقصى لمديونية الممرض 500 جنيه.';
        END IF;
    END IF;

    IF public.is_admin() THEN
        RETURN NEW;
    END IF;

    IF OLD.status = 'pending'
       AND NEW.status IN ('accepted', 'rejected', 'cancelled')
    THEN
        RETURN NEW;
    END IF;

    IF OLD.status = 'accepted'
       AND NEW.status = 'cancelled'
    THEN
        RETURN NEW;
    END IF;

    RAISE EXCEPTION
    'انتقال حالة الحجز غير مسموح من % إلى %',
    OLD.status, NEW.status;

END;
$function$;

-- ─── protect_nurse_documents() ───
CREATE OR REPLACE FUNCTION public.protect_nurse_documents()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
    IF NOT public.is_admin() THEN

        -- منع تغيير صاحب المستند أو نوعه
        IF NEW.nurse_id IS DISTINCT FROM OLD.nurse_id
           OR NEW.document_type IS DISTINCT FROM OLD.document_type THEN
            RAISE EXCEPTION 'غير مسموح بتغيير بيانات ملكية المستند';
        END IF;

        -- منع الممرض من اعتماد أو رفض مستنده بنفسه
        NEW.review_status := OLD.review_status;
        NEW.rejection_reason := OLD.rejection_reason;

        -- إعادة المستند للانتظار عند رفع ملف جديد
        IF NEW.storage_path IS DISTINCT FROM OLD.storage_path THEN
            NEW.review_status := 'pending';
            NEW.rejection_reason := NULL;
        END IF;
    END IF;

    NEW.updated_at := NOW();

    RETURN NEW;
END;
$function$;

-- ─── reject_commission_settlement(p_transaction_id uuid, p_reason text) ───
CREATE OR REPLACE FUNCTION public.reject_commission_settlement(p_transaction_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE sql
 SET search_path TO 'public'
AS $function$ select public.admin_review_commission_settlement(p_transaction_id, 'rejected', p_reason); $function$;

-- ─── submit_commission_settlement(p_amount numeric, p_payment_method text, p_receipt_path text, p_notes text) ───
CREATE OR REPLACE FUNCTION public.submit_commission_settlement(p_amount numeric, p_payment_method text, p_receipt_path text DEFAULT NULL::text, p_notes text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'storage', 'pg_temp'
AS $function$
DECLARE
    v_user_id UUID;
    v_nurse_id UUID;
    v_debt NUMERIC(12,2);
    v_pending NUMERIC(12,2);
    v_transaction_id UUID;
    v_method TEXT;
    v_receipt_path TEXT;
BEGIN
    v_user_id := auth.uid();

    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'يجب تسجيل الدخول أولاً';
    END IF;

    IF p_amount IS NULL OR p_amount <= 0 THEN
        RAISE EXCEPTION 'أدخل مبلغاً صحيحاً';
    END IF;

    v_method := LOWER(TRIM(COALESCE(p_payment_method, '')));

    IF v_method NOT IN ('vodafone_cash', 'instapay') THEN
        RAISE EXCEPTION 'طريقة السداد غير مدعومة';
    END IF;

    v_receipt_path := TRIM(COALESCE(p_receipt_path, ''));

    IF v_receipt_path = '' THEN
        RAISE EXCEPTION 'يجب رفع صورة إيصال التحويل أولاً';
    END IF;

    -- التأكد من أن الإيصال داخل مجلد المستخدم نفسه
    IF v_receipt_path NOT LIKE
       v_user_id::TEXT || '/commission-settlements/%'
       OR v_receipt_path LIKE '%..%'
       OR v_receipt_path LIKE '%//%'
    THEN
        RAISE EXCEPTION 'مسار الإيصال غير صالح أو لا يخص حسابك';
    END IF;

    -- التأكد من وجود الملف في التخزين الخاص
    IF NOT EXISTS (
        SELECT 1
        FROM storage.objects o
        WHERE o.bucket_id = 'private-docs'
          AND o.name = v_receipt_path
    ) THEN
        RAISE EXCEPTION 'ملف الإيصال غير موجود في التخزين الخاص';
    END IF;

    SELECT id
    INTO v_nurse_id
    FROM public.nurse_profiles
    WHERE user_id = v_user_id;

    IF v_nurse_id IS NULL THEN
        RAISE EXCEPTION 'حساب الممرض غير موجود';
    END IF;

    INSERT INTO public.nurse_wallets (
        nurse_id,
        nurse_user_id
    )
    VALUES (
        v_nurse_id,
        v_user_id
    )
    ON CONFLICT (nurse_id) DO NOTHING;

    SELECT commission_debt
    INTO v_debt
    FROM public.nurse_wallets
    WHERE nurse_id = v_nurse_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'محفظة الممرض غير موجودة';
    END IF;

    SELECT COALESCE(SUM(amount), 0)
    INTO v_pending
    FROM public.financial_transactions
    WHERE nurse_user_id = v_user_id
      AND type = 'commission_settlement'
      AND status = 'pending_review';

    IF p_amount > v_debt - v_pending THEN
        RAISE EXCEPTION
        'المبلغ أكبر من العمولة المستحقة بعد خصم طلبات السداد المعلقة';
    END IF;

    INSERT INTO public.financial_transactions (
        nurse_id,
        nurse_user_id,
        user_id,
        type,
        amount,
        status,
        payment_method,
        receipt_path,
        notes
    )
    VALUES (
        v_nurse_id,
        v_user_id,
        v_user_id,
        'commission_settlement',
        p_amount,
        'pending_review',
        v_method,
        v_receipt_path,
        p_notes
    )
    RETURNING id INTO v_transaction_id;

    RETURN v_transaction_id;
END;
$function$;

-- ─── submit_patient_payment(p_booking_id uuid, p_payment_method text, p_receipt_path text) ───
CREATE OR REPLACE FUNCTION public.submit_patient_payment(p_booking_id uuid, p_payment_method text, p_receipt_path text)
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

-- ─── submit_signed_contract(p_storage_path text, p_file_name text) ───
CREATE OR REPLACE FUNCTION public.submit_signed_contract(p_storage_path text, p_file_name text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
    v_user_id UUID;
    v_nurse_id UUID;
    v_contract_id UUID;
BEGIN
    -- التحقق من تسجيل الدخول
    v_user_id := auth.uid();

    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'يجب تسجيل الدخول أولاً.';
    END IF;

    -- التحقق من مسار الملف
    IF p_storage_path IS NULL
       OR p_storage_path NOT LIKE v_user_id::TEXT || '/contracts/%' THEN
        RAISE EXCEPTION 'مسار ملف العقد غير صحيح.';
    END IF;

    IF p_file_name IS NULL OR BTRIM(p_file_name) = '' THEN
        RAISE EXCEPTION 'اسم ملف العقد مطلوب.';
    END IF;

    -- جلب الملف المهني للممرض
    SELECT id
    INTO v_nurse_id
    FROM public.nurse_profiles
    WHERE user_id = v_user_id
    FOR UPDATE;

    IF v_nurse_id IS NULL THEN
        RAISE EXCEPTION 'الملف المهني للممرض غير موجود.';
    END IF;

    -- تسجيل العقد
    INSERT INTO public.nurse_contracts (
        nurse_id,
        nurse_user_id,
        storage_path,
        file_name,
        status,
        created_at,
        updated_at
    )
    VALUES (
        v_nurse_id,
        v_user_id,
        p_storage_path,
        p_file_name,
        'pending_review',
        NOW(),
        NOW()
    )
    RETURNING id INTO v_contract_id;

    -- تحديث حالة العقد في الملف المهني
    UPDATE public.nurse_profiles
    SET
        contract_status = 'pending_review',
        contract_rejection_reason = NULL,
        contract_reviewed_by = NULL,
        contract_reviewed_at = NULL
    WHERE id = v_nurse_id;

    RETURN jsonb_build_object(
        'success', TRUE,
        'contract_id', v_contract_id,
        'status', 'pending_review',
        'message', 'تم تسجيل العقد بنجاح وهو قيد المراجعة.'
    );
END;
$function$;

-- ─── trg_enforce_absence_rules() ───
CREATE OR REPLACE FUNCTION public.trg_enforce_absence_rules()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
DECLARE
  v_booking public.bookings%ROWTYPE;
  v_visit_dt timestamptz;
BEGIN
  SELECT *
  INTO v_booking
  FROM public.bookings
  WHERE id = NEW.booking_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'الحجز المطلوب غير موجود.';
  END IF;

  IF v_booking.patient_id <> auth.uid()
     AND NOT public.is_admin()
  THEN
    RAISE EXCEPTION
    'غير مصرح: المريض صاحب الحجز فقط يمكنه الإبلاغ عن عدم الحضور.';
  END IF;

  IF v_booking.status <> 'accepted' THEN
    RAISE EXCEPTION
    'لا يمكن الإبلاغ عن عدم الحضور إلا للحجوزات المقبولة.';
  END IF;

  BEGIN
    v_visit_dt :=
      (
        v_booking.visit_date::date
        + COALESCE(
            v_booking.start_time::time,
            '00:00:00'::time
          )
      )::timestamp AT TIME ZONE 'Africa/Cairo';

  EXCEPTION
    WHEN OTHERS THEN
      v_visit_dt := v_booking.created_at;
  END;

  IF now() < (v_visit_dt + INTERVAL '90 minutes') THEN
    RAISE EXCEPTION
    'لا يمكن تقديم بلاغ عدم الحضور إلا بعد مرور 90 دقيقة من موعد الزيارة.';
  END IF;

  NEW.patient_id := v_booking.patient_id;
  NEW.nurse_id := v_booking.nurse_id;
  NEW.report_time := now();

  RETURN NEW;
END;
$function$;

-- ─── trg_generate_initial_visit_code() ───
CREATE OR REPLACE FUNCTION public.trg_generate_initial_visit_code()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
DECLARE
  v_visit_datetime timestamptz;
  v_expires_at timestamptz;
BEGIN
  IF NEW.status = 'accepted'
     AND OLD.status IS DISTINCT FROM 'accepted'
  THEN

    BEGIN
      v_visit_datetime :=
        (
          NEW.visit_date::date
          + COALESCE(
              NEW.start_time::time,
              '00:00:00'::time
            )
        )::timestamp AT TIME ZONE 'Africa/Cairo';

    EXCEPTION
      WHEN OTHERS THEN
        v_visit_datetime := now();
    END;

    v_expires_at := v_visit_datetime + INTERVAL '12 hours';

    IF v_expires_at <= now() THEN
      v_expires_at := now() + INTERVAL '12 hours';
    END IF;

    PERFORM public._generate_and_store_code(
      NEW.id,
      'start',
      v_expires_at
    );
  END IF;

  RETURN NEW;
END;
$function$;

-- ─── trg_notify_booking_message() ───
CREATE OR REPLACE FUNCTION public.trg_notify_booking_message()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
    v_patient_id UUID;
    v_nurse_user_id UUID;
    v_recipient_id UUID;
    v_sender_name TEXT;
BEGIN

    SELECT
        b.patient_id,
        np.user_id

    INTO
        v_patient_id,
        v_nurse_user_id

    FROM public.bookings b

    LEFT JOIN public.nurse_profiles np
        ON np.id = b.nurse_id

    WHERE b.id = NEW.booking_id;

    IF v_patient_id IS NULL OR v_nurse_user_id IS NULL THEN
        RETURN NEW;
    END IF;

    IF NEW.sender_id = v_patient_id THEN
        v_recipient_id := v_nurse_user_id;

    ELSIF NEW.sender_id = v_nurse_user_id THEN
        v_recipient_id := v_patient_id;

    ELSE
        RETURN NEW;
    END IF;

    SELECT full_name
    INTO v_sender_name
    FROM public.profiles
    WHERE id = NEW.sender_id;

    INSERT INTO public.notifications (
        user_id,
        title,
        message,
        type,
        is_read
    )
    VALUES (
        v_recipient_id,
        'رسالة جديدة',
        COALESCE(v_sender_name, 'مستخدم') || ' أرسل لك رسالة جديدة',
        'message',
        false
    );

    RETURN NEW;

EXCEPTION
    WHEN OTHERS THEN
        RAISE WARNING 'Booking message notification failed: %', SQLERRM;
        RETURN NEW;
END;
$function$;

-- ─── trg_validate_review_integrity() ───
CREATE OR REPLACE FUNCTION public.trg_validate_review_integrity()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_booking record;
BEGIN
  SELECT id, status, patient_id, nurse_id, physio_id, provider_type
  INTO v_booking
  FROM public.bookings
  WHERE id = NEW.booking_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'الحجز المرتبط بهذا التقييم غير موجود في النظام';
  END IF;

  IF v_booking.status IS DISTINCT FROM 'completed' THEN
    RAISE EXCEPTION 'لا يمكن تقييم الزيارة إلا بعد اكتمالها بنجاح (حالة الحجز الحالية: %)', v_booking.status;
  END IF;

  IF NOT (v_booking.patient_id = auth.uid() OR public.is_admin()) THEN
    RAISE EXCEPTION 'غير مصرح: لا يحق إلا للمريض صاحب الحجز كتابة التقييم';
  END IF;

  NEW.patient_id := v_booking.patient_id;

  IF v_booking.provider_type = 'physiotherapist' OR v_booking.physio_id IS NOT NULL THEN
    NEW.physio_id := v_booking.physio_id;
    NEW.nurse_id  := NULL;
  ELSE
    NEW.nurse_id  := v_booking.nurse_id;
    NEW.physio_id := NULL;
  END IF;

  IF NEW.rating < 1 OR NEW.rating > 5 THEN
    RAISE EXCEPTION 'قيمة التقييم غير صالحة: يجب أن تكون بين 1 و 5 نجوم';
  END IF;

  RETURN NEW;
END;
$function$;

-- ─── validate_and_calculate_promo(p_code text, p_booking_amount numeric, p_service_name text, p_patient_id uuid) ───
CREATE OR REPLACE FUNCTION public.validate_and_calculate_promo(p_code text, p_booking_amount numeric, p_service_name text DEFAULT NULL::text, p_patient_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_promo public.promo_codes%ROWTYPE;
  v_clean_code text;
  v_amount numeric(10,2);
  v_discount numeric(10,2) := 0.00;
  v_matches integer;
BEGIN
  v_clean_code := upper(trim(coalesce(p_code, '')));
  IF v_clean_code = '' THEN
    RETURN jsonb_build_object('valid', false, 'message', 'يرجى إدخال كود الخصم.');
  END IF;

  SELECT count(*) INTO v_matches
  FROM public.promo_codes
  WHERE upper(trim(code)) = v_clean_code;

  IF v_matches = 0 THEN
    RETURN jsonb_build_object('valid', false, 'message', 'كود الخصم غير موجود أو غير صالح.');
  ELSIF v_matches > 1 THEN
    RETURN jsonb_build_object('valid', false, 'message', 'يوجد تعارض في بيانات هذا الكود. يرجى التواصل مع الدعم.');
  END IF;

  SELECT * INTO v_promo
  FROM public.promo_codes
  WHERE upper(trim(code)) = v_clean_code;

  IF NOT coalesce(v_promo.is_active, false) THEN
    RETURN jsonb_build_object('valid', false, 'message', 'تم إيقاف هذا الكود ولا يمكن استخدامه حالياً.');
  END IF;
  IF v_promo.start_date IS NOT NULL AND now() < v_promo.start_date THEN
    RETURN jsonb_build_object('valid', false, 'message', 'هذا الكود غير سارٍ بعد.');
  END IF;
  IF v_promo.end_date IS NOT NULL AND now() > v_promo.end_date THEN
    RETURN jsonb_build_object('valid', false, 'message', 'انتهت صلاحية كود الخصم هذا.');
  END IF;
  IF v_promo.max_uses IS NOT NULL AND coalesce(v_promo.current_uses, 0) >= v_promo.max_uses THEN
    RETURN jsonb_build_object('valid', false, 'message', 'استنفد هذا الكود الحد الأقصى لمرات الاستخدام.');
  END IF;
  IF coalesce(v_promo.min_booking_amount, 0) < 0
     OR coalesce(v_promo.discount_value, 0) <= 0
     OR (v_promo.max_discount_cap IS NOT NULL AND v_promo.max_discount_cap < 0) THEN
    RETURN jsonb_build_object('valid', false, 'message', 'إعدادات كود الخصم غير صحيحة.');
  END IF;

  v_amount := greatest(0.00, coalesce(p_booking_amount, 0.00));
  IF v_amount < coalesce(v_promo.min_booking_amount, 0.00) THEN
    RETURN jsonb_build_object('valid', false, 'message',
      format('الحد الأدنى لقيمة الحجز لتفعيل هذا الكود هو %s ج.م.', v_promo.min_booking_amount));
  END IF;

  IF v_promo.applicable_services IS NOT NULL
     AND cardinality(v_promo.applicable_services) > 0
     AND p_service_name IS NOT NULL
     AND NOT (p_service_name = ANY(v_promo.applicable_services)) THEN
    RETURN jsonb_build_object('valid', false, 'message', 'هذا الكود غير متاح للخدمة المحددة.');
  END IF;

  IF v_promo.discount_type = 'percentage' THEN
    IF v_promo.discount_value > 100 THEN
      RETURN jsonb_build_object('valid', false, 'message', 'نسبة الخصم المسجلة غير صحيحة.');
    END IF;
    v_discount := round(v_amount * (v_promo.discount_value / 100.0), 2);
    IF v_promo.max_discount_cap IS NOT NULL THEN
      v_discount := least(v_discount, v_promo.max_discount_cap);
    END IF;
  ELSIF v_promo.discount_type = 'fixed' THEN
    v_discount := v_promo.discount_value;
  ELSE
    RETURN jsonb_build_object('valid', false, 'message', 'نوع الخصم المسجل غير مدعوم.');
  END IF;

  v_discount := least(greatest(v_discount, 0), v_amount);

  RETURN jsonb_build_object(
    'valid', true,
    'code_id', v_promo.id,
    'code', v_promo.code,
    'discount_type', v_promo.discount_type,
    'discount_value', v_promo.discount_value,
    'discount_amount', v_discount,
    'discount_applied', v_discount,
    'final_amount', greatest(0.00, v_amount - v_discount),
    'promo', jsonb_build_object(
      'id', v_promo.id,
      'code', v_promo.code,
      'discount_type', v_promo.discount_type,
      'discount_value', v_promo.discount_value,
      'max_discount_cap', v_promo.max_discount_cap
    ),
    'message', format('تم تفعيل كود الخصم بنجاح! وفرت %s ج.م.', v_discount)
  );
END;
$function$;

-- ─── verify_visit_code_atomic(p_booking_id uuid, p_entered_code text, p_code_type text, p_nurse_user_id uuid) ───
CREATE OR REPLACE FUNCTION public.verify_visit_code_atomic(p_booking_id uuid, p_entered_code text, p_code_type text, p_nurse_user_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
DECLARE
    v_booking public.bookings%ROWTYPE;
    v_nurse_profile public.nurse_profiles%ROWTYPE;
    v_physio_id uuid;
    v_code_rec public.visit_codes%ROWTYPE;
    v_computed_hash text;
    v_now timestamptz := now();
    v_visit_datetime timestamptz;
    v_end_expires_at timestamptz;
    v_remaining int;
    v_is_physio boolean := false;
BEGIN

    IF p_code_type NOT IN ('start', 'end') THEN
        RETURN json_build_object(
            'success', false,
            'error', 'نوع كود غير صالح.',
            'status_code', 400
        );
    END IF;

    IF p_nurse_user_id IS NULL THEN
        RETURN json_build_object(
            'success', false,
            'error', 'تعذر تحديد حساب مقدم الخدمة.',
            'status_code', 403
        );
    END IF;

    SELECT *
    INTO v_booking
    FROM public.bookings
    WHERE id = p_booking_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN json_build_object(
            'success', false,
            'error', 'الحجز غير موجود.',
            'status_code', 404
        );
    END IF;

    -- التحقق من مقدم الخدمة الصحيح حسب نوع الحجز
    IF v_booking.provider_type = 'physiotherapist'
       OR v_booking.physio_id IS NOT NULL
    THEN
        v_is_physio := true;

        SELECT id
        INTO v_physio_id
        FROM public.physiotherapist_profiles
        WHERE user_id = p_nurse_user_id;

        IF v_physio_id IS NULL
           OR v_physio_id <> v_booking.physio_id
        THEN
            RETURN json_build_object(
                'success', false,
                'error', 'غير مصرح: الحجز غير مسند إلى حساب أخصائي العلاج الطبيعي.',
                'status_code', 403
            );
        END IF;

    ELSE
        SELECT *
        INTO v_nurse_profile
        FROM public.nurse_profiles
        WHERE user_id = p_nurse_user_id;

        IF NOT FOUND
           OR v_nurse_profile.id <> v_booking.nurse_id
        THEN
            RETURN json_build_object(
                'success', false,
                'error', 'غير مصرح: الحجز غير مسند إلى حسابك.',
                'status_code', 403
            );
        END IF;
    END IF;

    IF p_code_type = 'start'
       AND v_booking.status <> 'accepted'
    THEN
        RETURN json_build_object(
            'success', false,
            'error', 'لا يمكن بدء الزيارة إلا إذا كانت بحالة مقبول.',
            'status_code', 409
        );

    ELSIF p_code_type = 'end'
       AND v_booking.status <> 'in_progress'
    THEN
        RETURN json_build_object(
            'success', false,
            'error', 'لا يمكن إنهاء الزيارة إلا إذا كانت جارية حالياً.',
            'status_code', 409
        );
    END IF;

    SELECT *
    INTO v_code_rec
    FROM public.visit_codes
    WHERE booking_id = p_booking_id
      AND code_type = p_code_type
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN json_build_object(
            'success', false,
            'error', 'كود التأكيد غير متوفر.',
            'status_code', 404
        );
    END IF;

    IF v_code_rec.is_locked THEN
        RETURN json_build_object(
            'success', false,
            'error', 'تم إيقاف الكود لتجاوز 5 محاولات خاطئة.',
            'status_code', 423
        );
    END IF;

    IF v_code_rec.is_used THEN
        RETURN json_build_object(
            'success', false,
            'error', 'تم استخدام هذا الكود مسبقاً.',
            'status_code', 409
        );
    END IF;

    IF v_now > v_code_rec.expires_at THEN
        RETURN json_build_object(
            'success', false,
            'error', 'انتهت صلاحية كود التأكيد.',
            'status_code', 410
        );
    END IF;

    v_computed_hash := encode(
        digest(trim(p_entered_code) || v_code_rec.salt, 'sha256'),
        'hex'
    );

    IF v_computed_hash <> v_code_rec.code_hash THEN

        UPDATE public.visit_codes
        SET attempts = attempts + 1,
            is_locked = (attempts + 1 >= 5)
        WHERE id = v_code_rec.id;

        v_remaining := 5 - (v_code_rec.attempts + 1);

        IF v_remaining <= 0 THEN
            RETURN json_build_object(
                'success', false,
                'error', 'الكود غير صحيح. تم إيقاف الكود لتكرار الخطأ 5 مرات.',
                'status_code', 423
            );
        ELSE
            RETURN json_build_object(
                'success', false,
                'error', format(
                    'الكود غير صحيح. متبقٍ %s محاولة/محاولات.',
                    v_remaining
                ),
                'status_code', 400
            );
        END IF;
    END IF;

    UPDATE public.visit_codes
    SET is_used = true,
        used_at = v_now
    WHERE id = v_code_rec.id;

    IF p_code_type = 'start' THEN

        UPDATE public.bookings
        SET status = 'in_progress',
            updated_at = v_now
        WHERE id = p_booking_id;

        BEGIN
            v_visit_datetime :=
                (
                    v_booking.visit_date::date
                    + COALESCE(
                        v_booking.start_time::time,
                        '00:00:00'::time
                    )
                )::timestamp AT TIME ZONE 'Africa/Cairo';

        EXCEPTION
            WHEN OTHERS THEN
                v_visit_datetime := v_now;
        END;

        v_end_expires_at := GREATEST(
            v_now + INTERVAL '12 hours',
            v_visit_datetime + INTERVAL '18 hours'
        );

        PERFORM public._generate_and_store_code(
            p_booking_id,
            'end',
            v_end_expires_at
        );

        RETURN json_build_object(
            'success', true,
            'message', 'تم تأكيد بداية الجلسة بنجاح وتجهيز كود إنهائها.',
            'new_status', 'in_progress'
        );

    ELSIF p_code_type = 'end' THEN

        UPDATE public.bookings
        SET status = 'completed',
            updated_at = v_now
        WHERE id = p_booking_id;

        RETURN json_build_object(
            'success', true,
            'message', 'تم تأكيد اكتمال الجلسة بنجاح.',
            'new_status', 'completed'
        );
    END IF;

    RETURN json_build_object(
        'success', false,
        'error', 'نوع كود غير صالح.',
        'status_code', 400
    );

END;
$function$;


-- (ج) جداول مش موجودة في المستودع
--
-- ملاحظة: فيه كمان جدول deleted_test_providers_2026_12_23 موجود في القاعدة ومش
-- هنا بقصد — ده أرشيف لمرة واحدة لحسابات اختبار اتحذفت، مش جزء من المنتج.

-- ─── crm_audit_log ───
create table if not exists public.crm_audit_log (
  "id" uuid default gen_random_uuid() not null,
  "actor_id" uuid,
  "actor_name" text,
  "action" text not null,
  "entity" text not null,
  "entity_id" uuid,
  "entity_label" text,
  "details" jsonb default '{}'::jsonb not null,
  "created_at" timestamp with time zone default now() not null
);
alter table public.crm_audit_log add constraint crm_audit_log_pkey PRIMARY KEY (id);
alter table public.crm_audit_log enable row level security;
CREATE INDEX crm_audit_log_created_idx ON public.crm_audit_log USING btree (created_at DESC);

-- ─── crm_settings ───
create table if not exists public.crm_settings (
  "key" text not null,
  "value" jsonb default '{}'::jsonb not null,
  "updated_by" uuid,
  "updated_at" timestamp with time zone default now() not null
);
alter table public.crm_settings add constraint crm_settings_pkey PRIMARY KEY (key);
alter table public.crm_settings enable row level security;

-- ─── crm_staff ───
create table if not exists public.crm_staff (
  "id" uuid default gen_random_uuid() not null,
  "user_id" uuid not null,
  "full_name" text,
  "email" text,
  "phone" text,
  "role" text default 'viewer'::text not null,
  "permissions" jsonb default '[]'::jsonb not null,
  "is_active" boolean default true not null,
  "note" text,
  "created_by" uuid,
  "created_at" timestamp with time zone default now() not null,
  "updated_at" timestamp with time zone default now() not null
);
alter table public.crm_staff add constraint crm_staff_pkey PRIMARY KEY (id);
alter table public.crm_staff add constraint crm_staff_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE;
alter table public.crm_staff add constraint crm_staff_user_id_key UNIQUE (user_id);
alter table public.crm_staff enable row level security;
CREATE UNIQUE INDEX crm_staff_user_id_key ON public.crm_staff USING btree (user_id);

-- ─── provider_live_status ───
create table if not exists public.provider_live_status (
  "user_id" uuid not null,
  "is_available" boolean default false not null,
  "note" text,
  "updated_by" uuid,
  "updated_at" timestamp with time zone default now() not null
);
alter table public.provider_live_status add constraint provider_live_status_pkey PRIMARY KEY (user_id);
alter table public.provider_live_status add constraint provider_live_status_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE;
alter table public.provider_live_status enable row level security;

-- ─── wheel_codes ───
create table if not exists public.wheel_codes (
  "code" text not null,
  "tier" text not null,
  "audience" text default 'patient'::text not null,
  "dedication" text,
  "status" text default 'available'::text not null,
  "assigned_phone" text,
  "assigned_name" text,
  "assigned_at" timestamp with time zone,
  "profile_id" uuid,
  "linked_at" timestamp with time zone,
  "used_at" timestamp with time zone,
  "booking_id" uuid,
  "created_at" timestamp with time zone default now() not null
);
alter table public.wheel_codes add constraint wheel_codes_audience_check CHECK ((audience = ANY (ARRAY['patient'::text, 'provider'::text, 'both'::text])));
alter table public.wheel_codes add constraint wheel_codes_pkey PRIMARY KEY (code);
alter table public.wheel_codes add constraint wheel_codes_status_check CHECK ((status = ANY (ARRAY['available'::text, 'assigned'::text, 'linked'::text, 'used'::text, 'void'::text])));
alter table public.wheel_codes add constraint wheel_codes_tier_fkey FOREIGN KEY (tier) REFERENCES wheel_prizes(tier);
alter table public.wheel_codes enable row level security;
CREATE UNIQUE INDEX wheel_codes_phone_uq ON public.wheel_codes USING btree (assigned_phone) WHERE (assigned_phone IS NOT NULL);
CREATE INDEX wheel_codes_status_tier_idx ON public.wheel_codes USING btree (status, tier);

-- ─── wheel_prizes ───
create table if not exists public.wheel_prizes (
  "tier" text not null,
  "label_ar" text not null,
  "discount_type" text default 'percentage'::text not null,
  "discount_value" numeric(10,2) default 0 not null,
  "max_discount_cap" numeric(10,2),
  "weight" integer default 0 not null,
  "sort_order" integer default 0 not null,
  "is_winning" boolean default true not null,
  "is_active" boolean default true not null,
  "created_at" timestamp with time zone default now() not null
);
alter table public.wheel_prizes add constraint wheel_prizes_discount_type_check CHECK ((discount_type = ANY (ARRAY['percentage'::text, 'fixed'::text])));
alter table public.wheel_prizes add constraint wheel_prizes_discount_value_check CHECK ((discount_value >= (0)::numeric));
alter table public.wheel_prizes add constraint wheel_prizes_pkey PRIMARY KEY (tier);
alter table public.wheel_prizes add constraint wheel_prizes_weight_check CHECK ((weight >= 0));
alter table public.wheel_prizes enable row level security;

-- ─── wheel_settings ───
create table if not exists public.wheel_settings (
  "id" integer default 1 not null,
  "is_open" boolean default true not null,
  "opens_at" timestamp with time zone,
  "closes_at" timestamp with time zone,
  "updated_at" timestamp with time zone default now() not null,
  "updated_by" uuid
);
alter table public.wheel_settings add constraint wheel_settings_id_check CHECK ((id = 1));
alter table public.wheel_settings add constraint wheel_settings_pkey PRIMARY KEY (id);
alter table public.wheel_settings enable row level security;

-- ─── wheel_spins ───
create table if not exists public.wheel_spins (
  "id" bigint default nextval('wheel_spins_id_seq'::regclass) not null,
  "phone" text not null,
  "name" text,
  "tier" text not null,
  "code" text,
  "spun_at" timestamp with time zone default now() not null
);
alter table public.wheel_spins add constraint wheel_spins_pkey PRIMARY KEY (id);
alter table public.wheel_spins enable row level security;
CREATE UNIQUE INDEX wheel_spins_phone_uq ON public.wheel_spins USING btree (phone);


-- (د) فيوهات

-- ─── excel_campaign_providers ───
create or replace view public.excel_campaign_providers as
 WITH base AS (
         SELECT np.id AS profile_row_id,
            p.full_name,
            p.phone,
            np.governorate,
            np.specialization,
            np.visit_price AS price,
            np.is_active AS taking_bookings,
            COALESCE(np.verification_status,
                CASE
                    WHEN np.verified THEN 'approved'::text
                    ELSE 'pending'::text
                END) AS status,
            'nurse'::text AS provider_type,
            p.created_at,
            ( SELECT count(*) AS count
                   FROM bookings b
                  WHERE b.nurse_id = np.id AND b.visit_date = CURRENT_DATE AND (b.status = ANY (ARRAY['pending'::text, 'accepted'::text, 'in_progress'::text, 'completed'::text]))) AS bookings_today,
            ( SELECT count(*) AS count
                   FROM nurse_availability a
                  WHERE a.nurse_id = np.id AND a.is_available) AS weekly_slots
           FROM nurse_profiles np
             JOIN profiles p ON p.id = np.user_id
        UNION ALL
         SELECT pp.id,
            p.full_name,
            p.phone,
            pp.governorate,
            pp.specialization,
            pp.session_price,
            pp.accepting_bookings,
            COALESCE(pp.verification_status,
                CASE
                    WHEN pp.verified THEN 'approved'::text
                    ELSE 'pending'::text
                END) AS "coalesce",
            'physio'::text AS text,
            p.created_at,
            ( SELECT count(*) AS count
                   FROM bookings b
                  WHERE b.physio_id = pp.id AND b.visit_date = CURRENT_DATE AND (b.status = ANY (ARRAY['pending'::text, 'accepted'::text, 'in_progress'::text, 'completed'::text]))) AS count,
            0
           FROM physiotherapist_profiles pp
             JOIN profiles p ON p.id = pp.user_id
        ), norm AS (
         SELECT b.profile_row_id,
            b.full_name,
            b.phone,
            b.governorate,
            b.specialization,
            b.price,
            b.taking_bookings,
            b.status,
            b.provider_type,
            b.created_at,
            b.bookings_today,
            b.weekly_slots,
            regexp_replace(COALESCE(b.phone, ''::text), '\D'::text, ''::text, 'g'::text) AS d
           FROM base b
        )
 SELECT full_name,
        CASE
            WHEN d ~~ '0020%'::text THEN substr(d, 3)
            WHEN d ~~ '20%'::text THEN d
            WHEN d ~~ '0%'::text THEN '20'::text || substr(d, 2)
            WHEN length(d) = 10 THEN '20'::text || d
            ELSE NULL::text
        END AS phone_intl,
    provider_type,
    specialization,
    price,
    status,
    governorate,
    created_at,
    taking_bookings,
    bookings_today,
    weekly_slots,
        CASE
            WHEN taking_bookings IS NOT TRUE THEN 'موقوف عن استقبال الحجوزات'::text
            WHEN bookings_today > 0 THEN 'مشغول النهاردة'::text
            ELSE 'متاح النهاردة'::text
        END AS availability_today
   FROM norm
  WHERE d <> ''::text AND length(d) >= 10
  ORDER BY created_at DESC;

-- ─── excel_provider_applications ───
create or replace view public.excel_provider_applications as
 SELECT 'nurse'::text AS provider_type,
    p.full_name,
    p.email,
    p.phone,
    np.governorate,
    np.city,
    COALESCE(np.verification_status,
        CASE
            WHEN np.verified THEN 'approved'::text
            ELSE 'pending'::text
        END) AS status,
    np.verified,
    np.is_active,
    ( SELECT count(*) AS count
           FROM nurse_documents d
          WHERE d.nurse_id = np.id) AS documents_submitted,
    ( SELECT string_agg(d.document_type, ', '::text ORDER BY d.document_type) AS string_agg
           FROM nurse_documents d
          WHERE d.nurse_id = np.id) AS document_types,
    np.created_at
   FROM nurse_profiles np
     JOIN profiles p ON p.id = np.user_id
UNION ALL
 SELECT 'physio'::text AS provider_type,
    p.full_name,
    p.email,
    p.phone,
    pp.governorate,
    pp.city,
    COALESCE(pp.verification_status,
        CASE
            WHEN pp.verified THEN 'approved'::text
            ELSE 'pending'::text
        END) AS status,
    pp.verified,
    pp.is_active,
    ( SELECT count(*) AS count
           FROM physiotherapist_documents d
          WHERE d.physio_id = pp.id) AS documents_submitted,
    ( SELECT string_agg(d.document_type, ', '::text ORDER BY d.document_type) AS string_agg
           FROM physiotherapist_documents d
          WHERE d.physio_id = pp.id) AS document_types,
    pp.created_at
   FROM physiotherapist_profiles pp
     JOIN profiles p ON p.id = pp.user_id
  ORDER BY 12 DESC;

-- ─── excel_signups ───
create or replace view public.excel_signups as
 SELECT p.full_name,
    p.email,
    p.phone,
    COALESCE(NULLIF(p.national_id, ''::text), NULLIF(n.national_id, ''::text), NULLIF(n.encrypted_national_id, ''::text)) IS NOT NULL AS has_national_id,
    p.governorate,
    p.city,
        CASE p.role
            WHEN 'physiotherapist'::text THEN 'physio'::text
            ELSE p.role
        END AS role,
    p.created_at
   FROM profiles p
     LEFT JOIN user_national_ids n ON n.user_id = p.id
  ORDER BY p.created_at DESC;

-- ─── public_physiotherapists ───
create or replace view public.public_physiotherapists as
 SELECT pp.id,
    p.full_name,
    p.avatar_url,
    pp.specialization,
    pp.qualifications,
    pp.experience_years,
    pp.session_price,
    pp.governorate,
    pp.city,
    pp.bio,
    pp.verified,
    pp.is_active,
    pp.accepting_bookings,
    COALESCE(avg_r.avg_rating, 5.0) AS rating,
    COALESCE(avg_r.review_count, 0::bigint) AS total_reviews,
    pp.created_at
   FROM physiotherapist_profiles pp
     JOIN profiles p ON p.id = pp.user_id
     LEFT JOIN ( SELECT r.physio_id,
            round(avg(r.rating), 1) AS avg_rating,
            count(r.id) AS review_count
           FROM reviews r
          WHERE r.physio_id IS NOT NULL
          GROUP BY r.physio_id) avg_r ON avg_r.physio_id = pp.id
  WHERE pp.verified = true AND pp.is_active = true AND pp.verification_status = 'approved'::text AND pp.contract_status = 'approved'::text AND pp.accepting_bookings = true;


-- (هـ) سياسات RLS
-- عددها: 77
create policy "booking_messages_insert_participants_only" on public.booking_messages for insert to authenticated with check (((sender_id = auth.uid()) AND (NOT is_admin()) AND (EXISTS ( SELECT 1
   FROM bookings b
  WHERE ((b.id = booking_messages.booking_id) AND ((b.patient_id = auth.uid()) OR (EXISTS ( SELECT 1
           FROM nurse_profiles np
          WHERE ((np.id = b.nurse_id) AND (np.user_id = auth.uid())))) OR (EXISTS ( SELECT 1
           FROM physiotherapist_profiles pp
          WHERE ((pp.id = b.physio_id) AND (pp.user_id = auth.uid()))))))))));
create policy "booking_messages_select_participants_admin" on public.booking_messages for select to authenticated using ((is_admin() OR (EXISTS ( SELECT 1
   FROM bookings b
  WHERE ((b.id = booking_messages.booking_id) AND ((b.patient_id = auth.uid()) OR (EXISTS ( SELECT 1
           FROM nurse_profiles np
          WHERE ((np.id = b.nurse_id) AND (np.user_id = auth.uid())))) OR (EXISTS ( SELECT 1
           FROM physiotherapist_profiles pp
          WHERE ((pp.id = b.physio_id) AND (pp.user_id = auth.uid()))))))))));
create policy "Admins can insert bookings" on public.bookings for insert to authenticated with check (is_admin());
create policy "Admins can update all bookings" on public.bookings for update to authenticated using (is_admin()) with check (is_admin());
create policy "Admins can view all bookings" on public.bookings for select to authenticated using (is_admin());
create policy "Nurses can update related bookings" on public.bookings for update to authenticated using ((EXISTS ( SELECT 1
   FROM nurse_profiles np
  WHERE ((np.id = bookings.nurse_id) AND (np.user_id = ( SELECT auth.uid() AS uid)))))) with check ((EXISTS ( SELECT 1
   FROM nurse_profiles np
  WHERE ((np.id = bookings.nurse_id) AND (np.user_id = ( SELECT auth.uid() AS uid))))));
create policy "Patients can view own bookings" on public.bookings for select to authenticated using ((patient_id = auth.uid()));
create policy "crm_staff_read_bookings" on public.bookings for select to authenticated using (crm_staff_any(ARRAY['view.patients'::text, 'view.revenue'::text, 'view.providers'::text, 'view.coverage'::text, 'view.availability'::text, 'view.nursing'::text, 'view.physio'::text]));
create policy "Admins can read contact messages" on public.contact_messages for select to authenticated using (is_admin());
create policy "Anyone can submit contact messages" on public.contact_messages for insert to anon,authenticated with check (true);
create policy "crm audit insert admins" on public.crm_audit_log for insert to authenticated with check ((is_admin() AND (actor_id = auth.uid())));
create policy "crm audit read admins" on public.crm_audit_log for select to authenticated using (is_admin());
create policy "crm_staff_read_audit" on public.crm_audit_log for select to authenticated using ((crm_staff_has('view.audit'::text) OR crm_staff_any(ARRAY['act.doc.review'::text, 'act.provider.edit'::text, 'act.availability.set'::text, 'act.commission.set'::text])));
create policy "crm_staff_write_audit" on public.crm_audit_log for insert to authenticated with check (crm_staff_any(ARRAY['act.doc.review'::text, 'act.provider.edit'::text, 'act.availability.set'::text, 'act.commission.set'::text]));
create policy "crm settings read admins" on public.crm_settings for select to authenticated using (is_admin());
create policy "crm settings write admins" on public.crm_settings for all to authenticated using (is_admin()) with check (is_admin());
create policy "crm_staff_read_crm_settings" on public.crm_settings for select to authenticated using (crm_staff_any(ARRAY['view.providers'::text, 'view.nursing'::text, 'view.physio'::text, 'view.documents'::text, 'view.revenue'::text, 'view.contact'::text, 'view.coverage'::text, 'view.availability'::text, 'view.quality'::text, 'view.audit'::text, 'view.patients'::text]));
create policy "crm_staff_write_crm_settings" on public.crm_settings for all to authenticated using (crm_staff_has('act.provider.edit'::text)) with check (crm_staff_has('act.provider.edit'::text));
create policy "crm_staff_admin_all" on public.crm_staff for all to authenticated using (is_admin()) with check (is_admin());
create policy "crm_staff_read_own" on public.crm_staff for select to authenticated using ((user_id = auth.uid()));
create policy "carenest_transactions_admin_manage" on public.financial_transactions for all to authenticated using ((EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (profiles.role = 'admin'::text))))) with check ((EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (profiles.role = 'admin'::text)))));
create policy "carenest_transactions_read_own" on public.financial_transactions for select to authenticated using (((nurse_user_id = auth.uid()) OR (user_id = auth.uid()) OR (patient_id = auth.uid()) OR (EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (profiles.role = 'admin'::text))))));
create policy "Only admins can delete supplies requests" on public.medical_supplies_requests for delete to public using (is_admin());
create policy "Parties can update allowed fields on supplies" on public.medical_supplies_requests for update to public using (((auth.uid() = patient_id) OR (auth.uid() = provider_id) OR is_admin())) with check (((auth.uid() = patient_id) OR (auth.uid() = provider_id) OR is_admin()));
create policy "Parties can view their supplies requests" on public.medical_supplies_requests for select to public using (((auth.uid() = patient_id) OR (auth.uid() = provider_id) OR is_admin()));
create policy "Providers can insert supplies requests" on public.medical_supplies_requests for insert to public with check (((auth.uid() = provider_id) OR is_admin()));
create policy "Users can mark own notifications as read" on public.notifications for update to authenticated using ((user_id = ( SELECT auth.uid() AS uid))) with check ((user_id = ( SELECT auth.uid() AS uid)));
create policy "Nurses manage own availability" on public.nurse_availability for all to authenticated using ((EXISTS ( SELECT 1
   FROM nurse_profiles np
  WHERE ((np.id = nurse_availability.nurse_id) AND (np.user_id = ( SELECT auth.uid() AS uid)))))) with check ((EXISTS ( SELECT 1
   FROM nurse_profiles np
  WHERE ((np.id = nurse_availability.nurse_id) AND (np.user_id = ( SELECT auth.uid() AS uid))))));
create policy "Read nurse availability" on public.nurse_availability for select to anon,authenticated using ((EXISTS ( SELECT 1
   FROM nurse_profiles np
  WHERE ((np.id = nurse_availability.nurse_id) AND (np.is_active = true)))));
create policy "crm_staff_read_availability" on public.nurse_availability for select to authenticated using (crm_staff_any(ARRAY['view.availability'::text, 'view.providers'::text, 'view.nursing'::text]));
create policy "carenest_contracts_admin_manage" on public.nurse_contracts for all to authenticated using ((EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (profiles.role = 'admin'::text))))) with check ((EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (profiles.role = 'admin'::text)))));
create policy "carenest_contracts_insert_own" on public.nurse_contracts for insert to authenticated with check (((nurse_user_id = auth.uid()) AND (nurse_id = ( SELECT nurse_profiles.id
   FROM nurse_profiles
  WHERE (nurse_profiles.user_id = auth.uid()))) AND (status = 'pending_review'::text) AND (reviewed_by IS NULL) AND (reviewed_at IS NULL)));
create policy "carenest_contracts_read_own" on public.nurse_contracts for select to authenticated using (((nurse_user_id = auth.uid()) OR (EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (profiles.role = 'admin'::text))))));
create policy "crm_staff_read_contracts" on public.nurse_contracts for select to authenticated using (crm_staff_has('view.documents'::text));
create policy "Admins manage nurse documents" on public.nurse_documents for all to authenticated using (is_admin()) with check (is_admin());
create policy "Nurses can upload own document records" on public.nurse_documents for insert to authenticated with check ((EXISTS ( SELECT 1
   FROM nurse_profiles np
  WHERE ((np.id = nurse_documents.nurse_id) AND (np.user_id = ( SELECT auth.uid() AS uid))))));
create policy "Nurses can view own documents" on public.nurse_documents for select to authenticated using ((EXISTS ( SELECT 1
   FROM nurse_profiles np
  WHERE ((np.id = nurse_documents.nurse_id) AND (np.user_id = ( SELECT auth.uid() AS uid))))));
create policy "crm_staff_read_nurse_docs" on public.nurse_documents for select to authenticated using (crm_staff_has('view.documents'::text));
create policy "crm_staff_review_docs_nurse" on public.nurse_documents for update to authenticated using (crm_staff_has('act.doc.review'::text)) with check (crm_staff_has('act.doc.review'::text));
create policy "Admins can update all nurse profiles" on public.nurse_profiles for update to authenticated using (is_admin()) with check (is_admin());
create policy "Admins can view all nurse profiles" on public.nurse_profiles for select to authenticated using (is_admin());
create policy "Anyone can view active nurse profiles" on public.nurse_profiles for select to anon,authenticated using (((is_active = true) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = nurse_profiles.user_id) AND (p.role = 'nurse'::text))))));
create policy "crm_staff_edit_nurse" on public.nurse_profiles for update to authenticated using (crm_staff_any(ARRAY['act.provider.edit'::text, 'act.commission.set'::text])) with check (crm_staff_any(ARRAY['act.provider.edit'::text, 'act.commission.set'::text]));
create policy "crm_staff_read_providers_nurse" on public.nurse_profiles for select to authenticated using (crm_staff_any(ARRAY['view.nursing'::text, 'view.providers'::text, 'view.revenue'::text, 'view.availability'::text, 'view.quality'::text, 'view.documents'::text]));
create policy "carenest_wallet_admin_manage" on public.nurse_wallets for all to authenticated using ((EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (profiles.role = 'admin'::text))))) with check ((EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (profiles.role = 'admin'::text)))));
create policy "carenest_wallet_read_own" on public.nurse_wallets for select to authenticated using (((nurse_user_id = auth.uid()) OR (EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (profiles.role = 'admin'::text))))));
create policy "Admins manage all physiotherapist documents" on public.physiotherapist_documents for all to public using (is_admin()) with check (is_admin());
create policy "Physiotherapists insert own documents" on public.physiotherapist_documents for insert to public with check (((EXISTS ( SELECT 1
   FROM physiotherapist_profiles pp
  WHERE ((pp.id = physiotherapist_documents.physio_id) AND (pp.user_id = auth.uid())))) OR is_admin()));
create policy "Physiotherapists update own documents" on public.physiotherapist_documents for update to public using (((EXISTS ( SELECT 1
   FROM physiotherapist_profiles pp
  WHERE ((pp.id = physiotherapist_documents.physio_id) AND (pp.user_id = auth.uid())))) OR is_admin())) with check (((EXISTS ( SELECT 1
   FROM physiotherapist_profiles pp
  WHERE ((pp.id = physiotherapist_documents.physio_id) AND (pp.user_id = auth.uid())))) OR is_admin()));
create policy "Physiotherapists view own documents" on public.physiotherapist_documents for select to public using (((EXISTS ( SELECT 1
   FROM physiotherapist_profiles pp
  WHERE ((pp.id = physiotherapist_documents.physio_id) AND (pp.user_id = auth.uid())))) OR is_admin()));
create policy "crm_staff_read_physio_docs" on public.physiotherapist_documents for select to authenticated using (crm_staff_has('view.documents'::text));
create policy "crm_staff_review_docs_physio" on public.physiotherapist_documents for update to authenticated using (crm_staff_has('act.doc.review'::text)) with check (crm_staff_has('act.doc.review'::text));
create policy "Admins can delete physiotherapist profiles" on public.physiotherapist_profiles for delete to public using (is_admin());
create policy "Physiotherapists can insert own profile" on public.physiotherapist_profiles for insert to public with check (((auth.uid() = user_id) OR is_admin()));
create policy "Physiotherapists can update own profile" on public.physiotherapist_profiles for update to public using (((auth.uid() = user_id) OR is_admin())) with check (((auth.uid() = user_id) OR is_admin()));
create policy "Public can view verified active physiotherapists" on public.physiotherapist_profiles for select to public using ((((verified = true) AND (is_active = true) AND (verification_status = 'approved'::text) AND (contract_status = 'approved'::text) AND (accepting_bookings = true)) OR (auth.uid() = user_id) OR is_admin()));
create policy "crm_staff_edit_physio" on public.physiotherapist_profiles for update to authenticated using (crm_staff_any(ARRAY['act.provider.edit'::text, 'act.commission.set'::text])) with check (crm_staff_any(ARRAY['act.provider.edit'::text, 'act.commission.set'::text]));
create policy "crm_staff_read_providers_physio" on public.physiotherapist_profiles for select to authenticated using (crm_staff_any(ARRAY['view.physio'::text, 'view.providers'::text, 'view.revenue'::text, 'view.availability'::text, 'view.quality'::text, 'view.documents'::text]));
create policy "carenest_settings_admin_manage" on public.platform_settings for all to authenticated using ((EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (profiles.role = 'admin'::text))))) with check ((EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (profiles.role = 'admin'::text)))));
create policy "crm_staff_edit_profile" on public.profiles for update to authenticated using (crm_staff_has('act.provider.edit'::text)) with check (crm_staff_has('act.provider.edit'::text));
create policy "crm_staff_read_profiles" on public.profiles for select to authenticated using (crm_staff_any(ARRAY['view.nursing'::text, 'view.physio'::text, 'view.providers'::text, 'view.patients'::text, 'view.revenue'::text, 'view.documents'::text, 'view.availability'::text, 'view.quality'::text, 'view.audit'::text, 'view.coverage'::text, 'view.contact'::text]));
create policy "Patients view own promo redemptions" on public.promo_code_redemptions for select to authenticated using (((patient_id = auth.uid()) OR is_admin()));
create policy "Users can read own or public promo codes" on public.promo_codes for select to authenticated using ((((is_active = true) AND (user_id IS NULL)) OR (user_id = auth.uid()) OR is_admin()));
create policy "crm_staff_read_live_status" on public.provider_live_status for select to authenticated using (crm_staff_any(ARRAY['view.availability'::text, 'view.providers'::text, 'view.nursing'::text, 'view.physio'::text]));
create policy "crm_staff_set_availability" on public.provider_live_status for all to authenticated using (crm_staff_has('act.availability.set'::text)) with check (crm_staff_has('act.availability.set'::text));
create policy "live status read admins" on public.provider_live_status for select to authenticated using (is_admin());
create policy "live status write admins" on public.provider_live_status for all to authenticated using (is_admin()) with check (is_admin());
create policy "Patients can create review for own completed booking" on public.reviews for insert to authenticated with check (((patient_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM bookings b
  WHERE ((b.id = reviews.booking_id) AND (b.patient_id = ( SELECT auth.uid() AS uid)) AND (b.nurse_id = reviews.nurse_id) AND (b.status = 'completed'::text))))));
create policy "reviews_read_authenticated" on public.reviews for select to authenticated using (true);
create policy "services_admin_write" on public.services for all to authenticated using (is_admin()) with check (is_admin());
create policy "services_public_read" on public.services for select to anon,authenticated using ((is_active = true));
create policy "support_tickets_insert_anon" on public.support_tickets for insert to anon with check (((user_id IS NULL) AND (status = 'open'::text) AND (btrim(COALESCE(subject, ''::text)) <> ''::text) AND (length(subject) <= 200) AND ((length(message) >= 1) AND (length(message) <= 4000)) AND (user_role = ANY (ARRAY['patient'::text, 'nurse'::text, 'physiotherapist'::text, 'visitor'::text]))));
create policy "support_tickets_insert_own" on public.support_tickets for insert to authenticated with check (((user_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = auth.uid()) AND (p.role = support_tickets.user_role)))) AND ((booking_id IS NULL) OR (EXISTS ( SELECT 1
   FROM ((bookings b
     LEFT JOIN nurse_profiles np ON ((np.id = b.nurse_id)))
     LEFT JOIN physiotherapist_profiles pp ON ((pp.id = b.physio_id)))
  WHERE ((b.id = support_tickets.booking_id) AND ((b.patient_id = auth.uid()) OR (np.user_id = auth.uid()) OR (pp.user_id = auth.uid()))))))));
create policy "support_tickets_select_owner_or_admin" on public.support_tickets for select to authenticated using (((user_id = auth.uid()) OR is_admin()));
create policy "support_tickets_update_admin_only" on public.support_tickets for update to authenticated using (is_admin()) with check (is_admin());
create policy "national_ids_admin_read" on public.user_national_ids for select to public using ((EXISTS ( SELECT 1
   FROM profiles
  WHERE ((profiles.id = auth.uid()) AND (profiles.role = 'admin'::text)))));
create policy "crm_staff_read_visit_codes" on public.visit_codes for select to authenticated using (crm_staff_any(ARRAY['view.providers'::text, 'view.patients'::text, 'view.revenue'::text, 'view.nursing'::text, 'view.physio'::text]));


-- (و) تريجرز

-- ─── protect_audit_logs on admin_audit_logs ───
CREATE TRIGGER protect_audit_logs BEFORE DELETE OR UPDATE ON public.admin_audit_logs FOR EACH ROW EXECUTE FUNCTION prevent_audit_log_changes();

-- ─── trg_aa_guard_booking_financial_columns on bookings ───
CREATE TRIGGER trg_aa_guard_booking_financial_columns BEFORE UPDATE ON public.bookings FOR EACH ROW EXECUTE FUNCTION guard_booking_financial_columns();

-- ─── trg_bookings_before_insert on bookings ───
CREATE TRIGGER trg_bookings_before_insert BEFORE INSERT ON public.bookings FOR EACH ROW EXECUTE FUNCTION bookings_before_insert();

-- ─── trg_notify_booking_status_changes on bookings ───
CREATE TRIGGER trg_notify_booking_status_changes AFTER UPDATE OF status ON public.bookings FOR EACH ROW EXECUTE FUNCTION notify_booking_status_changes();

-- ─── trg_prevent_physiotherapist_double_booking on bookings ───
CREATE TRIGGER trg_prevent_physiotherapist_double_booking BEFORE INSERT OR UPDATE ON public.bookings FOR EACH ROW EXECUTE FUNCTION prevent_physiotherapist_double_booking();

-- ─── trg_record_booking_commission on bookings ───
CREATE TRIGGER trg_record_booking_commission AFTER UPDATE OF status ON public.bookings FOR EACH ROW EXECUTE FUNCTION record_booking_commission();

-- ─── audit_financial_transactions on financial_transactions ───
CREATE TRIGGER audit_financial_transactions AFTER UPDATE ON public.financial_transactions FOR EACH ROW EXECUTE FUNCTION capture_admin_audit_log();

-- ─── trg_protect_medical_supplies_requests on medical_supplies_requests ───
CREATE TRIGGER trg_protect_medical_supplies_requests BEFORE INSERT OR UPDATE ON public.medical_supplies_requests FOR EACH ROW EXECUTE FUNCTION protect_medical_supplies_requests();

-- ─── audit_nurse_profiles on nurse_profiles ───
CREATE TRIGGER audit_nurse_profiles AFTER UPDATE ON public.nurse_profiles FOR EACH ROW EXECUTE FUNCTION capture_admin_audit_log();

-- ─── trg_guard_nurse_profiles on nurse_profiles ───
CREATE TRIGGER trg_guard_nurse_profiles BEFORE INSERT OR UPDATE ON public.nurse_profiles FOR EACH ROW EXECUTE FUNCTION guard_nurse_profiles();

-- ─── trg_guard_physiotherapist_document on physiotherapist_documents ───
CREATE TRIGGER trg_guard_physiotherapist_document BEFORE INSERT OR UPDATE ON public.physiotherapist_documents FOR EACH ROW EXECUTE FUNCTION guard_physiotherapist_document();

-- ─── trg_protect_physiotherapist_documents on physiotherapist_documents ───
CREATE TRIGGER trg_protect_physiotherapist_documents BEFORE INSERT OR UPDATE ON public.physiotherapist_documents FOR EACH ROW EXECUTE FUNCTION protect_physiotherapist_documents();

-- ─── trg_protect_physiotherapist_status on physiotherapist_profiles ───
CREATE TRIGGER trg_protect_physiotherapist_status BEFORE INSERT OR UPDATE ON public.physiotherapist_profiles FOR EACH ROW EXECUTE FUNCTION protect_physiotherapist_status();

-- ─── audit_platform_settings on platform_settings ───
CREATE TRIGGER audit_platform_settings AFTER UPDATE ON public.platform_settings FOR EACH ROW EXECUTE FUNCTION capture_admin_audit_log();

-- ─── protect_profile_role on profiles ───
CREATE TRIGGER protect_profile_role BEFORE UPDATE OF role ON public.profiles FOR EACH ROW EXECUTE FUNCTION prevent_profile_role_change();

-- ─── trg_prevent_role_change on profiles ───
CREATE TRIGGER trg_prevent_role_change BEFORE UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION prevent_role_change();

-- ─── audit_services on services ───
CREATE TRIGGER audit_services AFTER UPDATE ON public.services FOR EACH ROW EXECUTE FUNCTION capture_admin_audit_log();

-- ─── trg_support_ticket_rate_limit on support_tickets ───
CREATE TRIGGER trg_support_ticket_rate_limit BEFORE INSERT ON public.support_tickets FOR EACH ROW EXECUTE FUNCTION support_ticket_rate_limit();


-- (ز) مهام cron
select cron.schedule('care-plan-expiry', '0 2 * * *', 'select public.expire_unused_care_plans();');
select cron.schedule('care-plan-tick', '* * * * *', 'select public.materialize_care_plans();');
select cron.schedule('provider-duty-tick', '7 * * * *', 'select public.provider_duty_tick()');
select cron.schedule('purge-app-errors', '23 4 * * *', 'select public.purge_old_app_errors();');
select cron.schedule('purge-arrival-checks', '47 4 * * *', 'select public.purge_old_arrival_checks()');
select cron.schedule('purge-locations', '17 * * * *', 'select public.purge_old_locations();');
select cron.schedule('purge-presence', '41 3 * * *', 'select public.purge_stale_presence();');
select cron.schedule('recurring-tick', '* * * * *', 'select public.materialize_recurring_bookings()');
select cron.schedule('scrub-emergency-coords', '53 4 * * *', 'select public.scrub_old_emergency_coords()');
select cron.schedule('tick-requests', '* * * * *', 'select public.tick_booking_requests()');
