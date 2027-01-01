# Refund admin screen — what it sends and what it shows

The mechanism is `public.admin_record_refund`. Nothing in the dashboard calls it yet, so
until a screen exists the only way to refund is SQL.

## Before the button: what the screen reads

For the booking, the screen needs three numbers and a flag:

- `paid_total` — sum of `financial_transactions` rows for the booking with
  `type = 'patient_payment'` and `status in ('approved','completed')`. If that is zero and
  the booking's `payment_status` is `paid` or `approved`, use `bookings.total_price`.
- `refunded_total` — sum of rows with `type in ('refund','patient_refund')` and
  `status in ('approved','completed','pending_review')`.
- `remaining` — `paid_total - refunded_total`. This is what the "refund the rest" button
  should prefill. Never prefill `paid_total` on a booking that has already been refunded.
- `bookings.refund_owed` — true means money is still owed on this booking. It goes false
  by itself when the refunds reach `paid_total`.

## The call

`POST /rest/v1/rpc/admin_record_refund`

| Field | Required | Notes |
|---|---|---|
| `p_booking_id` | yes | the booking being refunded |
| `p_amount` | yes | positive, and not more than `remaining` |
| `p_method` | no | how the money went back: `cash`, `instapay`, `vodafone_cash` |
| `p_reason` | no | goes to the audit log and the booking note, not to the patient |
| `p_receipt_path` | no | storage path if a transfer receipt was uploaded |

It returns:

```
{ "success": true, "transaction_id": "...", "amount": 100,
  "paid_total": 250, "refunded_total": 100, "refund_owed": true }
```

## What to display back

- After a partial refund: "تم استرداد 100 من 250 — متبقي 150". `refund_owed` stays true.
- After the last refund: "تم استرداد 250 من 250" and `refund_owed` false. Show that no
  further refund is possible.
- Show `refunded_total` on the booking card always, so an admin can see history without
  opening the ledger.

## Rules the screen must respect

- Disable the button while the call is in flight. A second press within 10 minutes with
  the same amount is refused as `duplicate_refund`, and a second full refund is refused
  as `refund_exceeds_paid` — but the screen should not rely on that as the only guard.
- Ask for the amount. There is no "refund everything" default, by decision.

## Errors to translate, not dump raw

| Code | Meaning |
|---|---|
| `no_payment_to_refund` | nothing was collected on this booking |
| `refund_exceeds_paid` | amount is more than what is left to refund |
| `duplicate_refund` | the same amount was recorded in the last 10 minutes |
| `invalid_amount` | zero, negative or missing |
| `not_allowed` | the caller is not an admin |
| `booking_not_found` | wrong id |

## Where the money is recorded

`financial_transactions`, one row per refund, `type = 'refund'`, `status = 'approved'`.
`nurse_wallets` is not touched by a refund; a refund does not reverse a nurse's commission.
If a refund should also cancel a commission, that is a separate decision and is not built.
