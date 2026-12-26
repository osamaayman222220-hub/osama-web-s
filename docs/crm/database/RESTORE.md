# CRM backup and restore

Two things are exported, and they answer different questions.

## 1. Full JSON backup (every table)

CRM → 💾 النسخ الاحتياطي → «تصدير نسخة كاملة» downloads one JSON file:

```json
{
  "schema_version": "1.x",
  "created_at": "2026-12-27T...",
  "row_counts": { "crm_leads": 56, "crm_audit_logs": 129, ... },
  "checksum_sha256": "…",
  "data": { "crm_leads": [ … ], "crm_staff": [ … ], … }
}
```

It covers all sixteen CRM tables, in this order (the order matters when restoring,
because of foreign keys):

| # | table | what it holds |
|---|-------|----------------|
| 1 | crm_roles | role catalogue |
| 2 | crm_permissions | permission catalogue |
| 3 | crm_role_permissions | which role may do what |
| 4 | crm_staff | employees (accounts, role, code, manager) |
| 5 | crm_staff_permissions | per-person extra grants |
| 6 | crm_leads | customers |
| 7 | crm_stage_history | every stage move |
| 8 | crm_activities | calls, messages, follow-ups |
| 9 | crm_tasks | tasks and reminders |
| 10 | crm_lead_requests | customer orders/requests |
| 11 | crm_approval_requests | manager approvals |
| 12 | crm_notifications | bell notifications |
| 13 | crm_staff_targets | monthly targets |
| 14 | crm_settings | CRM settings (idle timeout, theme, …) |
| 15 | crm_backup_snapshots | the backup log itself |
| 16 | crm_audit_logs | audit trail |

Each table is read 1000 rows at a time, so nothing is silently cut off. Views
(`crm_v_*`) are computed and are not exported.

## 2. Restoring

### Option A — the built-in restore (safe, additive)

`crm_restore_backup_full(p_backup jsonb)` inserts rows that are **missing** and
never deletes or overwrites anything. Run it in the Supabase SQL editor:

```sql
select public.crm_restore_backup_full(
  '<paste the whole JSON file here>'::jsonb
);
```

It returns a per-table count of inserted rows, for example
`{"restored": {"crm_leads": 0, "crm_settings": 1, …}}`.

Use this to bring back deleted rows, or to seed a fresh project. Because it never
overwrites, it cannot undo an unwanted edit — use Option B for that.

### Option B — a clean rebuild (destructive, for a lost project)

1. Create the new Supabase project and run every file in
   `docs/crm/database/migrations/` in filename order. This creates the schema.
2. Paste the backup JSON into a temporary table so it can be read per table:

   ```sql
   create temporary table _backup as
   select '<paste the whole JSON here>'::jsonb as doc;
   ```

3. Load each table in the order of the list above, for example:

   ```sql
   insert into public.crm_roles
   select * from json_populate_recordset(
     null::public.crm_roles,
     (select doc->'data'->'crm_roles' from _backup)::json
   );
   ```

   Repeat for each table, in order. Skip a table whose array is empty.
4. Compare `select count(*)` per table against `row_counts` in the backup file.
5. Sign in with a Super Admin account and check one customer, the staff list, and
   the dashboard totals.

### What a backup does not contain

- Auth accounts (emails, passwords) live in Supabase Auth, not in these tables.
  After a rebuild, each employee needs their account recreated and linked
  (إدارة الموظفين → تعديل, or «كلمة المرور» to reset).
- Storage files, if any are added later.
- The project's API keys and edge functions.

## One caveat today

The export runs with the signed-in user's own permissions, and notifications are
row-level protected (`recipient_staff_id = me`). So `crm_notifications` in the
file holds **the exporting user's** notifications, not everyone's. Everything else
(leads, staff, activities, audit logs, approvals, settings) is exported in full for
a Super Admin. A `crm_backup_table()` function that reads any table as the owner
would close this gap; until then, export from the Super Admin account and treat
other people's notifications as not covered.

## Automatic check

The backup page writes an entry to `crm_backup_snapshots` every time an export
runs, with the row counts and checksum, so you can see when the last good backup
was taken.
