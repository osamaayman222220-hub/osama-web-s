-- ════════════════════════════════════════════════════════════════════════════
-- رعاية | تقارير الأخطاء (app_errors)
-- إضافة فقط. الجدول بيستقبل أخطاء التطبيق من المستخدمين المسجلين بس.
--
-- الحمايات:
--   • الإدخال للمسجلين بس، والصف لازم يكون صاحبه هو المستخدم نفسه (RLS).
--   • anon مالوش أي صلاحية: لا قراءة ولا كتابة — لا بالسياسة ولا بالـ grant.
--   • القراءة للإدارة بس.
--   • أطوال كل الحقول النصية محدودة في الجدول نفسه (check)، مش بس في التطبيق.
--
-- سياسة الاحتفاظ: 90 يومًا. تقارير الأخطاء مالهاش نهاية طبيعية، فبنتحذف
-- بالعمر: purge_old_app_errors() يوميًا (cron: purge-app-errors).
-- ════════════════════════════════════════════════════════════════════════════

create table if not exists public.app_errors (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.profiles(id) on delete set null,
  kind text not null default 'handled',
  message text not null,
  stack text,
  screen text,
  app_version text,
  platform text,
  created_at timestamptz not null default now(),
  constraint app_errors_message_len check (length(message) <= 500),
  constraint app_errors_stack_len check (stack is null or length(stack) <= 3000),
  constraint app_errors_screen_len check (screen is null or length(screen) <= 120),
  constraint app_errors_kind_len check (length(kind) <= 40),
  constraint app_errors_version_len check (app_version is null or length(app_version) <= 40),
  constraint app_errors_platform_len check (platform is null or length(platform) <= 40)
);
create index if not exists app_errors_created_idx on public.app_errors (created_at desc);
create index if not exists app_errors_screen_idx on public.app_errors (screen, created_at desc);

alter table public.app_errors enable row level security;

-- المستخدم بيكتب صفه هو بس. مفيش كتابة مجهولة (anon) خالص.
drop policy if exists app_errors_insert on public.app_errors;
create policy app_errors_insert on public.app_errors for insert to authenticated
  with check (user_id = auth.uid());

-- القراءة للإدارة بس.
drop policy if exists app_errors_read on public.app_errors;
create policy app_errors_read on public.app_errors for select to authenticated
  using (public.is_admin());

-- anon مالوش أي صلاحية على الجدول ده: المفتاح العام موجود جوه الـ APK.
revoke all on public.app_errors from anon;
revoke all on public.app_errors from public;

-- ───────────────────────── سياسة الاحتفاظ: 90 يومًا ─────────────────────────
create or replace function public.purge_old_app_errors()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_deleted integer;
begin
  delete from public.app_errors where created_at < now() - interval '90 days';
  get diagnostics v_deleted = row_count;
  return v_deleted;
end;
$$;

revoke all on function public.purge_old_app_errors() from public, anon, authenticated;

select cron.unschedule(jobid) from cron.job where jobname = 'purge-app-errors';
select cron.schedule('purge-app-errors', '23 4 * * *', 'select public.purge_old_app_errors();');
