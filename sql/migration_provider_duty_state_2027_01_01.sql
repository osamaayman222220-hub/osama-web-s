-- ═══════════════════════════════════════════════════════════════════════════
--  رعاية — حالة الخدمة: الكادر متاح لأنه قال كده، مش لأن التطبيق مفتوح
--
--  الخلفية: provider_presence مكانت بتتكتب من أي مكان في المنتج — مفيش سطر
--  واحد في الموقع بيكتبها، وفالداتابيز مفيش غير قراءة. يعني بوابة الـ 3 دقايق
--  مكانت بوابة على «التطبيق مفتوح»؛ مكانت بوابة على «مفيش حد بيفتحها أصلاً».
--  كل عرض اتعمل في النظام ده كان من fixture.
--
--  الشكل الجديد:
--   on_duty       قرار الكادر. مفيش تصفية على قدم الإشارة.
--   duty_since    بداية الخدمة، عشان سقف الـ 14 ساعة.
--   snoozed_until «مش دلوقتي» — بيوقف العروض لباقي اليوم بدون ما يتحسب رفض.
--   updated_at    بقى إشارة حياة للموقع بس: لو أقدم من ٣٠ دقيقة، المسافة
--                 بتتسقط والمطابقة بتحصل بالمحافظة والمدينة.
--
--  الدخول في الخدمة محتاج جهاز مسجّل: وعد إننا هنبعت لك شغل من غير ما يوصلك
--  إشعار هو وعد مش هنقدر ننفذه.
-- ═══════════════════════════════════════════════════════════════════════════

alter table public.provider_presence
  add column if not exists on_duty boolean not null default false,
  add column if not exists duty_since timestamptz,
  add column if not exists snoozed_until timestamptz;

create index if not exists provider_presence_duty_idx
  on public.provider_presence (on_duty, snoozed_until) where on_duty;

comment on column public.provider_presence.on_duty is
  'الكادر قال إنه متاح للشغل. البوابة الوحيدة للمطابقة. مفيش backfill: كل واحد بيقرر بنفسه.';
comment on column public.provider_presence.snoozed_until is
  '«مش دلوقتي» — بيتوقف لحد آخر اليوم بتوقيت القاهرة، ومابيتحسبش رفض.';

-- ───────────────────── 1) الدخول والخروج من الخدمة ─────────────────────
create or replace function public.set_on_duty(p_on boolean)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_row public.provider_presence%rowtype;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'not_authenticated');
  end if;

  if p_on then
    -- من غير جهاز مسجّل، الإشعار اللي بيبني عليه الشغل مش هيوصل.
    if not exists (select 1 from public.push_tokens where user_id = v_uid) then
      return jsonb_build_object('ok', false, 'error', 'no_device');
    end if;

    insert into public.provider_presence (provider_id, on_duty, duty_since, updated_at)
    values (v_uid, true, now(), now())
    on conflict (provider_id) do update
      set on_duty = true,
          duty_since = case when public.provider_presence.on_duty
                            then coalesce(public.provider_presence.duty_since, now())
                            else now() end,
          snoozed_until = null,
          updated_at = now()
    returning * into v_row;
  else
    update public.provider_presence
       set on_duty = false, duty_since = null, snoozed_until = null, updated_at = now()
     where provider_id = v_uid
    returning * into v_row;

    -- خرج من الخدمة: العروض اللي في إيده بتنسحب، مش بتتحسب رفض.
    update public.booking_offers
       set status = 'withdrawn', responded_at = now()
     where provider_id = v_uid and status = 'offered';
  end if;

  return jsonb_build_object('ok', true, 'on_duty', coalesce(v_row.on_duty, p_on));
end;
$$;

revoke all on function public.set_on_duty(boolean) from public, anon;
grant execute on function public.set_on_duty(boolean) to authenticated;

-- ───────────────────── 2) «مش دلوقتي» — سنوز ─────────────────────
create or replace function public.provider_not_now()
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_until timestamptz;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'not_authenticated');
  end if;

  -- آخر اليوم بتوقيت القاهرة، ومحسوب بتوقيت المنطقة عشان التوقيت الصيفي.
  v_until := ((date_trunc('day', now() at time zone 'Africa/Cairo') + interval '1 day')
              at time zone 'Africa/Cairo');

  update public.provider_presence
     set snoozed_until = v_until, updated_at = now()
   where provider_id = v_uid;

  -- العروض اللي في إيده بتنسحب بدون ما تزوّد offers_count: ده مش رفض،
  -- ومالوش يحسب من الثلاثة.
  update public.booking_offers
     set status = 'withdrawn', responded_at = now()
   where provider_id = v_uid and status = 'offered';

  return jsonb_build_object('ok', true, 'snoozed_until', v_until);
end;
$$;

revoke all on function public.provider_not_now() from public, anon;
grant execute on function public.provider_not_now() to authenticated;

-- ───────── 3) سقف ١٤ ساعة + سؤال «لسه على الخدمة؟» الساعة ٩ ─────────
create or replace function public.provider_duty_tick(p_hour int default null)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_hour int;
  v_off int := 0;
  v_asked int := 0;
begin
  with off as (
    update public.provider_presence
       set on_duty = false, duty_since = null, updated_at = now()
     where on_duty = true
       and duty_since is not null
       and duty_since < now() - interval '14 hours'
    returning provider_id
  ), n as (
    insert into public.notifications (user_id, title, message, type, link)
    select o.provider_id, 'خدمتك اتقفلت تلقائيًا',
           'كنت على الخدمة أكتر من 14 ساعة، فقفلناها عشان ماحدش يبعتلك شغل وانت مش متاح. تقدر ترجع بأي وقت.',
           'duty_auto_off', '/pages/nurse-dashboard.html'
      from off o
    returning 1
  )
  select count(*) into v_off from n;

  v_hour := coalesce(p_hour, extract(hour from (now() at time zone 'Africa/Cairo'))::int);

  if v_hour = 21 then
    with asked as (
      insert into public.notifications (user_id, title, message, type, link)
      select p.provider_id, 'لسه على الخدمة؟',
             'لو خلصت شغلك النهاردة، اقفل الخدمة عشان ماحدش يبعتلك طلبات وانت مش متاح.',
             'duty_check', '/pages/nurse-dashboard.html'
        from public.provider_presence p
       where p.on_duty = true
         and not exists (
           select 1 from public.notifications x
            where x.user_id = p.provider_id
              and x.type = 'duty_check'
              and x.created_at > now() - interval '12 hours'
         )
      returning 1
    )
    select count(*) into v_asked from asked;
  end if;

  return jsonb_build_object('ok', true, 'auto_off', v_off, 'asked', v_asked);
end;
$$;

revoke all on function public.provider_duty_tick(int) from public, anon, authenticated;

select cron.schedule('provider-duty-tick', '7 * * * *', 'select public.provider_duty_tick()');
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
    select np.user_id as provider_user_id, pp.lat, pp.lng, np.governorate, np.city, pp.updated_at as presence_at
      from public.nurse_profiles np
      join public.provider_presence pp on pp.provider_id = np.user_id
     where v_ptype = 'nurse'
       and coalesce(np.verified, false) = true
       and coalesce(np.is_active, false) = true
       -- الحضور بقى قرار الكادر مش حالة التطبيق: on_duty، ومفيش تصفية على
       -- قدم آخر إشارة. الحداثة بقت بتأثر على المسافة بس.
       and coalesce(pp.on_duty, false) = true
       and (pp.snoozed_until is null or pp.snoozed_until < now())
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
    select pf.user_id, pr.lat, pr.lng, pf.governorate, pf.city, pr.updated_at as presence_at
      from public.physiotherapist_profiles pf
      join public.provider_presence pr on pr.provider_id = pf.user_id
     where v_ptype = 'physiotherapist'
       and coalesce(pf.verified, false) = true
       and coalesce(pf.is_active, false) = true
       and coalesce(pf.accepting_bookings, false) = true
       and pf.archived_at is null
       and coalesce(pr.on_duty, false) = true
       and (pr.snoozed_until is null or pr.snoozed_until < now())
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
       -- موقع قديم مش سبب للاستبعاد: بنسقط على المحافظة والمدينة.
       c.presence_at is null
       or c.presence_at <= now() - interval '30 minutes'
       or v_req.lat is null or v_req.lng is null or c.lat is null or c.lng is null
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

