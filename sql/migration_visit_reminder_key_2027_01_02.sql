-- =====================================================================
-- Correction to the visit reminder: the claim was keyed on
-- (booking_id, kind), so a rescheduled booking would have spent its claim
-- and the new time would get no reminder. Key it on the visit instant.
--
-- The table is empty at the time of this migration, so the change is a
-- straight rebuild of the primary key.
-- =====================================================================
alter table public.booking_reminders drop constraint if exists booking_reminders_pkey;
alter table public.booking_reminders add column if not exists visit_at timestamptz;
update public.booking_reminders set visit_at = sent_at where visit_at is null;
alter table public.booking_reminders alter column visit_at set not null;
alter table public.booking_reminders add primary key (booking_id, kind, visit_at);

create or replace function public.remind_upcoming_visits()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row      record;
  v_start    timestamptz;
  v_provider uuid;
  v_sent     int := 0;
  v_gaps     int := 0;
  v_claimed  int;
begin
  for v_row in
    select b.id, b.patient_id, b.nurse_id, b.physio_id, b.provider_type,
           b.service_type, b.start_time,
           (b.visit_date + b.start_time) at time zone 'Africa/Cairo' as starts_at
      from public.bookings b
     where b.status = 'accepted'
       and b.archived_at is null
       and (b.visit_date + b.start_time) at time zone 'Africa/Cairo'
             between now() and now() + interval '2 hours'
       and not exists (
             select 1 from public.booking_reminders r
              where r.booking_id = b.id
                and r.kind = 'visit_soon'
                and r.visit_at = (b.visit_date + b.start_time) at time zone 'Africa/Cairo')
     order by (b.visit_date + b.start_time)
  loop
    v_start := v_row.starts_at;

    -- claim the visit instant itself; a rescheduled visit is a different key
    insert into public.booking_reminders (booking_id, kind, visit_at)
    values (v_row.id, 'visit_soon', v_start)
    on conflict (booking_id, kind, visit_at) do nothing;
    get diagnostics v_claimed = row_count;
    continue when v_claimed = 0;

    if v_row.provider_type = 'physiotherapist' then
      select p.user_id into v_provider
        from public.physiotherapist_profiles p where p.id = v_row.physio_id;
    else
      select p.user_id into v_provider
        from public.nurse_profiles p where p.id = v_row.nurse_id;
    end if;

    if v_row.patient_id is null and v_provider is null then
      insert into public.notification_gaps (event, booking_id, reason)
      values ('visit_soon', v_row.id, 'no patient user and no provider user on the booking');
      v_gaps := v_gaps + 1;
      continue;
    end if;

    if v_row.patient_id is not null then
      insert into public.notifications (user_id, title, message, type, link)
      values (v_row.patient_id,
              'زيارتك بعد ساعتين',
              format('زيارة %s مع فريق رعاية تبدأ الساعة %s. اتأكد إن حد موجود في العنوان.',
                     coalesce(v_row.service_type, 'رعاية'), to_char(v_start at time zone 'Africa/Cairo', 'HH24:MI')),
              'visit_soon',
              'pages/patient-dashboard.html');
      v_sent := v_sent + 1;
    end if;

    if v_provider is not null then
      insert into public.notifications (user_id, title, message, type, link)
      values (v_provider,
              'زيارتك القادمة بعد ساعتين',
              format('عندك زيارة %s الساعة %s. راجع العنوان قبل ما تتحرك.',
                     coalesce(v_row.service_type, 'رعاية'), to_char(v_start at time zone 'Africa/Cairo', 'HH24:MI')),
              'visit_soon',
              'pages/nurse-dashboard.html');
      v_sent := v_sent + 1;
    else
      insert into public.notification_gaps (event, booking_id, reason)
      values ('visit_soon', v_row.id, 'provider profile has no auth user');
      v_gaps := v_gaps + 1;
    end if;
  end loop;

  return jsonb_build_object('notifications', v_sent, 'gaps', v_gaps);
end $$;
