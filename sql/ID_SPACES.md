# فضاءات المعرّفات في رعاية — اقرأ ده قبل أي مقارنة بـ `auth.uid()`

في قاعدة البيانات فضاءين معرّفات، وبيتشابهوا بصورة بتخلي الكود يبان صح وهو غلط:

| الفضاء | إيه هو | إزاي تعرفه |
|---|---|---|
| **user id** | `auth.users.id` = `profiles.id`. المستخدم نفسه. | اسم العمود بينتهي بـ `_user_id`، أو الـ FK رايح على `profiles` |
| **provider profile id** | `nurse_profiles.id` أو `physiotherapist_profiles.id`. سطر الكادر، مش المستخدم. | اسم العمود `nurse_id` / `physio_id`، والـ FK رايح على `nurse_profiles` / `physiotherapist_profiles` |

`auth.uid()` بيرجّع **user id** دايماً. فأي عمود من النوع التاني لو اتقارن بـ
`auth.uid()` المقارنة مابتنفعش أبداً — مابترميش خطأ، بترجّع صفر صفوف أو false،
والكود بيكمّل كأن كل حاجة تمام. ده اللي كلّفنا مرتين في ليلة واحدة:

- `get_booking_payment_details`: ممرضة ماقدرتش تشوف بيانات دفع حجزها.
- `request_account_deletion`: ممرضة بتحذف حسابها زيارة مستقبلية مقبولة مالاتلغتش،
  فالحجز فضل على إن حد هيغطيه.

## الأعمدة، بنوع كل واحد

**provider profile id (متقارنش بـ auth.uid() مباشرة):**

- `bookings.nurse_id` → `nurse_profiles.id`
- `bookings.physio_id` → `physiotherapist_profiles.id`
- `reviews.nurse_id` → `nurse_profiles.id`، `reviews.physio_id` → `physiotherapist_profiles.id`
- `nurse_availability.nurse_id`، `nurse_documents.nurse_id`، `nurse_wallets.nurse_id`،
  `nurse_contracts.nurse_id`، `financial_transactions.nurse_id` → `nurse_profiles.id`
- `physiotherapist_documents.physio_id` → `physiotherapist_profiles.id`

**user id (مقارنته بـ auth.uid() صح):**

- `nurse_profiles.user_id`، `physiotherapist_profiles.user_id` → `profiles.id`
- `bookings.patient_id`، وكل `patient_id` تاني → `profiles.id`
- `notifications.user_id`، `push_tokens.user_id`، `app_errors.user_id` → `profiles.id`
- `provider_locations.provider_id`، `provider_presence.provider_id`،
  `provider_events.provider_id`، `booking_offers.provider_id`،
  `visit_reports.provider_id`، `payments.provider_id` → `profiles.id`
- `emergency_alerts.nurse_user_id`، `booking_arrival_checks.nurse_user_id` → `profiles.id`
- `nurse_wallets.nurse_user_id`، `financial_transactions.nurse_user_id`،
  `nurse_contracts.nurse_user_id` → `profiles.id`

**الاستثناء اللي بيغلّط الناس:** `physio_cases.physio_id` و `physio_plans.physio_id`
رايحين على **`profiles.id`** (user id)، مش على `physiotherapist_profiles.id` —
عكس `bookings.physio_id` بالحرف. ده مش تناقض مقصود، بس ده اللي هو عليه، وسياسات
`physio_*` كلها مبنية على كده وهي صح.

## الدوال: كل واحدة بتاخد إيه

| الدالة | البارامتر | الفضاء |
|---|---|---|
| `create_booking_with_verified_supplies` | `p_provider_id` | **provider profile id** (بيتحط في `bookings.nurse_id` على طول) |
| `reassign_booking` | `p_new_provider_id` | **user id** (بتحلّه بـ `np.user_id = p_new_provider_id`) |
| `assign_booking_request` | `p_provider_id` | **user id** (نفس الحل) |
| `get_booking_payment_details` | `p_booking_id` | — (بتحل الكادر بنفسها) |
| `raise_emergency` / `record_arrival` | — | بتسجّل `auth.uid()` في `*_user_id` |

فدالتين معناهم «الكادر ده» وبيختلفوا في الفضاء. ده مش باج النهارده لأن
الاتنين صح، بس أي حد جديد هيقلّد واحدة منهم ويغلط في التانية.

## القاعدة

1. قبل أي مقارنة أو فلترة، اسأل: العمود ده الـ FK بتاعه رايح فين؟
   `select pg_get_constraintdef(oid) from pg_constraint where conrelid='bookings'::regclass and contype='f';`
2. لو العمود provider profile id، حلّ الكادر الأول:
   `exists (select 1 from nurse_profiles np where np.id = b.nurse_id and np.user_id = auth.uid())`
3. في RLS، لو السياسة المفروض تخص المستخدم، خليها على عمود user id. لو مفيش
   عمود user id على الجدول، اكتب السياسة بـ `exists` على جدول الكادر.
4. في الدوال `security definer`، متعتمدش على إن اسم البارامتر بيقول فضاها —
   اقرأ الـ `select` اللي جواه.

## `is_active` مش `on_duty` — الاتنين بيفرقوا حرف واحد وبيعملوا حاجتين

| | مين بيغيّرها | بتعني إيه |
|---|---|---|
| `nurse_profiles.is_active` / `physiotherapist_profiles.is_active` | الأدمن بس (الاعتماد). الكادر نفسه ممنوع، والحماية بترجّع القيمة القديمة بصمت | هل الحساب مدرج ونشط على المنصة |
| `provider_presence.on_duty` | الكادر نفسه، بمفتاح «متاح للشغل» (`set_on_duty`) | هل هي مستعدة تستقبل شغل النهاردة |

`offer_booking_request` بتحتاج الاتنين: `is_active` (مدرجة) و`on_duty` (متاحة).
قفل الخدمة بيقفل التانية بس. أي كود بيخلط بينهم بيخلّي قرار يوم يشيل حساب من
الإدراج — وده حصل فعلاً في مفتاح الخدمة في الموقع قبل ما يتصلح.
