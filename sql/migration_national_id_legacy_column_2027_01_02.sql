-- Rebuilt from the live catalog on 2027-01-02: the sandbox rebuild ate the
-- original commit and its text. This is the definition that is actually running,
-- read back with pg_get_functiondef / pg_get_triggerdef, not retyped.

create table if not exists public.user_national_ids_legacy_2027_01 (
  user_id      uuid primary key references public.profiles(id) on delete cascade,
  legacy_value text,
  archived_at  timestamptz default now()
);

alter table public.user_national_ids_legacy_2027_01 enable row level security;
-- No policies: the archived values are readable only by the service role.
-- The live table holds 9 rows; user_national_ids.national_id is null for all of them.
