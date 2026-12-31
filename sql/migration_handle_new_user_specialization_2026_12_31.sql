CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  meta   jsonb := COALESCE(NEW.raw_user_meta_data, '{}'::jsonb);
  v_role text := CASE
    WHEN meta->>'role' = 'nurse' THEN 'nurse'
    WHEN meta->>'role' = 'physiotherapist' THEN 'physiotherapist'
    ELSE 'patient'
  END;
  v_gender text := NULLIF(lower(trim(meta->>'gender')), '');
  v_exp integer := CASE
    WHEN COALESCE(meta->>'experience_years', '') ~ '^[0-9]+$' THEN (meta->>'experience_years')::int
    ELSE 0
  END;
BEGIN
  IF v_gender NOT IN ('male', 'female') THEN
    v_gender := NULL;
  END IF;

  INSERT INTO public.profiles (id, email, full_name, phone, role)
  VALUES (
    NEW.id,
    NEW.email,
    COALESCE(NULLIF(meta->>'full_name', ''), split_part(NEW.email, '@', 1)),
    COALESCE(meta->>'phone', ''),
    v_role
  )
  ON CONFLICT (id) DO NOTHING;

  -- الكادر الجديد بيتسجل ببياناته المهنية كاملة وبحالة "قيد المراجعة"،
  -- ومش بيتفعل ولا يظهر للحجز غير بعد اعتماد الإدارة.
  IF v_role = 'nurse' THEN
    INSERT INTO public.nurse_profiles (
      user_id, governorate, city, is_active, verified, gender,
      specialization, qualifications, experience_years, license_number,
      verification_status, contract_status
    )
    VALUES (
      NEW.id,
      NULLIF(meta->>'governorate', ''),
      NULLIF(meta->>'city', ''),
      FALSE,
      FALSE,
      v_gender,
      COALESCE(NULLIF(meta->>'specialization', ''), 'تمريض عام'),
      NULLIF(meta->>'qualifications', ''),
      v_exp,
      NULLIF(meta->>'license_number', ''),
      'pending',
      'pending'
    )
    ON CONFLICT (user_id) DO NOTHING;

  ELSIF v_role = 'physiotherapist' THEN
    INSERT INTO public.physiotherapist_profiles (
      user_id, governorate, city, is_active, verified, gender,
      specialization, qualifications, experience_years, license_number,
      verification_status, contract_status, accepting_bookings, session_price
    )
    VALUES (
      NEW.id,
      NULLIF(meta->>'governorate', ''),
      NULLIF(meta->>'city', ''),
      FALSE,
      FALSE,
      v_gender,
      COALESCE(NULLIF(meta->>'specialization', ''), 'العلاج الطبيعي والتأهيل'),
      NULLIF(meta->>'qualifications', ''),
      v_exp,
      NULLIF(meta->>'license_number', ''),
      'pending',
      'pending',
      FALSE,
      0
    )
    ON CONFLICT (user_id) DO NOTHING;
  END IF;

  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING 'handle_new_user failed for %: %', NEW.id, SQLERRM;
  RETURN NEW;
END;
$function$;
