-- =====================================================================
-- Patient refund requests: a claim that an admin can refuse without any
-- money moving. Nothing here auto-approves, and approval does not write
-- money itself — it calls the existing admin_record_refund(), which
-- already checks that the refund cannot exceed what was paid and that the
-- same amount is not recorded twice inside ten minutes.
--
-- One open request per booking is a partial unique index, not a hope.
-- =====================================================================
create table if not exists public.refund_requests (
  id                       uuid primary key default gen_random_uuid(),
  booking_id               uuid not null references public.bookings(id) on delete cascade,
  patient_id               uuid not null references public.profiles(id) on delete cascade,
  amount                   numeric(12,2) not null check (amount > 0),
  reason                   text not null check (length(btrim(reason)) between 3 and 1000),
  status                   text not null default 'pending'
                             check (status in ('pending','approved','rejected','withdrawn')),
  requested_at             timestamptz not null default now(),
  decided_by               uuid references public.profiles(id),
  decided_at               timestamptz,
  decision_note            text,
  financial_transaction_id uuid references public.financial_transactions(id)
);

create unique index if not exists refund_requests_one_open
  on public.refund_requests (booking_id) where status = 'pending';
create index if not exists refund_requests_patient_idx
  on public.refund_requests (patient_id, requested_at desc);

alter table public.refund_requests enable row level security;

drop policy if exists refund_requests_read_own on public.refund_requests;
create policy refund_requests_read_own on public.refund_requests
  for select to authenticated
  using (patient_id = auth.uid() or public.is_admin());
-- No insert/update/delete policies: requests are made and decided only
-- through the functions below, so no client can move a status directly.

-- how much has actually been paid and refunded on a booking -------------
create or replace function public.booking_paid_and_refunded(p_booking_id uuid)
returns table (paid numeric, refunded numeric)
language sql
stable
security definer
set search_path = public
as $$
  select
    coalesce((select sum(f.amount) from public.financial_transactions f
               where f.booking_id = p_booking_id and f.type = 'patient_payment'
                 and f.status in ('approved','completed')), 0)
      + case when coalesce((select sum(f.amount) from public.financial_transactions f
                             where f.booking_id = p_booking_id and f.type = 'patient_payment'
                               and f.status in ('approved','completed')), 0) = 0
               and (select b.payment_status from public.bookings b where b.id = p_booking_id)
                   in ('paid','approved')
             then coalesce((select b.total_price from public.bookings b where b.id = p_booking_id), 0)
             else 0 end,
    coalesce((select sum(f.amount) from public.financial_transactions f
               where f.booking_id = p_booking_id
                 and f.type in ('refund','patient_refund')
                 and f.status in ('approved','completed','pending_review')), 0);
$$;

-- the patient asks ------------------------------------------------------
create or replace function public.request_refund(
  p_booking_id uuid,
  p_amount     numeric,
  p_reason     text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid      uuid := auth.uid();
  v_booking  record;
  v_paid     numeric;
  v_refunded numeric;
  v_id       uuid;
begin
  if v_uid is null then return jsonb_build_object('ok', false, 'error', 'not_authenticated'); end if;
  if p_amount is null or p_amount <= 0 then return jsonb_build_object('ok', false, 'error', 'invalid_amount'); end if;
  if p_reason is null or length(btrim(p_reason)) < 3 then return jsonb_build_object('ok', false, 'error', 'reason_required'); end if;

  select * into v_booking from public.bookings where id = p_booking_id;
  if not found then return jsonb_build_object('ok', false, 'error', 'booking_not_found'); end if;
  if v_booking.patient_id <> v_uid then return jsonb_build_object('ok', false, 'error', 'not_your_booking'); end if;
  if v_booking.archived_at is not null then return jsonb_build_object('ok', false, 'error', 'booking_archived'); end if;

  select paid, refunded into v_paid, v_refunded from public.booking_paid_and_refunded(p_booking_id);
  if v_paid <= 0 then return jsonb_build_object('ok', false, 'error', 'no_payment_to_refund'); end if;
  if p_amount > v_paid - v_refunded + 0.009 then
    return jsonb_build_object('ok', false, 'error', 'amount_exceeds_paid',
                              'paid', v_paid, 'refunded', v_refunded);
  end if;

  if exists (select 1 from public.refund_requests r
              where r.booking_id = p_booking_id and r.status = 'pending') then
    return jsonb_build_object('ok', false, 'error', 'request_already_open');
  end if;

  insert into public.refund_requests (booking_id, patient_id, amount, reason)
  values (p_booking_id, v_uid, round(p_amount, 2), btrim(p_reason))
  returning id into v_id;

  return jsonb_build_object('ok', true, 'request_id', v_id, 'status', 'pending');
end $$;

-- the patient withdraws -------------------------------------------------
create or replace function public.withdraw_refund(p_request_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_row record;
begin
  if v_uid is null then return jsonb_build_object('ok', false, 'error', 'not_authenticated'); end if;

  select * into v_row from public.refund_requests where id = p_request_id for update;
  if not found then return jsonb_build_object('ok', false, 'error', 'request_not_found'); end if;
  if v_row.patient_id <> v_uid then return jsonb_build_object('ok', false, 'error', 'not_your_request'); end if;
  if v_row.status <> 'pending' then return jsonb_build_object('ok', false, 'error', 'not_pending'); end if;

  update public.refund_requests
     set status = 'withdrawn', decided_by = v_uid, decided_at = now(), decision_note = 'withdrawn by patient'
   where id = p_request_id;

  return jsonb_build_object('ok', true, 'status', 'withdrawn');
end $$;

-- the admin decides -----------------------------------------------------
create or replace function public.admin_decide_refund(
  p_request_id uuid,
  p_decision   text,
  p_note       text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid    uuid := auth.uid();
  v_row    record;
  v_result jsonb;
  v_tx     uuid;
begin
  if v_uid is null then return jsonb_build_object('ok', false, 'error', 'not_authenticated'); end if;
  if not public.is_admin() then return jsonb_build_object('ok', false, 'error', 'not_allowed'); end if;
  if p_decision not in ('approve','reject') then return jsonb_build_object('ok', false, 'error', 'invalid_decision'); end if;

  select * into v_row from public.refund_requests where id = p_request_id for update;
  if not found then return jsonb_build_object('ok', false, 'error', 'request_not_found'); end if;
  if v_row.status <> 'pending' then return jsonb_build_object('ok', false, 'error', 'not_pending'); end if;

  if p_decision = 'reject' then
    update public.refund_requests
       set status = 'rejected', decided_by = v_uid, decided_at = now(), decision_note = p_note
     where id = p_request_id;
    return jsonb_build_object('ok', true, 'status', 'rejected');
  end if;

  -- approval moves money only through the function that already guards it
  begin
    v_result := public.admin_record_refund(v_row.booking_id, v_row.amount, null, v_row.reason, null);
  exception when others then
    return jsonb_build_object('ok', false, 'error', sqlerrm);
  end;

  if not coalesce((v_result->>'success')::boolean, false) then
    return jsonb_build_object('ok', false, 'error', coalesce(v_result->>'error', 'refund_failed'));
  end if;

  v_tx := nullif(v_result->>'transaction_id','')::uuid;

  update public.refund_requests
     set status = 'approved', decided_by = v_uid, decided_at = now(),
         decision_note = p_note, financial_transaction_id = v_tx
   where id = p_request_id;

  return jsonb_build_object('ok', true, 'status', 'approved', 'transaction_id', v_tx);
end $$;

revoke all on function public.booking_paid_and_refunded(uuid)      from public, anon, authenticated;
revoke all on function public.request_refund(uuid, numeric, text)  from public, anon;
revoke all on function public.withdraw_refund(uuid)                from public, anon;
revoke all on function public.admin_decide_refund(uuid, text, text) from public, anon;
grant execute on function public.request_refund(uuid, numeric, text)  to authenticated;
grant execute on function public.withdraw_refund(uuid)                to authenticated;
grant execute on function public.admin_decide_refund(uuid, text, text) to authenticated;
