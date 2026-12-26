-- ============================================================================
-- CARAK CRM — Key accounts flag (2026-12-26)
-- Additive: one new column on crm_leads, its index, and nothing else.
-- Existing rows are not rewritten; the column defaults to false for them.
-- Idempotent: safe to run more than once.
-- ============================================================================

alter table public.crm_leads
  add column if not exists is_key_account boolean not null default false;

comment on column public.crm_leads.is_key_account is
  'عميل كبير: يظهر في تبويب كبير العملاء وبشارة على صفه وصفحته';

create index if not exists crm_leads_key_account_idx
  on public.crm_leads (is_key_account)
  where is_key_account;

-- Lets the UI flip the flag through the normal RLS-checked update path
-- (policy crm_leads_update_scoped + leads.edit). No new policy is needed.
