-- ============================================================================
-- REAYA — Admin delete / archive migration (2026-12-25, part 2)
-- Additive. Adds archive columns, one guarded RPC for every admin delete,
-- and the RLS delete policies for the entities that may be hard-deleted.
-- ============================================================================

-- @@ 1. archive columns for the entities that must keep their history
alter table public.profiles add column if not exists archived_at timestamptz;
alter table public.profiles add column if not exists archived_by uuid;

-- @@ 2. nurse_profiles archive columns
alter table public.nurse_profiles add column if not exists archived_at timestamptz;
alter table public.nurse_profiles add column if not exists archived_by uuid;

-- @@ 3. physiotherapist_profiles archive columns
alter table public.physiotherapist_profiles add column if not exists archived_at timestamptz;
alter table public.physiotherapist_profiles add column if not exists archived_by uuid;

-- @@ 4. bookings archive columns
alter table public.bookings add column if not exists archived_at timestamptz;
alter table public.bookings add column if not exists archived_by uuid;

-- @@ 5. services archive columns
alter table public.services add column if not exists archived_at timestamptz;
alter table public.services add column if not exists archived_by uuid;

-- @@ 6. promo_codes archive columns
alter table public.promo_codes add column if not exists archived_at timestamptz;
alter table public.promo_codes add column if not exists archived_by uuid;

-- @@ 7. promotions archive columns
alter table public.promotions add column if not exists archived_at timestamptz;
alter table public.promotions add column if not exists archived_by uuid;

-- @@ 8. support_tickets archive columns
alter table public.support_tickets add column if not exists archived_at timestamptz;
alter table public.support_tickets add column if not exists archived_by uuid;

-- @@ 9. one guarded entry point for every admin delete
create or replace function public.admin_delete_entity(
  p_entity text,
  p_id uuid,
  p_reason text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_row jsonb;
  v_deps integer := 0;
  v_mode text;
  v_target uuid;
begin
  if auth.uid() is null then raise exception 'يجب تسجيل الدخول أولاً'; end if;
  if not public.is_admin() then raise exception 'غير مصرح لك بتنفيذ هذا الإجراء'; end if;
  if p_id is null then raise exception 'معرّف العنصر غير موجود'; end if;

  case p_entity
    when 'patient' then
      select to_jsonb(t) into v_row from public.profiles t where t.id = p_id;
      if v_row is null then raise exception 'المريض غير موجود'; end if;
      if (v_row->>'role') = 'admin' then raise exception 'لا يمكن حذف حساب إدارة'; end if;
      v_target := p_id;
      select (select count(*) from public.bookings where patient_id = p_id)
           + (select count(*) from public.financial_transactions where patient_id = p_id)
        into v_deps;
      update public.profiles
         set archived_at = now(), archived_by = auth.uid(), is_active = false,
             suspension_reason = coalesce(p_reason, suspension_reason, 'أرشفة إدارية'), updated_at = now()
       where id = p_id;
      v_mode := 'archived';

    when 'nurse' then
      select to_jsonb(t) into v_row from public.nurse_profiles t where t.id = p_id;
      if v_row is null then raise exception 'الممرض غير موجود'; end if;
      v_target := (v_row->>'user_id')::uuid;
      select (select count(*) from public.bookings where nurse_id = p_id)
           + (select count(*) from public.nurse_wallets where nurse_id = p_id)
           + (select count(*) from public.nurse_documents where nurse_id = p_id)
           + (select count(*) from public.nurse_contracts where nurse_id = p_id)
        into v_deps;
      update public.nurse_profiles
         set archived_at = now(), archived_by = auth.uid(), is_active = false,
             verification_status = 'suspended',
             rejection_reason = coalesce(p_reason, rejection_reason, 'أرشفة إدارية'), updated_at = now()
       where id = p_id;
      v_mode := 'archived';

    when 'physiotherapist' then
      select to_jsonb(t) into v_row from public.physiotherapist_profiles t where t.id = p_id;
      if v_row is null then raise exception 'الأخصائي غير موجود'; end if;
      v_target := (v_row->>'user_id')::uuid;
      select (select count(*) from public.bookings where physio_id = p_id)
           + (select count(*) from public.physiotherapist_documents where physio_id = p_id)
        into v_deps;
      update public.physiotherapist_profiles
         set archived_at = now(), archived_by = auth.uid(), is_active = false, accepting_bookings = false,
             verification_status = 'suspended',
             rejection_reason = coalesce(p_reason, rejection_reason, 'أرشفة إدارية'), updated_at = now()
       where id = p_id;
      v_mode := 'archived';

    when 'booking' then
      select to_jsonb(t) into v_row from public.bookings t where t.id = p_id;
      if v_row is null then raise exception 'الحجز غير موجود'; end if;
      v_target := (v_row->>'patient_id')::uuid;
      select (select count(*) from public.financial_transactions where booking_id = p_id)
           + (select count(*) from public.visit_codes where booking_id = p_id)
           + (select count(*) from public.booking_messages where booking_id = p_id)
           + (select count(*) from public.absence_reports where booking_id = p_id)
        into v_deps;
      if v_deps = 0 then
        delete from public.bookings where id = p_id;
        v_mode := 'deleted';
      else
        update public.bookings
           set archived_at = now(), archived_by = auth.uid(), updated_at = now()
         where id = p_id;
        v_mode := 'archived';
      end if;

    when 'service' then
      select to_jsonb(t) into v_row from public.services t where t.id = p_id;
      if v_row is null then raise exception 'الخدمة غير موجودة'; end if;
      select count(*) into v_deps from public.bookings where service_type = (v_row->>'name_ar');
      if v_deps = 0 then
        delete from public.services where id = p_id;
        v_mode := 'deleted';
      else
        update public.services
           set archived_at = now(), archived_by = auth.uid(), is_active = false
         where id = p_id;
        v_mode := 'archived';
      end if;

    when 'promo_code' then
      select to_jsonb(t) into v_row from public.promo_codes t where t.id = p_id;
      if v_row is null then raise exception 'كود الخصم غير موجود'; end if;
      select count(*) into v_deps from public.promo_code_redemptions where promo_code_id = p_id;
      if v_deps = 0 then
        delete from public.promo_codes where id = p_id;
        v_mode := 'deleted';
      else
        update public.promo_codes
           set archived_at = now(), archived_by = auth.uid(), is_active = false, updated_at = now()
         where id = p_id;
        v_mode := 'archived';
      end if;

    when 'promotion' then
      select to_jsonb(t) into v_row from public.promotions t where t.id = p_id;
      if v_row is null then raise exception 'العرض غير موجود'; end if;
      select count(*) into v_deps from public.promo_code_redemptions where promotion_id = p_id;
      if v_deps = 0 then
        delete from public.promotions where id = p_id;
        v_mode := 'deleted';
      else
        update public.promotions
           set archived_at = now(), archived_by = auth.uid(), is_active = false, updated_at = now()
         where id = p_id;
        v_mode := 'archived';
      end if;

    when 'review' then
      select to_jsonb(t) into v_row from public.reviews t where t.id = p_id;
      if v_row is null then raise exception 'التقييم غير موجود'; end if;
      v_target := (v_row->>'patient_id')::uuid;
      delete from public.reviews where id = p_id;
      v_mode := 'deleted';

    when 'support_ticket' then
      select to_jsonb(t) into v_row from public.support_tickets t where t.id = p_id;
      if v_row is null then raise exception 'التذكرة غير موجودة'; end if;
      v_target := nullif(v_row->>'user_id','')::uuid;
      delete from public.support_tickets where id = p_id;
      v_mode := 'deleted';

    when 'notification' then
      select to_jsonb(t) into v_row from public.notifications t where t.id = p_id;
      if v_row is null then raise exception 'الإشعار غير موجود'; end if;
      v_target := nullif(v_row->>'user_id','')::uuid;
      delete from public.notifications where id = p_id;
      v_mode := 'deleted';

    when 'national_id' then
      select to_jsonb(t) into v_row from public.user_national_ids t where t.user_id = p_id;
      if v_row is null then raise exception 'سجل الرقم القومي غير موجود'; end if;
      v_target := p_id;
      delete from public.user_national_ids where user_id = p_id;
      v_mode := 'deleted';

    when 'contact_message' then
      select to_jsonb(t) into v_row from public.contact_messages t where t.id = p_id;
      if v_row is null then raise exception 'الرسالة غير موجودة'; end if;
      delete from public.contact_messages where id = p_id;
      v_mode := 'deleted';

    when 'loyalty_reward' then
      select to_jsonb(t) into v_row from public.loyalty_rewards t where t.id = p_id;
      if v_row is null then raise exception 'المكافأة غير موجودة'; end if;
      delete from public.loyalty_rewards where id = p_id;
      v_mode := 'deleted';

    else
      raise exception 'نوع العنصر غير مدعوم للحذف: %', p_entity;
  end case;

  insert into public.admin_audit_logs (admin_id, action, target_user_id, entity_type, entity_id, details, notes)
  values (
    auth.uid(),
    case when v_mode = 'deleted' then 'entity_deleted' else 'entity_archived' end,
    v_target,
    p_entity,
    p_id::text,
    jsonb_build_object('mode', v_mode, 'dependents', v_deps, 'reason', p_reason, 'snapshot', v_row),
    case when v_mode = 'deleted' then 'حذف إداري نهائي' else 'أرشفة إدارية بدل الحذف' end
  );

  return jsonb_build_object('success', true, 'mode', v_mode, 'entity', p_entity, 'id', p_id, 'dependents', v_deps);
end;
$fn$;

-- @@ 10. grants for the delete RPC
grant execute on function public.admin_delete_entity(text, uuid, text) to authenticated;

-- @@ 11. RLS: admins may delete reviews
drop policy if exists "Admins can delete reviews" on public.reviews;
create policy "Admins can delete reviews" on public.reviews
for delete to authenticated using (public.is_admin());

-- @@ 12. RLS: admins may delete support tickets
drop policy if exists "Admins can delete support tickets" on public.support_tickets;
create policy "Admins can delete support tickets" on public.support_tickets
for delete to authenticated using (public.is_admin());

-- @@ 13. RLS: admins may delete notifications
drop policy if exists "Admins can delete notifications" on public.notifications;
create policy "Admins can delete notifications" on public.notifications
for delete to authenticated using (public.is_admin());

-- @@ 14. RLS: admins may delete national id rows
drop policy if exists "Admins can delete national ids" on public.user_national_ids;
create policy "Admins can delete national ids" on public.user_national_ids
for delete to authenticated using (public.is_admin());

-- @@ 15. RLS: admins may delete contact messages
drop policy if exists "Admins can delete contact messages" on public.contact_messages;
create policy "Admins can delete contact messages" on public.contact_messages
for delete to authenticated using (public.is_admin());

-- @@ 16. RLS: admins may delete services
drop policy if exists "Admins can delete services" on public.services;
create policy "Admins can delete services" on public.services
for delete to authenticated using (public.is_admin());

-- @@ 17. RLS: admins may delete promo codes
drop policy if exists "Admins can delete promo codes" on public.promo_codes;
create policy "Admins can delete promo codes" on public.promo_codes
for delete to authenticated using (public.is_admin());

-- @@ 18. RLS: admins may delete promotions
drop policy if exists "Admins can delete promotions" on public.promotions;
create policy "Admins can delete promotions" on public.promotions
for delete to authenticated using (public.is_admin());

-- @@ 19. reload PostgREST
notify pgrst, 'reload schema';
