-- migration_bookings_rls_grants_2026_12_31.sql
-- كان جدول bookings ممنوع على authenticated يعمل UPDATE خالص (منحة الجدول ناقصة)،
-- فقبول الممرض للطلب وإلغاء المريض واعتماد الدفع كانوا بيفشلوا.
-- وكمان الممرض مكانش يقدر يقرأ الحجز بتاعه. وبعد ما التحديث بقى متاح،
-- حقول الدفع اتقفلت على غير الإدارة.

-- 1) منح صلاحية التحديث للجداول: الجداول كانت بتسمح للمستخدم بالقراءة والإضافة بس،
--    فأي إجراء (قبول ممرض، إلغاء مريض، اعتماد دفع) كان بيترفض من الجدول نفسه
--    حتى لو سياسات RLS بتسمح. سياسات RLS هي اللي بتحدد الصفوف، فالمنح لازم يكون موجود.
GRANT UPDATE ON public.bookings TO authenticated;

-- 2) الممرض لازم يقدر يقرأ الحجوزات المرتبطة بيه (كان بيقرأها من RPC بس،
--    فأي فحص مباشر للحجز كان بيرجع "غير موجود").
DROP POLICY IF EXISTS "Nurses can view their bookings" ON public.bookings;
CREATE POLICY "Nurses can view their bookings"
  ON public.bookings
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.nurse_profiles np
      WHERE np.id = bookings.nurse_id AND np.user_id = auth.uid()
    )
  );

-- 3) قفل حقول الدفع على غير الإدارة: بعد ما التحديث بقى متاح، لازم المريض
--    ما يقدرش يعلّم حجزه "مدفوع" أو يغيّر مسار الإيصال بنفسه.
CREATE OR REPLACE FUNCTION public.guard_booking_financial_columns()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
BEGIN
  IF current_user NOT IN ('authenticated', 'anon') THEN
    RETURN NEW;
  END IF;
  IF public.is_admin() THEN
    RETURN NEW;
  END IF;

  -- المريض مسموح له يختار طريقة الدفع قبل رفع الإيصال، بس مش حالة الدفع نفسها
  IF NEW.price                IS DISTINCT FROM OLD.price
  OR NEW.total_price          IS DISTINCT FROM OLD.total_price
  OR NEW.supplies_cost        IS DISTINCT FROM OLD.supplies_cost
  OR NEW.promo_code_id        IS DISTINCT FROM OLD.promo_code_id
  OR NEW.promo_discount       IS DISTINCT FROM OLD.promo_discount
  OR NEW.payment_discount     IS DISTINCT FROM OLD.payment_discount
  OR NEW.commission_rate      IS DISTINCT FROM OLD.commission_rate
  OR NEW.commission_amount    IS DISTINCT FROM OLD.commission_amount
  OR NEW.nurse_net_amount     IS DISTINCT FROM OLD.nurse_net_amount
  OR NEW.commission_recorded  IS DISTINCT FROM OLD.commission_recorded
  OR NEW.patient_id           IS DISTINCT FROM OLD.patient_id
  OR NEW.nurse_id             IS DISTINCT FROM OLD.nurse_id
  OR NEW.physio_id            IS DISTINCT FROM OLD.physio_id
  OR NEW.provider_type        IS DISTINCT FROM OLD.provider_type
  OR NEW.payment_status       IS DISTINCT FROM OLD.payment_status
  OR NEW.payment_receipt_path IS DISTINCT FROM OLD.payment_receipt_path
  OR NEW.payment_reviewed_by  IS DISTINCT FROM OLD.payment_reviewed_by
  OR NEW.payment_reviewed_at  IS DISTINCT FROM OLD.payment_reviewed_at
  OR NEW.payment_rejection_reason IS DISTINCT FROM OLD.payment_rejection_reason
  THEN
    RAISE EXCEPTION 'لا يمكن تعديل البيانات المالية أو أطراف الحجز مباشرة.';
  END IF;

  RETURN NEW;
END;
$function$;
