# REVIEW_SEED — بيانات تجريبية لحسابي المراجعة

الغرض: حساب المراجعة في Play لازم يشوف زيارة مكتملة بفاتورة، وتقرير زيارة، وأرباح
حقيقية. من غير البيانات دي الحساب بيفتح فاضي، والمراجع مش هيقدر يشوف أي حاجة.

**كل صف هنا متعلّم.** أي حد بيلاقي `REVIEW_SEED 2027-01-02` في `bookings.patient_notes`
أو `financial_transactions.notes` يعرف إنه بيانات مراجعة، مش زيارة حقيقية ولا فلوس
حقيقية.

## اللي اتعمل (2027-01-02)

| إيه | التفاصيل |
|---|---|
| الحجز | `ef9c0da9-10b9-4527-b70b-111081eec2c3` — رعاية كبار السن، ٢٥٠ ج، كاش عند الزيارة، الفيوم، الحالة `completed` |
| الفاتورة | `RY-2027-000095` (اتولّدت بالتريجر) |
| أكواد الزيارة | ٢ صفوف في `visit_codes` (بداية ونهاية)، مستخدمة |
| العمولة | `879fff99-834f-40d3-98c4-def856cdb490` — `platform_commission` ٣٧.٥٠ ج، `pending_review` |
| الصرف | `b15efb6b-5547-4ec2-8732-051c77f649a6` — `nurse_payout` ٢١٢.٥٠ ج، `completed` |
| المحفظة | `nurse_wallets` للممرضة التجريبية: إيراد ٢٥٠، عمولات مستحقة ٣٧.٥٠، مصروف ٢١٢.٥٠، رصيد ٠ |

الحسابين بس: المريض `eb488cd2-8aa2-490f-b14d-9ff1d2981457` والممرضة
`9923fb32-2d87-4f6c-b10b-f2fe31d0e349`. مفيش أي مستخدم أو كادر حقيقي.

**ملاحظة أمانة:** أكواد الزيارة اتعلمت `is_used = true` مباشرة في نفس المعاملة، مش
عن طريق `verify_visit_code_atomic`، لأن الكود بيتخزن hash ومش متاح نصه. يعني
التريجرات (الفاتورة، العمولة، المحفظة) اشتغلت بمساراتها الحقيقية، لكن التحقق من
الكود نفسه ماتجربش في الصف ده.

## التنضيف — بيان واحد

```sql
-- ١) الحركات المالية المرتبطة بالحجز أو المعلّمة
delete from public.financial_transactions
 where notes like '%REVIEW_SEED 2027-01-02%'
    or booking_id in (select id from public.bookings
                       where patient_notes like 'REVIEW_SEED 2027-01-02%');

-- ٢) الحجز (أكواد الزيارة بتتمسح معاه بالـ cascade)
delete from public.bookings
 where patient_notes like 'REVIEW_SEED 2027-01-02%';

-- ٣) صف المحفظة — بس لو لسه فيه نفس الأرقام (يعني مفيش شغل حقيقي اتحط عليه)
delete from public.nurse_wallets
 where nurse_id = '850634a3-c3dc-4c64-b86f-b340b48b7d8b'
   and total_visits_revenue = 250.00
   and total_paid_payouts = 212.50;

-- ٤) تحقق
select count(*) from public.bookings where patient_notes like 'REVIEW_SEED%';
```

لو فيه صفوف في `admin_audit_logs` اتكتبت بسبب خطوة الصرف، مش هتتمسح — الجدول
محمي بقصد، وسيبها وقول لحد.
