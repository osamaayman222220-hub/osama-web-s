-- ═══════════════════════════════════════════════════════════════════════════
--  رعاية — تفعيل أخصائي العلاج الطبيعي عند الاعتماد + احتفاظ تنبيهات الطوارئ
--
--  1) physiotherapist_profiles.is_active الافتراضي false، ومفيش حاجة بتقلبه
--     لما الإدارة تعتمد الأخصائي. النتيجة: أخصائي بيسجّل، بيتعتمد، ويفضل
--     مختفي من public_physiotherapists للأبد — عملت كل اللي اتطلب منها ومفيش
--     نتيجة. الاعتماد هو اللحظة اللي فيها إنسان قرر إنها صالحة للشغل، فدي
--     اللحظة اللي لازم تفتحها.
--
--  2) الحماية الموجودة (protect_physiotherapist_status) كانت بتقفل
--     accepting_bookings على أي حد مش أدمن — يعني الأخصائي نفسه مايقدرش
--     يوقف الاستقبال لو أخد راحة. ده اتصلح: قبول الطلبات بقى بإيده، والحقول
--     اللي بتخص الاعتماد (verified / verification_status / contract_status)
--     لسه مقفولة عليه. is_active لسه بتتفتح بالاعتماد بس.
--
--  3) تنفيذ التفعيل جوه نفس دالة الحماية، مش تريجر AFTER منفصل: التريجر
--     AFTER كان بيقع تحت نفس الحماية، فكان هيتمسح في صمت. الحماية بتشتغل
--     BEFORE، فالحل الوحيد إنها هي اللي تفتح.
--
--  4) emergency_alerts: الصف بيفضل (سجل إن تنبيه اترفع، إمتى، ومين)،
--     والإحداثيات بتتمسح بعد ١٨٠ يوم. مكان الشخص من ٦ شهور مش audit record.
-- ═══════════════════════════════════════════════════════════════════════════

create or replace function public.protect_physiotherapist_status()
returns trigger
language plpgsql security definer set search_path to 'pg_catalog', 'public', 'pg_temp'
as $$
declare
  -- is_admin() بترجع false لما auth.uid() يكون null (زي اتصال الإدارة المباشر)،
  -- والفلاج ده هو الطريق الوحيد لعملية صيانة متعمدة زي التفعيل الجماعي.
  v_privileged boolean := public.is_admin()
    or coalesce(current_setting('carenest.physio_activation', true), '') = 'on';
begin
  if not v_privileged then
    if tg_op = 'INSERT' then
      if auth.uid() is not null then
        new.user_id := auth.uid();
      elsif new.user_id is null then
        raise exception 'لا يمكن إنشاء ملف أخصائي بدون ربطه بحساب مستخدم صالح.';
      end if;

      new.verified := false;
      new.verification_status := 'pending';
      new.contract_status := 'pending';
      new.is_active := false;
      new.accepting_bookings := false;
      new.reviewed_by := null;
      new.reviewed_at := null;
      new.rejection_reason := null;
      new.contract_rejection_reason := null;

    elsif tg_op = 'UPDATE' then
      if new.user_id is distinct from old.user_id then
        raise exception 'غير مصرح: لا يمكن تغيير حساب المستخدم المرتبط بالملف المهني.';
      end if;

      -- كل حقل بيخص قرار الإدارة مقفول على صاحبه. accepting_bookings مستثنى
      -- بقرار: الأخصائي بيوقف استقبال الطلبات ويرجعها بإيده.
      new.verified := old.verified;
      new.verification_status := old.verification_status;
      new.contract_status := old.contract_status;
      new.is_active := old.is_active;
      new.contract_rejection_reason := old.contract_rejection_reason;
      new.rejection_reason := old.rejection_reason;
      new.reviewed_by := old.reviewed_by;
      new.reviewed_at := old.reviewed_at;
    end if;
  else
    -- الاعتماد بيفتح الملف. مرة واحدة عند الانتقال لـ approved، فلو الأخصائي
    -- قفل accepting_bookings بعد كده مش هيتفتح تاني من نفسه.
    if tg_op = 'UPDATE'
       and new.verification_status = 'approved'
       and new.verified
       and old.verification_status is distinct from 'approved' then
      new.is_active := true;
      new.accepting_bookings := true;
    end if;

    if tg_op = 'UPDATE' and (
      new.verification_status is distinct from old.verification_status or
      new.verified is distinct from old.verified or
      new.contract_status is distinct from old.contract_status or
      new.is_active is distinct from old.is_active or
      new.accepting_bookings is distinct from old.accepting_bookings
    ) then
      new.reviewed_by := auth.uid();
      new.reviewed_at := now();
    end if;
  end if;

  new.updated_at := now();
  return new;
end;
$$;

-- التريجر المنفصل اللي كان في النسخة الأولى: اتشال، التفعيل بقى جوه الحماية.
drop trigger if exists trg_activate_approved_physio on public.physiotherapist_profiles;
drop function if exists public.activate_approved_physio();

-- الأخصائيين المعتمدين الموجودين حالياً: approved وis_active=false.
select set_config('carenest.physio_activation', 'on', false);
update public.physiotherapist_profiles
   set is_active = true,
       accepting_bookings = true
 where verification_status = 'approved'
   and verified
   and archived_at is null
   and (is_active = false or accepting_bookings = false);
select set_config('carenest.physio_activation', '', false);

-- ─────────────── احتفاظ تنبيهات الطوارئ: امسح الموقع، سيب الحدث ───────────────
create or replace function public.scrub_old_emergency_coords(p_days int default 180)
returns int
language plpgsql security definer set search_path = public
as $$
declare v_n int;
begin
  update public.emergency_alerts
     set lat = null, lng = null, accuracy_m = null
   where raised_at < now() - make_interval(days => greatest(p_days, 30))
     and (lat is not null or lng is not null or accuracy_m is not null);
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

revoke all on function public.scrub_old_emergency_coords(int) from public, anon, authenticated;

select cron.schedule('scrub-emergency-coords', '53 4 * * *', 'select public.scrub_old_emergency_coords()');
