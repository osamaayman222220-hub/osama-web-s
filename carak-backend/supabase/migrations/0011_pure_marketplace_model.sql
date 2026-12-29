-- ============================================================================
-- CARAK – كارك | Migration 0011: Pure Multi-Vendor Marketplace Model
-- Project ID: zgadatffggaolxpezpme
-- Non-destructive: Preserves existing tables & data while enforcing Marketplace ownership.
-- ============================================================================

-- 1. Configurable Commission Rates per Vertical in site_settings (no hardcoded rates)
ALTER TABLE public.site_settings
  ADD COLUMN IF NOT EXISTS commission_parts_percent NUMERIC(5,2) NOT NULL DEFAULT 10.00,
  ADD COLUMN IF NOT EXISTS commission_workshops_percent NUMERIC(5,2) NOT NULL DEFAULT 10.00,
  ADD COLUMN IF NOT EXISTS commission_services_percent NUMERIC(5,2) NOT NULL DEFAULT 10.00,
  ADD COLUMN IF NOT EXISTS commission_roadside_percent NUMERIC(5,2) NOT NULL DEFAULT 10.00,
  ADD COLUMN IF NOT EXISTS additional_fee_egp NUMERIC(10,2) NOT NULL DEFAULT 0.00,
  ADD COLUMN IF NOT EXISTS ticker_enabled BOOLEAN NOT NULL DEFAULT TRUE;

-- 2. Announcement Ticker Messages (editable & toggleable from Admin)
CREATE TABLE IF NOT EXISTS public.announcement_messages (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  message_ar TEXT NOT NULL,
  message_en TEXT,
  link_url TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.announcement_messages ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Public read active announcements" ON public.announcement_messages
  FOR SELECT USING (is_active = TRUE OR public.is_admin(auth.uid()));
CREATE POLICY "Admins manage announcements" ON public.announcement_messages
  FOR ALL USING (public.get_admin_role(auth.uid()) IN ('super_admin', 'product_manager'));

-- 3. Part Quote Requests: add audio_path + delivery_mode on orders
ALTER TABLE public.part_quote_requests
  ADD COLUMN IF NOT EXISTS audio_path TEXT,
  ADD COLUMN IF NOT EXISTS governorate TEXT,
  ADD COLUMN IF NOT EXISTS city TEXT;

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS delivery_mode TEXT DEFAULT 'merchant_arranged'; -- 'self_delivery', 'shipping_company', 'merchant_arranged'

-- 4. Commissions & Payouts Ledger
CREATE TABLE IF NOT EXISTS public.commissions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id UUID REFERENCES public.orders(id) ON DELETE CASCADE,
  booking_id UUID REFERENCES public.service_bookings(id) ON DELETE CASCADE,
  provider_id UUID NOT NULL REFERENCES public.provider_profiles(id) ON DELETE CASCADE,
  vertical TEXT NOT NULL DEFAULT 'parts' CHECK (vertical IN ('parts', 'workshop', 'service', 'roadside')),
  gross_amount_egp NUMERIC(12,2) NOT NULL,
  commission_percent NUMERIC(5,2) NOT NULL,
  commission_amount_egp NUMERIC(12,2) NOT NULL,
  seller_net_egp NUMERIC(12,2) NOT NULL,
  collection_status TEXT NOT NULL DEFAULT 'pending' CHECK (collection_status IN ('pending', 'collected', 'cancelled')),
  settlement_status TEXT NOT NULL DEFAULT 'unsettled' CHECK (settlement_status IN ('unsettled', 'paid_out', 'cancelled')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.payouts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  provider_id UUID NOT NULL REFERENCES public.provider_profiles(id) ON DELETE CASCADE,
  amount_egp NUMERIC(12,2) NOT NULL CHECK (amount_egp > 0),
  payment_method TEXT NOT NULL,
  reference_number TEXT,
  notes TEXT,
  processed_by UUID REFERENCES public.profiles(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.commissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payouts ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Providers read own commissions" ON public.commissions
  FOR SELECT USING (public.is_admin(auth.uid()) OR EXISTS (SELECT 1 FROM public.provider_profiles pp WHERE pp.id = provider_id AND pp.user_id = auth.uid()));
CREATE POLICY "Admins manage commissions" ON public.commissions
  FOR ALL USING (public.get_admin_role(auth.uid()) IN ('super_admin', 'finance_manager'));

CREATE POLICY "Providers read own payouts" ON public.payouts
  FOR SELECT USING (public.is_admin(auth.uid()) OR EXISTS (SELECT 1 FROM public.provider_profiles pp WHERE pp.id = provider_id AND pp.user_id = auth.uid()));
CREATE POLICY "Admins manage payouts" ON public.payouts
  FOR ALL USING (public.get_admin_role(auth.uid()) IN ('super_admin', 'finance_manager'));

-- 5. Pure Marketplace RLS: Merchants read orders containing their items (isolated per merchant!)
CREATE POLICY "Merchants read own orders" ON public.orders
  FOR SELECT USING (
    EXISTS (
      SELECT 1 FROM public.provider_profiles pp
      WHERE pp.id = merchant_id AND pp.user_id = auth.uid() AND pp.verification_status = 'approved'
    )
  );

CREATE POLICY "Merchants update own order fulfillment" ON public.orders
  FOR UPDATE USING (
    EXISTS (
      SELECT 1 FROM public.provider_profiles pp
      WHERE pp.id = merchant_id AND pp.user_id = auth.uid() AND pp.verification_status = 'approved'
    )
  );

CREATE POLICY "Merchants read own order items" ON public.order_items
  FOR SELECT USING (
    EXISTS (
      SELECT 1 FROM public.provider_profiles pp
      WHERE pp.id = merchant_id AND pp.user_id = auth.uid() AND pp.verification_status = 'approved'
    )
  );

-- 6. RPC: Record commission automatically when order is created (and cancel commission if order is cancelled)
CREATE OR REPLACE FUNCTION public.record_order_commission()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rate NUMERIC(5,2);
  v_comm NUMERIC(12,2);
BEGIN
  IF TG_OP = 'INSERT' AND NEW.merchant_id IS NOT NULL THEN
    SELECT COALESCE(commission_parts_percent, 10.00) INTO v_rate FROM public.site_settings WHERE id = 1;
    v_comm := ROUND((NEW.subtotal_egp * v_rate / 100.0)::numeric, 2);
    INSERT INTO public.commissions (order_id, provider_id, vertical, gross_amount_egp, commission_percent, commission_amount_egp, seller_net_egp)
    VALUES (NEW.id, NEW.merchant_id, 'parts', NEW.subtotal_egp, v_rate, v_comm, GREATEST(0, NEW.subtotal_egp - v_comm));
  ELSIF TG_OP = 'UPDATE' AND NEW.status IN ('cancelled', 'returned', 'refunded') AND OLD.status NOT IN ('cancelled', 'returned', 'refunded') THEN
    UPDATE public.commissions SET collection_status = 'cancelled', settlement_status = 'cancelled' WHERE order_id = NEW.id;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_order_commission ON public.orders;
CREATE TRIGGER trg_order_commission
  AFTER INSERT OR UPDATE ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.record_order_commission();

-- 7. Seed honest Marketplace announcement ticker defaults
INSERT INTO public.announcement_messages (message_ar, message_en, link_url, sort_order, is_active) VALUES
  ('اكتشف عروض التجار المعتمدين على CARAK', 'Explore verified merchant offers on CARAK', 'products.html?deals=true', 1, true),
  ('سجّل متجرك أو ورشتك وابدأ استقبال طلبات العملاء', 'Register your store or workshop on CARAK', 'provider-portal.html', 2, true),
  ('اطلب قطعة غيار سيارتك بالصورة أو الصوت وقارن عروض التجار', 'Request a part by photo or voice and compare quotes', 'part-search.html', 3, true)
ON CONFLICT DO NOTHING;
