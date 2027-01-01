-- ═══════════════════════════════════════════════════════════════════════════
--  رعاية — is_active بتاعة الاعتماد والإدراج، مش بتاعة جدول اليوم
--
--  مفتاح «متاح للشغل» في الموقع كان بيكتب is_active كمان. النتيجة: ممرضة
--  بتقفل خدمتها النهاردة كانت بتتشال من الإدراج على المنصة كلها — يعني قرار
--  يوم بيغيّر حالة حساب. والحماية على physiotherapist_profiles كانت بتمنع ده
--  أصلاً، فالمفتاح نفسه كان بيعمل حاجتين مختلفتين حسب الدور.
--
--  دلوقتي الاتنين زي بعض: الكادر مايغيّرش is_active بتاعته، وon_duty هي اللي
--  بإيده. تغيير verified كان ولا زال بيرمي استثناء لغير الأدمن.
-- ═══════════════════════════════════════════════════════════════════════════

create or replace function public.protect_nurse_status()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  v_admin boolean;
begin
  -- اتصال الإدارة المباشر (auth.uid() = null) مش بيمر على الحماية دي.
  if auth.uid() is null then
    return new;
  end if;

  select exists (
    select 1 from public.profiles where id = auth.uid() and role = 'admin'
  ) into v_admin;

  if not v_admin then
    if new.verified is distinct from old.verified then
      raise exception 'غير مسموح بتغيير حالة الاعتماد';
    end if;
    -- صامت زي فيزيو: is_active مابتتغيّرش من الكادر.
    new.is_active := old.is_active;
  end if;

  return new;
end;
$$;
