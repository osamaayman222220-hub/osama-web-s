-- Activities can hang off a partner as well as a customer.
-- Applied live on 2026-12-30; kept here so the schema is reproducible.
-- Additive only: one new nullable column, one relaxed NOT NULL, one index.

alter table public.crm_activities
  add column if not exists partner_id uuid references public.crm_partners(id) on delete set null;

alter table public.crm_activities
  alter column lead_id drop not null;

create index if not exists idx_crm_activities_partner on public.crm_activities (partner_id);
