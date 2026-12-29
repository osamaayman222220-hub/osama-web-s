-- 20261230_crm_partners_orders_quotes.sql
-- Partners, orders, quotes, governorate, and the money views.
-- Additive only: new tables, new columns with defaults, new permissions, new views.
-- Existing rows are never deleted: the workshop/trader records stay in crm_leads and
-- are marked record_kind = 'partner', with a partner row linked back to them.

/* ---------------- 1. customers vs partners on crm_leads ---------------- */

alter table public.crm_leads add column if not exists record_kind text not null default 'customer';
alter table public.crm_leads drop constraint if exists crm_leads_record_kind_check;
alter table public.crm_leads add constraint crm_leads_record_kind_check
  check (record_kind in ('customer', 'partner'));

alter table public.crm_leads add column if not exists governorate text default 'الشرقية';
create index if not exists idx_crm_leads_record_kind on public.crm_leads (record_kind);
create index if not exists idx_crm_leads_governorate on public.crm_leads (governorate);

/* ---------------- 2. partners ---------------- */

create table if not exists public.crm_partners (
  id               uuid primary key default gen_random_uuid(),
  name             text not null check (length(btrim(name)) >= 2),
  phone            text,
  normalized_phone text,
  email            text,
  type             text not null default 'workshop'
                   check (type in ('workshop', 'parts_trader', 'tow_truck', 'other')),
  governorate      text default 'الشرقية',
  area             text,
  address          text,
  status           text not null default 'prospect'
                   check (status in ('prospect', 'contacted', 'active', 'paused', 'rejected')),
  commission_pct   numeric(5,2) not null default 10
                   check (commission_pct >= 0 and commission_pct <= 100),
  notes            text,
  source           text,
  source_lead_id   uuid references public.crm_leads(id) on delete set null,
  assigned_to      uuid references public.crm_staff(id) on delete set null,
  created_by       uuid references public.crm_staff(id) on delete set null,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  deleted_at       timestamptz,
  deleted_by       uuid references public.crm_staff(id) on delete set null
);

create index if not exists idx_crm_partners_type on public.crm_partners (type);
create index if not exists idx_crm_partners_status on public.crm_partners (status);
create index if not exists idx_crm_partners_governorate on public.crm_partners (governorate);
create index if not exists idx_crm_partners_source_lead on public.crm_partners (source_lead_id);

drop trigger if exists trg_crm_partners_updated_at on public.crm_partners;
create trigger trg_crm_partners_updated_at
  before update on public.crm_partners
  for each row execute function public.crm_set_updated_at();

/* ---------------- 3. orders (a real job) ---------------- */

create table if not exists public.crm_orders (
  id                uuid primary key default gen_random_uuid(),
  order_no          text,
  lead_id           uuid references public.crm_leads(id) on delete set null,
  partner_id        uuid references public.crm_partners(id) on delete set null,
  request_id        uuid references public.crm_lead_requests(id) on delete set null,
  title             text not null check (length(btrim(title)) >= 2),
  description       text,
  amount_charged    numeric(12,2) not null default 0 check (amount_charged >= 0),
  commission_pct    numeric(5,2) not null default 10
                    check (commission_pct >= 0 and commission_pct <= 100),
  commission_amount numeric(12,2) generated always as (round(amount_charged * commission_pct / 100.0, 2)) stored,
  payment_status    text not null default 'unpaid'
                    check (payment_status in ('unpaid', 'partial', 'paid', 'waived')),
  amount_paid       numeric(12,2) not null default 0 check (amount_paid >= 0),
  order_date        date not null default current_date,
  paid_at           timestamptz,
  governorate       text default 'الشرقية',
  notes             text,
  recorded_by       uuid references public.crm_staff(id) on delete set null,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  deleted_at        timestamptz,
  deleted_by        uuid references public.crm_staff(id) on delete set null
);

create index if not exists idx_crm_orders_lead on public.crm_orders (lead_id);
create index if not exists idx_crm_orders_partner on public.crm_orders (partner_id);
create index if not exists idx_crm_orders_date on public.crm_orders (order_date desc);
create index if not exists idx_crm_orders_payment on public.crm_orders (payment_status);

drop trigger if exists trg_crm_orders_updated_at on public.crm_orders;
create trigger trg_crm_orders_updated_at
  before update on public.crm_orders
  for each row execute function public.crm_set_updated_at();

/** Sequential human reference: ORD-0001 */
create or replace function public.crm_order_number()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
begin
  if new.order_no is null or btrim(new.order_no) = '' then
    new.order_no := 'ORD-' || lpad((nextval('public.crm_orders_no_seq'))::text, 4, '0');
  end if;
  return new;
end;
$function$;

create sequence if not exists public.crm_orders_no_seq start 1;

drop trigger if exists trg_crm_orders_number on public.crm_orders;
create trigger trg_crm_orders_number
  before insert on public.crm_orders
  for each row execute function public.crm_order_number();

/* ---------------- 4. quotes ---------------- */

create table if not exists public.crm_quotes (
  id           uuid primary key default gen_random_uuid(),
  quote_no     text,
  lead_id      uuid references public.crm_leads(id) on delete set null,
  partner_id   uuid references public.crm_partners(id) on delete set null,
  title        text not null check (length(btrim(title)) >= 2),
  description  text,
  amount       numeric(12,2) not null default 0 check (amount >= 0),
  valid_until  date,
  status       text not null default 'sent'
               check (status in ('draft', 'sent', 'accepted', 'declined', 'expired')),
  sent_via     text check (sent_via in ('whatsapp', 'email', 'phone', 'in_person', 'other')),
  sent_at      timestamptz,
  decided_at   timestamptz,
  notes        text,
  created_by   uuid references public.crm_staff(id) on delete set null,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  deleted_at   timestamptz,
  deleted_by   uuid references public.crm_staff(id) on delete set null
);

create index if not exists idx_crm_quotes_lead on public.crm_quotes (lead_id);
create index if not exists idx_crm_quotes_status on public.crm_quotes (status);

drop trigger if exists trg_crm_quotes_updated_at on public.crm_quotes;
create trigger trg_crm_quotes_updated_at
  before update on public.crm_quotes
  for each row execute function public.crm_set_updated_at();

create sequence if not exists public.crm_quotes_no_seq start 1;

create or replace function public.crm_quote_number()
returns trigger
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
begin
  if new.quote_no is null or btrim(new.quote_no) = '' then
    new.quote_no := 'QT-' || lpad((nextval('public.crm_quotes_no_seq'))::text, 4, '0');
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_crm_quotes_number on public.crm_quotes;
create trigger trg_crm_quotes_number
  before insert on public.crm_quotes
  for each row execute function public.crm_quote_number();

/* ---------------- 5. permissions ---------------- */

insert into public.crm_permissions (permission_key, module, description_ar, description_en)
select v.key, v.module, v.ar, v.en
from (values
  ('partners.view',   'partners', 'عرض الموردين والشركاء',        'View partners'),
  ('partners.manage', 'partners', 'إضافة وتعديل الموردين والشركاء', 'Manage partners'),
  ('orders.view',     'orders',   'عرض الطلبات المنفذة',           'View orders'),
  ('orders.manage',   'orders',   'تسجيل وتعديل الطلبات',          'Manage orders'),
  ('quotes.manage',   'quotes',   'إنشاء ومتابعة عروض الأسعار',    'Manage quotes'),
  ('reports.money',   'reports',  'تقارير الفلوس والعمولات',        'Money and commission reports')
) as v(key, module, ar, en)
where not exists (select 1 from public.crm_permissions p where p.permission_key = v.key);

insert into public.crm_role_permissions (role_key, permission_key)
select r.role_key, r.permission_key
from (values
  ('super_admin','partners.view'), ('super_admin','partners.manage'), ('super_admin','orders.view'),
  ('super_admin','orders.manage'), ('super_admin','quotes.manage'), ('super_admin','reports.money'),
  ('admin','partners.view'), ('admin','partners.manage'), ('admin','orders.view'),
  ('admin','orders.manage'), ('admin','quotes.manage'), ('admin','reports.money'),
  ('sales_manager','partners.view'), ('sales_manager','partners.manage'), ('sales_manager','orders.view'),
  ('sales_manager','orders.manage'), ('sales_manager','quotes.manage'), ('sales_manager','reports.money'),
  ('cs_manager','partners.view'), ('cs_manager','partners.manage'), ('cs_manager','orders.view'),
  ('cs_manager','orders.manage'), ('cs_manager','quotes.manage'), ('cs_manager','reports.money'),
  ('key_account_manager','partners.view'), ('key_account_manager','orders.view'),
  ('key_account_manager','orders.manage'), ('key_account_manager','quotes.manage'),
  ('key_account_manager','reports.money'),
  ('pr_manager','partners.view'), ('pr_manager','partners.manage'),
  ('sales_employee','partners.view'), ('sales_employee','orders.view'), ('sales_employee','orders.manage'),
  ('sales_employee','quotes.manage'),
  ('followup_agent','partners.view'), ('followup_agent','orders.view'),
  ('customer_support','partners.view'), ('customer_support','orders.view')
) as r(role_key, permission_key)
where exists (select 1 from public.crm_roles ro where ro.role_key = r.role_key)
  and not exists (
    select 1 from public.crm_role_permissions rp
     where rp.role_key = r.role_key and rp.permission_key = r.permission_key
  );

/* ---------------- 6. RLS ---------------- */

alter table public.crm_partners enable row level security;
alter table public.crm_orders enable row level security;
alter table public.crm_quotes enable row level security;

drop policy if exists crm_partners_select on public.crm_partners;
create policy crm_partners_select on public.crm_partners
  for select using (public.crm_is_active_staff());

drop policy if exists crm_partners_write on public.crm_partners;
create policy crm_partners_write on public.crm_partners
  for all using (public.crm_has_permission('partners.manage'))
  with check (public.crm_has_permission('partners.manage'));

drop policy if exists crm_orders_select on public.crm_orders;
create policy crm_orders_select on public.crm_orders
  for select using (public.crm_is_active_staff());

drop policy if exists crm_orders_write on public.crm_orders;
create policy crm_orders_write on public.crm_orders
  for all using (public.crm_has_permission('orders.manage'))
  with check (public.crm_has_permission('orders.manage'));

drop policy if exists crm_quotes_select on public.crm_quotes;
create policy crm_quotes_select on public.crm_quotes
  for select using (public.crm_is_active_staff());

drop policy if exists crm_quotes_write on public.crm_quotes;
create policy crm_quotes_write on public.crm_quotes
  for all using (public.crm_has_permission('quotes.manage'))
  with check (public.crm_has_permission('quotes.manage'));

/* ---------------- 7. move the workshops and traders into partners ---------- */
-- The lead rows stay exactly as they are and are marked record_kind = 'partner';
-- each partner row points back at its lead row, so nothing is lost.

insert into public.crm_partners
  (name, phone, normalized_phone, email, type, area, status, commission_pct, notes,
   source, source_lead_id, assigned_to, created_by, created_at)
select l.name,
       l.phone,
       l.normalized_phone,
       l.email,
       case when l.type in ('workshop', 'parts_trader', 'tow_truck') then l.type else 'other' end,
       l.area,
       case l.stage
         when 'converted' then 'active'
         when 'lost' then 'rejected'
         when 'new_lead' then 'prospect'
         when 'first_contact' then 'contacted'
         when 'interested' then 'contacted'
         when 'negotiation' then 'contacted'
         when 'waiting_for_decision' then 'contacted'
         else 'prospect'
       end,
       10,
       l.notes,
       l.source,
       l.id,
       l.assigned_to,
       l.created_by,
       l.created_at
  from public.crm_leads l
 where l.type <> 'customer'
   and l.record_kind = 'customer'
   and not exists (select 1 from public.crm_partners p where p.source_lead_id = l.id);

update public.crm_leads set record_kind = 'partner' where type <> 'customer' and record_kind = 'customer';

-- Sharqia is the working area: existing records take it where nothing was set.
update public.crm_leads set governorate = 'الشرقية' where governorate is null;
update public.crm_partners set governorate = 'الشرقية' where governorate is null;

/* ---------------- 8. money views ---------------- */

create or replace view public.crm_v_money_summary
with (security_invoker = true) as
select
  date_trunc('month', o.order_date)::date as month,
  count(*)                                as orders,
  sum(o.amount_charged)                   as revenue,
  sum(o.commission_amount)                as commission_earned,
  sum(o.amount_paid)                      as collected,
  sum(case when o.payment_status in ('unpaid', 'partial')
           then greatest(o.amount_charged - o.amount_paid, 0) else 0 end)              as outstanding
from public.crm_orders o
where o.deleted_at is null
group by 1;

create or replace view public.crm_v_partner_volume
with (security_invoker = true) as
select p.id                                as partner_id,
       p.name,
       p.type,
       p.governorate,
       p.commission_pct,
       count(o.id)                         as orders,
       coalesce(sum(o.amount_charged), 0)  as revenue,
       coalesce(sum(o.commission_amount), 0) as commission_earned,
       coalesce(sum(case when o.payment_status in ('unpaid', 'partial')
                         then greatest(o.amount_charged - o.amount_paid, 0) else 0 end), 0) as outstanding
  from public.crm_partners p
  left join public.crm_orders o
    on o.partner_id = p.id and o.deleted_at is null
 where p.deleted_at is null
 group by p.id, p.name, p.type, p.governorate, p.commission_pct;
