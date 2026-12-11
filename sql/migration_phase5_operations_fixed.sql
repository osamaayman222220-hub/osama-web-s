-- ============================================================================
-- CareNest (رعاية) - Phase 5 Operations Migration
-- نسخة متوافقة مع نتائج فحص قاعدة البيانات المرسلة بتاريخ 2026-11-22
--
-- تشمل:
-- 1) support_tickets مع صلاحيات آمنة للمريض والإدارة.
-- 2) دعم محادثات الممرض والعلاج الطبيعي.
-- 3) دالة ملخص محادثات الإدارة بنفس شكل الإرجاع القديم المتوقع (8 أعمدة).
-- 4) إعدادات التغطية والعروض الافتراضية دون استبدال إعدادات موجودة.
-- 5) فهارس أداء آمنة.
--
-- لا تعدّل الحجوزات أو الأرصدة أو عمولة المنصة (15%).
-- شغّل يدويًا في Supabase SQL Editor بعد مراجعة النسخة الاحتياطية.
-- ============================================================================

BEGIN;

-- --------------------------------------------------------------------------
-- 0) التأكد من الجداول والأعمدة الأساسية التي تم تأكيد وجودها
-- --------------------------------------------------------------------------
DO $$
BEGIN
  IF to_regclass('public.profiles') IS NULL
     OR to_regclass('public.bookings') IS NULL
     OR to_regclass('public.booking_messages') IS NULL
     OR to_regclass('public.nurse_profiles') IS NULL
     OR to_regclass('public.physiotherapist_profiles') IS NULL
     OR to_regclass('public.platform_settings') IS NULL THEN
    RAISE EXCEPTION 'CareNest Phase 5: one or more required tables are missing.';
  END IF;

  IF to_regprocedure('public.is_admin()') IS NULL THEN
    RAISE EXCEPTION 'CareNest Phase 5: public.is_admin() is missing.';
  END IF;
END;
$$;

-- --------------------------------------------------------------------------
-- 1) مركز الدعم والتذاكر
-- --------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.support_tickets (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  ticket_number TEXT NOT NULL UNIQUE
    DEFAULT ('TCK-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8))),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  user_role TEXT NOT NULL,
  user_name TEXT NOT NULL,
  user_phone TEXT,
  category TEXT NOT NULL,
  subject TEXT NOT NULL,
  message TEXT NOT NULL,
  priority TEXT NOT NULL DEFAULT 'normal',
  status TEXT NOT NULL DEFAULT 'open',
  booking_id UUID REFERENCES public.bookings(id) ON DELETE SET NULL,
  admin_reply TEXT,
  admin_notes TEXT,
  resolved_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT support_tickets_role_check
    CHECK (user_role IN ('patient', 'nurse', 'physiotherapist')),
  CONSTRAINT support_tickets_priority_check
    CHECK (priority IN ('normal', 'urgent', 'critical')),
  CONSTRAINT support_tickets_status_check
    CHECK (status IN ('open', 'in_progress', 'resolved', 'closed')),
  CONSTRAINT support_tickets_category_check
    CHECK (category IN ('complaint', 'suggestion', 'incident', 'billing', 'medical_quality', 'other'))
);

CREATE INDEX IF NOT EXISTS idx_support_tickets_user_id
  ON public.support_tickets(user_id);
CREATE INDEX IF NOT EXISTS idx_support_tickets_status
  ON public.support_tickets(status);
CREATE INDEX IF NOT EXISTS idx_support_tickets_category
  ON public.support_tickets(category);
CREATE INDEX IF NOT EXISTS idx_support_tickets_priority
  ON public.support_tickets(priority);
CREATE INDEX IF NOT EXISTS idx_support_tickets_created_at
  ON public.support_tickets(created_at DESC);

ALTER TABLE public.support_tickets ENABLE ROW LEVEL SECURITY;

-- إزالة أي سياسات قديمة لتفادي وجود سياسة permissive أوسع.
DO $$
DECLARE pol RECORD;
BEGIN
  FOR pol IN
    SELECT policyname
    FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'support_tickets'
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.support_tickets', pol.policyname);
  END LOOP;
END;
$$;

REVOKE ALL ON public.support_tickets FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.support_tickets TO authenticated;
-- لا نمنح العميل ticket_number أو status أو admin_reply أو admin_notes.
GRANT INSERT (
  user_id, user_role, user_name, user_phone,
  category, subject, message, priority, booking_id
) ON public.support_tickets TO authenticated;
-- RLS أدناه يقصر UPDATE على الأدمن فقط.
GRANT UPDATE ON public.support_tickets TO authenticated;
GRANT ALL ON public.support_tickets TO service_role;

CREATE POLICY support_tickets_select_owner_or_admin
  ON public.support_tickets
  FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR public.is_admin());

CREATE POLICY support_tickets_insert_own
  ON public.support_tickets
  FOR INSERT TO authenticated
  WITH CHECK (
    user_id = auth.uid()
    AND EXISTS (
      SELECT 1
      FROM public.profiles p
      WHERE p.id = auth.uid()
        AND p.role::text = user_role
    )
    AND (
      booking_id IS NULL
      OR EXISTS (
        SELECT 1
        FROM public.bookings b
        LEFT JOIN public.nurse_profiles np ON np.id = b.nurse_id
        LEFT JOIN public.physiotherapist_profiles pp ON pp.id = b.physio_id
        WHERE b.id = support_tickets.booking_id
          AND (
            b.patient_id = auth.uid()
            OR np.user_id = auth.uid()
            OR pp.user_id = auth.uid()
          )
      )
    )
  );

CREATE POLICY support_tickets_update_admin_only
  ON public.support_tickets
  FOR UPDATE TO authenticated
  USING (public.is_admin())
  WITH CHECK (public.is_admin());

-- --------------------------------------------------------------------------
-- 2) صلاحيات المحادثات: المريض + الممرض + أخصائي العلاج الطبيعي
--    الأدمن يستطيع القراءة فقط ولا يستطيع إرسال رسائل من خلال هذه السياسات.
-- --------------------------------------------------------------------------
DO $$
DECLARE pol RECORD;
BEGIN
  FOR pol IN
    SELECT policyname
    FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'booking_messages'
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.booking_messages', pol.policyname);
  END LOOP;
END;
$$;

ALTER TABLE public.booking_messages ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.booking_messages FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT ON public.booking_messages TO authenticated;
GRANT ALL ON public.booking_messages TO service_role;

CREATE POLICY booking_messages_select_participants_admin
  ON public.booking_messages
  FOR SELECT TO authenticated
  USING (
    public.is_admin()
    OR EXISTS (
      SELECT 1
      FROM public.bookings b
      WHERE b.id = booking_messages.booking_id
        AND (
          b.patient_id = auth.uid()
          OR EXISTS (
            SELECT 1
            FROM public.nurse_profiles np
            WHERE np.id = b.nurse_id
              AND np.user_id = auth.uid()
          )
          OR EXISTS (
            SELECT 1
            FROM public.physiotherapist_profiles pp
            WHERE pp.id = b.physio_id
              AND pp.user_id = auth.uid()
          )
        )
    )
  );

CREATE POLICY booking_messages_insert_participants_only
  ON public.booking_messages
  FOR INSERT TO authenticated
  WITH CHECK (
    sender_id = auth.uid()
    AND NOT public.is_admin()
    AND EXISTS (
      SELECT 1
      FROM public.bookings b
      WHERE b.id = booking_messages.booking_id
        AND (
          b.patient_id = auth.uid()
          OR EXISTS (
            SELECT 1
            FROM public.nurse_profiles np
            WHERE np.id = b.nurse_id
              AND np.user_id = auth.uid()
          )
          OR EXISTS (
            SELECT 1
            FROM public.physiotherapist_profiles pp
            WHERE pp.id = b.physio_id
              AND pp.user_id = auth.uid()
          )
        )
    )
  );

-- --------------------------------------------------------------------------
-- 3) ملخص محادثات الإدارة.
--    نحافظ على أسماء وأنواع أعمدة الدالة الحالية حرفيًا، وبالأخص service_name.
--    يشمل الحجوزات التي ليس بها رسائل، والممرض والعلاج الطبيعي.
-- --------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_bookings_with_messages()
RETURNS TABLE (
  booking_id UUID,
  patient_name TEXT,
  nurse_name TEXT,
  service_name TEXT,
  visit_date DATE,
  status TEXT,
  message_count BIGINT,
  last_message_at TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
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
$$;

ALTER FUNCTION public.get_bookings_with_messages() OWNER TO postgres;
REVOKE ALL ON FUNCTION public.get_bookings_with_messages() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_bookings_with_messages()
  TO authenticated, service_role;

-- --------------------------------------------------------------------------
-- 4) إعدادات التغطية والعروض: إضافة القيم الافتراضية فقط إن لم تكن موجودة.
--    لا يتم تعديل commission_rate أو أي بيانات مالية.
-- --------------------------------------------------------------------------
INSERT INTO public.platform_settings (key, value, updated_at)
VALUES
(
  'service_coverage',
  '{
    "activeGovernorates": ["الفيوم", "الدقهلية", "البحيرة", "بني سويف", "الغربية", "القاهرة", "الجيزة", "الإسكندرية"],
    "allowOutsideRequests": true,
    "noticeTextAr": "خدماتنا متوفرة حالياً في المحافظات المحددة ونتوسع تباعاً لتغطية كامل أنحاء الجمهورية."
  }'::jsonb,
  now()
),
(
  'smart_promotions_config',
  '{
    "welcomeOffer": {"enabled": true, "code": "WELCOME10", "discountPercent": 10, "maxDiscount": 100},
    "winbackOffer": {"enabled": true, "code": "COMEBACK15", "discountPercent": 15, "inactiveDays": 45},
    "milestoneOffer": {"enabled": true, "code": "LOYALTY5", "visitsThreshold": 5, "bonusPoints": 100}
  }'::jsonb,
  now()
)
ON CONFLICT (key) DO NOTHING;

-- --------------------------------------------------------------------------
-- 5) فهارس أداء إضافية (الأعمدة مؤكدة الوجود من فحص قاعدة البيانات).
-- --------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_bookings_visit_date_status
  ON public.bookings(visit_date, status);
CREATE INDEX IF NOT EXISTS idx_bookings_patient_visit_date
  ON public.bookings(patient_id, visit_date DESC);
CREATE INDEX IF NOT EXISTS idx_bookings_nurse_status
  ON public.bookings(nurse_id, status);
CREATE INDEX IF NOT EXISTS idx_bookings_physio_status
  ON public.bookings(physio_id, status);

COMMIT;

-- --------------------------------------------------------------------------
-- تحقق بعد التنفيذ (نفّذ هذه الاستعلامات منفصلة بعد نجاح migration):
-- SELECT to_regclass('public.support_tickets');
-- SELECT policyname, tablename, cmd
-- FROM pg_policies
-- WHERE schemaname='public'
--   AND tablename IN ('support_tickets','booking_messages')
-- ORDER BY tablename, policyname;
-- SELECT key, value FROM public.platform_settings
-- WHERE key IN ('service_coverage','smart_promotions_config','commission_rate');
-- SELECT * FROM public.get_bookings_with_messages() LIMIT 10;
--
-- ملاحظة: هذا الملف لم يُنفّذ على قاعدة Supabase الحية. راجع النسخة الاحتياطية
-- أولاً. إذا كان نوع إرجاع الدالة الحالية مختلفًا عن الأعمدة الثمانية أعلاه،
-- CREATE OR REPLACE سيُظهر خطأ ويؤدي BEGIN/ROLLBACK إلى عدم تطبيق أي جزء.
-- --------------------------------------------------------------------------
