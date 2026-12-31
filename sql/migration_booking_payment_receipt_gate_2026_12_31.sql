-- migration_booking_payment_receipt_gate_2026_12_31.sql
-- الحجز الإلكتروني مبقاش يدخل "قيد المراجعة" وهو لسه من غير إيصال.
-- بيبدأ 'pending'، وsubmit_patient_payment هي اللي بتحوّله لـ 'pending_review' بعد رفع الإيصال.

CREATE OR REPLACE FUNCTION public.create_booking_with_promo(p_provider_type text DEFAULT 'nurse'::text, p_provider_id uuid DEFAULT NULL::uuid, p_service_type text DEFAULT NULL::text, p_visit_date date DEFAULT NULL::date, p_start_time time without time zone DEFAULT NULL::time without time zone, p_duration_hours numeric DEFAULT 1, p_patient_address text DEFAULT NULL::text, p_patient_notes text DEFAULT NULL::text, p_payment_method text DEFAULT 'cash'::text, p_supplies_cost numeric DEFAULT 0, p_medical_supplies_choice text DEFAULT 'patient_provides'::text, p_governorate text DEFAULT NULL::text, p_city text DEFAULT NULL::text, p_promo_code text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
DECLARE
  v_patient_id uuid;
  v_patient_profile record;
  v_provider_type text;
  v_nurse_profile record;
  v_physio_profile record;
  v_final_nurse_id uuid := NULL;
  v_final_physio_id uuid := NULL;
  v_provider_gov text := '';
  v_patient_gov text := '';
  v_service_record record;
  v_service_type text;
  v_duration_minutes integer := 60;
  v_hours numeric(10,2);
  v_start_minutes integer;
  v_end_minutes integer;
  v_end_time time;

  v_original_price numeric(10,2) := 0.00;
  v_payment_discount numeric(10,2) := 0.00;
  v_promo_discount numeric(10,2) := 0.00;
  v_net_price numeric(10,2) := 0.00;
  v_supplies numeric(10,2) := 0.00;
  v_total_price numeric(10,2) := 0.00;

  v_incentives jsonb;
  v_methods jsonb;
  v_method_cfg jsonb;
  v_pct numeric(10,2);
  v_max_cap numeric(10,2);
  v_min_amt numeric(10,2);

  v_clean_code text;
  v_promo public.promo_codes%ROWTYPE;
  v_promo_id uuid := NULL;
  v_promo_matches integer;
  v_booking_id uuid;
  v_payment_method text;
  v_payment_status text;
  v_final_notes text;
  v_inserted_booking record;
BEGIN
  v_patient_id := auth.uid();
  IF v_patient_id IS NULL THEN
    RAISE EXCEPTION 'يجب تسجيل الدخول أولاً لإتمام الحجز.';
  END IF;
  IF p_provider_id IS NULL THEN
    RAISE EXCEPTION 'يرجى اختيار مقدم الخدمة لإتمام الحجز.';
  END IF;
  IF p_visit_date IS NULL OR p_start_time IS NULL THEN
    RAISE EXCEPTION 'يرجى تحديد تاريخ ووقت الزيارة.';
  END IF;
  IF extract(second FROM p_start_time) <> 0 THEN
    RAISE EXCEPTION 'وقت بدء الزيارة غير صحيح: يجب أن يكون بالدقائق وبدون ثوانٍ.';
  END IF;
  IF p_duration_hours IS NULL OR p_duration_hours <= 0 OR p_duration_hours > 24 THEN
    RAISE EXCEPTION 'مدة الزيارة غير صحيحة.';
  END IF;
  IF coalesce(p_supplies_cost, 0) < 0 THEN
    RAISE EXCEPTION 'تكلفة المستلزمات غير صحيحة.';
  END IF;

  IF lower(trim(coalesce(p_provider_type, ''))) NOT IN ('nurse', 'physiotherapist') THEN
    RAISE EXCEPTION 'نوع مقدم الخدمة غير صحيح.';
  END IF;
  v_provider_type := lower(trim(p_provider_type));

  SELECT id, full_name, phone, role, governorate, city, address
  INTO v_patient_profile
  FROM public.profiles
  WHERE id = v_patient_id;

  IF NOT FOUND OR v_patient_profile.role <> 'patient' THEN
    RAISE EXCEPTION 'هذا الحساب غير مصرح له بإنشاء حجز مريض.';
  END IF;

  v_patient_gov := trim(coalesce(v_patient_profile.governorate, ''));
  IF v_patient_gov = '' THEN
    RAISE EXCEPTION 'لم يتم تسجيل المحافظة في ملفك الشخصي. يرجى استكمال البيانات أولاً.';
  END IF;
  IF trim(coalesce(p_patient_address, v_patient_profile.address, '')) = '' THEN
    RAISE EXCEPTION 'يرجى تحديد عنوان الزيارة لإتمام الحجز.';
  END IF;

  v_hours := p_duration_hours;
  v_duration_minutes := greatest(1, round(p_duration_hours * 60)::integer);

  IF v_provider_type = 'physiotherapist' THEN
    SELECT id, user_id, session_price, governorate, city, verified,
           is_active, verification_status, accepting_bookings, contract_status
    INTO v_physio_profile
    FROM public.physiotherapist_profiles
    WHERE id = p_provider_id OR user_id = p_provider_id
    LIMIT 1;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'تعذر التحقق من بيانات أخصائي العلاج الطبيعي.';
    END IF;
    IF v_physio_profile.user_id = v_patient_id THEN
      RAISE EXCEPTION 'لا يمكنك حجز جلسة لنفسك.';
    END IF;
    IF v_physio_profile.verified IS DISTINCT FROM true
       OR v_physio_profile.verification_status IS DISTINCT FROM 'approved'
       OR v_physio_profile.is_active IS DISTINCT FROM true
       OR v_physio_profile.accepting_bookings IS DISTINCT FROM true
       OR v_physio_profile.contract_status IS DISTINCT FROM 'approved' THEN
      RAISE EXCEPTION 'أخصائي العلاج الطبيعي غير متاح حالياً.';
    END IF;
    IF coalesce(v_physio_profile.session_price, 0) <= 0 THEN
      RAISE EXCEPTION 'سعر جلسة العلاج الطبيعي غير محدد.';
    END IF;

    v_final_physio_id := v_physio_profile.id;
    v_service_type := coalesce(nullif(trim(p_service_type), ''), 'جلسة علاج طبيعي وتأهيل منزلي');
    v_original_price := round(v_physio_profile.session_price, 2);
    v_provider_gov := trim(coalesce(v_physio_profile.governorate, ''));
  ELSE
    SELECT id, user_id, visit_price, governorate, city, verified, is_active
    INTO v_nurse_profile
    FROM public.nurse_profiles
    WHERE id = p_provider_id OR user_id = p_provider_id
    LIMIT 1;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'تعذر التحقق من بيانات الممرض المختار.';
    END IF;
    IF v_nurse_profile.user_id = v_patient_id THEN
      RAISE EXCEPTION 'لا يمكن حجز زيارة لنفسك.';
    END IF;
    IF v_nurse_profile.is_active IS DISTINCT FROM true
       OR v_nurse_profile.verified IS DISTINCT FROM true THEN
      RAISE EXCEPTION 'الممرض غير متاح حالياً.';
    END IF;

    v_final_nurse_id := v_nurse_profile.id;
    v_provider_gov := trim(coalesce(v_nurse_profile.governorate, ''));

    v_service_type := trim(coalesce(p_service_type, ''));
    IF v_service_type = '' THEN
      RAISE EXCEPTION 'يرجى اختيار الخدمة المطلوبة.';
    END IF;

    SELECT id, name_ar, base_price, duration_minutes, is_active
    INTO v_service_record
    FROM public.services
    WHERE name_ar = v_service_type
    LIMIT 1;

    IF NOT FOUND OR v_service_record.is_active IS DISTINCT FROM true THEN
      RAISE EXCEPTION 'الخدمة المطلوبة غير متاحة حالياً.';
    END IF;
    IF coalesce(v_service_record.base_price, 0) <= 0 THEN
      RAISE EXCEPTION 'سعر الخدمة غير محدد بشكل صحيح.';
    END IF;

    IF coalesce(v_nurse_profile.visit_price, 0) > 0 THEN
      v_original_price := round(
        greatest(v_service_record.base_price,
                 (v_duration_minutes / 60.0) * v_nurse_profile.visit_price),
        2
      );
    ELSE
      v_original_price := round(v_service_record.base_price, 2);
    END IF;
  END IF;

  IF v_original_price <= 0 THEN
    RAISE EXCEPTION 'تعذر تحديد سعر الخدمة بشكل صحيح.';
  END IF;

  v_start_minutes := extract(hour FROM p_start_time)::integer * 60
                   + extract(minute FROM p_start_time)::integer;
  v_end_minutes := v_start_minutes + v_duration_minutes;
  IF v_end_minutes > 1440 THEN
    RAISE EXCEPTION 'وقت انتهاء الزيارة يتجاوز نهاية اليوم. اختر موعدًا أبكر أو قلل المدة.';
  END IF;
  IF v_end_minutes >= 1440 THEN
    RAISE EXCEPTION 'يجب أن تنتهي الزيارة قبل منتصف الليل.';
  END IF;
  v_end_time := make_time((v_end_minutes / 60)::integer,
                          (v_end_minutes % 60)::integer, 0.0);

  v_payment_method := lower(trim(coalesce(p_payment_method, 'cash')));
  IF v_payment_method NOT IN ('cash', 'vodafone_cash', 'instapay') THEN
    RAISE EXCEPTION 'وسيلة الدفع المختارة غير مدعومة.';
  END IF;
  -- الحجز الإلكتروني بيفضل 'pending' لحد ما الإيصال يترفع فعلاً،
  -- وبعدها submit_patient_payment هي اللي بتحوّله لـ 'pending_review'.
  -- كده مفيش حجز يدخل طابور المراجعة من غير إيصال.
  v_payment_status := 'pending';

  IF v_payment_method IN ('vodafone_cash', 'instapay') THEN
    SELECT value INTO v_methods FROM public.platform_settings WHERE key = 'payment_methods' LIMIT 1;
    IF v_methods IS NULL OR jsonb_typeof(v_methods) <> 'object' THEN
      RAISE EXCEPTION 'وسيلة الدفع المختارة غير مفعلة حالياً.';
    END IF;
    IF v_payment_method = 'vodafone_cash'
       AND coalesce(nullif(v_methods->'vodafone_cash'->>'phone', ''), nullif(v_methods->'vodafone_cash'->>'number', '')) IS NULL THEN
      RAISE EXCEPTION 'وسيلة الدفع المختارة غير مفعلة حالياً.';
    END IF;
    IF v_payment_method = 'instapay'
       AND coalesce(nullif(v_methods->'instapay'->>'handle', ''), nullif(v_methods->'instapay'->>'account', '')) IS NULL THEN
      RAISE EXCEPTION 'وسيلة الدفع المختارة غير مفعلة حالياً.';
    END IF;
  END IF;

  SELECT value INTO v_incentives
  FROM public.platform_settings
  WHERE key = 'payment_incentives'
  LIMIT 1;

  IF v_incentives IS NOT NULL AND jsonb_typeof(v_incentives) = 'object'
     AND v_incentives ? v_payment_method THEN
    v_method_cfg := v_incentives -> v_payment_method;
    IF jsonb_typeof(v_method_cfg) = 'object'
       AND coalesce((v_method_cfg->>'is_discount_active')::boolean, false)
       AND coalesce((v_method_cfg->>'is_configured')::boolean, true) THEN
      IF (v_method_cfg->>'start_date' IS NULL OR now() >= (v_method_cfg->>'start_date')::timestamptz)
         AND (v_method_cfg->>'end_date' IS NULL OR now() <= (v_method_cfg->>'end_date')::timestamptz) THEN
        v_min_amt := coalesce((v_method_cfg->>'min_booking_amount')::numeric, 0);
        v_pct := coalesce((v_method_cfg->>'discount_percentage')::numeric, 0);
        v_max_cap := coalesce((v_method_cfg->>'max_discount')::numeric, 0);
        IF v_min_amt < 0 OR v_pct < 0 OR v_pct > 100 OR v_max_cap < 0 THEN
          RAISE EXCEPTION 'إعدادات خصم وسيلة الدفع غير صحيحة. يرجى مراجعة إعدادات المنصة.';
        END IF;
        IF v_original_price >= v_min_amt AND v_pct > 0 THEN
          v_payment_discount := round(v_original_price * (v_pct / 100.0), 2);
          IF v_max_cap > 0 THEN
            v_payment_discount := least(v_payment_discount, v_max_cap);
          END IF;
        END IF;
      END IF;
    END IF;
  END IF;
  v_payment_discount := least(greatest(v_payment_discount, 0), v_original_price);

  v_clean_code := upper(trim(coalesce(p_promo_code, '')));
  IF v_clean_code <> '' THEN
    SELECT count(*) INTO v_promo_matches
    FROM public.promo_codes
    WHERE upper(trim(code)) = v_clean_code;
    IF v_promo_matches = 0 THEN
      RAISE EXCEPTION 'كود الخصم (%) غير موجود أو غير صالح.', v_clean_code;
    ELSIF v_promo_matches > 1 THEN
      RAISE EXCEPTION 'يوجد أكثر من كوبون بنفس الرمز؛ يرجى التواصل مع الإدارة.';
    END IF;

    SELECT * INTO v_promo
    FROM public.promo_codes
    WHERE upper(trim(code)) = v_clean_code
    FOR UPDATE;

    IF NOT coalesce(v_promo.is_active, false) THEN
      RAISE EXCEPTION 'تم إيقاف كود الخصم (%) ولا يمكن استخدامه حالياً.', v_clean_code;
    END IF;
    IF v_promo.start_date IS NOT NULL AND now() < v_promo.start_date THEN
      RAISE EXCEPTION 'كود الخصم (%) غير سارٍ بعد.', v_clean_code;
    END IF;
    IF v_promo.end_date IS NOT NULL AND now() > v_promo.end_date THEN
      RAISE EXCEPTION 'انتهت صلاحية كود الخصم (%).', v_clean_code;
    END IF;
    IF v_promo.max_uses IS NOT NULL AND coalesce(v_promo.current_uses, 0) >= v_promo.max_uses THEN
      RAISE EXCEPTION 'استنفد كود الخصم (%) الحد الأقصى لمرات الاستخدام.', v_clean_code;
    END IF;
    IF coalesce(v_promo.min_booking_amount, 0) < 0
       OR coalesce(v_promo.discount_value, 0) <= 0
       OR (v_promo.max_discount_cap IS NOT NULL AND v_promo.max_discount_cap < 0) THEN
      RAISE EXCEPTION 'إعدادات كود الخصم غير صحيحة؛ يرجى مراجعة الإدارة.';
    END IF;
    IF v_original_price < coalesce(v_promo.min_booking_amount, 0) THEN
      RAISE EXCEPTION 'الحد الأدنى لقيمة الحجز لتفعيل هذا الكوبون هو % ج.م.', v_promo.min_booking_amount;
    END IF;
    IF v_promo.applicable_services IS NOT NULL
       AND cardinality(v_promo.applicable_services) > 0
       AND NOT (v_service_type = ANY(v_promo.applicable_services)) THEN
      RAISE EXCEPTION 'كود الخصم (%) غير متاح للخدمة المحددة.', v_clean_code;
    END IF;

    IF v_promo.discount_type = 'percentage' THEN
      IF v_promo.discount_value > 100 THEN
        RAISE EXCEPTION 'نسبة الخصم في الكوبون غير صحيحة.';
      END IF;
      v_promo_discount := round(v_original_price * (v_promo.discount_value / 100.0), 2);
      IF v_promo.max_discount_cap IS NOT NULL THEN
        v_promo_discount := least(v_promo_discount, v_promo.max_discount_cap);
      END IF;
    ELSIF v_promo.discount_type = 'fixed' THEN
      v_promo_discount := v_promo.discount_value;
    ELSE
      RAISE EXCEPTION 'نوع الخصم في الكوبون غير مدعوم.';
    END IF;

    v_promo_discount := least(
      greatest(v_promo_discount, 0),
      greatest(0, v_original_price - v_payment_discount)
    );
    v_promo_id := v_promo.id;
  END IF;

  v_net_price := greatest(0, round(v_original_price - v_payment_discount - v_promo_discount, 2));
  v_supplies := round(coalesce(p_supplies_cost, 0), 2);
  v_total_price := round(v_net_price + v_supplies, 2);

  v_final_notes := nullif(trim(coalesce(p_patient_notes, '')), '');
  IF v_promo_id IS NOT NULL AND v_promo_discount > 0 THEN
    v_final_notes := CASE
      WHEN v_final_notes IS NOT NULL
        THEN format('كود الخصم المطبق: %s (خصم: %s ج.م)', v_promo.code, v_promo_discount) || E'\n' || v_final_notes
      ELSE format('كود الخصم المطبق: %s (خصم: %s ج.م)', v_promo.code, v_promo_discount)
    END;
  END IF;

  v_booking_id := gen_random_uuid();

  PERFORM set_config('carenest.booking_rpc', 'on', true);

  INSERT INTO public.bookings (
    id, patient_id, nurse_id, physio_id, provider_type, service_type,
    visit_date, start_time, end_time, price, supplies_cost, total_price,
    status, payment_method, payment_status, governorate, city,
    patient_address, patient_notes, medical_supplies_choice,
    promo_code_id, promo_discount, payment_discount
  ) VALUES (
    v_booking_id, v_patient_id, v_final_nurse_id, v_final_physio_id, v_provider_type,
    v_service_type, p_visit_date, p_start_time, v_end_time, v_net_price,
    v_supplies, v_total_price, 'pending', v_payment_method, v_payment_status,
    v_patient_gov,
    nullif(trim(coalesce(p_city, v_patient_profile.city, '')), ''),
    trim(coalesce(p_patient_address, v_patient_profile.address)),
    v_final_notes,
    CASE
      WHEN p_medical_supplies_choice IN ('provider_brings', 'provider_brings_supplies') OR v_supplies > 0
        THEN 'provider_brings'
      ELSE 'patient_provides'
    END,
    v_promo_id, v_promo_discount, v_payment_discount
  )
  RETURNING * INTO v_inserted_booking;

  IF v_promo_id IS NOT NULL THEN
    INSERT INTO public.promo_code_redemptions (
      promo_code_id, booking_id, patient_id, discount_amount
    ) VALUES (
      v_promo_id, v_booking_id, v_patient_id, v_promo_discount
    );

    UPDATE public.promo_codes
    SET current_uses = coalesce(current_uses, 0) + 1,
        updated_at = now()
    WHERE id = v_promo_id;
  END IF;

  PERFORM set_config('carenest.booking_rpc', 'off', true);

  RETURN jsonb_build_object(
    'success', true,
    'booking', row_to_json(v_inserted_booking),
    'id', v_booking_id,
    'original_price', v_original_price,
    'payment_discount', v_payment_discount,
    'promo_discount', v_promo_discount,
    'net_price', v_inserted_booking.price,
    'supplies_cost', v_inserted_booking.supplies_cost,
    'total_price', v_inserted_booking.total_price,
    'promo_code', CASE WHEN v_promo_id IS NOT NULL THEN v_promo.code ELSE NULL END
  );
END;
$function$
