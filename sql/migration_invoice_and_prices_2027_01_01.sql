-- ════════════════════════════════════════════════════════════════════════════
-- رعاية | رقم فاتورة متسلسل لكل حجز + قايمة أسعار عامة
-- ════════════════════════════════════════════════════════════════════════════
--
-- رقم الفاتورة: RY-<سنة الإنشاء>-<رقم متسلسل 6 خانات>، بيتحط مرة واحدة وقت
-- الإنشاء ومابيتغيرش. التسلسل عام (مش لكل سنة) عشان يبقى فيه رقم واحد فريد
-- مهما اتعملت حجوزات في أكتر من سنة؛ السنة في الرقم للعرض والترتيب بس.
--
-- قايمة الأسعار: جدول services مقروء للجميع أصلاً (سياسة is_active = true
-- وجرانت anon موجود)، والأعمدة كلها قابلة للنشر. المشكلة إن أي عمود جديد
-- على services هيبقى عام تلقائياً. فبنضيف view بالعواميد العامة بس، وبنسيب
-- الجدول زي ما هو لحد ما التطبيق يتحول على الـ view، وبعدها يتشال الجرانت.
-- ════════════════════════════════════════════════════════════════════════════

-- ─────────────────────────── 1) رقم الفاتورة ───────────────────────────
create sequence if not exists public.booking_invoice_seq;

alter table public.bookings add column if not exists invoice_no text;

-- ترقيم الصفوف الموجودة بترتيب الإنشاء
with ordered as (
  select id, row_number() over (order by created_at, id) as rn
    from public.bookings
   where invoice_no is null
)
update public.bookings b
   set invoice_no = 'RY-' || to_char(b.created_at, 'YYYY') || '-' || lpad(o.rn::text, 6, '0')
  from ordered o
 where o.id = b.id;

select setval('public.booking_invoice_seq',
              greatest((select count(*) from public.bookings), 1), true);

create or replace function public.bookings_set_invoice_no()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.invoice_no is null then
    new.invoice_no := 'RY-' || to_char(coalesce(new.created_at, now()), 'YYYY')
                      || '-' || lpad(nextval('public.booking_invoice_seq')::text, 6, '0');
  end if;
  return new;
end $$;

drop trigger if exists trg_bookings_invoice_no on public.bookings;
create trigger trg_bookings_invoice_no before insert on public.bookings
  for each row execute function public.bookings_set_invoice_no();

do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conrelid = 'public.bookings'::regclass and conname = 'bookings_invoice_no_key'
  ) then
    alter table public.bookings add constraint bookings_invoice_no_key unique (invoice_no);
  end if;
end $$;

-- الرقم مايتعدلش من أي حد (حتى الإدارة: الفاتورة بتتصدر مرة واحدة).
create or replace function public.guard_booking_financial_columns()
returns trigger
language plpgsql
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  if public.is_admin() then
    return new;
  end if;

  if new.price                is distinct from old.price
  or new.total_price          is distinct from old.total_price
  or new.supplies_cost        is distinct from old.supplies_cost
  or new.promo_code_id        is distinct from old.promo_code_id
  or new.promo_discount       is distinct from old.promo_discount
  or new.payment_discount     is distinct from old.payment_discount
  or new.commission_rate      is distinct from old.commission_rate
  or new.commission_amount    is distinct from old.commission_amount
  or new.nurse_net_amount     is distinct from old.nurse_net_amount
  or new.commission_recorded  is distinct from old.commission_recorded
  or new.patient_id           is distinct from old.patient_id
  or new.nurse_id             is distinct from old.nurse_id
  or new.physio_id            is distinct from old.physio_id
  or new.provider_type        is distinct from old.provider_type
  or new.payment_status       is distinct from old.payment_status
  or new.payment_receipt_path is distinct from old.payment_receipt_path
  or new.payment_reviewed_by  is distinct from old.payment_reviewed_by
  or new.payment_reviewed_at  is distinct from old.payment_reviewed_at
  or new.payment_rejection_reason is distinct from old.payment_rejection_reason
  or new.invoice_no           is distinct from old.invoice_no
  then
    raise exception 'لا يمكن تعديل البيانات المالية أو أطراف الحجز مباشرة.';
  end if;

  return new;
end;
$$;

-- ─────────────────────────── 2) قايمة الأسعار العامة ───────────────────────────
drop view if exists public.public_price_list;
create view public.public_price_list as
select id, name_ar, name_en, icon, base_price, duration_minutes,
       category, provider_type, price_type
  from public.services
 where is_active = true
 order by category, name_ar;

revoke all on public.public_price_list from public;
grant select on public.public_price_list to anon, authenticated;
