-- ════════════════════════════════════════════════════════════════════════════
-- رعاية | إصلاحين في محرك المطابقة (دلتا صغيرة)
-- إضافة/استبدال دوال بس. مفيش أي تغيير على الجداول.
--
-- 1) كان الكادر بيتستبعد من التوزيع طول اليوم لو عنده أي حجز في نفس التاريخ،
--    حتى لو في ساعة تانية. ده كان بيقصم يوم الممرض نصين. بقى التداخل بالوقت
--    الفعلي (من البداية لنهاية المدة) مش بالتاريخ كله.
--
-- 2) كان الطلب بيتلغي بعد 30 دقيقة من ميعاد الزيارة، يعني المريض يشوف
--    "بندور" على زيارة بدأت خلاص. بقى بيتلغي في ميعاد الزيارة نفسه.
--    المقارنة بتوقيت القاهرة زي باقي الدوال.
-- ════════════════════════════════════════════════════════════════════════════

create or replace function public.offer_booking_request(p_request_id uuid)
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  v_req public.booking_requests%rowtype;
  v_offered int := 0;
begin
  select * into v_req from public.booking_requests where id = p_request_id for update;
  if not found or v_req.status <> 'searching' then
    return 0;
  end if;

  insert into public.booking_offers (request_id, provider_id, distance_km, round)
  select
    v_req.id,
    np.user_id,
    case
      when pp.lat is not null and v_req.lat is not null
        then round(public.haversine_km(v_req.lat, v_req.lng, pp.lat, pp.lng)::numeric, 2)
      else null
    end,
    v_req.escalation_level + 1
  from public.nurse_profiles np
  join public.provider_presence pp on pp.provider_id = np.user_id
  where coalesce(np.verified, false) = true
    and coalesce(np.is_active, false) = true
    and pp.is_online = true
    and pp.updated_at > now() - interval '3 minutes'
    and (
      v_req.lat is null or v_req.lng is null or pp.lat is null or pp.lng is null
      or public.haversine_km(v_req.lat, v_req.lng, pp.lat, pp.lng) * 1000 <= v_req.radius_m
    )
    and (
      v_req.governorate is null
      or np.governorate is null
      or np.governorate = v_req.governorate
      or (v_req.city is not null and np.city = v_req.city)
    )
    and not exists (
      select 1 from public.booking_offers o
      where o.request_id = v_req.id and o.provider_id = np.user_id
    )
    -- التداخل بالوقت مش بالتاريخ: حجز 9 الصبح مش بيمنع زيارة 6 المغرب.
    and not exists (
      select 1
      from public.bookings b
      -- bookings.nurse_id references nurse_profiles.id, NOT the user id. The old
      -- comparison was against np.user_id, so it never matched and no provider was
      -- ever excluded for being busy.
      where b.nurse_id = np.id
        and b.visit_date = v_req.visit_date
        and b.status in ('pending', 'accepted', 'in_progress')
        and (b.start_time, coalesce(b.end_time, b.start_time + interval '1 hour'))
            overlaps
            (v_req.visit_time, v_req.visit_time + (v_req.duration_hours || ' hours')::interval)
    )
  on conflict (request_id, provider_id) do nothing;

  get diagnostics v_offered = row_count;

  update public.booking_requests
     set accept_window_ends_at = now() + interval '2 minutes',
         updated_at = now()
   where id = v_req.id;

  insert into public.notifications (user_id, title, message, type, link)
  select o.provider_id,
         'طلب زيارة جديد',
         v_req.service_name || ' — ' || coalesce(v_req.district, v_req.city, v_req.governorate, 'منطقتك')
           || ' — ' || to_char(v_req.visit_time, 'HH24:MI'),
         'booking_request',
         v_req.id::text
  from public.booking_offers o
  where o.request_id = v_req.id and o.round = v_req.escalation_level + 1;

  return v_offered;
end;
$$;

revoke all on function public.offer_booking_request(uuid) from public, anon;
grant execute on function public.offer_booking_request(uuid) to authenticated;

-- ─────────────────────────────────────────────────────────────────────────────

create or replace function public.tick_booking_requests()
returns void
language plpgsql
security definer
set search_path = public
as $$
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
    if exists (
      select 1 from public.booking_offers o
      where o.request_id = r.id and (o.status = 'accepted' or o.proposed_price is not null)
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
$$;

revoke all on function public.tick_booking_requests() from public, anon;
grant execute on function public.tick_booking_requests() to authenticated;

-- ملاحظات:
-- • الـ overlaps بيشتغل على (time, time) في Postgres، ومابيتأثرش بالتاريخ
--   لأننا بنفلتر b.visit_date = v_req.visit_date الأول.
-- • الحجوزات القديمة اللي end_time بتاعها null: بنفترض ساعة واحدة.
-- • لو الحجوزات اللي جاية من الموقع مش بتحدد end_time، التداخل هيبقى تقديري
--   بساعة — أحسن من منع اليوم كله، وأسوأ حاجة فيه إن حجزين متتاليين ممكن
--   يتعرضوا على نفس الكادر لو المسافة بينهم ساعة بالظبط.
