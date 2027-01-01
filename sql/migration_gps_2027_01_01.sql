-- رعاية | مواقع الزيارة (GPS)
-- إضافة فقط: أعمدة جديدة على bookings + جدول لتتبع موقع الكادر. مفيش أي تغيير على أعمدة موجودة.

alter table public.bookings add column if not exists patient_lat double precision;
alter table public.bookings add column if not exists patient_lng double precision;
alter table public.bookings add column if not exists visit_started_at timestamptz;
alter table public.bookings add column if not exists visit_started_lat double precision;
alter table public.bookings add column if not exists visit_started_lng double precision;
alter table public.bookings add column if not exists visit_completed_at timestamptz;
alter table public.bookings add column if not exists visit_completed_lat double precision;
alter table public.bookings add column if not exists visit_completed_lng double precision;

-- تتبع مباشر لموقع الكادر أثناء الزيارة
create table if not exists public.provider_locations (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references public.bookings(id) on delete cascade,
  provider_id uuid not null references public.profiles(id) on delete cascade,
  lat double precision not null,
  lng double precision not null,
  accuracy_m double precision,
  recorded_at timestamptz not null default now()
);
create index if not exists provider_locations_booking_idx on public.provider_locations(booking_id, recorded_at desc);

alter table public.provider_locations enable row level security;

-- الكادر يكتب موقعه هو، والمريض صاحب الحجز يقرا، والإدارة تقرا الكل
drop policy if exists provider_locations_read on public.provider_locations;
create policy provider_locations_read on public.provider_locations for select using (
  provider_id = auth.uid()
  or exists (select 1 from public.bookings b where b.id = booking_id and b.patient_id = auth.uid())
  or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin')
);
drop policy if exists provider_locations_insert on public.provider_locations;
create policy provider_locations_insert on public.provider_locations for insert with check (
  provider_id = auth.uid()
);

-- تقرير الزيارة: مين جه، إمتى، عمل إيه
create table if not exists public.visit_reports (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references public.bookings(id) on delete cascade,
  provider_id uuid not null references public.profiles(id) on delete cascade,
  tasks text,
  notes text,
  patient_condition text,
  created_at timestamptz not null default now()
);
create unique index if not exists visit_reports_booking_idx on public.visit_reports(booking_id);

alter table public.visit_reports enable row level security;

drop policy if exists visit_reports_read on public.visit_reports;
create policy visit_reports_read on public.visit_reports for select using (
  provider_id = auth.uid()
  or exists (select 1 from public.bookings b where b.id = booking_id and b.patient_id = auth.uid())
  or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin')
);
drop policy if exists visit_reports_write on public.visit_reports;
create policy visit_reports_write on public.visit_reports for insert with check (
  provider_id = auth.uid()
);
