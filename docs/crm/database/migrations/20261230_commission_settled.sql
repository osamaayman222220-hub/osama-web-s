alter table public.crm_orders
  add column if not exists commission_settled boolean not null default false,
  add column if not exists commission_settled_at timestamp with time zone;
