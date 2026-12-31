-- رعاية | جدول المدفوعات
-- إضافة فقط: جدول جديد + سياسات RLS. مفيش أي تغيير على أي جدول أو عمود موجود.
-- شغّله مرة واحدة في Supabase → SQL Editor. آمن للتشغيل أكثر من مرة.

create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid references public.bookings(id) on delete set null,
  user_id uuid not null references public.profiles(id) on delete cascade,
  provider_id uuid references public.profiles(id) on delete set null,
  amount numeric(10,2) not null default 0,
  commission numeric(10,2) not null default 0,
  vat numeric(10,2) not null default 0,
  method text not null default 'cash' check (method in ('cash','card','vodafone_cash','instapay')),
  status text not null default 'pending'
    check (status in ('pending','awaiting_review','paid','failed','refunded')),
  reference text,
  gateway text,
  gateway_ref text,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists payments_user_idx on public.payments(user_id);
create index if not exists payments_booking_idx on public.payments(booking_id);
create index if not exists payments_provider_idx on public.payments(provider_id);

alter table public.payments enable row level security;

-- المريض: يشوف ويسجل مدفوعاته هو بس
drop policy if exists payments_select_own on public.payments;
create policy payments_select_own on public.payments for select using (
  user_id = auth.uid()
  or provider_id = auth.uid()
  or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin')
);
drop policy if exists payments_insert_own on public.payments;
create policy payments_insert_own on public.payments for insert with check (
  user_id = auth.uid()
  or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin')
);
drop policy if exists payments_update_admin on public.payments;
create policy payments_update_admin on public.payments for update using (
  exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin')
) with check (
  exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin')
);
