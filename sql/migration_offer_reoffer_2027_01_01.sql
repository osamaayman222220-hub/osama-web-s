alter table public.booking_offers add column if not exists offers_count int not null default 1;
comment on column public.booking_offers.offers_count is 'عدد المرات اللي اتعرض فيها الطلب على الكادر ده؛ الحد الأقصى ٣ لكل طلب.';
CREATE OR REPLACE FUNCTION public.offer_booking_request(p_request_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_req public.booking_requests%rowtype;
  v_offered int := 0;
begin
  select * into v_req from public.booking_requests where id = p_request_id for update;
  if not found or v_req.status <> 'searching' then
    return 0;
  end if;

  insert into public.booking_offers (request_id, provider_id, distance_km, round, status, offers_count, offered_at)
  select
    v_req.id,
    np.user_id,
    case
      when pp.lat is not null and v_req.lat is not null
        then round(public.haversine_km(v_req.lat, v_req.lng, pp.lat, pp.lng)::numeric, 2)
      else null
    end,
    v_req.escalation_level + 1,
    'offered',
    1,
    now()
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
    -- اللي قال لأ خلاص قال لأ. اللي عرضه انتهى أو انسحب يتعرض عليه تاني في
    -- جولة لاحقة، بحد أقصى ٣ عروض لكل كادر لكل طلب، عشان مايتحوّلش لإزعاج.
    and not exists (
      select 1 from public.booking_offers o
      where o.request_id = v_req.id
        and o.provider_id = np.user_id
        and (o.status in ('offered', 'accepted', 'declined') or o.offers_count >= 3)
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
  -- إعادة عرض بقت تحديث للصف الموجود (القيد الفريد بيمنع صف تاني، وده صح)،
  -- وبتزوّد العدّاد عشان الحد أقصى ٣ يبقى قابل للفحص.
  on conflict (request_id, provider_id) do update
    set status = 'offered',
        round = excluded.round,
        offered_at = now(),
        responded_at = null,
        distance_km = excluded.distance_km,
        offers_count = public.booking_offers.offers_count + 1
    where public.booking_offers.status in ('expired', 'withdrawn')
      and public.booking_offers.offers_count < 3;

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
$function$

