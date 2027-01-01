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
| `balance` | **nothing. See "dead columns" below.** | nobody |
| `commission_credit` | **nothing. See "dead columns" below.** | nobody |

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

## Dead columns — read this before wiring a screen

**`commission_credit`** is written by nothing and read by nothing: no function body
mentions it, and no page or edge function selects it. It is safe to drop whenever someone
wants to tidy the table.

**`balance`** is a trap, and it is currently a live bug. No function in the database
maintains it — not one body mentions it. But three screens read it as the nurse's net:

- `docs/pages/nurse-dashboard.html` line ~1305: `const net = Number(wallet?.balance || 0)`
- `docs/pages/physiotherapist-dashboard.html` line ~1448: the same
- `docs/pages/admin-dashboard.html` line ~6008: the same

`getNurseWallet()` in `docs/js/supabase.js` selects `*` and its fallback object even
includes `balance: 0.00`, so the field always arrives. Three wallet rows carry a non-zero
`balance` from older data; every other nurse sees zero. Either the field is maintained
and given a definition, or those three screens move to `pending_payouts` and
`commission_debt` and the column is dropped. Until one of those happens, a nurse is
looking at a number nothing updates.

## The ceiling

`commission_debt` is capped at 500 EGP. It is checked when a **cash booking is created**
(`bookings_cash_debt_ceiling`), because cash confirms immediately and never passes through
an acceptance step. A nurse over the ceiling cannot take a cash visit, and the refusal
names what she owes, what this visit adds, the total, and how far over she is. There is no
admin override, deliberately.
