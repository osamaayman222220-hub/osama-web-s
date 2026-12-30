# Database grants applied for the public site

## 2026-12-30 — anonymous visitors could not read products or categories

The storefront queries failed with `permission denied for function carak_admin_role`
(Postgres 42501). The read policies call `public.get_admin_role()`, which calls
`private.carak_admin_role(uuid)` — a SECURITY DEFINER function that returns the caller's
own admin role, and NULL when the caller is not signed in or asks about another user.

Applied (single statement, nothing else changed):

```sql
grant execute on function private.carak_admin_role(uuid) to anon;
```

`authenticated` already had EXECUTE. No policy, table privilege or function body was modified.
Verified afterwards with the publishable key: `categories` and `services` return rows;
`products` returns an empty set because the table has no rows yet.
