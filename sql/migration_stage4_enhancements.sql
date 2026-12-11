-- ============================================================
-- CareNest Stage 4 Migration: Notifications, Audit Logs, Referrals & Packages
-- آمن بالكامل ويحافظ على البيانات والعمولة (15%)
-- ============================================================

-- 1. جدول سجل نشاط الإدارة (Admin Audit Logs)
CREATE TABLE IF NOT EXISTS public.admin_audit_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    admin_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    action TEXT NOT NULL,
    target_user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    entity_type TEXT,
    entity_id TEXT,
    details JSONB DEFAULT '{}'::jsonb,
    notes TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE INDEX IF NOT EXISTS idx_audit_logs_created_at ON public.admin_audit_logs(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_audit_logs_admin_id ON public.admin_audit_logs(admin_id);

ALTER TABLE public.admin_audit_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins full access on audit logs" ON public.admin_audit_logs;
CREATE POLICY "Admins full access on audit logs"
ON public.admin_audit_logs FOR ALL
USING (
    EXISTS (
        SELECT 1 FROM public.profiles 
        WHERE profiles.id = auth.uid() AND profiles.role = 'admin'
    )
);

-- 2. دعم نظام الإحالة (Referral System)
-- إضافة عمود كود الإحالة والمُحيل في جدول profiles إذا لم يكونا موجودين
ALTER TABLE public.profiles
    ADD COLUMN IF NOT EXISTS referral_code TEXT UNIQUE,
    ADD COLUMN IF NOT EXISTS referred_by UUID REFERENCES auth.users(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_profiles_referral_code ON public.profiles(referral_code);

-- جدول متابعة وتوثيق الإحالات والمكافآت الناتجة عنها
CREATE TABLE IF NOT EXISTS public.referral_rewards (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    referrer_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    referee_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    first_booking_id UUID REFERENCES public.bookings(id) ON DELETE SET NULL,
    points_awarded INTEGER NOT NULL DEFAULT 50,
    status TEXT NOT NULL DEFAULT 'completed' CHECK (status IN ('pending', 'completed', 'cancelled')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    UNIQUE(referrer_id, referee_id)
);

ALTER TABLE public.referral_rewards ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can read own referral rewards" ON public.referral_rewards;
CREATE POLICY "Users can read own referral rewards"
ON public.referral_rewards FOR SELECT
USING (auth.uid() = referrer_id OR auth.uid() = referee_id);

DROP POLICY IF EXISTS "Admins full access on referral rewards" ON public.referral_rewards;
CREATE POLICY "Admins full access on referral rewards"
ON public.referral_rewards FOR ALL
USING (
    EXISTS (
        SELECT 1 FROM public.profiles 
        WHERE profiles.id = auth.uid() AND profiles.role = 'admin'
    )
);

-- 3. التأكد من جدول الإشعارات العامة والسياسات
CREATE TABLE IF NOT EXISTS public.notifications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    message TEXT NOT NULL,
    type TEXT DEFAULT 'info',
    link TEXT,
    is_read BOOLEAN NOT NULL DEFAULT false,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

CREATE INDEX IF NOT EXISTS idx_notifications_user_read ON public.notifications(user_id, is_read, created_at DESC);

ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can manage own notifications" ON public.notifications;
CREATE POLICY "Users can manage own notifications"
ON public.notifications FOR ALL
USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "Service role & Admins can insert notifications" ON public.notifications;
CREATE POLICY "Service role & Admins can insert notifications"
ON public.notifications FOR INSERT
WITH CHECK (true);

-- 4. الباقات والاشتراكات الشهرية في platform_settings
INSERT INTO public.platform_settings (key, value)
VALUES (
    'monthly_packages',
    jsonb_build_array(
        jsonb_build_object(
            'id', 'pkg_basic',
            'name', 'باقة الرعاية الأساسية',
            'description', 'متابعة دورية وقياس علامات حيوية 4 زيارات شهرياً',
            'visits_count', 4,
            'price', 650,
            'savings_percent', 10,
            'features', jsonb_build_array('4 زيارات تمريضية شهرياً', 'قياس الضغط والسكر والحرارة', 'أولوية في اختيار المواعيد'),
            'is_active', true
        ),
        jsonb_build_object(
            'id', 'pkg_elderly',
            'name', 'باقة رعاية كبار السن الشاملة',
            'description', 'رعاية فائقة للمسنين 8 زيارات شهرياً مع غيار الجروح',
            'visits_count', 8,
            'price', 1200,
            'savings_percent', 15,
            'features', jsonb_build_array('8 زيارات تمريضية شهرياً', 'متابعة الأدوية ومخطط العلاج', 'غيار دوري على الجروح', 'تقرير صحي شهري للأسرة'),
            'is_active', true
        ),
        jsonb_build_object(
            'id', 'pkg_physio_rehab',
            'name', 'باقة التأهيل والعلاج الطبيعي',
            'description', '6 جلسات علاج طبيعي وتأهيل حركي منزلي مكثف',
            'visits_count', 6,
            'price', 1500,
            'savings_percent', 18,
            'features', jsonb_build_array('6 جلسات علاج طبيعي منزلي', 'خطة تأهيل حركي مخصصة', 'إشراف أخصائي معتمد', 'متابعة تحسن المدى الحركي'),
            'is_active', true
        )
    )
)
ON CONFLICT (key) DO NOTHING;
