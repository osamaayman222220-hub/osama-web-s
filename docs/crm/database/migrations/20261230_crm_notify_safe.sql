create or replace function public.crm_notify_owners(
  p_type text, p_title text, p_message text, p_link text,
  p_exclude_staff uuid default null, p_also_staff uuid default null, p_lead uuid default null
) returns void
language plpgsql security definer set search_path = public as $$
declare r record; who uuid; targets uuid[] := '{}';
begin
  for r in
    select s.id from public.crm_staff s
    where s.is_active and s.role in ('super_admin','admin')
  loop
    if p_exclude_staff is null or r.id <> p_exclude_staff then
      targets := targets || r.id;
    end if;
  end loop;
  if p_also_staff is not null
     and (p_exclude_staff is null or p_also_staff <> p_exclude_staff)
     and not (p_also_staff = any(targets)) then
    targets := targets || p_also_staff;
  end if;

  for i in 1 .. coalesce(array_length(targets, 1), 0) loop
    who := targets[i];
    begin
      update public.crm_notifications n
         set is_read = true, read_at = now()
       where n.recipient_staff_id = who
         and n.type = p_type
         and n.is_read = false
         and coalesce(n.related_lead_id, '00000000-0000-0000-0000-000000000000'::uuid)
             = coalesce(p_lead, '00000000-0000-0000-0000-000000000000'::uuid)
         and n.related_task_id is null;
      insert into public.crm_notifications (recipient_staff_id, type, title, message, link_url, related_lead_id)
      values (who, p_type, p_title, p_message, p_link, p_lead);
    exception when others then
      null;  -- a notification must never block the order, quote or approval it describes
    end;
  end loop;
end $$;
