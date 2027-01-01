-- رعاية | إصلاح مقارنة معرّف الملف بمعرّف المستخدم في دالتين
-- bookings.nurse_id و physio_id في الدالتين دول كانوا بيتقارنوا بـ auth.uid()
-- (اللي هو user id)، فالمقارنة ماكانتش بتطابق أبداً.

CREATE OR REPLACE FUNCTION public.get_booking_payment_details(p_booking_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_b record; v_allowed boolean;
begin
  if auth.uid() is null then raise exception 'يجب تسجيل الدخول أولاً'; end if;
  select * into v_b from public.bookings where id = p_booking_id;
  if not found then raise exception 'الحجز غير موجود'; end if;
  v_allowed := public.is_admin()
    or v_b.patient_id = auth.uid()
    or exists (select 1 from public.nurse_profiles np where np.id = v_b.nurse_id and np.user_id = auth.uid())
    or exists (select 1 from public.physiotherapist_profiles pp where pp.id = v_b.physio_id and pp.user_id = auth.uid());
  if not v_allowed then raise exception 'غير مصرح لك بعرض بيانات هذا الحجز'; end if;
  return jsonb_build_object(
    'booking_id', v_b.id,
    'price', v_b.price,
    'total_price', v_b.total_price,
    'payment_method', v_b.payment_method,
    'payment_status', v_b.payment_status,
    'payment_receipt_path', v_b.payment_receipt_path,
    'payment_reviewed_at', v_b.payment_reviewed_at,
    'payment_rejection_reason', v_b.payment_rejection_reason,
    'commission_rate', v_b.commission_rate,
    'commission_amount', v_b.commission_amount,
    'nurse_net_amount', v_b.nurse_net_amount,
    'status', v_b.status
  );
end;
$function$


CREATE OR REPLACE FUNCTION public.request_account_deletion(p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid     uuid := auth.uid();
  v_profile public.profiles%rowtype;
  v_n       integer;
  v_new     integer;
  v_docs    integer := 0;
  v_nid     boolean := false;
  v_paths   text[]  := '{}';
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;

  select * into v_profile from public.profiles where id = v_uid;
  if not found then
    raise exception 'profile_not_found';
  end if;

  insert into public.deletion_requests (user_id, reason) values (v_uid, p_reason)
  on conflict (user_id) do nothing;
  get diagnostics v_new = row_count;

  -- 1) إقفال تسجيل الدخول
  update auth.users
     set banned_until = now() + interval '100 years',
         updated_at   = now()
   where id = v_uid;
  delete from auth.sessions where user_id = v_uid;
  delete from auth.refresh_tokens where user_id = v_uid::text;

  -- 2) مسارات ملفات الوثائق قبل حذف الصفوف
  select coalesce(array_agg(storage_path), '{}') into v_paths
    from public.nurse_documents
   where storage_path is not null
     and nurse_id in (select id from public.nurse_profiles where user_id = v_uid);
  v_paths := v_paths || (select coalesce(array_agg(storage_path), '{}')
                           from public.physiotherapist_documents
                          where storage_path is not null
                            and physio_id in (select id from public.physiotherapist_profiles where user_id = v_uid));

  delete from public.nurse_documents
   where nurse_id in (select id from public.nurse_profiles where user_id = v_uid);
  get diagnostics v_n = row_count; v_docs := v_docs + v_n;

  delete from public.physiotherapist_documents
   where physio_id in (select id from public.physiotherapist_profiles where user_id = v_uid);
  get diagnostics v_n = row_count; v_docs := v_docs + v_n;

  -- 3) الرقم القومي
  delete from public.user_national_ids where user_id = v_uid;
  get diagnostics v_n = row_count; v_nid := (v_n > 0);

  -- 4) كل ملفات المستخدم في الـ buckets (بتتسجل، والحذف الفعلي عبر Storage API)
  v_paths := v_paths || (select coalesce(array_agg(bucket_id || '/' || name), '{}')
                           from storage.objects where owner = v_uid);

  -- 5) توكنات الإشعارات
  delete from public.push_tokens where user_id = v_uid;

  -- 6) إلغاء الحجوزات الجاية
  update public.bookings
     set status = 'cancelled', updated_at = now()
   where status in ('pending', 'accepted')
     and visit_date >= current_date
     and (patient_id = v_uid
          or nurse_id in (select id from public.nurse_profiles where user_id = v_uid)
          or physio_id in (select id from public.physiotherapist_profiles where user_id = v_uid));

  -- 7) أي حجز مدفوع بيتعلّم إنه محتاج رد مبلغ
  update public.bookings b
     set refund_owed = true,
         refund_note = 'الحجز كان مدفوعًا وقت حذف الحساب — المبلغ محتاج رد'
   where (b.patient_id = v_uid
          or b.nurse_id in (select id from public.nurse_profiles where user_id = v_uid)
          or b.physio_id in (select id from public.physiotherapist_profiles where user_id = v_uid))
     and (b.payment_status in ('paid', 'approved', 'pending_review')
          or exists (select 1 from public.payments p
                      where p.booking_id = b.id and p.status in ('paid', 'awaiting_review')));

  -- 8) العنوان بيتشال من كل حجوزات المستخدم
  update public.bookings
     set patient_address = 'محذوف'
   where patient_id = v_uid
     and patient_address is distinct from 'محذوف';

  -- 9) تعقيم البروفايل
  update public.profiles
     set full_name  = 'حساب محذوف',
         email      = 'deleted+' || v_uid::text || '@reaya.invalid',
         phone      = null,
         address    = null,
         avatar_url = null,
         updated_at = now()
   where id = v_uid;

  -- 10) أثر التنظيف من غير بيانات شخصية
  update public.deletion_requests
     set documents_deleted   = v_docs,
         files_pending       = (select array_agg(distinct x) from unnest(v_paths) x),
         national_id_deleted = v_nid,
         login_banned        = true
   where user_id = v_uid;

  if v_new > 0 then
    insert into public.notifications (user_id, title, message, type, link)
    select p.id,
           'حذف حساب',
           'مستخدم طلب حذف حسابه. راجع الحجوزات المعلّمة «مطلوب رد مبلغ» قبل ما تتصرف.',
           'account_deletion',
           'admin'
      from public.profiles p
     where p.role = 'admin';
  end if;
end;
$function$

