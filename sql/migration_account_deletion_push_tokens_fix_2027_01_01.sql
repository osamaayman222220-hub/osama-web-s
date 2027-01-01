-- The shipped function deletes from public.push_tokens, a table that does not
-- exist in this project (no push/device token table exists at all), so every
-- call raised 42P01 and the whole deletion rolled back. Guard it so it works now
-- and still cleans tokens if that table is added later.
create or replace function public.request_account_deletion(p_reason text default null)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.profiles%rowtype;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;

  select * into v_profile from public.profiles where id = v_uid;
  if not found then
    raise exception 'profile_not_found';
  end if;

  insert into public.deletion_requests (user_id, full_name, phone, role, reason)
  values (v_uid, v_profile.full_name, v_profile.phone, v_profile.role, p_reason);

  update public.bookings
     set status = 'cancelled',
         updated_at = now()
   where status in ('pending', 'accepted')
     and visit_date >= current_date
     and (patient_id = v_uid or nurse_id = v_uid);

  if to_regclass('public.push_tokens') is not null then
    execute 'delete from public.push_tokens where user_id = $1' using v_uid;
  end if;

  update public.profiles
     set full_name = 'حساب محذوف',
         email = 'deleted+' || v_uid::text || '@reaya.invalid',
         phone = null,
         address = null,
         avatar_url = null,
         updated_at = now()
   where id = v_uid;
end;
$$;

revoke all on function public.request_account_deletion(text) from public;
revoke all on function public.request_account_deletion(text) from anon;
grant execute on function public.request_account_deletion(text) to authenticated;
