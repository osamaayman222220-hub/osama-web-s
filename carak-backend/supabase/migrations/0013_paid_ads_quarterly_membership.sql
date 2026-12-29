-- ============================================================================
-- CARAK – كارك | Migration 0013: Paid Ads Requests, CTR & Quarterly Membership
-- Project ID: zgadatffggaolxpezpme
-- ============================================================================

-- 1. Paid Advertising Request Columns on advertisements
ALTER TABLE public.advertisements
  ADD COLUMN IF NOT EXISTS price_egp NUMERIC(10,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS payment_status TEXT NOT NULL DEFAULT 'unpaid' CHECK (payment_status IN ('unpaid', 'pending_review', 'paid', 'rejected')),
  ADD COLUMN IF NOT EXISTS proof_url TEXT,
  ADD COLUMN IF NOT EXISTS requested_by_provider_id UUID REFERENCES public.provider_profiles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS approval_status TEXT NOT NULL DEFAULT 'approved' CHECK (approval_status IN ('pending', 'approved', 'rejected'));

-- Providers can submit ad requests (pending approval & payment verification)
CREATE POLICY "Providers read and request own ads" ON public.advertisements
  FOR ALL USING (
    public.is_admin(auth.uid())
    OR EXISTS (SELECT 1 FROM public.provider_profiles pp WHERE pp.id = requested_by_provider_id AND pp.user_id = auth.uid())
  )
  WITH CHECK (
    public.is_admin(auth.uid())
    OR (approval_status = 'pending' AND payment_status IN ('unpaid', 'pending_review') AND EXISTS (SELECT 1 FROM public.provider_profiles pp WHERE pp.id = requested_by_provider_id AND pp.user_id = auth.uid() AND pp.verification_status = 'approved'))
  );

-- 2. Quarterly Membership & Usage Tracking
ALTER TABLE public.membership_plans
  ADD COLUMN IF NOT EXISTS quarterly_price_egp NUMERIC(10,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS included_uses_limit INTEGER NOT NULL DEFAULT 4;

UPDATE public.membership_plans SET quarterly_price_egp = monthly_price_egp * 3 * 0.9 WHERE quarterly_price_egp = 0;

ALTER TABLE public.customer_memberships DROP CONSTRAINT IF EXISTS customer_memberships_billing_cycle_check;
ALTER TABLE public.customer_memberships
  ADD CONSTRAINT customer_memberships_billing_cycle_check CHECK (billing_cycle IN ('monthly', 'quarterly', 'yearly')),
  ADD COLUMN IF NOT EXISTS remaining_uses INTEGER NOT NULL DEFAULT 0;

CREATE TABLE IF NOT EXISTS public.membership_usage_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  membership_id UUID NOT NULL REFERENCES public.customer_memberships(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  service_name TEXT NOT NULL,
  discount_applied_egp NUMERIC(10,2) NOT NULL DEFAULT 0,
  used_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.membership_usage_logs ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Users read own membership usage" ON public.membership_usage_logs
  FOR SELECT USING (user_id = auth.uid() OR public.is_admin(auth.uid()));

-- Update admin_verify_membership to support quarterly (90 days) and initialize remaining_uses
CREATE OR REPLACE FUNCTION public.admin_verify_membership(p_mem_id UUID, p_decision TEXT, p_notes TEXT DEFAULT NULL)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role admin_role_enum;
  v_mem RECORD;
  v_plan RECORD;
  v_days INTEGER;
BEGIN
  v_role := public.get_admin_role(auth.uid());
  IF v_role NOT IN ('super_admin', 'finance_manager') THEN RAISE EXCEPTION 'Forbidden'; END IF;
  SELECT * INTO v_mem FROM public.customer_memberships WHERE id = p_mem_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Membership not found'; END IF;
  SELECT * INTO v_plan FROM public.membership_plans WHERE id = v_mem.plan_id;
  v_days := CASE WHEN v_mem.billing_cycle = 'yearly' THEN 365 WHEN v_mem.billing_cycle = 'quarterly' THEN 90 ELSE 30 END;

  IF p_decision = 'active' THEN
    UPDATE public.customer_memberships
    SET status = 'active', starts_at = NOW(), ends_at = NOW() + (v_days || ' days')::interval,
        remaining_uses = COALESCE(v_plan.included_uses_limit, 4),
        reviewed_by = auth.uid(), review_notes = p_notes
    WHERE id = p_mem_id;
  ELSE
    UPDATE public.customer_memberships
    SET status = 'rejected', reviewed_by = auth.uid(), review_notes = p_notes
    WHERE id = p_mem_id;
  END IF;

  INSERT INTO public.notifications (user_id, type, title_ar, title_en, body_ar, body_en, message, link_url)
  VALUES (v_mem.user_id, 'info', 'تحديث عضوية CARAK', 'Membership Update',
    CASE WHEN p_decision = 'active' THEN 'تم تفعيل عضويتك في ' || v_plan.name_ar || ' ✓' ELSE 'تم رفض طلب العضوية: ' || COALESCE(p_notes, '') END,
    'Membership status: ' || p_decision,
    CASE WHEN p_decision = 'active' THEN 'تم تفعيل عضويتك بنجاح ✓' ELSE 'تم رفض طلب العضوية' END,
    'membership.html');
END;
$$;
