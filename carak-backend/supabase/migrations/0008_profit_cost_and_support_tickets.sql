-- ============================================================================
-- CARAK – كارك | Migration 0008: Real Cost/Profit Tracking, Support Tickets & CMS
-- Project ID: zgadatffggaolxpezpme
-- Non-destructive & idempotent.
-- ============================================================================

-- 1. Add real cost tracking to products & order_items (removes fake 25% profit estimate)
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS cost_price_egp NUMERIC(12,2) CHECK (cost_price_egp IS NULL OR cost_price_egp >= 0);

ALTER TABLE public.order_items
  ADD COLUMN IF NOT EXISTS unit_cost_egp NUMERIC(12,2);

-- 2. Support & Complaints Tickets Table
CREATE TABLE IF NOT EXISTS public.support_tickets (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  ticket_number TEXT NOT NULL UNIQUE,
  user_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  name TEXT NOT NULL,
  phone TEXT NOT NULL,
  subject TEXT NOT NULL,
  message TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'in_progress', 'resolved', 'closed')),
  admin_reply TEXT,
  replied_by UUID REFERENCES public.profiles(id),
  replied_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_support_tickets_user ON public.support_tickets(user_id, created_at DESC);
ALTER TABLE public.support_tickets ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users read own tickets" ON public.support_tickets
  FOR SELECT USING (user_id = auth.uid() OR public.is_admin(auth.uid()));

CREATE POLICY "Authenticated users create tickets" ON public.support_tickets
  FOR INSERT WITH CHECK (auth.uid() IS NOT NULL AND (user_id IS NULL OR user_id = auth.uid()));

CREATE POLICY "Admins manage all tickets" ON public.support_tickets
  FOR ALL USING (public.get_admin_role(auth.uid()) IN ('super_admin', 'customer_service', 'order_manager'));

-- 3. Seed Shipping & Return Policy CMS page
INSERT INTO public.cms_pages (slug, title_ar, title_en, body_ar, body_en) VALUES
  ('shipping-returns', 'سياسة الشحن والاسترجاع والاستبدال', 'Shipping & Return Policy',
   'يتم الشحن لجميع محافظات مصر خلال 24 إلى 72 ساعة حسب المحافظة. يحق للعميل استبدال أو استرجاع قطعة الغيار خلال 14 يوماً من الاستلام بشرط وجودها بحالتها الأصلية.',
   'Shipping across all Egyptian governorates takes 24-72 hours. Parts may be returned or exchanged within 14 days in original unused condition.')
ON CONFLICT (slug) DO NOTHING;
