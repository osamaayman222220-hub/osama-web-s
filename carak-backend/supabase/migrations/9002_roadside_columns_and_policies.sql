-- Companion migration (mine, not part of the original 0001-0013 set).
-- The roadside page submits user_id / provider_id / request_number / governorate / phone /
-- problem_description, and reads provider_profiles through provider_id. The live table was
-- created earlier with customer_id / assigned_provider_id and none of those columns, which is
-- why 0005's three roadside policies could not be created.
-- Nothing is dropped and no row is rewritten: the old columns stay and a trigger keeps both
-- shapes in step.

alter table public.roadside_requests
  add column if not exists user_id uuid,
  add column if not exists provider_id uuid,
  add column if not exists request_number text,
  add column if not exists governorate text,
  add column if not exists phone text,
  add column if not exists problem_description text,
  add column if not exists rating integer;

-- the customer is the signed-in user; keeps the NOT NULL customer_id satisfied for new rows
alter table public.roadside_requests alter column customer_id set default auth.uid();

update public.roadside_requests set user_id = customer_id where user_id is null;
update public.roadside_requests set provider_id = assigned_provider_id where provider_id is null;

create or replace function public.carak_roadside_sync_ids() returns trigger
language plpgsql as $$
begin
  new.user_id := coalesce(new.user_id, new.customer_id);
  new.customer_id := coalesce(new.customer_id, new.user_id);
  new.provider_id := coalesce(new.provider_id, new.assigned_provider_id);
  new.assigned_provider_id := coalesce(new.assigned_provider_id, new.provider_id);
  return new;
end $$;

drop trigger if exists trg_roadside_sync_ids on public.roadside_requests;
create trigger trg_roadside_sync_ids before insert or update on public.roadside_requests
for each row execute function public.carak_roadside_sync_ids();

-- the three policies 0005 could not apply
drop policy if exists "Users and providers read roadside" on public.roadside_requests;
create policy "Users and providers read roadside" on public.roadside_requests
for select using (
  user_id = auth.uid()
  or exists (select 1 from public.provider_profiles p where p.id = provider_id and p.user_id = auth.uid())
);

drop policy if exists "Users create roadside request" on public.roadside_requests;
create policy "Users create roadside request" on public.roadside_requests
for insert with check (user_id = auth.uid());

drop policy if exists "Providers or owner update roadside" on public.roadside_requests;
create policy "Providers or owner update roadside" on public.roadside_requests
for update using (
  user_id = auth.uid()
  or exists (select 1 from public.provider_profiles p where p.id = provider_id and p.user_id = auth.uid())
);

-- RLS policies do not grant table privileges; the signed-in role needs them explicitly.
grant select, insert, update on public.roadside_requests to authenticated;

-- The page's service types (tow_truck, car_transport, emergency) were not in the old check.
alter table public.roadside_requests drop constraint if exists roadside_requests_service_type_check;
alter table public.roadside_requests add constraint roadside_requests_service_type_check check (
  service_type = any (array['towing','mechanic','tire_change','battery_jump','fuel_delivery','other',
                            'tow_truck','car_transport','emergency'])
);
