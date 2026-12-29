-- ============================================================================
-- CARAK – كارك | Migration 0009: RPC EXECUTE Grants & Order Notification Polish
-- Project ID: zgadatffggaolxpezpme
-- ============================================================================

-- 1. Restrict EXECUTE on sensitive SECURITY DEFINER RPCs to authenticated users only
REVOKE ALL ON FUNCTION public.create_secure_order(UUID, JSONB, JSONB, payment_method_enum, TEXT, TEXT, TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_secure_order(UUID, JSONB, JSONB, payment_method_enum, TEXT, TEXT, TEXT, UUID) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_verify_payment(UUID, payment_status_enum, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_verify_payment(UUID, payment_status_enum, TEXT) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_update_order_status(UUID, order_status_enum, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_update_order_status(UUID, order_status_enum, TEXT, TEXT) TO authenticated;

REVOKE ALL ON FUNCTION public.book_service_secure(UUID, UUID, TEXT, JSONB, DATE, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.book_service_secure(UUID, UUID, TEXT, JSONB, DATE, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT[]) TO authenticated;

REVOKE ALL ON FUNCTION public.provider_update_booking_status(UUID, booking_status_enum, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.provider_update_booking_status(UUID, booking_status_enum, TEXT) TO authenticated;

REVOKE ALL ON FUNCTION public.cancel_own_booking(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.cancel_own_booking(UUID) TO authenticated;

REVOKE ALL ON FUNCTION public.log_admin_action(TEXT, TEXT, TEXT, JSONB) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.log_admin_action(TEXT, TEXT, TEXT, JSONB) TO authenticated;

-- 2. Ensure order status notification trigger fills title_ar, title_en, body_ar, body_en, and message
CREATE OR REPLACE FUNCTION public.notify_order_status_change()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  msg TEXT;
BEGIN
  IF OLD.status IS DISTINCT FROM NEW.status THEN
    CASE NEW.status
      WHEN 'confirmed'        THEN msg := 'تم تأكيد طلبك رقم ' || NEW.order_number || ' بنجاح ✓';
      WHEN 'preparing'        THEN msg := 'جاري تجهيز طلبك رقم ' || NEW.order_number;
      WHEN 'processing'       THEN msg := 'جاري تجهيز طلبك رقم ' || NEW.order_number;
      WHEN 'shipped'          THEN msg := 'تم شحن طلبك رقم ' || NEW.order_number || '. رقم التتبع: ' || COALESCE(NEW.tracking_number, 'قيد الإضافة');
      WHEN 'out_for_delivery' THEN msg := 'طلبك رقم ' || NEW.order_number || ' خرج للتوصيل';
      WHEN 'delivered'        THEN msg := 'تم تسليم طلبك رقم ' || NEW.order_number || ' بنجاح! نتمنى رضاك 🎉';
      WHEN 'cancelled'        THEN msg := 'تم إلغاء طلبك رقم ' || NEW.order_number;
      WHEN 'returned'         THEN msg := 'تمت معالجة مرتجع طلبك رقم ' || NEW.order_number;
      WHEN 'refunded'         THEN msg := 'تم استرداد مبلغ طلبك رقم ' || NEW.order_number;
      ELSE msg := NULL;
    END CASE;

    IF msg IS NOT NULL THEN
      INSERT INTO public.notifications (user_id, type, title_ar, title_en, body_ar, body_en, message, link_url)
      VALUES (NEW.user_id, 'order', 'تحديث حالة الطلب', 'Order Status Update', msg, 'Order ' || NEW.order_number || ' is now ' || NEW.status::text, msg, 'orders.html');
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
