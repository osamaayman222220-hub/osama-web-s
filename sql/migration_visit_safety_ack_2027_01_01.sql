-- ═══════════════════════════════════════════════════════════════════════════
--  رعاية — أمان الزيارة: زر الطوارئ، والتحقق من الوصول
--  إضافي بحت: جدولين جديدين ودالتين. مفيش تغيير على أي جدول موجود.
--
--  القرارات اللي الملف ده بيترجمها، وليه:
--
--  1) زر الطوارئ لازم يوصل لإنسان. أسرع طريق مضمون هو مكالمة (الإسعاف 123،
--     وخط رعاية). التنبيه في التطبيق بيتسجل وبيوصل للإدارة، بس مش بيوعد بحد
--     صاحي في أي وقت — وعد من غير أساس أسوأ من مفيش وعد.
--  2) التنبيه بياخد مكانها والحجز ووقته، عشان اللي يستجيب مايسألهاش حاجة.
--  3) الشبكة بتقطع. التنبيه بيتحفظ على الجهاز لو الإرسال فشل، وبيتبعت لما ترجع،
--     والوقت المسجل هو وقت الضغط مش وقت الإرسال.
--  4) التحقق من الوصول بيسجّل، ومابيمنعش. ممرضة واقفة على الباب وواقفة مكانها
--     لازم تقدر تبدأ الزيارة وتقول السبب.
--
--  تعديلات على نسخة مطوّر التطبيق (اتطبقت في نفس الميجريشن ده):
--
--  أ) raise_emergency كان بيبني نص الإشعار بـ format('%.5f, %.5f'). الدالة
--     format() في Postgres مابتاخدش محددات أرقام عشرية (مفيش %.5f)، فكانت
--     بترمي استثناء، والإشعار في نفس المعاملة، فالتنبيه كان بيترجع بالكامل
--     ويضيع في أي حالة فيها إحداثيات — يعني في الحالة الطبيعية. اتصلح.
--  ب) لو الحجز المذكور اتشال (حذف حساب بيمسح حجوزاته) الـ FK كان بيرمي
--     استثناء، فالتنبيه اللي اتبعت من طابور الأوفلاين كان يضيع. دلوقتي التنبيه
--     بيتسجل من غير ربط، ومعرّف الحجز المعلّق بيتكتب في الملاحظة.
--  ج) أي فشل في صف إشعار (وtrg_push_on_notification بيكتب في push_deliveries
--     وينادي net.http_post) كان بيرجّع المعاملة كلها ويمسح التنبيه. إشعارات
--     الإدارة بقت في بلوك مستقل مع exception.
--  د) record_arrival مكانش بيتأكد إن اللي بيسجّل هو الكادر المسؤول عن الحجز،
--     وكان بيرجّع patient_id لأي مستخدم مسجّل يعرف معرّف الحجز. اتقفل.
--  هـ) تسجيل الوصول فيه موقع شخص: حذف بعد ٩٠ يوم (زي provider_locations).
-- ═══════════════════════════════════════════════════════════════════════════

-- ─────────────────────────── 1) تنبيهات الطوارئ ───────────────────────────
create table if not exists public.emergency_alerts (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid references public.bookings(id) on delete set null,
  nurse_user_id uuid not null references public.profiles(id) on delete cascade,
  patient_id uuid references public.profiles(id) on delete set null,
  lat double precision,
  lng double precision,
  accuracy_m double precision,
  -- وقت الضغط على الزر. ممكن يكون أقدم من created_at لو التنبيه اتبعت بعد كده.
  raised_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  note text,
  status text not null default 'open' check (status in ('open', 'acknowledged', 'resolved', 'false_alarm')),
  acknowledged_at timestamptz,
  acknowledged_by uuid references public.profiles(id) on delete set null,
  ack_note text
);
create index if not exists emergency_alerts_open_idx on public.emergency_alerts (status, created_at desc);
create index if not exists emergency_alerts_nurse_idx on public.emergency_alerts (nurse_user_id, created_at desc);

alter table public.emergency_alerts enable row level security;

drop policy if exists emergency_alerts_own on public.emergency_alerts;
create policy emergency_alerts_own on public.emergency_alerts for select to authenticated
  using (nurse_user_id = auth.uid() or public.is_admin());

drop policy if exists emergency_alerts_insert_own on public.emergency_alerts;
create policy emergency_alerts_insert_own on public.emergency_alerts for insert to authenticated
  with check (nurse_user_id = auth.uid() and status = 'open');

drop policy if exists emergency_alerts_admin_update on public.emergency_alerts;
create policy emergency_alerts_admin_update on public.emergency_alerts for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

revoke all on public.emergency_alerts from anon;
grant select, insert on public.emergency_alerts to authenticated;

-- ────────────────────────── 2) التحقق من الوصول ──────────────────────────
create table if not exists public.booking_arrival_checks (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references public.bookings(id) on delete cascade,
  nurse_user_id uuid not null references public.profiles(id) on delete cascade,
  lat double precision,
  lng double precision,
  distance_m int,
  within_radius boolean not null default true,
  reason text,
  created_at timestamptz not null default now()
);
create index if not exists arrival_checks_booking_idx on public.booking_arrival_checks (booking_id);
create index if not exists arrival_checks_outside_idx on public.booking_arrival_checks (created_at desc)
  where within_radius = false;

alter table public.booking_arrival_checks enable row level security;

drop policy if exists arrival_checks_own on public.booking_arrival_checks;
create policy arrival_checks_own on public.booking_arrival_checks for select to authenticated
  using (nurse_user_id = auth.uid() or public.is_admin());

drop policy if exists arrival_checks_insert_own on public.booking_arrival_checks;
create policy arrival_checks_insert_own on public.booking_arrival_checks for insert to authenticated
  with check (nurse_user_id = auth.uid());

revoke all on public.booking_arrival_checks from anon;
grant select, insert on public.booking_arrival_checks to authenticated;

-- ─────────────────────── 3) رفع تنبيه طوارئ ───────────────────────
-- بترجع {ok, id} ومش بترمي استثناء: تنبيه طوارئ بيرمي خطأ أسوأ من تنبيه
-- محفوظ على الجهاز، والممرضة مش هتعرف تفرّق.
create or replace function public.raise_emergency(
  p_booking_id uuid,
  p_lat double precision default null,
  p_lng double precision default null,
  p_accuracy_m double precision default null,
  p_note text default null,
  p_raised_at timestamptz default null
) returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
  v_patient uuid;
  v_booking uuid;
  v_note text;
  v_place text;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'not_authenticated');
  end if;

  -- الحجز ممكن يكون اتشال (حذف حساب بيمسح حجوزاته) والحجز لسه في طابور الجهاز.
  -- في الحالتين التنبيه بيتسجل؛ اللي بيتغير هو الربط بس.
  if p_booking_id is not null then
    select b.id, b.patient_id into v_booking, v_patient
      from public.bookings b where b.id = p_booking_id;
  end if;

  v_note := left(coalesce(p_note, ''), 500);
  if p_booking_id is not null and v_booking is null then
    v_note := left(v_note || ' [حجز غير موجود: ' || p_booking_id || ']', 500);
  end if;

  insert into public.emergency_alerts (
    booking_id, nurse_user_id, patient_id, lat, lng, accuracy_m, raised_at, note
  ) values (
    v_booking, v_uid, v_patient, p_lat, p_lng, p_accuracy_m,
    least(coalesce(p_raised_at, now()), now()), v_note
  ) returning id into v_id;

  -- مكان تقريبي بنص، عشان اللي بيقرا الإشعار يعرف هو فين من غير ما يفتح خريطة.
  v_place := case
    when p_lat is null or p_lng is null then 'من غير موقع'
    -- format() في Postgres بتفهم %s و%I و%L بس، مفيش %.5f.
    else round(p_lat::numeric, 5)::text || ', ' || round(p_lng::numeric, 5)::text
  end;

  -- الإشعارات في بلوك مستقل: لو أي إشعار أو الـ push فشل، التنبيه يفضل محفوظ.
  begin
    insert into public.notifications (user_id, title, message, type, link)
    select a.id,
           '🚨 تنبيه طوارئ من كادر',
           'الكادر ضغط زر الطوارئ على زيارة. الموقع: ' || v_place ||
             '. افتح سجل الطوارئ فورًا.',
           'emergency',
           '/pages/admin-dashboard.html'
      from public.profiles a
     where a.role = 'admin';
  exception when others then
    null;
  end;

  return jsonb_build_object('ok', true, 'id', v_id);
end;
$$;

revoke all on function public.raise_emergency(uuid, double precision, double precision, double precision, text, timestamptz) from public, anon;
grant execute on function public.raise_emergency(uuid, double precision, double precision, double precision, text, timestamptz) to authenticated;

-- ─────────────────── 4) تسجيل الوصول (أو عدمه) ───────────────────
create or replace function public.record_arrival(
  p_booking_id uuid,
  p_lat double precision default null,
  p_lng double precision default null,
  p_distance_m int default null,
  p_within boolean default true,
  p_reason text default null
) returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
  v_booking uuid;
  v_mine boolean;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'not_authenticated');
  end if;
  if p_booking_id is null then
    return jsonb_build_object('ok', false, 'error', 'booking_required');
  end if;

  -- الكادر المسؤول بس هو اللي بيسجّل وصوله. الحجز اللي مش موجود بيرجع خطأ في
  -- الحقول، مش استثناء، عشان التطبيق يعرف يتعامل معاه.
  select b.id,
         exists (select 1 from public.nurse_profiles np
                  where np.id = b.nurse_id and np.user_id = v_uid)
         or exists (select 1 from public.physiotherapist_profiles pp
                     where pp.id = b.physio_id and pp.user_id = v_uid)
         or public.is_admin()
    into v_booking, v_mine
    from public.bookings b where b.id = p_booking_id;

  if v_booking is null then
    return jsonb_build_object('ok', false, 'error', 'booking_not_found');
  end if;
  if not coalesce(v_mine, false) then
    return jsonb_build_object('ok', false, 'error', 'not_your_booking');
  end if;

  insert into public.booking_arrival_checks (
    booking_id, nurse_user_id, lat, lng, distance_m, within_radius, reason
  ) values (
    v_booking, v_uid, p_lat, p_lng, p_distance_m, coalesce(p_within, true),
    left(coalesce(p_reason, ''), 500)
  ) returning id into v_id;

  -- بره النطاق: بنبلّغ الإدارة، وبنسجّل السبب لو الكادر كتبه.
  if coalesce(p_within, true) = false then
    begin
      insert into public.notifications (user_id, title, message, type, link)
      select a.id,
             'زيارة بدأت بعيد عن العنوان',
             format('المسافة بين الكادر والعنوان حوالي %s متر.', coalesce(p_distance_m, 0)) ||
               case when coalesce(p_reason, '') = '' then ' (من غير سبب مكتوب)'
                    else ' السبب: ' || p_reason end,
             'arrival_mismatch',
             '/pages/admin-dashboard.html'
        from public.profiles a
       where a.role = 'admin';
    exception when others then
      null;
    end;
  end if;

  return jsonb_build_object('ok', true, 'id', v_id);
end;
$$;

revoke all on function public.record_arrival(uuid, double precision, double precision, int, boolean, text) from public, anon;
grant execute on function public.record_arrival(uuid, double precision, double precision, int, boolean, text) to authenticated;

-- ─────────────────── 5) تأكيد إن الإدارة شافت التنبيه ───────────────────
-- من غير الخطوة دي، التنبيه بيتسجل ويفضل في الجدول ومحدش عارف مين شافه.
-- العمودين إضافة على نفس الجدول الجديد، والملف كله يتشغل تاني بأمان.
alter table public.emergency_alerts add column if not exists acknowledged_at timestamptz;
alter table public.emergency_alerts add column if not exists acknowledged_by uuid
  references public.profiles(id) on delete set null;

create index if not exists emergency_alerts_unacked_idx
  on public.emergency_alerts(raised_at desc) where acknowledged_at is null;

create or replace function public.acknowledge_emergency(p_alert_id uuid)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'not_authenticated');
  end if;
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'not_allowed');
  end if;

  update public.emergency_alerts
     set acknowledged_at = coalesce(acknowledged_at, now()),
         acknowledged_by = coalesce(acknowledged_by, v_uid)
   where id = p_alert_id;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'alert_not_found');
  end if;
  return jsonb_build_object('ok', true);
end;
$$;

revoke all on function public.acknowledge_emergency(uuid) from public, anon;
grant execute on function public.acknowledge_emergency(uuid) to authenticated;

-- ─────────────── 6) الاحتفاظ: تسجيل الوصول فيه موقع شخص ───────────────
-- نفس قاعدة provider_locations: السجل اللي فيه مكان إنسان مابيعيشش للأبد.
create or replace function public.purge_old_arrival_checks(p_days int default 90)
returns int
language plpgsql security definer set search_path = public
as $$
declare v_n int;
begin
  delete from public.booking_arrival_checks
   where created_at < now() - make_interval(days => greatest(p_days, 30));
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

revoke all on function public.purge_old_arrival_checks(int) from public, anon, authenticated;

select cron.schedule('purge-arrival-checks', '47 4 * * *', 'select public.purge_old_arrival_checks()');
