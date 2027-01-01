-- ════════════════════════════════════════════════════════════════════════════
-- حذف الحساب (account deletion)
-- بيضيف: جدول deletion_requests + دالة request_account_deletion()
-- ملاحظة مهمة: الدالة دي بتقفل الحساب وبتنظف البيانات الشخصية، لكنها مش بتقدر
-- تحذف سجل الدخول من auth.users لأن ده محتاج service_role. الطلب بيتسجل في
-- deletion_requests وفريق التشغيل بيكمّل حذف سجل المصادقة من لوحة Supabase.
-- الكلام ده مكتوب للمستخدم في شاشة حذف الحساب وفي صفحة الموقع.
-- ════════════════════════════════════════════════════════════════════════════

create table if not exists public.deletion_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,
  full_name text,
  phone text,
  role text,
  reason text,
  status text not null default 'pending',
  requested_at timestamptz not null default now(),
  processed_at timestamptz,
  processed_by uuid
);

create index if not exists deletion_requests_status_idx
  on public.deletion_requests (status, requested_at desc);

alter table public.deletion_requests enable row level security;

drop policy if exists deletion_requests_self_read on public.deletion_requests;
create policy deletion_requests_self_read on public.deletion_requests
  for select using (auth.uid() = user_id);

-- مفيش policy للكتابة: الصفوف بتتكتب من الدالة بس (security definer).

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

  -- 1) بنسجل الطلب قبل ما نمسح أي حاجة، عشان يفضل أثر للحذف.
  insert into public.deletion_requests (user_id, full_name, phone, role, reason)
  values (v_uid, v_profile.full_name, v_profile.phone, v_profile.role, p_reason);

  -- 2) الحجوزات الجاية بتتلغي (المريض أو الممرض/الأخصائي).
  update public.bookings
     set status = 'cancelled',
         updated_at = now()
   where status in ('pending', 'accepted')
     and visit_date >= current_date
     and (patient_id = v_uid or nurse_id = v_uid);

  -- 3) رموز الإشعارات بتتمسح.
  delete from public.push_tokens where user_id = v_uid;

  -- 4) البيانات الشخصية بتتمسح. الإيميل مش بيقدر يكون null (not null في المخطط)،
  --    فبيتحول لعنوان غير قابل للاستخدام بدل ما يفضل إيميل حقيقي.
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

-- للمراجعة من لوحة الإدارة (service_role) أو من SQL مباشرة:
--   select * from public.deletion_requests where status = 'pending' order by requested_at;
