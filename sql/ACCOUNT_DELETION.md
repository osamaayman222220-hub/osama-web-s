# حذف الحساب — التدفق الكامل

## اللي التطبيق بيعمله، بالترتيب

1. **يسرد ملفات المستخدم** (بصلاحيات المستخدم نفسه):
   - `POST /storage/v1/object/list/private-docs` بالجسم `{"prefix": "<user_id>"}` — وثائق الممرض/الأخصائي.
   - للحجوزات: `{"prefix": "receipts/<booking_id>"}` لكل حجز للمستخدم.
   - `POST /storage/v1/object/list/profile-photos` بالجسم `{"prefix": "<user_id>"}`.

2. **يحذف الملفات بنفسه** (نفس جلسة المستخدم):
   `DELETE /storage/v1/object/private-docs` بالجسم `{"prefixes": ["receipts/<booking_id>/x.pdf", ...]}`
   أو مسار واحد: `DELETE /storage/v1/object/private-docs/<path>`.
   السياسات مفتوحة للمستخدم على ملفاته فقط: إيصالات حجوزاته، ملفاته تحت مجلد uid بتاعه، وملفات حالاته.
   لو خطوة دي فشلت، كمّل — الدالة بتسجل الباقي في `files_pending`.

3. **ينادي الدالة**: `POST /rest/v1/rpc/request_account_deletion` بالجسم `{"p_reason": "..."}`.
   النداء ده بيقفل الدخول (ban + مسح الجلسات)، بيمسح الرقم القومي والوثائق والتوكنات، بيلغي الحجوزات الجاية، بيعلم المدفوع «مطلوب رد مبلغ»، بيعقم البروفايل، وبيسجل أي ملفات فاضلة.

## اللي العمليات بيعمله (خلال 7 أيام)

```sql
select user_id, full_name, path from public.deletion_files_queue;
```
لكل مسار: احذفه من Storage API بمفتاح service_role:
`DELETE /storage/v1/object/<bucket>/<path>`

بعدين:
```sql
select public.mark_deletion_files_cleared('<user_id>', array['<bucket>/<path>', ...]);
-- أو الكل مرة واحدة
select public.mark_deletion_files_cleared('<user_id>');
```
`processed_at` بيتسجل لما القائمة تفضى.

## حاجات لازم تتذكر

- **الـ access token القديم بيفضل شغال لحد ما ينتهي (حوالي ساعة)** بعد الحذف. الـ ban بيمنع أي دخول جديد وبيقتل الـ refresh، لكن توكن صادر بالفعل مش ممكن سحبه. مقبول ومقصود.
- **مفيش حذف مباشر من `storage.objects`** — Supabase بيرفض بـ 42501. لازم Storage API.
- **مفيش حذف نهائي لسجل `auth.users`** في الدالة: حذفه بيكسح `payments` (cascade) وبيفشل لأي مستخدم كتب تقييم. البان + التعقيم + نافذة الـ 7 أيام هي السياسة المعتمدة.
- الصفحة بتوعد بـ 7 أيام، والسلوك مطابق للوعد.
