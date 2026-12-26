# رؤوس الأمان في موقع رعايه — الوضع الحقيقي وحدوده

الموقع مستضاف على GitHub Pages، ودي حاجة لازم تتقال بوضوح: **GitHub Pages مش بيدعم أي رؤوس HTTP مخصّصة**
(لا `_headers` زي Netlify، ولا `netlify.toml`، ولا `vercel.json`، ولا Cloudflare Worker في الريبو).
الرؤوس اللي بتيجي من السيرفر حاليًا هي `strict-transport-security` بس، وهي جاية من GitHub نفسه.

## اللي اتعمل فعلًا (بدون أي حساب جديد)

1. **سياسة CSP داخل كل صفحة** (`<meta http-equiv="Content-Security-Policy">`) موجودة في كل صفحات الموقع
   العامة ولوحات التحكم (20 صفحة تحت `docs/` و`docs/pages/`) بنفس المحتوى، وبتمنع تحميل سكربتات من أي
   دومين غير الموقع نفسه و`cdn.jsdelivr.net`، وبتمنع `object`/`base` الخارجية، وبتحدد أماكن الاتصال
   المسموحة (Supabase وOpenStreetMap بس).
2. **`<meta name="referrer" content="strict-origin-when-cross-origin">`** في كل صفحة، فمفيش تسريب
   للمسار الكامل في الـ Referer لما حد يدوس لينك خارجي.
3. **حارس ضد التضمين في iframe** (`docs/js/frame-guard.js`): الصفحة بتكسر الإطار وتنقل المتصفح للصفحة
   نفسها، ولو المتصفح منعها بتخفي المحتوى.

## اللي مش ممكن على GitHub Pages

- **`X-Frame-Options` و`Content-Security-Policy: frame-ancestors`** — الاتنين رؤوس سيرفر.
  `frame-ancestors` مكتوبة داخل `<meta>` **بيتم تجاهلها** من المتصفح، فمكانهاش في الميتا عن قصد.
  حارس الـ iframe بديل ضعيف: بيعتمد على JavaScript، ولو الصفحة اتضمّنت في إطار فيه `sandbox`
  مش هيشتغل. يعني بيقلل الخطر، مش بيقفله.
- **`X-Content-Type-Options: nosniff`** و**`Permissions-Policy`** — رؤوس سيرفر برضه.

## الطريقة الصح لو عايز الرؤوس الحقيقية

الحل اللي مش محتاج تغيير استضافة: تحط **Cloudflare** (الخطة المجانية كفاية) قدام الموقع بدومين ملكك.

1. اشترِ/اربط دومين، وضيفه في Cloudflare (Nameservers بتاعة Cloudflare).
2. في GitHub: Settings → Pages → Custom domain، وحدّث الـ DNS في Cloudflare (CNAME للدومين على
   `osamaayman222220-hub.github.io`، وProxy = **Proxied** 🟠 مش DNS only).
3. في Cloudflare: Rules → Transform Rules → Modify Response Header، وضيف:
   - `Content-Security-Policy` = نفس قيمة الميتا الموجودة في الصفحات **+ `frame-ancestors 'self'`**
   - `X-Frame-Options` = `SAMEORIGIN`
   - `X-Content-Type-Options` = `nosniff`
   - `Referrer-Policy` = `strict-origin-when-cross-origin`
   - `Permissions-Policy` = `camera=(), microphone=(), geolocation=(self)`
   - `Strict-Transport-Security` = `max-age=31536000; includeSubDomains`
4. اختبر على `https://securityheaders.com` — المفروض الدرجة تطلع A أو A+.

اللي بيشتريه: منع التضمين في iframe بشكل حقيقي (ضد Clickjacking على لوحة الأدمن)، ومنع تخمين نوع
المحتوى، وتقليل الصلاحيات الافتراضية للمتصفح، وسياسة موحدة مش معتمدة على وجود الميتا في كل صفحة.

**تكلفة**: دومين (حوالي 10–15 دولار في السنة) + شوية إعداد مرة واحدة. من غير دومين مفيش رؤوس،
وده حد GitHub Pages نفسه.

## ملاحظة على باقي أقسام الموقع

`docs/crm/` و`docs/app/` و`docs/outreach/` مش عليها ميتا CSP لحد الآن (أقسام أحدث، مش جزء من صفحات
رعايه العامة). لو هتفتح الـ CRM على دومين عام، المفروض تاخد نفس الميتا أو تتحمي بـ Cloudflare.
