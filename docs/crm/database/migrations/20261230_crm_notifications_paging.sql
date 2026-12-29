-- In-app notifications for orders, quotes and approvals + a link target, and a
-- quote link on orders so an accepted quote can become an order.
-- Additive: one nullable column on crm_orders, one nullable column on
-- crm_notifications, a wider notification type list, and new functions/triggers.

alter table public.crm_orders
  add column if not exists quote_id uuid references public.crm_quotes(id) on delete set null;

alter table public.crm_notifications
  add column if not exists link_url text;

alter table public.crm_notifications
  drop constraint if exists crm_notifications_type_check;
alter table public.crm_notifications
  add constraint crm_notifications_type_check check (type = any (array[
    'lead_assigned','stage_changed','task_assigned','task_overdue','follow_up_due',
    'system_alert','approval_request',
    'order_new','payment_recorded','quote_new','quote_accepted','quote_declined'
  ]));

create index if not exists idx_crm_orders_quote on public.crm_orders (quote_id);

-- Notify every active owner/manager (super_admin, admin), optionally also one staff member.
create or replace function public.crm_notify_owners(
  p_type text, p_title text, p_message text, p_link text,
  p_exclude_staff uuid default null, p_also_staff uuid default null, p_lead uuid default null
) returns void
language plpgsql security definer set search_path = public as $$
declare r record;
begin
  for r in
    select s.id from public.crm_staff s
    where s.is_active and s.role in ('super_admin','admin')
  loop
    if p_exclude_staff is null or r.id <> p_exclude_staff then
      insert into public.crm_notifications (recipient_staff_id, type, title, message, link_url, related_lead_id)
      values (r.id, p_type, p_title, p_message, p_link, p_lead);
    end if;
  end loop;
  if p_also_staff is not null and (p_exclude_staff is null or p_also_staff <> p_exclude_staff) then
    if not exists (select 1 from public.crm_staff s
                   where s.id = p_also_staff and s.is_active and s.role in ('super_admin','admin')) then
      insert into public.crm_notifications (recipient_staff_id, type, title, message, link_url, related_lead_id)
      values (p_also_staff, p_type, p_title, p_message, p_link, p_lead);
    end if;
  end if;
end $$;

create or replace function public.crm_trg_order_notify() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    perform public.crm_notify_owners('order_new', 'طلب جديد ' || coalesce(new.order_no,''),
      coalesce(new.title,'') || ' — ' || coalesce(new.amount_charged,0)::text || ' ج.م',
      './orders.html', new.recorded_by, new.recorded_by, new.lead_id);
  elsif tg_op = 'UPDATE' then
    if (new.amount_paid is distinct from old.amount_paid and coalesce(new.amount_paid,0) > coalesce(old.amount_paid,0))
       or (new.payment_status is distinct from old.payment_status and new.payment_status = 'paid') then
      perform public.crm_notify_owners('payment_recorded', 'تحصيل على ' || coalesce(new.order_no,''),
        coalesce(new.title,'') || ' — ' || coalesce(new.amount_paid,0)::text || ' ج.م (' || coalesce(new.payment_status,'') || ')',
        './orders.html', new.recorded_by, new.recorded_by, new.lead_id);
    end if;
  end if;
  return new;
end $$;

create or replace function public.crm_trg_quote_notify() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    perform public.crm_notify_owners('quote_new', 'عرض سعر جديد ' || coalesce(new.quote_no,''),
      coalesce(new.title,'') || ' — ' || coalesce(new.amount,0)::text || ' ج.م',
      './orders.html', new.created_by, new.created_by, new.lead_id);
  elsif tg_op = 'UPDATE' and new.status is distinct from old.status then
    if new.status = 'accepted' then
      perform public.crm_notify_owners('quote_accepted', 'اتقبل عرض السعر ' || coalesce(new.quote_no,''),
        coalesce(new.title,'') || ' — ' || coalesce(new.amount,0)::text || ' ج.م',
        './orders.html', null, new.created_by, new.lead_id);
    elsif new.status = 'declined' then
      perform public.crm_notify_owners('quote_declined', 'اترفض عرض السعر ' || coalesce(new.quote_no,''),
        coalesce(new.title,'') || ' — ' || coalesce(new.amount,0)::text || ' ج.م',
        './orders.html', null, new.created_by, new.lead_id);
    end if;
  end if;
  return new;
end $$;

create or replace function public.crm_trg_approval_notify() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' and coalesce(new.status,'pending') = 'pending' then
    perform public.crm_notify_owners('approval_request', 'موافقة مستنية: ' || coalesce(new.title,''),
      coalesce(new.requested_by_name,'') || ' — ' || coalesce(new.amount_egp,0)::text || ' ج.م',
      './approvals.html', new.requested_by, null, new.lead_id);
  end if;
  return new;
end $$;

drop trigger if exists trg_crm_order_notify on public.crm_orders;
create trigger trg_crm_order_notify after insert or update on public.crm_orders
for each row execute function public.crm_trg_order_notify();

drop trigger if exists trg_crm_quote_notify on public.crm_quotes;
create trigger trg_crm_quote_notify after insert or update on public.crm_quotes
for each row execute function public.crm_trg_quote_notify();

drop trigger if exists trg_crm_approval_notify on public.crm_approval_requests;
create trigger trg_crm_approval_notify after insert on public.crm_approval_requests
for each row execute function public.crm_trg_approval_notify();
