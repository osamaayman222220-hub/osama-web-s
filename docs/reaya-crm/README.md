# CRM رعاية

دليل مقدمي الخدمة على منصة رعاية، مقسوم بالمحافظة: كل محافظة ليها عدّاداتها وقايمتها لوحدها،
وفيه فلتر بين التمريض المنزلي والعلاج الطبيعي.

- الموقع كله بيتقرأ لايف من مشروع Supabase بتاع رعاية (tfolrgauojmbeofartaq):
  profiles + nurse_profiles / physiotherapist_profiles + nurse_documents / physiotherapist_documents.
- الدخول لحساب المدير بس: تسجيل دخول على نفس مشروع Supabase، وبعدها نفس شرط لوحة الإدارة
  (profiles.role = 'admin').
- القايمة بتاعة المحافظات بتتبني من البيانات نفسها، مش من لستة ثابتة. مقدم الخدمة اللي
  محافظته فاضية على profile بياخد محافظة ملفه (nurse_profiles / physiotherapist_profiles)،
  واللي مالوش محافظة خالص بيظهر تحت «بدون محافظة».

## الملفات
- `index.html` — مدخل الموقع.
- `pages/providers.html` — الدليل (المحافظات + الفلتر + كروت المقدمين).
- `pages/login.html` — دخول مدير النظام.
- `assets/css/*` — نفس تنظيم CARAK CRM: main / layout / components / dashboard / responsive + providers.
- `assets/js/*` — config (إعدادات المشروع والمفاتيح العامة)، supabase، auth، app، navigation، providers، login.

## النشر
GitHub Pages من فرع `main` على الجذر (فيه `.nojekyll`). مفيش أي أسرار في الكود،
المفتاح الموجود هو publishable/anon بتاع المتصفح.
