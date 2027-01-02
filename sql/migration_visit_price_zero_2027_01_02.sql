-- =====================================================================
-- Pricing by visit, not by hour.
--
-- bookings_before_insert (nurse branch) prices a booking as
--   greatest(services.base_price, hours * nurse_profiles.visit_price)
-- and create_booking_with_promo does the same. With every rate at zero both
-- fall through to services.base_price, so the service's own price is the
-- price and the hour multiplier stops existing.
--
-- The physiotherapy branch is NOT touched: it already prices flat as
-- round(session_price, 2) with no multiplication, and zeroing it would only
-- make every physiotherapy booking raise «سعر جلسة العلاج الطبيعي غير محدد».
--
-- Before and after, per row (7 rows changed, 13 already at zero):
--   be392675-fbbd-4b5a-a417-ad2a44937214   550 -> 0
--   c03dfa62-4819-438c-9d11-93044bd0d426   500 -> 0
--   12ea85ec-aead-412e-b853-adea94a0f703   250 -> 0
--   6806984b-f671-4402-a50d-81a7074a0ae7   200 -> 0
--   3bd8df49-b09c-4f13-962d-06a7367381ac   100 -> 0
--   12ffdbbf-9145-4a76-9291-135ce3d6807c    70 -> 0   (the live provider)
--   850634a3-c3dc-4c64-b86f-b340b48b7d8b    70 -> 0   (test account)
--
-- Nothing reads visit_price except the two booking functions above; the
-- commission is a percentage of the booking price, so it follows the price
-- rather than the rate.
-- =====================================================================
update public.nurse_profiles
   set visit_price = 0
 where coalesce(visit_price, 0) <> 0;
