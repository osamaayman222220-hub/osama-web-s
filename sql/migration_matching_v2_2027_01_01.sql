-- ═══════════════════════════════════════════════════════════════════════════
--  رعاية — مطابقة: علاج طبيعي، حماية العرض المقبول، إبلاغ المريض، نافذة قابلة
--  للضبط، وإشعار العروض اللي اتلمست بس
--
--  1) المطابقة كانت بتبعت كل طلب على nurse_profiles. services.provider_type
--     موجود وفيه 10 خدمات علاج طبيعي، فطلب علاج طبيعي كان هيتعرض على ممرضين.
--     دلوقتي النوع بيتقرأ من الخدمة، وممرضين بيروحوا للممرضين وأخصائيين
--     العلاج الطبيعي لأخصائيين العلاج الطبيعي. الخدمة لو مش محددة → ممرضين
--     (نفس السلوك القديم).
--
--  2) عرض مقبول من غير حجز = محدش بيعمل حاجة، والكل فاكر إن فيه. لو الطلب لسه
--     searching وفيه عرض accepted من أكتر من دقيقتين ومفيش booking_id، الطلب
--     بيتحول escalated وبيوصل للأدمن والمريض، بدل ما يفضل يدور لحد ميعاد
--     الزيارة ويقفل في صمت.
--
--  3) المريض بقى بيتبلّغ: عند التصعيد، وعند قفل الطلب لأن ميعاد الزيارة عدّى.
--     قبل كده كان بيقعد يستنى من غير رسالة واحدة.
--
--  4) نافذة القبول بقت إعداد في platform_settings (request_accept_window_seconds،
--     الافتراضي 120 ثانية)، مش رقم ثابت جوه الدالة.
--
--  5) الإشعار بقى للعروض اللي اتلمست في النداء ده بس، مش لكل عرض بنفس رقم
--     الجولة. قبل كده نداء تاني على نفس الجولة كان بيعيد الإشعار لنفس الناس.
-- ═══════════════════════════════════════════════════════════════════════════

insert into public.platform_settings (key, value, description, is_public)
values ('request_accept_window_seconds', '120'::jsonb,
        'المدة اللي الكادر عنده للرد على عرض زيارة، بالثواني', false)
on conflict (key) do nothing;

-- ─────────────────────────── 1) توزيع العروض ───────────────────────────
create or replace function public.offer_booking_request(p_request_id uuid)
returns integer
language plpgsql security definer set search_path = public
as $$
declare
  v_req public.booking_requests%rowtype;
  v_ptype text;
  v_window int;
  v_touched uuid[];
  v_offered int := 0;
begin
  select * into v_req from public.booking_requests where id = p_request_id for update;
  if not found or v_req.status <> 'searching' then
    return 0;
  end if;

  -- نوع الكادر من الخدمة نفسها. لو الخدمة مش مربوطة، السلوك القديم: ممرضين.
  select coalesce(s.provider_type, 'nurse') into v_ptype
    from public.services s where s.id = v_req.service_id;
  v_ptype := coalesce(v_ptype, 'nurse');

  select coalesce((
      select case when jsonb_typeof(value) = 'number' then (value::text)::int end
        from public.platform_settings where key = 'request_accept_window_seconds'
    ), 120) into v_window;
  v_window := greatest(coalesce(v_window, 120), 30);

  with cand as (
    select np.user_id as provider_user_id, pp.lat, pp.lng, np.governorate, np.city
      from public.nurse_profiles np
      join public.provider_presence pp on pp.provider_id = np.user_id
     where v_ptype = 'nurse'
       and coalesce(np.verified, false) = true
       and coalesce(np.is_active, false) = true
       and pp.is_online = true
       and pp.updated_at > now() - interval '3 minutes'
       -- التداخل بالوقت مش بالتاريخ، وbookings.nurse_id بيروح على
       -- nurse_profiles.id مش على user id.
       and not exists (
         select 1 from public.bookings b
          where b.nurse_id = np.id
            and b.visit_date = v_req.visit_date
            and b.status in ('pending', 'accepted', 'in_progress')
            and (b.start_time, coalesce(b.end_time, b.start_time + interval '1 hour'))
                overlaps
                (v_req.visit_time, v_req.visit_time + (v_req.duration_hours || ' hours')::interval)
       )
    union all
    select pf.user_id, pr.lat, pr.lng, pf.governorate, pf.city
      from public.physiotherapist_profiles pf
      join public.provider_presence pr on pr.provider_id = pf.user_id
     where v_ptype = 'physiotherapist'
       and coalesce(pf.verified, false) = true
       and coalesce(pf.is_active, false) = true
       and coalesce(pf.accepting_bookings, false) = true
       and pf.archived_at is null
       and pr.is_online = true
       and pr.updated_at > now() - interval '3 minutes'
       and not exists (
         select 1 from public.bookings b
          where b.physio_id = pf.id
            and b.visit_date = v_req.visit_date
            and b.status in ('pending', 'accepted', 'in_progress')
            and (b.start_time, coalesce(b.end_time, b.start_time + interval '1 hour'))
                overlaps
                (v_req.visit_time, v_req.visit_time + (v_req.duration_hours || ' hours')::interval)
       )
  ),
  upsert as (
    insert into public.booking_offers (request_id, provider_id, distance_km, round, status, offers_count, offered_at)
    select v_req.id,
           c.provider_user_id,
           case
             when c.lat is not null and v_req.lat is not null
               then round(public.haversine_km(v_req.lat, v_req.lng, c.lat, c.lng)::numeric, 2)
             else null
           end,
           v_req.escalation_level + 1,
           'offered',
           1,
           now()
      from cand c
     where (
       v_req.lat is null or v_req.lng is null or c.lat is null or c.lng is null
       or public.haversine_km(v_req.lat, v_req.lng, c.lat, c.lng) * 1000 <= v_req.radius_m
     )
       and (
         v_req.governorate is null
         or c.governorate is null
         or c.governorate = v_req.governorate
         or (v_req.city is not null and c.city = v_req.city)
       )
       -- اللي قال لأ خلاص قال لأ. اللي عرضه انتهى أو انسحب يتعرض عليه تاني في
       -- جولة لاحقة، بحد أقصى ٣ عروض لكل كادر لكل طلب.
       and not exists (
         select 1 from public.booking_offers o
          where o.request_id = v_req.id
            and o.provider_id = c.provider_user_id
            and (o.status in ('offered', 'accepted', 'declined') or o.offers_count >= 3)
       )
    -- القيد الفريد على (request_id, provider_id) بيمنع صف تاني، فإعادة العرض
    -- بقت تحديث للصف الموجود وبتزوّد العدّاد.
    on conflict (request_id, provider_id) do update
      set status = 'offered',
          round = excluded.round,
          offered_at = now(),
          responded_at = null,
          distance_km = excluded.distance_km,
          offers_count = public.booking_offers.offers_count + 1
      where public.booking_offers.status in ('expired', 'withdrawn')
        and public.booking_offers.offers_count < 3
    returning provider_id
  )
  select coalesce(array_agg(provider_id), '{}') into v_touched from upsert;

  v_offered := coalesce(array_length(v_touched, 1), 0);

  update public.booking_requests
     set accept_window_ends_at = now() + make_interval(secs => v_window),
         updated_at = now()
   where id = v_req.id;

  insert into public.notifications (user_id, title, message, type, link)
  select t.provider_id,
         'طلب زيارة جديد',
         v_req.service_name || ' — ' || coalesce(v_req.district, v_req.city, v_req.governorate, 'منطقتك')
           || ' — ' || to_char(v_req.visit_time, 'HH24:MI'),
         'booking_request',
         v_req.id::text
    from unnest(v_touched) as t(provider_id);

  return v_offered;
end;
$$;

-- ───────────── 2 و3) الطلب المقبول من غير حجز + إبلاغ المريض ─────────────
create or replace function public.tick_booking_requests()
returns void
language plpgsql security definer set search_path = public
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

  -- ميعاد الزيارة عدّى والطلب لسه بيدور: بيقفل، والمريض بيتبلّغ.
  with gone as (
    update public.booking_requests q
       set status = 'expired', updated_at = now()
     where q.status = 'searching'
       and ((q.visit_date + q.visit_time) at time zone 'Africa/Cairo') < now()
    returning q.id, q.patient_id, q.service_name
  )
  insert into public.notifications (user_id, title, message, type, link)
  select g.patient_id, 'طلب الزيارة اتقفل',
         'ميعاد الزيارة عدّى قبل ما نلاقي كادر لطلب ' || g.service_name || '. لو محتاج، اطلب تاني.',
         'request_expired', g.id::text
    from gone g;

  -- عرض مقبول من غير حجز: الكادر قال أيوه والحجز مش اتكوّن. الطلب كان بيفضل
  -- searching للأبد والكل فاكر إن حد جاي. بنحوّله escalated وبنبلّغ الأدمن
  -- والمريض، بدل ما يقفل في صمت عند ميعاد الزيارة.
  for r in
    select q.* from public.booking_requests q
     where q.status = 'searching'
       and q.booking_id is null
       and exists (
         select 1 from public.booking_offers o
          where o.request_id = q.id
            and o.status = 'accepted'
            and coalesce(o.responded_at, o.offered_at) < now() - interval '2 minutes'
       )
     for update skip locked
  loop
    update public.booking_requests
       set status = 'escalated', updated_at = now()
     where id = r.id;

    insert into public.notifications (user_id, title, message, type, link)
    select p.id, 'طلب مقبول من غير حجز',
           'طلب ' || r.service_name || ' فيه عرض مقبول بس الحجز ماتكوّنش. محتاج مراجعة.',
           'request_stuck', r.id::text
      from public.profiles p where p.role = 'admin';

    insert into public.notifications (user_id, title, message, type, link)
    values (r.patient_id, 'طلبك محتاج مراجعة',
            'كادر قبل طلب ' || r.service_name || ' بس الحجز لسه ماتأكدش. فريق رعاية بيتابعه.',
            'request_stuck', r.id::text);
  end loop;

  for r in
    select * from public.booking_requests
     where status = 'searching' and accept_window_ends_at < now()
     for update skip locked
  loop
    -- عرض منتهي أو مسحوب مش عرض شغال. قبل كده كان أي عرض فيه سعر مقترح
    -- بيمنع التصعيد للأبد.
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

      insert into public.notifications (user_id, title, message, type, link)
      values (r.patient_id, 'مفيش كادر متاح لحد دلوقتي',
              'جربنا نلاقي كادر لطلب ' || r.service_name || ' ومفيش حد قبل. فريق رعاية بيتابعه وبيتواصل معاك.',
              'request_escalated', r.id::text);
    end if;
  end loop;

end;
$$;
