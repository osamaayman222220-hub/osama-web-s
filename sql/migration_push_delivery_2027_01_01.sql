-- Push delivery plumbing: deliveries (idempotency), send log, pg_net trigger.
-- Push delivery infrastructure.
create table if not exists public.push_deliveries (
  notification_id uuid primary key references public.notifications(id) on delete cascade,
  user_id uuid,
  status text not null default 'queued',
  attempts integer not null default 0,
  last_error text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists push_deliveries_status_idx on public.push_deliveries (status, created_at desc);

create table if not exists public.push_send_log (
  id bigserial primary key,
  notification_id uuid,
  user_id uuid,
  token text,
  ok boolean not null,
  http_status integer,
  error_code text,
  error_message text,
  created_at timestamptz not null default now()
);
create index if not exists push_send_log_notification_idx on public.push_send_log (notification_id, created_at desc);

alter table public.push_deliveries enable row level security;
alter table public.push_send_log enable row level security;
revoke all on public.push_deliveries from anon, authenticated;
revoke all on public.push_send_log from anon, authenticated;

create extension if not exists pg_net;

-- Store the public anon key in Vault so the trigger does not hardcode it.
select vault.create_secret('eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InRmb2xyZ2F1b2ptYmVvZmFydGFxIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTIyMzg1NzgsImV4cCI6MjEwNzgxNDU3OH0.yUYbsR7Sf_2TzvugC8s_PCzwwvT_Amn7YA3yMPtoJdU', 'reaya_anon_key', 'public anon key used by the push trigger');

create or replace function public.push_on_notification()
returns trigger
language plpgsql
security definer
set search_path = public, net
as $$
declare
  v_anon text;
begin
  insert into public.push_deliveries (notification_id, user_id)
  values (new.id, new.user_id)
  on conflict (notification_id) do nothing;
  if not found then
    return new;
  end if;

  select decrypted_secret into v_anon
    from vault.decrypted_secrets where name = 'reaya_anon_key' limit 1;

  perform net.http_post(
    url := 'https://tfolrgauojmbeofartaq.supabase.co/functions/v1/send-push',
    body := jsonb_build_object('notification_id', new.id),
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'apikey', coalesce(v_anon, ''),
      'Authorization', 'Bearer ' || coalesce(v_anon, '')
    ),
    timeout_milliseconds := 5000
  );
  return new;
end $$;

drop trigger if exists trg_push_on_notification on public.notifications;
create trigger trg_push_on_notification
after insert on public.notifications
for each row execute function public.push_on_notification();
