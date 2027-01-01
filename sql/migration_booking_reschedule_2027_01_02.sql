-- =====================================================================
-- Rescheduling: the patient or the provider asks for a new time, the other
-- side accepts or refuses, and the booking's date and time change only on
-- accept — never on request.
--
-- One open request per booking is a partial unique index, not a hope.
-- Times are compared in Africa/Cairo, never in the server's timezone.
-- The four-hour cutoff applies to the visit being moved: once it is less
-- than four hours away it is too late to ask.
-- =====================================================================
create table if not exists public.reschedule_requests (
  id              uuid primary key default gen_random_uuid(),
  booking_id      uuid not null references public.bookings(id) on delete cascade,
  requested_by    uuid not null references public.profiles(id) on delete cascade,
  requested_role  text not null check (requested_role in ('patient','provider')),
  old_visit_date  date not null,
  old_start_time  time not null,
  new_visit_date  date not null,
  new_start_time  time not null,
  new_end_time    time,
  reason          text,
  status          text not null default 'pending'
                    check (status in ('pending','accepted','rejected','withdrawn','expired')),
  requested_at    timestamptz not null default now(),
  responded_by    uuid references public.profiles(id),
  responded_at    timestamptz,
  response_note   text
);

create unique index if not exists reschedule_requests_one_open
  on public.reschedule_requests (booking_id) where status = 'pending';
create index if not exists reschedule_requests_booking_idx
  on public.reschedule_requests (booking_id, requested_at desc);

alter table public.reschedule_requests enable row level security;

drop policy if exists reschedule_requests_read_involved on public.reschedule_requests;
create policy reschedule_requests_read_involved on public.reschedule_requests
  for select to authenticated
  using (
    public.is_admin()
    or exists (select 1 from public.bookings b
                where b.id = booking_id
                  and (b.patient_id = auth.uid()
                       or b.nurse_id in (select id from public.nurse_profiles where user_id = auth.uid())
                       or b.physio_id in (select id from public.physiotherapist_profiles where user_id = auth.uid())))
  );
-- No write policies: requests are created and answered only through the
-- functions below.

-- the provider's auth user for a booking --------------------------------
create or replace function public.booking_provider_user(p_booking_id uuid)
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select case when b.provider_type = 'physiotherapist'
              then (select p.user_id from public.physiotherapist_profiles p where p.id = b.physio_id)
              else (select p.user_id from public.nurse_profiles p where p.id = b.nurse_id)
         end
    from public.bookings b where b.id = p_booking_id;
$$;

-- ask for a new time ----------------------------------------------------
create or replace function public.request_reschedule(
  p_booking_id  uuid,
  p_new_date    date,
  p_new_start   time,
  p_reason      text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid       uuid := auth.uid();
  v_booking   record;
  v_provider  uuid;
  v_role      text;
  v_current   timestamptz;
  v_new       timestamptz;
  v_id        uuid;
begin
  if v_uid is null then return jsonb_build_object('ok', false, 'error', 'not_authenticated'); end if;
  if p_new_date is null or p_new_start is null then return jsonb_build_object('ok', false, 'error', 'missing_time'); end if;

  select * into v_booking from public.bookings where id = p_booking_id;
  if not found then return jsonb_build_object('ok', false, 'error', 'booking_not_found'); end if;

  v_provider := public.booking_provider_user(p_booking_id);

  if v_booking.patient_id = v_uid then
    v_role := 'patient';
  elsif v_provider = v_uid then
    v_role := 'provider';
  else
    return jsonb_build_object('ok', false, 'error', 'not_your_booking');
  end if;

  if v_booking.status <> 'accepted' then
    return jsonb_build_object('ok', false, 'error', 'booking_not_reschedulable', 'status', v_booking.status);
  end if;
  if v_booking.archived_at is not null then
    return jsonb_build_object('ok', false, 'error', 'booking_archived');
  end if;

  v_current := (v_booking.visit_date + v_booking.start_time) at time zone 'Africa/Cairo';
  v_new     := (p_new_date + p_new_start) at time zone 'Africa/Cairo';

  if now() > v_current - interval '4 hours' then
    return jsonb_build_object('ok', false, 'error', 'too_late_to_reschedule',
                              'visit_at', v_current, 'cutoff_hours', 4);
  end if;
  if v_new <= now() + interval '4 hours' then
    return jsonb_build_object('ok', false, 'error', 'new_time_too_soon', 'new_visit_at', v_new, 'cutoff_hours', 4);
  end if;
  if v_new = v_current then
    return jsonb_build_object('ok', false, 'error', 'same_time');
  end if;

  if exists (select 1 from public.reschedule_requests r
              where r.booking_id = p_booking_id and r.status = 'pending') then
    return jsonb_build_object('ok', false, 'error', 'request_already_open');
  end if;

  insert into public.reschedule_requests
    (booking_id, requested_by, requested_role, old_visit_date, old_start_time,
     new_visit_date, new_start_time, new_end_time, reason)
  values
    (p_booking_id, v_uid, v_role, v_booking.visit_date, v_booking.start_time,
     p_new_date, p_new_start,
     case when v_booking.end_time is not null
          then (p_new_start + (v_booking.end_time - v_booking.start_time))
          else (p_new_start + make_interval(hours => coalesce(v_booking.duration_hours, 2)::int))
     end,
     nullif(btrim(coalesce(p_reason,'')), ''))
  returning id into v_id;

  return jsonb_build_object('ok', true, 'request_id', v_id, 'status', 'pending', 'requested_role', v_role);
end $$;

-- accept or refuse ------------------------------------------------------
create or replace function public.respond_reschedule(
  p_request_id uuid,
  p_accept     boolean,
  p_note       text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid      uuid := auth.uid();
  v_req      record;
  v_booking  record;
  v_provider uuid;
begin
  if v_uid is null then return jsonb_build_object('ok', false, 'error', 'not_authenticated'); end if;

  select * into v_req from public.reschedule_requests where id = p_request_id for update;
  if not found then return jsonb_build_object('ok', false, 'error', 'request_not_found'); end if;
  if v_req.status <> 'pending' then return jsonb_build_object('ok', false, 'error', 'not_pending'); end if;

  select * into v_booking from public.bookings where id = v_req.booking_id for update;
  if not found then return jsonb_build_object('ok', false, 'error', 'booking_not_found'); end if;

  v_provider := public.booking_provider_user(v_req.booking_id);

  -- only the other side answers
  if v_req.requested_role = 'patient' then
    if v_uid <> v_provider then return jsonb_build_object('ok', false, 'error', 'not_your_request_to_answer'); end if;
  else
    if v_uid <> v_booking.patient_id then return jsonb_build_object('ok', false, 'error', 'not_your_request_to_answer'); end if;
  end if;

  -- a cancelled, started or finished booking cannot be moved, whatever the request says
  if v_booking.status <> 'accepted' then
    update public.reschedule_requests
       set status = 'expired', responded_by = v_uid, responded_at = now(),
           response_note = coalesce(p_note, 'booking is ' || v_booking.status)
     where id = p_request_id;
    return jsonb_build_object('ok', false, 'error', 'booking_not_reschedulable', 'status', v_booking.status);
  end if;

  if not coalesce(p_accept, false) then
    update public.reschedule_requests
       set status = 'rejected', responded_by = v_uid, responded_at = now(), response_note = p_note
     where id = p_request_id;
    return jsonb_build_object('ok', true, 'status', 'rejected');
  end if;

  -- the date and time move here and nowhere else. updated_at is left untouched
  -- on purpose: protect_booking_updates refuses a time change without a status change.
  begin
    update public.bookings
       set visit_date = v_req.new_visit_date,
           start_time = v_req.new_start_time,
           end_time   = v_req.new_end_time
     where id = v_req.booking_id;
  exception when others then
    -- double booking, governorate mismatch and the other guards speak here
    return jsonb_build_object('ok', false, 'error', sqlerrm);
  end;

  update public.reschedule_requests
     set status = 'accepted', responded_by = v_uid, responded_at = now(), response_note = p_note
   where id = p_request_id;

  insert into public.notifications (user_id, title, message, type, link)
  values (case when v_req.requested_role = 'patient' then v_provider else v_booking.patient_id end,
          'تم تأكيد الموعد الجديد',
          format('الزيارة اتنقلت ليوم %s الساعة %s.',
                 to_char(v_req.new_visit_date, 'YYYY-MM-DD'),
                 to_char(v_req.new_start_time, 'HH24:MI')),
          'booking',
          case when v_req.requested_role = 'patient'
               then 'pages/nurse-dashboard.html' else 'pages/patient-dashboard.html' end);

  return jsonb_build_object('ok', true, 'status', 'accepted',
                            'visit_date', v_req.new_visit_date, 'start_time', v_req.new_start_time);
end $$;

-- the requester can take it back ----------------------------------------
create or replace function public.withdraw_reschedule(p_request_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_req record;
begin
  if v_uid is null then return jsonb_build_object('ok', false, 'error', 'not_authenticated'); end if;
  select * into v_req from public.reschedule_requests where id = p_request_id for update;
  if not found then return jsonb_build_object('ok', false, 'error', 'request_not_found'); end if;
  if v_req.requested_by <> v_uid then return jsonb_build_object('ok', false, 'error', 'not_your_request'); end if;
  if v_req.status <> 'pending' then return jsonb_build_object('ok', false, 'error', 'not_pending'); end if;

  update public.reschedule_requests
     set status = 'withdrawn', responded_by = v_uid, responded_at = now(), response_note = 'withdrawn by requester'
   where id = p_request_id;
  return jsonb_build_object('ok', true, 'status', 'withdrawn');
end $$;

revoke all on function public.booking_provider_user(uuid) from public, anon, authenticated;
revoke all on function public.request_reschedule(uuid, date, time, text) from public, anon;
revoke all on function public.respond_reschedule(uuid, boolean, text) from public, anon;
revoke all on function public.withdraw_reschedule(uuid) from public, anon;
grant execute on function public.request_reschedule(uuid, date, time, text) to authenticated;
grant execute on function public.respond_reschedule(uuid, boolean, text) to authenticated;
grant execute on function public.withdraw_reschedule(uuid) to authenticated;
