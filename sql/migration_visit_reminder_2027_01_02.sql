-- =====================================================================
-- PROPOSAL ONLY — NOT APPLIED. Nothing here has run on production.
--
-- Event 4 of the nine: «اقتراب موعد الزيارة» — visit approaching.
-- Today this event has NO PATH at all: no cron job, and no function
-- writes a notification for it. That is a missing feature, not a bug.
--
-- The five decisions, answered:
--
-- 1) Which bookings qualify.
--    status = 'accepted' only.
--      pending   -> a request nobody has accepted yet; reminding the patient
--                   about a visit that may never happen is worse than silence.
--      in_progress / completed -> the visit already started or ended.
--      cancelled / rejected    -> no visit.
--    and the start must still be in the future: start in (now(), now()+2h].
--    A booking accepted inside the window still gets one reminder; that is
--    useful, not a bug.
--
-- 2) How far ahead. 2 hours, checked every 5 minutes. Two hours is enough
--    for a nurse to travel across a governorate and for a patient to be home,
--    and it is late enough that it does not read as a second confirmation.
--
-- 3) Who gets it. Patient AND provider. The patient needs to be at the
--    address; the provider needs to leave. Same reminder, two rows.
--
-- 4) How it avoids notifying twice. A unique key, not a flag on bookings:
--    booking_reminders (booking_id, kind) primary key. The job inserts the
--    dedupe row first with `on conflict do nothing`; if nothing was inserted
--    it skips the booking. It never touches public.bookings, which is
--    deliberate: bookings carries protect_booking_updates and a stack of
--    guard triggers, and a cron job fighting them is how this feature breaks.
--
-- 5) Reuse or direct insert. It inserts into public.notifications and lets
--    trg_push_on_notification fan out, exactly like every other event. No
--    second push path, no second place to keep in step.
--
-- The "no recipients leaves no trace" hole: if a reminder finds no patient
-- user and no provider user, it writes a row into notification_gaps instead
-- of returning silently. Same for an admin event with no admin profile —
-- that is a separate fix, but the table is here for it.
-- =====================================================================

-- 1) Dedupe -----------------------------------------------------------------
create table if not exists public.booking_reminders (
  booking_id uuid        not null references public.bookings(id) on delete cascade,
  kind       text        not null default 'visit_soon',
  sent_at    timestamptz not null default now(),
  primary key (booking_id, kind)
);

alter table public.booking_reminders enable row level security;
-- No policies on purpose: only the definer function and the service role
-- touch this table. Clients have no business reading or writing it.

-- 2) Gap log ----------------------------------------------------------------
create table if not exists public.notification_gaps (
  id         uuid        primary key default gen_random_uuid(),
  event      text        not null,
  booking_id uuid,
  reason     text        not null,
  created_at timestamptz not null default now()
);

alter table public.notification_gaps enable row level security;
-- Read-only for admins; no client writes.
drop policy if exists notification_gaps_admin_read on public.notification_gaps;
create policy notification_gaps_admin_read on public.notification_gaps
  for select to authenticated using (public.is_admin());

-- 3) The job ----------------------------------------------------------------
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
              where r.booking_id = b.id and r.kind = 'visit_soon')
     order by (b.visit_date + b.start_time)
  loop
    -- claim it first: if another run already did, nothing is inserted and we skip
    insert into public.booking_reminders (booking_id, kind)
    values (v_row.id, 'visit_soon')
    on conflict (booking_id, kind) do nothing;
    get diagnostics v_claimed = row_count;
    continue when v_claimed = 0;

    v_start := v_row.starts_at;

    -- provider's auth user id, across the two id spaces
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

revoke all on function public.remind_upcoming_visits() from public, anon, authenticated;

-- 4) The schedule -----------------------------------------------------------
-- Every 5 minutes. If the job is down for a while it catches up only for
-- visits that have not started yet; it never reminds about a past visit.
select cron.schedule('visit-reminder-tick', '*/5 * * * *',
                     $$select public.remind_upcoming_visits()$$);
