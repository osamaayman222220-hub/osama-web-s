-- payments: a non-admin payment row must point at his own booking and carry
-- exactly that booking's total. No booking, no row. Admin/service-role untouched.
drop policy if exists payments_insert_own on public.payments;
create policy payments_insert_own on public.payments for insert to authenticated with check (
  public.is_admin()
  or (
    user_id = auth.uid()
    and status = 'pending'
    and commission = 0
    and vat = 0
    and booking_id is not null
    and exists (
      select 1 from public.bookings b
      where b.id = payments.booking_id
        and b.patient_id = auth.uid()
        and (payments.provider_id is null or payments.provider_id in (b.nurse_id, b.physio_id))
        and payments.amount = coalesce(b.total_price, b.price)
    )
  )
);
