# Family accounts and care plans: what a caregiver may reach

Applied 2027-01-01. Migrations `migration_care_links_2027_01_01.sql` and
`migration_care_plans_2027_01_01.sql`.

## How access is extended

Nothing existing was dropped or rewritten. Each table gets one extra permissive
policy, so the original clauses keep working exactly as they were. The caregiver
policy for a booking goes through `care_can_view_booking(booking_id)`, which requires
all four:

1. an active link between the caller and that patient,
2. the link to be accepted (`accepted_at` not null),
3. `visit_date` not earlier than the day the link was activated,
4. the booking not hidden from that caregiver in `care_hidden_bookings`.

The app agent's original file used `patient_id = any(care_patient_ids())` directly,
which granted every historical visit and ignored the hidden-booking table entirely.
`care_hidden_bookings` existed but nothing read it.

## Gets the caregiver, and how

| Table | Permission | Gate |
|---|---|---|
| `bookings` (select) | any active link | `care_can_view_booking` |
| `visit_reports` (select) | `can_view_reports` | `care_can_view_reports` |
| `booking_requests` (select) | `can_book` | active link, from the link date on |
| `care_plans`, `care_plan_visits` (select) | any active link | `care_patient_ids()` |

## Does not get it, and why

| Table | Why not |
|---|---|
| `booking_request_details` | the address and patient phone. The caregiver sees the request row (status, price, time), never the details table. |
| `profiles` | account settings. The caregiver's patient list comes from `care_patients()` (name, phone, city only). |
| `user_national_ids` | admin only, untouched. |
| `payments`, `financial_transactions` | a caregiver sees only money they paid (`user_id = auth.uid()`). The patient's payment history is not theirs. |
| `bookings` (update) | cancelling a visit is the patient's act or a function call, not a caregiver edit. |
| `absence_reports` | reporting a no-show is the patient's own report, not something a caregiver files for them. |
| `reviews` (insert) | a review is the patient's voice. |
| `support_tickets`, `notifications`, `push_tokens`, `deletion_requests`, `loyalty_transactions`, `promo_code_redemptions`, `app_errors` | personal to the account holder. |

## Not decided yet

`booking_messages`, `provider_locations`, `medical_supplies_requests`,
`physio_cases`/`physio_plans`/`physio_sessions`/`physio_exercise_logs`, and
`recurring_bookings` are untouched. Each is a product decision, not a mechanical
extension: who may speak to the provider, who may watch the nurse's live position,
who may order supplies, who may read the clinical record, and who may cancel a
standing schedule.

## Limits enforced in the database

- 3 active caregivers per patient, 3 active patients per caregiver
  (`care_links_guard`, with advisory locks so two simultaneous accepts cannot both pass).
- A caregiver accepting an invite can change `status` and `accepted_at` and nothing
  else. Permissions are the patient's to grant.
- An admin-created link must carry `created_by_admin = true`, `created_by = the admin`,
  and an `admin_note` of at least 10 characters (a table check, not an app check).
  Every admin insert or update on the link writes an `admin_audit_logs` row.

## Care plans: the money rules

- A plan is created `draft` with `paid_total = 0`. `activate_care_plan` (admin only,
  after the payment is verified) writes `paid_total` and `payer_id`. Until then the
  materialiser ignores it, so an unpaid plan produces no visits.
- Refunds round **down** to the piaster. The remainder stays with the platform. Rounding
  up could push the total refund above what was paid, and the refund function would then
  refuse a number the patient had already been told.
- `cancel_care_plan` computes `refund_due` and stores it; it does not move money.
  `admin_record_plan_refund` pays it, with the same guards as `admin_record_refund`:
  a ceiling at `paid_total`, and no second refund of the same amount within 10 minutes.
- The materialiser passes the patient explicitly (`create_booking_request_as`) because
  it runs from pg_cron with no JWT. Failures are written to `care_plan_visits.last_error`
  and retried, then marked `missed` after three attempts.
