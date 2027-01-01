-- ════════════════════════════════════════════════════════════════════════════
-- رعاية | حساب العائلة / مقدّم الرعاية — النسخة المعدّلة بعد المراجعة
-- إضافة فقط. مفيش أي سياسة قائمة بتتشال أو بتتستبدل.
-- ════════════════════════════════════════════════════════════════════════════
--
-- الفرق عن ملف التطبيق، ولماذا:
--
-- 1) سياسات الحجوزات: الملف بيشيل سياسات بأسماء مش موجودة أصلاً
--    ("Users can view their related bookings" / "Users can view their own bookings")،
--    والسياسات الحقيقية اسمها "Patients can view own bookings" و"Nurses can view
--    their bookings" و"Admins can view all bookings". يعني الـ drop كان no-op
--    والسياسات الجديدة كانت بتتضاف — وده مقبول — بس جواها auth.uid() = nurse_id
--    اللي بيقارن user id بـ nurse_profiles.id ومش بيطابق حاجة.
--    هنا: سياسة واحدة إضافية باسم care_bookings_read، من غير لمس أي سياسة قائمة.
--
-- 2) الوصول مش بس «لينك نشط»: لازم كمان تاريخ. الربط مالوش وصول لحجوزات
--    قبل تاريخ التفعيل، والحجز المخفي عن المفوَّض ده مش بيظهر له.
--    الاتنين كانوا غايبين: care_hidden_bookings كان موجود ومحدش بيقراه.
--
-- 3) حدود 3 مفوَّضين للمريض و3 مرضى للمفوَّض: كانت في التطبيق بس — بقت trigger
--    في القاعدة مع قفل استشاري لمنع التسابق.
--
-- 4) مسار الإدارة: created_by_admin لازم true و created_by = اللي عملها،
--    وadmin_note إجباري 10 حروف على الأقل (check على الجدول نفسه).
--    والإغلاق (الوفاة) بيتسجل في admin_audit_logs تلقائياً.
--
-- 5) العنوان مش بيتوسّع: مفيش أي سياسة جديدة على booking_request_details
--    ولا provider_locations. المفوَّض بيقرأ الطلب (الحالة والسعر) لو عنده
--    can_book، لكن تفاصيل العنوان ورقم المريض تفضل للمريض والإدارة.
--
-- 6) الاسترداد: payments.paid_by بيتسجل، لكن admin_record_refund لسه زي ما هو
--    (بيرجع للمريض). التغيير محتاج قرار منفصل.
-- ════════════════════════════════════════════════════════════════════════════

-- ─────────────────────────────── 1) جدول الربط ───────────────────────────────
create table if not exists public.care_links (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null references public.profiles(id) on delete cascade,
  caregiver_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'invited'
    check (status in ('invited', 'active', 'revoked', 'closed')),
  can_book boolean not null default false,
  can_pay boolean not null default false,
  can_view_reports boolean not null default false,
  created_by uuid references public.profiles(id) on delete set null,
  created_by_admin boolean not null default false,
  admin_note text,
  invited_at timestamptz not null default now(),
  accepted_at timestamptz,
  revoked_at timestamptz,
  unique (patient_id, caregiver_id),
  constraint care_links_admin_note_required check (
    not created_by_admin or (admin_note is not null and length(btrim(admin_note)) >= 10)
  ),
  constraint care_links_no_self check (patient_id <> caregiver_id)
);
create index if not exists care_links_patient_idx on public.care_links (patient_id, status);
create index if not exists care_links_caregiver_idx on public.care_links (caregiver_id, status);

alter table public.care_links enable row level security;

drop policy if exists care_links_read on public.care_links;
create policy care_links_read on public.care_links for select to authenticated using (
  patient_id = auth.uid() or caregiver_id = auth.uid() or public.is_admin()
);

drop policy if exists care_links_insert on public.care_links;
create policy care_links_insert on public.care_links for insert to authenticated with check (
  (patient_id = auth.uid() and created_by = auth.uid() and not created_by_admin)
  or (public.is_admin() and created_by_admin and created_by = auth.uid())
);

drop policy if exists care_links_update on public.care_links;
create policy care_links_update on public.care_links for update to authenticated
  using (
    patient_id = auth.uid()
    or (caregiver_id = auth.uid() and status = 'invited')
    or public.is_admin()
  )
  with check (
    patient_id = auth.uid() or caregiver_id = auth.uid() or public.is_admin()
  );

revoke all on public.care_links from anon;

-- ─────────────────── 3) إخفاء زيارة معيّنة عن مفوَّض معيّن ───────────────────
create table if not exists public.care_hidden_bookings (
  caregiver_id uuid not null references public.profiles(id) on delete cascade,
  booking_id uuid not null references public.bookings(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (caregiver_id, booking_id)
);

alter table public.care_hidden_bookings enable row level security;

drop policy if exists care_hidden_own on public.care_hidden_bookings;
create policy care_hidden_own on public.care_hidden_bookings for all to authenticated
  using (
    exists (select 1 from public.bookings b where b.id = booking_id and b.patient_id = auth.uid())
    or public.is_admin()
  )
  with check (
    exists (select 1 from public.bookings b where b.id = booking_id and b.patient_id = auth.uid())
  );

revoke all on public.care_hidden_bookings from anon;

-- ─────────────────────── 2) الدوال المساعدة (security definer) ───────────────────────
create or replace function public.care_patient_ids()
returns uuid[]
language sql stable security definer set search_path = public
as $$
  select coalesce(array_agg(patient_id), '{}'::uuid[])
  from public.care_links
  where caregiver_id = auth.uid() and status = 'active';
$$;

-- الحجز ظاهر للمفوَّض لو: الربط نشط، والحجز مش قبل تاريخ التفعيل، ومش مخفي عنه.
create or replace function public.care_can_view_booking(p_booking_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1
      from public.bookings b
      join public.care_links cl on cl.patient_id = b.patient_id
     where b.id = p_booking_id
       and cl.caregiver_id = auth.uid()
       and cl.status = 'active'
       and cl.accepted_at is not null
       and b.visit_date >= (cl.accepted_at at time zone 'Africa/Cairo')::date
       and not exists (
         select 1 from public.care_hidden_bookings h
          where h.caregiver_id = auth.uid() and h.booking_id = b.id
       )
  );
$$;

create or replace function public.care_can_view_reports(p_booking_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.care_can_view_booking(p_booking_id)
     and exists (
       select 1
         from public.bookings b
         join public.care_links cl on cl.patient_id = b.patient_id
        where b.id = p_booking_id
          and cl.caregiver_id = auth.uid()
          and cl.status = 'active'
          and cl.can_view_reports
     );
$$;

create or replace function public.care_can_book_for(p_patient_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.care_links cl
     where cl.patient_id = p_patient_id
       and cl.caregiver_id = auth.uid()
       and cl.status = 'active'
       and cl.accepted_at is not null
       and cl.can_book
  );
$$;

-- قايمة المرضى للمفوَّض: الاسم والتليفون والمدينة، من غير ما نوسّع سياسة profiles.
create or replace function public.care_patients()
returns table (
  patient_id uuid, full_name text, phone text, city text, governorate text,
  can_book boolean, can_pay boolean, can_view_reports boolean, since timestamptz
)
language sql stable security definer set search_path = public
as $$
  select cl.patient_id, p.full_name, p.phone, p.city, p.governorate,
         cl.can_book, cl.can_pay, cl.can_view_reports, cl.accepted_at
    from public.care_links cl
    join public.profiles p on p.id = cl.patient_id
   where cl.caregiver_id = auth.uid() and cl.status = 'active'
   order by p.full_name;
$$;

revoke all on function public.care_patient_ids() from public, anon;
revoke all on function public.care_can_view_booking(uuid) from public, anon;
revoke all on function public.care_can_view_reports(uuid) from public, anon;
revoke all on function public.care_can_book_for(uuid) from public, anon;
revoke all on function public.care_patients() from public, anon;
grant execute on function public.care_patient_ids() to authenticated;
grant execute on function public.care_can_view_booking(uuid) to authenticated;
grant execute on function public.care_can_view_reports(uuid) to authenticated;
grant execute on function public.care_can_book_for(uuid) to authenticated;
grant execute on function public.care_patients() to authenticated;

-- ───────────────────── 4) سياسات إضافية (مش استبدال) ─────────────────────
drop policy if exists care_bookings_read on public.bookings;
create policy care_bookings_read on public.bookings for select to authenticated
  using (public.care_can_view_booking(id));

drop policy if exists care_visit_reports_read on public.visit_reports;
create policy care_visit_reports_read on public.visit_reports for select to authenticated
  using (public.care_can_view_reports(booking_id));

-- الطلب نفسه (الحالة والسعر والميعاد) لصاحب can_book؛ التفاصيل لأ.
drop policy if exists care_booking_requests_read on public.booking_requests;
create policy care_booking_requests_read on public.booking_requests for select to authenticated
  using (
    exists (
      select 1 from public.care_links cl
       where cl.patient_id = booking_requests.patient_id
         and cl.caregiver_id = auth.uid()
         and cl.status = 'active'
         and cl.can_book
         and cl.accepted_at is not null
         and booking_requests.visit_date >= (cl.accepted_at at time zone 'Africa/Cairo')::date
    )
  );

-- ───────────────── 5) أعمدة التتبع + حماية الحدود والصلاحيات ─────────────────
alter table public.bookings add column if not exists created_by uuid references public.profiles(id) on delete set null;
alter table public.payments add column if not exists paid_by uuid references public.profiles(id) on delete set null;
comment on column public.bookings.created_by is 'مين عمل الحجز: المريض نفسه أو مفوَّض عنه. مش المدفوع.';
comment on column public.payments.paid_by is 'مين دفع فعلاً. الاسترداد لازم يرجع لصاحبه.';

-- مين أنشأ الحجز، تلقائياً، من غير لمس أي دالة إنشاء موجودة.
create or replace function public.bookings_touch_created_by()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.created_by is null and auth.uid() is not null then
    new.created_by := auth.uid();
  end if;
  return new;
end $$;

drop trigger if exists trg_bookings_created_by on public.bookings;
create trigger trg_bookings_created_by before insert on public.bookings
  for each row execute function public.bookings_touch_created_by();

-- الدافع بيتسجل بنفسه؛ مفيش حد بيكتب دفع باسم حد تاني.
create or replace function public.payments_force_payer()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.is_admin() then
    new.paid_by := auth.uid();
  end if;
  return new;
end $$;

drop trigger if exists trg_payments_force_payer on public.payments;
create trigger trg_payments_force_payer before insert on public.payments
  for each row execute function public.payments_force_payer();

drop policy if exists payments_insert_caregiver on public.payments;
create policy payments_insert_caregiver on public.payments for insert to authenticated with check (
  public.is_admin() or (
    user_id = auth.uid()
    and paid_by = auth.uid()
    and status = 'pending'
    and commission = 0
    and vat = 0
    and exists (
      select 1 from public.bookings b
       where b.id = payments.booking_id
         and public.care_can_book_for(b.patient_id)
         and payments.amount = coalesce(b.total_price, b.price)
         and (payments.provider_id is null
              or payments.provider_id = b.nurse_id
              or payments.provider_id = b.physio_id)
    )
  )
);

-- الحارس: الصلاحيات والحدود والإغلاق.
create or replace function public.care_links_guard()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_admin boolean := public.is_admin();
  v_active_patient int;
  v_active_caregiver int;
begin
  -- من غير مستخدم (migration / SQL مباشر) مفيش إعادة كتابة.
  if v_uid is null then
    return new;
  end if;

  if tg_op = 'INSERT' then
    if v_admin then
      new.created_by := coalesce(new.created_by, v_uid);
      new.created_by_admin := true;
    else
      new.created_by := v_uid;
      new.created_by_admin := false;
      new.status := 'invited';
      new.accepted_at := null;
      new.revoked_at := null;
    end if;
  else
    -- المفوَّض بيقبل الدعوة بس: مابيغيّرش صلاحية ولا طرف.
    if not v_admin and v_uid = old.caregiver_id and v_uid <> old.patient_id then
      if new.status is distinct from old.status
         and not (old.status = 'invited' and new.status = 'active') then
        raise exception 'not_allowed';
      end if;
      if new.can_book is distinct from old.can_book
         or new.can_pay is distinct from old.can_pay
         or new.can_view_reports is distinct from old.can_view_reports
         or new.patient_id is distinct from old.patient_id
         or new.caregiver_id is distinct from old.caregiver_id
         or new.admin_note is distinct from old.admin_note
         or new.created_by_admin is distinct from old.created_by_admin then
        raise exception 'not_allowed';
      end if;
      new.accepted_at := coalesce(old.accepted_at, now());
    end if;
  end if;

  if new.status = 'active' and new.accepted_at is null then
    new.accepted_at := now();
  end if;

  if new.status in ('revoked', 'closed') and new.revoked_at is null then
    new.revoked_at := now();
  end if;

  -- الحدود: 3 مفوَّضين نشطين لكل مريض، و3 مرضى لكل مفوَّض.
  if new.status = 'active' and (tg_op = 'INSERT' or old.status is distinct from 'active') then
    perform pg_advisory_xact_lock(hashtextextended(new.patient_id::text, 0));
    perform pg_advisory_xact_lock(hashtextextended(new.caregiver_id::text, 0));

    select count(*) into v_active_patient
      from public.care_links
     where patient_id = new.patient_id and status = 'active' and id <> new.id;

    if v_active_patient >= 3 then
      raise exception 'caregiver_limit_reached';
    end if;

    select count(*) into v_active_caregiver
      from public.care_links
     where caregiver_id = new.caregiver_id and status = 'active' and id <> new.id;

    if v_active_caregiver >= 3 then
      raise exception 'patient_limit_reached';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists trg_care_links_guard on public.care_links;
create trigger trg_care_links_guard before insert or update on public.care_links
  for each row execute function public.care_links_guard();

-- مسار الإدارة بيتسجل: مين، امتى، وإيه اللي اتأكد.
create or replace function public.care_links_audit()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is not null and public.is_admin() then
    insert into public.admin_audit_logs (admin_id, action, target_user_id, entity_type, entity_id, details, notes)
    values (
      auth.uid(),
      case when tg_op = 'INSERT' then 'care_link_created'
           when new.status = 'closed' then 'care_link_closed'
           else 'care_link_updated' end,
      new.patient_id,
      'care_links',
      new.id::text,
      jsonb_build_object(
        'caregiver_id', new.caregiver_id,
        'status', new.status,
        'can_book', new.can_book,
        'can_pay', new.can_pay,
        'can_view_reports', new.can_view_reports,
        'created_by_admin', new.created_by_admin
      ),
      new.admin_note
    );
  end if;
  return new;
end;
$$;

drop trigger if exists trg_care_links_audit on public.care_links;
create trigger trg_care_links_audit after insert or update on public.care_links
  for each row execute function public.care_links_audit();
