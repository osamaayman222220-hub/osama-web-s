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

## The five that were extended later

The rule: a caregiver reaches exactly what the permission they were granted covers,
and never the patient's identity, saved payment methods, or account settings.
(There is no saved-payment-method table in the schema today; if one is added it does
not extend.)

| Table | Permission | What it allows |
|---|---|---|
| `booking_messages` | `can_book` **and** `can_view_reports` | reading and writing on a booking. A caregiver who only pays does not read the family's messages. |
| `provider_locations` | `can_view_reports` | watching the nurse's live position during the visit. |
| `medical_supplies_requests` | `can_book` | reading and updating a supplies order. |
| `physio_cases`, `physio_plans`, `physio_sessions`, `physio_exercises`, `physio_exercise_logs`, `physio_case_files` | `can_view_reports`, read only | the clinical record. |
| `recurring_bookings`, `recurring_booking_details`, `recurring_occurrences` | `can_book` | reading the schedule and stopping it. |

## Refund to the payer

`admin_record_refund` now refunds to whoever paid: `payments.paid_by` →
`payments.user_id` → `bookings.patient_id`. The payer is notified, and the patient
gets a copy when they are not the payer. The cap, the duplicate guard and
`refund_owed` are unchanged because they key off the booking, not the payer.

There is deliberately no payer column on `bookings`: the payment knows who paid, and a
booking-level payer would be a second source of truth that can disagree with the money.

`payments.status` allows `pending`, `awaiting_review`, `paid`, `failed`, `refunded`.
Only `paid` counts as money collected, so only `paid` rows identify the payer.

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


## Why the caregiver reads a view and not `bookings`

RLS is row-level, not column-level, and `authenticated` is one role shared by patient,
nurse and caregiver. No column grant can withhold `patient_address` from a caregiver
without also withholding it from the nurse who needs it. So the caregiver has no policy
on `bookings` at all and reads `care_visible_bookings`, which exposes a fixed column
list. The view has `select` granted to `authenticated` and nothing else, so it cannot be
written through, and it carries no foreign key for PostgREST to embed `bookings` into.

The same problem existed in two other places and was fixed the same way:
`recurring_booking_details` (name, phone, address) lost its caregiver policy — the
schedule itself has no personal data, so the caregiver keeps `recurring_bookings` and
`recurring_occurrences`; and `booking_requests` lost its caregiver policy because it
carries `lat`/`lng`, replaced by `care_visible_requests` without coordinates.

**Maintenance rule:** a new column on `bookings` reaches a caregiver only by being added
to the view on purpose. A new table holding an address or a phone gets a view, never a
row policy.
