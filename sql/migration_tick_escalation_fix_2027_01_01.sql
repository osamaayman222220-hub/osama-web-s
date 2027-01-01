CREATE OR REPLACE FUNCTION public.tick_booking_requests()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  r record;
begin
  update public.booking_offers o
     set status = 'expired', responded_at = now()
   from public.booking_requests q
   where o.request_id = q.id
     and o.status = 'offered'
     and q.status = 'searching'
     and q.accept_window_ends_at < now()
     and not exists (
       select 1 from public.booking_offers a
       where a.request_id = q.id and a.status = 'accepted'
     );

  for r in
    select * from public.booking_requests
     where status = 'searching' and accept_window_ends_at < now()
     for update skip locked
  loop
    -- عرض منتهي أو مسحوب مش عرض شغال. قبل كده كان أي عرض فيه سعر مقترح
    -- بيمنع التصعيد للأبد، فطلب محدش قبله كان بيفضل searching لحد ميعاد الزيارة
    -- من غير ما الإدارة تعرف. دلوقتي بنعد العروض الحية بس.
    if exists (
      select 1 from public.booking_offers o
      where o.request_id = r.id and o.status in ('offered', 'accepted')
    ) then
      continue;
    end if;

    if r.escalation_level < 2 then
      update public.booking_requests
         set escalation_level = r.escalation_level + 1,
             radius_m = r.radius_m * 2,
             updated_at = now()
       where id = r.id;
      perform public.offer_booking_request(r.id);
    else
      update public.booking_requests
         set status = 'escalated', updated_at = now()
       where id = r.id;

      insert into public.notifications (user_id, title, message, type, link)
      select p.id, 'طلب محتاج تدخل',
             'طلب زيارة من غير قبول بعد 3 جولات: ' || r.service_name,
             'request_escalated', r.id::text
      from public.profiles p where p.role = 'admin';
    end if;
  end loop;

  -- ميعاد الزيارة عدّى والطلب لسه بيدور: خلاص، مفيش فايدة منه.
  update public.booking_requests q
     set status = 'expired', updated_at = now()
   where q.status = 'searching'
     and ((q.visit_date + q.visit_time) at time zone 'Africa/Cairo') < now();
end;
$function$

