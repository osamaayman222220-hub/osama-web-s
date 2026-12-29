-- ============================================================================
-- CARAK – كارك | Migration 0003: Notifications & Profile Addresses
-- Run this in Supabase SQL Editor AFTER 0001 and 0002
-- ============================================================================

-- =============================================
-- 1. Add saved_addresses column to profiles
-- =============================================
ALTER TABLE profiles
  ADD COLUMN IF NOT EXISTS saved_addresses JSONB DEFAULT '[]'::jsonb;

-- =============================================
-- 2. Notifications Table
-- =============================================
CREATE TABLE IF NOT EXISTS notifications (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id      UUID NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  type         TEXT NOT NULL DEFAULT 'info',   -- 'order', 'promo', 'info'
  message      TEXT NOT NULL,
  link_url     TEXT,
  is_read      BOOLEAN NOT NULL DEFAULT false,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS notifications_user_idx ON notifications (user_id, created_at DESC);

-- RLS for notifications
ALTER TABLE notifications ENABLE ROW LEVEL SECURITY;

CREATE POLICY "notifications: owner can read"
  ON notifications FOR SELECT
  USING (user_id = auth.uid());

CREATE POLICY "notifications: owner can update (mark read)"
  ON notifications FOR UPDATE
  USING (user_id = auth.uid());

-- Service role can insert (from edge functions / triggers)
CREATE POLICY "notifications: service role can insert"
  ON notifications FOR INSERT
  WITH CHECK (true);

-- =============================================
-- 3. Auto-notification on order status change
-- =============================================
CREATE OR REPLACE FUNCTION notify_order_status_change()
RETURNS TRIGGER LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
  msg TEXT;
BEGIN
  IF OLD.status IS DISTINCT FROM NEW.status THEN
    CASE NEW.status
      WHEN 'confirmed'  THEN msg := 'تم تأكيد طلبك رقم ' || NEW.order_number || ' بنجاح ✓';
      WHEN 'preparing'  THEN msg := 'جاري تجهيز طلبك رقم ' || NEW.order_number;
      WHEN 'shipped'    THEN msg := 'تم شحن طلبك رقم ' || NEW.order_number || '. رقم التتبع: ' || COALESCE(NEW.tracking_number, 'قيد الإضافة');
      WHEN 'delivered'  THEN msg := 'تم استلام طلبك رقم ' || NEW.order_number || ' بنجاح! نتمنى رضاك 🎉';
      WHEN 'cancelled'  THEN msg := 'تم إلغاء طلبك رقم ' || NEW.order_number;
      WHEN 'returned'   THEN msg := 'تمت معالجة مرتجع طلبك رقم ' || NEW.order_number;
      ELSE msg := NULL;
    END CASE;

    IF msg IS NOT NULL THEN
      INSERT INTO notifications (user_id, type, message, link_url)
      VALUES (NEW.user_id, 'order', msg, '/orders.html');
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_order_notification ON orders;
CREATE TRIGGER trg_order_notification
  AFTER UPDATE ON orders
  FOR EACH ROW EXECUTE FUNCTION notify_order_status_change();

-- =============================================
-- 4. Add compare_at_price_egp if missing
-- =============================================
ALTER TABLE products
  ADD COLUMN IF NOT EXISTS compare_at_price_egp NUMERIC(10,2),
  ADD COLUMN IF NOT EXISTS origin_country TEXT DEFAULT '',
  ADD COLUMN IF NOT EXISTS warranty_ar TEXT DEFAULT '6 أشهر',
  ADD COLUMN IF NOT EXISTS description_en TEXT DEFAULT '';

-- =============================================
-- 5. Add saved_addresses RLS policies
-- =============================================
-- profiles table already has RLS; saved_addresses is part of profiles row
-- existing RLS policies cover it automatically
