-- Physio module (applied to Supabase project tfolrgauojmbeofartaq on 2026-12-31).
-- Purely additive: 6 new tables (physio_cases, physio_case_files, physio_plans,
-- physio_sessions, physio_exercises, physio_exercise_logs), their indexes, RLS and
-- policies, plus 2 storage policies on the existing private-docs bucket scoped to
-- the 'case-files' folder prefix.
-- EXCLUDED from the file the Android agent sent: its `create or replace function
-- public.is_admin()` block, which changed search_path from pg_catalog to public on
-- an existing function. Not applied; the live definition is unchanged.
-- رعاية | وحدة العلاج الطبيعي — جداول جديدة (إضافة فقط، بدون أي تغيير على الجداول الموجودة)
-- شغّل الملف مرة واحدة في Supabase → SQL Editor. آمن للتشغيل أكثر من مرة.

-- 1) ملف الحالة
create table if not exists public.physio_cases (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null references public.profiles(id) on delete cascade,
  physio_id uuid references public.profiles(id) on delete set null,
  problem text not null,
  area text,
  symptoms text,
  started_on date,
  status text not null default 'open' check (status in ('open','closed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists physio_cases_patient_idx on public.physio_cases(patient_id);
create index if not exists physio_cases_physio_idx on public.physio_cases(physio_id);

-- 2) مرفقات الحالة (تقارير وأشعة) — الملفات في bucket خاص private-docs
create table if not exists public.physio_case_files (
  id uuid primary key default gen_random_uuid(),
  case_id uuid not null references public.physio_cases(id) on delete cascade,
  storage_path text not null,
  file_name text,
  mime_type text,
  uploaded_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists physio_case_files_case_idx on public.physio_case_files(case_id);

-- 3) خطة العلاج
create table if not exists public.physio_plans (
  id uuid primary key default gen_random_uuid(),
  case_id uuid not null references public.physio_cases(id) on delete cascade,
  physio_id uuid not null references public.profiles(id) on delete cascade,
  goal text,
  initial_assessment text,
  sessions_total int not null default 0,
  duration_weeks int,
  milestones text,
  status text not null default 'active' check (status in ('active','completed')),
  final_summary text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists physio_plans_case_idx on public.physio_plans(case_id);

-- 4) الجلسات
create table if not exists public.physio_sessions (
  id uuid primary key default gen_random_uuid(),
  plan_id uuid not null references public.physio_plans(id) on delete cascade,
  case_id uuid not null references public.physio_cases(id) on delete cascade,
  booking_id uuid references public.bookings(id) on delete set null,
  session_no int not null default 1,
  scheduled_at timestamptz,
  duration_min int,
  status text not null default 'planned' check (status in ('planned','done','cancelled')),
  procedures text,
  physio_notes text,
  patient_response text,
  recommendations text,
  started_at timestamptz,
  ended_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists physio_sessions_plan_idx on public.physio_sessions(plan_id);
create index if not exists physio_sessions_case_idx on public.physio_sessions(case_id);

-- 5) التمارين المنزلية
create table if not exists public.physio_exercises (
  id uuid primary key default gen_random_uuid(),
  plan_id uuid not null references public.physio_plans(id) on delete cascade,
  name text not null,
  description text,
  media_url text,
  sets int,
  reps int,
  duration_min int,
  instructions text,
  sort int not null default 0,
  created_at timestamptz not null default now()
);
create index if not exists physio_exercises_plan_idx on public.physio_exercises(plan_id);

-- 6) متابعة تنفيذ التمارين من المريض
create table if not exists public.physio_exercise_logs (
  id uuid primary key default gen_random_uuid(),
  exercise_id uuid not null references public.physio_exercises(id) on delete cascade,
  patient_id uuid not null references public.profiles(id) on delete cascade,
  done_on date not null default current_date,
  sets_done int,
  reps_done int,
  note text,
  created_at timestamptz not null default now()
);
create index if not exists physio_exercise_logs_ex_idx on public.physio_exercise_logs(exercise_id);

-- ================= RLS =================
alter table public.physio_cases enable row level security;
alter table public.physio_case_files enable row level security;
alter table public.physio_plans enable row level security;
alter table public.physio_sessions enable row level security;
alter table public.physio_exercises enable row level security;
alter table public.physio_exercise_logs enable row level security;

-- ملفات الحالة: المريض صاحبها، والأخصائي المسند له، والأدمن
drop policy if exists physio_cases_read on public.physio_cases;
create policy physio_cases_read on public.physio_cases for select using (
  patient_id = auth.uid() or physio_id = auth.uid() or public.is_admin()
);
drop policy if exists physio_cases_insert on public.physio_cases;
create policy physio_cases_insert on public.physio_cases for insert with check (
  patient_id = auth.uid() or public.is_admin()
);
drop policy if exists physio_cases_update on public.physio_cases;
create policy physio_cases_update on public.physio_cases for update using (
  patient_id = auth.uid() or physio_id = auth.uid() or public.is_admin()
);

-- مرفقات الحالة
drop policy if exists physio_case_files_read on public.physio_case_files;
create policy physio_case_files_read on public.physio_case_files for select using (
  exists (select 1 from public.physio_cases c where c.id = case_id
          and (c.patient_id = auth.uid() or c.physio_id = auth.uid() or public.is_admin()))
);
drop policy if exists physio_case_files_insert on public.physio_case_files;
create policy physio_case_files_insert on public.physio_case_files for insert with check (
  exists (select 1 from public.physio_cases c where c.id = case_id
          and (c.patient_id = auth.uid() or c.physio_id = auth.uid() or public.is_admin()))
);

-- الخطط: الأخصائي صاحبها يكتب، والمريض يقرأ
drop policy if exists physio_plans_read on public.physio_plans;
create policy physio_plans_read on public.physio_plans for select using (
  physio_id = auth.uid()
  or exists (select 1 from public.physio_cases c where c.id = case_id and c.patient_id = auth.uid())
  or public.is_admin()
);
drop policy if exists physio_plans_write on public.physio_plans;
create policy physio_plans_write on public.physio_plans for all using (
  physio_id = auth.uid() or public.is_admin()
) with check (
  physio_id = auth.uid() or public.is_admin()
);

-- الجلسات: الأخصائي يكتب، المريض يقرأ
drop policy if exists physio_sessions_read on public.physio_sessions;
create policy physio_sessions_read on public.physio_sessions for select using (
  exists (select 1 from public.physio_plans p where p.id = plan_id
          and (p.physio_id = auth.uid()
               or exists (select 1 from public.physio_cases c where c.id = p.case_id and c.patient_id = auth.uid())))
  or public.is_admin()
);
drop policy if exists physio_sessions_write on public.physio_sessions;
create policy physio_sessions_write on public.physio_sessions for all using (
  exists (select 1 from public.physio_plans p where p.id = plan_id and (p.physio_id = auth.uid() or public.is_admin()))
) with check (
  exists (select 1 from public.physio_plans p where p.id = plan_id and (p.physio_id = auth.uid() or public.is_admin()))
);

-- التمارين: الأخصائي يكتب، المريض يقرأ
drop policy if exists physio_exercises_read on public.physio_exercises;
create policy physio_exercises_read on public.physio_exercises for select using (
  exists (select 1 from public.physio_plans p where p.id = plan_id
          and (p.physio_id = auth.uid()
               or exists (select 1 from public.physio_cases c where c.id = p.case_id and c.patient_id = auth.uid())))
  or public.is_admin()
);
drop policy if exists physio_exercises_write on public.physio_exercises;
create policy physio_exercises_write on public.physio_exercises for all using (
  exists (select 1 from public.physio_plans p where p.id = plan_id and (p.physio_id = auth.uid() or public.is_admin()))
) with check (
  exists (select 1 from public.physio_plans p where p.id = plan_id and (p.physio_id = auth.uid() or public.is_admin()))
);

-- سجل التمارين: المريض يكتب لنفسه ويقرأ، والأخصائي يقرأ
drop policy if exists physio_exercise_logs_read on public.physio_exercise_logs;
create policy physio_exercise_logs_read on public.physio_exercise_logs for select using (
  patient_id = auth.uid()
  or exists (select 1 from public.physio_exercises e
             join public.physio_plans p on p.id = e.plan_id
             where e.id = exercise_id and p.physio_id = auth.uid())
  or public.is_admin()
);
drop policy if exists physio_exercise_logs_insert on public.physio_exercise_logs;
create policy physio_exercise_logs_insert on public.physio_exercise_logs for insert with check (
  patient_id = auth.uid()
);

-- Storage: ملفات الحالة في bucket خاص private-docs تحت مسار case-files/<case_id>/...
-- (لو الـ bucket موجود بالفعل، السياسات دي بتكمّله؛ لو مش موجود اعمله bucket خاص بالاسم private-docs)
drop policy if exists physio_storage_read on storage.objects;
create policy physio_storage_read on storage.objects for select using (
  bucket_id = 'private-docs' and (storage.foldername(name))[1] = 'case-files'
  and exists (
    select 1 from public.physio_cases c
    where c.id::text = (storage.foldername(name))[2]
      and (c.patient_id = auth.uid() or c.physio_id = auth.uid() or public.is_admin())
  )
);
drop policy if exists physio_storage_write on storage.objects;
create policy physio_storage_write on storage.objects for insert with check (
  bucket_id = 'private-docs' and (storage.foldername(name))[1] = 'case-files'
  and exists (
    select 1 from public.physio_cases c
    where c.id::text = (storage.foldername(name))[2]
      and (c.patient_id = auth.uid() or c.physio_id = auth.uid() or public.is_admin())
  )
);
