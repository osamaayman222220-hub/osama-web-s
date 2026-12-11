-- ============================================================
-- CareNest Migration: Complete Loyalty Points & Rewards System
-- نظام نقاط الولاء والمكافآت المتكامل
-- آمن بالكامل ويحافظ على RLS والعمولات والبيانات الحالية
-- ============================================================

-- 1. جدول حركات ونقاط الولاء (Loyalty Transactions Ledger)
CREATE TABLE IF NOT EXISTS public.loyalty_transactions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    booking_id UUID REFERENCES public.bookings(id) ON DELETE SET NULL,
    points INTEGER NOT NULL, -- موجب للاكتساب وموجب للتعديل الإيجابي، سالب للاستبدال أو الخصم
    transaction_type TEXT NOT NULL CHECK (transaction_type IN ('earned', 'redeemed', 'admin_adjustment', 'reward_claim', 'expired')),
    description TEXT,
    created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

-- منع تكرار منح النقاط تلقائياً لأكثر من مرة لنفس الحجز المكتمل
CREATE UNIQUE INDEX IF NOT EXISTS idx_unique_booking_loyalty_earned 
ON public.loyalty_transactions (booking_id) 
WHERE (transaction_type = 'earned' AND booking_id IS NOT NULL);

-- فهارس لتحسين سرعة الاستعلام
CREATE INDEX IF NOT EXISTS idx_loyalty_transactions_user_id ON public.loyalty_transactions(user_id);
CREATE INDEX IF NOT EXISTS idx_loyalty_transactions_created_at ON public.loyalty_transactions(created_at DESC);

-- 2. جدول عروض ومكافآت النقاط (Loyalty Rewards Catalog)
CREATE TABLE IF NOT EXISTS public.loyalty_rewards (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    title TEXT NOT NULL,
    description TEXT,
    points_cost INTEGER NOT NULL CHECK (points_cost > 0),
    reward_type TEXT NOT NULL DEFAULT 'discount_fixed' CHECK (reward_type IN ('discount_fixed', 'discount_percent', 'free_service', 'gift')),
    reward_value NUMERIC(10,2) NOT NULL DEFAULT 0,
    is_active BOOLEAN NOT NULL DEFAULT true,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now())
);

-- 3. تفعيل RLS على الجداول
ALTER TABLE public.loyalty_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.loyalty_rewards ENABLE ROW LEVEL SECURITY;

-- 4. سياسات الأمان (RLS) لجدول الحركات
DROP POLICY IF EXISTS "Users can read own loyalty transactions" ON public.loyalty_transactions;
CREATE POLICY "Users can read own loyalty transactions"
ON public.loyalty_transactions FOR SELECT
USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "Admins full access on loyalty transactions" ON public.loyalty_transactions;
CREATE POLICY "Admins full access on loyalty transactions"
ON public.loyalty_transactions FOR ALL
USING (
    EXISTS (
        SELECT 1 FROM public.profiles 
        WHERE profiles.id = auth.uid() AND profiles.role = 'admin'
    )
);

-- 5. سياسات الأمان (RLS) لجدول المكافآت
DROP POLICY IF EXISTS "Anyone authenticated can view active rewards" ON public.loyalty_rewards;
CREATE POLICY "Anyone authenticated can view active rewards"
ON public.loyalty_rewards FOR SELECT
USING (is_active = true);

DROP POLICY IF EXISTS "Admins full access on loyalty rewards" ON public.loyalty_rewards;
CREATE POLICY "Admins full access on loyalty rewards"
ON public.loyalty_rewards FOR ALL
USING (
    EXISTS (
        SELECT 1 FROM public.profiles 
        WHERE profiles.id = auth.uid() AND profiles.role = 'admin'
    )
);

-- 6. تهيئة إعدادات النقاط الافتراضية في platform_settings
INSERT INTO public.platform_settings (key, value)
VALUES (
    'loyalty_settings',
    jsonb_build_object(
        'enabled', true,
        'points_per_visit', 10,
        'points_per_10egp', 1,
        'point_value_egp', 0.20,
        'min_points_to_redeem', 50,
        'max_redemption_percent', 25,
        'expiry_days', 180
    )
)
ON CONFLICT (key) DO NOTHING;

-- 7. دالة لحساب رصيد نقاط المستخدم الحالي بأمان
CREATE OR REPLACE FUNCTION public.get_user_loyalty_balance(p_user_id UUID)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_balance INTEGER;
BEGIN
    SELECT COALESCE(SUM(points), 0)
    INTO v_balance
    FROM public.loyalty_transactions
    WHERE user_id = p_user_id;
    
    RETURN v_balance;
END;
$$;
