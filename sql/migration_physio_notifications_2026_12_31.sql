-- رعاية | إشعارات وحدة العلاج الطبيعي
-- إضافة فقط: دوال و triggers على جداول physio_* الجديدة. مفيش أي تغيير على جداول موجودة.
-- شغّله بعد physio_module.sql. آمن للتشغيل أكثر من مرة.

-- 1) خطة علاج جديدة → إشعار للمريض
create or replace function public.notify_physio_plan_new()
returns trigger language plpgsql security definer set search_path = public as $$
declare pid uuid;
begin
  select c.patient_id into pid from public.physio_cases c where c.id = new.case_id;
  if pid is null then return new; end if;
  insert into public.notifications (user_id, title, message, type, link, is_read, created_at)
  values (pid, 'خطة علاج جديدة', 'الأخصائي جهّز خطة العلاج بتاعتك. افتح ملف العلاج الطبيعي تشوفها.',
          'physio_plan', 'physio', false, now());
  return new;
end $$;

-- 2) خطة اكتملت → إشعار للمريض
create or replace function public.notify_physio_plan_done()
returns trigger language plpgsql security definer set search_path = public as $$
declare pid uuid;
begin
  if new.status = 'completed' and coalesce(old.status, '') <> 'completed' then
    select c.patient_id into pid from public.physio_cases c where c.id = new.case_id;
    if pid is not null then
      insert into public.notifications (user_id, title, message, type, link, is_read, created_at)
      values (pid, 'خطة العلاج اكتملت', 'الأخصائي قفل خطة العلاج وكتب الملخص النهائي.',
              'physio_plan', 'physio', false, now());
    end if;
  end if;
  return new;
end $$;

-- 3) جلسة جديدة → إشعار للمريض
create or replace function public.notify_physio_session_new()
returns trigger language plpgsql security definer set search_path = public as $$
declare pid uuid; when_txt text;
begin
  select c.patient_id into pid from public.physio_cases c where c.id = new.case_id;
  if pid is null then return new; end if;
  when_txt := coalesce(to_char(new.scheduled_at, 'YYYY-MM-DD HH24:MI'), 'بدون موعد محدد');
  insert into public.notifications (user_id, title, message, type, link, is_read, created_at)
  values (pid, 'جلسة علاج طبيعي', 'جلسة رقم ' || new.session_no || ' — ' || when_txt,
          'physio_session', 'physio', false, now());
  return new;
end $$;

-- 4) تقرير جلسة اتم → إشعار للمريض
create or replace function public.notify_physio_session_done()
returns trigger language plpgsql security definer set search_path = public as $$
declare pid uuid;
begin
  if new.status = 'done' and coalesce(old.status, '') <> 'done' then
    select c.patient_id into pid from public.physio_cases c where c.id = new.case_id;
    if pid is not null then
      insert into public.notifications (user_id, title, message, type, link, is_read, created_at)
      values (pid, 'تقرير الجلسة جاهز', 'الأخصائي سجّل ملاحظات الجلسة والتوصيات الجديدة.',
              'physio_session', 'physio', false, now());
    end if;
  end if;
  return new;
end $$;

-- 5) تمرين منزلي جديد → إشعار للمريض
create or replace function public.notify_physio_exercise_new()
returns trigger language plpgsql security definer set search_path = public as $$
declare pid uuid;
begin
  select c.patient_id into pid
  from public.physio_plans p join public.physio_cases c on c.id = p.case_id
  where p.id = new.plan_id;
  if pid is null then return new; end if;
  insert into public.notifications (user_id, title, message, type, link, is_read, created_at)
  values (pid, 'تمرين منزلي جديد', 'الأخصائي أضاف تمرين: ' || new.name, 'physio_exercise', 'physio', false, now());
  return new;
end $$;

-- 6) حالة اتسندت لأخصائي → إشعار للأخصائي
create or replace function public.notify_physio_case_assigned()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.physio_id is not null and (tg_op = 'INSERT' or old.physio_id is distinct from new.physio_id) then
    insert into public.notifications (user_id, title, message, type, link, is_read, created_at)
    values (new.physio_id, 'حالة جديدة', 'اتسندت لك حالة علاج طبيعي: ' || new.problem,
            'physio_case', 'physio', false, now());
  end if;
  return new;
end $$;

-- ربط الـ triggers
drop trigger if exists trg_physio_plan_new on public.physio_plans;
create trigger trg_physio_plan_new after insert on public.physio_plans
for each row execute function public.notify_physio_plan_new();

drop trigger if exists trg_physio_plan_done on public.physio_plans;
create trigger trg_physio_plan_done after update on public.physio_plans
for each row execute function public.notify_physio_plan_done();

drop trigger if exists trg_physio_session_new on public.physio_sessions;
create trigger trg_physio_session_new after insert on public.physio_sessions
for each row execute function public.notify_physio_session_new();

drop trigger if exists trg_physio_session_done on public.physio_sessions;
create trigger trg_physio_session_done after update on public.physio_sessions
for each row execute function public.notify_physio_session_done();

drop trigger if exists trg_physio_exercise_new on public.physio_exercises;
create trigger trg_physio_exercise_new after insert on public.physio_exercises
for each row execute function public.notify_physio_exercise_new();

drop trigger if exists trg_physio_case_assigned on public.physio_cases;
create trigger trg_physio_case_assigned after insert or update on public.physio_cases
for each row execute function public.notify_physio_case_assigned();
