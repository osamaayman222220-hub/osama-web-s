# The nurse wallet: what the numbers mean

Written for whoever builds the earnings screen. Read this before wiring a field.

## The shape

`nurse_wallets` has **one row per nurse**, keyed by `nurse_id` (which references
`nurse_profiles.id`, not a user id). Every number on it is a running total, not a
per-visit record and not a period:

| Column | Meaning | Who writes it |
|---|---|---|
| `commission_debt` | commission the nurse owes the platform, from cash visits | `record_commission_internal` (cash visit completes), `admin_review_commission_settlement` (settlement approved) |
| `pending_payouts` | money the platform holds and owes the nurse, from transfer visits | `record_commission_internal` (transfer visit completes), `admin_record_nurse_payout` (payout made) |
| `total_paid_payouts` | lifetime paid out | `admin_record_nurse_payout` |
| `total_settled_commissions` | lifetime commission settled | `admin_review_commission_settlement` |
| `total_visits_revenue` | lifetime gross of completed visits | `record_commission_internal` |
| `total_commissions_due` | lifetime commission charged | `record_commission_internal` |
| `balance` | net owed to the nurse: `pending_payouts - commission_debt` | **generated column** — the database computes it, nobody writes it |

Per-visit detail is not in the wallet. It is in `financial_transactions`
(`type = 'platform_commission'`, one row per completed visit) and on the booking itself
(`bookings.nurse_net_amount`). A screen can list visits, but it cannot say which visits a
given payout covered, because nothing records that.

## How money leaves each ledger

**`pending_payouts`** is settled by `admin_record_nurse_payout(nurse_id, amount, method,
receipt_path, notes)`, admin only. It refuses an amount larger than `pending_payouts`,
subtracts it from `pending_payouts`, adds it to `total_paid_payouts`, and writes a
`financial_transactions` row of type `nurse_payout` with status `completed`, the admin,
and `reviewed_at = now()`. It is a lump sum against the balance — there is no per-visit
allocation.

**`commission_debt`** is settled the other way round: the nurse calls
`submit_commission_settlement(amount, method, receipt, notes)`, which writes a
`commission_settlement` row as `pending_review` and reserves that amount against the
debt; an admin approves it, which subtracts from `commission_debt` and adds to
`total_settled_commissions`. A rejection leaves the debt untouched.

## There is no payout date

Nothing in the database stores when a payout is due, promised or scheduled. There is no
date column, no schedule and no function that produces one. The only dates that exist are
in the past: `financial_transactions.created_at` and `reviewed_at` on a `nurse_payout`
row, which say when the money was actually paid.

So the screen must not show a future date, and must not say "قريباً" — that reads as a
promise nobody made. For an unpaid balance it should say plainly that the amount is owed
and has not been paid yet, with no date attached:

> **مستحقاتك: ٢١٢.٥٠ ج.م — لسه ماتدفعتش.**

and, where a payout exists, the real date it was paid. If a promised payout date is ever
wanted, that is a new field and a new commitment, and it is the product owner's decision,
not a display choice.

## `balance` is generated

`balance` is `generated always as (coalesce(pending_payouts, 0) - coalesce(commission_debt, 0)) stored`.
The database computes it on every write, so it is always true and no function has to remember
to update it. Writing it directly is refused (`column "balance" can only be updated to DEFAULT`),
which is the point: there is no writer to forget and no writer to disagree.

Three screens read it as the nurse's net — `nurse-dashboard.html` (~1305),
`physiotherapist-dashboard.html` (~1448), `admin-dashboard.html` (~6008) — and they are
right to. Before this change nothing maintained the column, so those screens showed a
number that never moved; the three rows that carried a value happened to match the formula,
and all 16 wallets are now consistent with it.

`commission_credit` was dropped: no function, page or edge function read it or wrote it.

## The ceiling

`commission_debt` is capped at 500 EGP. It is checked when a **cash booking is created**
(`bookings_cash_debt_ceiling`), because cash confirms immediately and never passes through
an acceptance step. A nurse over the ceiling cannot take a cash visit, and the refusal
names what she owes, what this visit adds, the total, and how far over she is. There is no
admin override, deliberately.
