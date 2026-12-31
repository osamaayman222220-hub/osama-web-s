-- payments: tighten what a non-admin may insert, and keep updated_at honest.
-- Only touches the new payments table.

-- 1) Coerce the fields a patient must not control. Service-role and SQL-editor
--    writes (auth.uid() is null) pass through untouched.
create or replace function public.payments_force_pending()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.is_admin() then
    new.status     := 'pending';
    new.commission := 0;
    new.vat        := 0;
  end if;
  return new;
end $$;

drop trigger if exists trg_payments_force_pending on public.payments;
create trigger trg_payments_force_pending before insert on public.payments
for each row execute function public.payments_force_pending();

-- 2) Insert policy: own row, pending, no commission/vat, and the booking (if any)
--    must be the caller's own, with the provider taken from that booking.
drop policy if exists payments_insert_own on public.payments;
create policy payments_insert_own on public.payments for insert to authenticated with check (
  public.is_admin()
  or (
    user_id = auth.uid()
    and status = 'pending'
    and commission = 0
    and vat = 0
    and (
      (booking_id is null and provider_id is null)
      or (
        booking_id is not null
        and exists (
          select 1 from public.bookings b
          where b.id = payments.booking_id
            and b.patient_id = auth.uid()
            and (payments.provider_id is null
                 or payments.provider_id in (b.nurse_id, b.physio_id))
        )
      )
    )
  )
);

-- 3) updated_at
create or replace function public.payments_touch_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end $$;

drop trigger if exists trg_payments_touch on public.payments;
create trigger trg_payments_touch before update on public.payments
for each row execute function public.payments_touch_updated_at();
