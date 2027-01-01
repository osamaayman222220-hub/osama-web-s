-- ════════════════════════════════════════════════════════════════════════════
-- رعاية | balance عمود محسوب + شيل commission_credit
-- ════════════════════════════════════════════════════════════════════════════
--
-- balance: ثلاث شاشات (لوحة الممرض، لوحة العلاج الطبيعي، لوحة الإدارة) بتقراه
-- كصافي مستحقات الكادر — وده المعنى الصح. المشكلة كانت إن مفيش حاجة بتحدّثه.
-- بقى عمود generated دايماً = pending_payouts - commission_debt، فمستحيل يبقى
-- غلط ومستحيل حد ينسى يحدّثه، والكتابة المباشرة عليه بترفض من القاعدة نفسها.
-- الصفوف القديمة كانت أصلاً مساوية للمعادلة دي (٠ - ١٦٥ = -١٦٥ …)، فالتحويل
-- بينتج نفس الأرقام.
--
-- commission_credit: مفيش دالة ولا صفحة ولا edge function بتقراه أو بتكتبه.
-- اتشال.
-- ════════════════════════════════════════════════════════════════════════════

alter table public.nurse_wallets drop column if exists balance;
alter table public.nurse_wallets
  add column balance numeric generated always as
    (coalesce(pending_payouts, 0) - coalesce(commission_debt, 0)) stored;

alter table public.nurse_wallets drop column if exists commission_credit;
