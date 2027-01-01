# Batch 1 admin ops: what these functions trust, and why

Applied 2027-01-01. Migration: `migration_batch1_admin_ops_2027_01_01.sql`.

## Commission is a derived reservation, not a stored one

Nothing is written to `nurse_wallets` when a booking is accepted. `commission_debt`
only moves when a visit is completed (`record_booking_commission`,
`record_visit_commission`). The reservation the 500 EGP ceiling is checked against is
computed on the fly in `protect_booking_updates` from bookings with
`status in ('accepted','in_progress')` and `commission_recorded = false`.

So reassigning or cancelling a booking releases the old nurse's reservation and charges
the new nurse's automatically, because the number is read from `bookings.nurse_id`.
There is no amount to subtract by hand, and writing one would corrupt the wallet.
`reassign_booking` instead re-runs the 500 EGP check against the new nurse
(`provider_debt_limit`) before moving the booking.

## No-shows live in `absence_reports`, not `provider_events`

`absence_reports` already had the table, the RLS policies and
`trg_enforce_absence_rules` (patient of the booking only, booking must be `accepted`,
report only 90 minutes after the visit start). `provider_events` records
accepted / cancelled_after_accept / reassigned / completed for reputation only. It does
not carry a `no_show` kind.

`record_provider_no_show` is a thin wrapper that inserts into `absence_reports`, with
clean refusal codes in front of the trigger.

Reputation counts only admin-confirmed reports:
`provider_confirmed_no_show_count` counts rows where `admin_action is not null` and
`<> 'dismissed'`. A patient's raw report counts for nothing until an admin acts.

## Booking fields these functions touch

- `bookings.nurse_id` and `absence_reports.nurse_id` reference `nurse_profiles.id`,
  never a user id. Every function here maps the user id first.
- `reassign_booking` flips `nurse_id`, `provider_type` and `physio_id` in one statement
  and leaves `updated_at` alone: `protect_booking_updates` rejects an `updated_at`
  change while the status stays the same.
- Admin assignment and reassignment respect the negotiated price
  (`carenest.fixed_price`), so an admin does not silently revert a request to the list
  price.
- A nurse who cancels after accepting is not offered the same visit again on the
  re-created request (a `withdrawn` offer row excludes them from the matcher).

## Refusal codes returned to the app

`not_authenticated`, `not_allowed`, `not_your_booking`, `reason_required`,
`booking_not_found`, `request_not_found`, `details_missing`, `service_not_found`,
`cannot_cancel_<status>`, `cannot_reassign_<status>`, `request_<status>`,
`provider_not_available`, `provider_debt_limit`, `booking_not_accepted`,
`too_early_to_report`, `not_a_nurse_booking`, `price_below_minimum`.

No penalty for a cancellation or a no-show is decided here.
