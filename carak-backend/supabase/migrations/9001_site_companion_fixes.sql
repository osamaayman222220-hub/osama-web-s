-- Companion fixes written for this project (not part of the original 0001-0013 set).
-- Both are additive and exist because the live database already had these tables
-- before the original migrations ran, so their create-table statements were skipped.

-- 1. Provider trust stats the storefront and product pages read.
alter table public.provider_profiles
  add column if not exists rating_avg numeric(3,2) not null default 0,
  add column if not exists completed_orders_count integer not null default 0,
  add column if not exists cancelled_orders_count integer not null default 0;

-- 2. The contact form inserts a ticket without a number; give the column a default.
create sequence if not exists public.support_ticket_seq start 1000;
alter table public.support_tickets
  alter column ticket_number set default ('CARAK-' || lpad(nextval('public.support_ticket_seq')::text, 5, '0'));
