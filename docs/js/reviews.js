// ============================================================
// رعايه | REAYA — Public ratings & reviews
// ------------------------------------------------------------
// لماذا هذا الملف:
// عرض public_nurses يعيد avg_rating = 0 و review_count = 0 لكل الكوادر
// لأن التريجر الذي يعيد حساب التقييمات غير موجود، وجدول reviews نفسه
// مقروء للزائر. لذلك نحسب المتوسط وعدد التقييمات في المتصفح من صفوف
// reviews الحقيقية، ونستبعد صفوف الاختبار («5»، «فحل»، تعليقات بلا حروف).
// التقييمات المعروضة هنا هي بيانات حقيقية من القاعدة، لا أرقام مكتوبة يدوياً.
// ============================================================

(function (window) {
  'use strict';

  const CACHE_TTL_MS = 60 * 1000;

  // تعليقات اختبار معروفة في البيانات الحالية (تُستبعد من العرض فقط،
  // والتنظيف النهائي يتم بسكريبت sql/cleanup_test_reviews.sql)
  const JUNK_COMMENTS = ['5', 'فحل', 'تجربة', 'تجريبي', 'تجريبية', 'تست', 'test', 'aaa', 'xxx'];

  let cache = null;
  let cacheAt = 0;
  let inflight = null;

  function hasLetters(text) {
    return /[\u0600-\u06FFa-zA-Z]/.test(text);
  }

  function cleanComment(raw) {
    const text = String(raw === null || raw === undefined ? '' : raw).trim();
    if (!text) return '';
    if (!hasLetters(text)) return '';                 // "5" أو أرقام فقط
    if (text.length < 3) return '';                    // "؟" أو حرف واحد
    if (JUNK_COMMENTS.indexOf(text.toLowerCase()) !== -1) return '';
    return text;
  }

  function normalize(row) {
    if (!row) return null;
    const rating = Math.round(Number(row.rating));
    if (!Number.isFinite(rating) || rating < 1 || rating > 5) return null;

    const rawComment = String(row.comment === null || row.comment === undefined ? '' : row.comment).trim();
    const comment = cleanComment(rawComment);
    // تعليق موجود لكنه غير صالح = صف اختبار، يُستبعد بالكامل
    if (rawComment && !comment) return null;

    return {
      id: row.id,
      rating: rating,
      comment: comment,
      created_at: row.created_at || null,
      nurse_id: row.nurse_id || null,
      physio_id: row.physio_id || row.physiotherapist_id || null
    };
  }

  async function fetchRows() {
    const sb = window.getSupabase ? window.getSupabase() : null;
    if (!sb) return [];

    // نقرأ الأعمدة العامة فقط (بدون patient_id) من الجدول المقروء للزائر
    const res = await sb
      .from('public_reviews')
      .select('id, rating, comment, created_at, nurse_id, physio_id')
      .order('created_at', { ascending: false })
      .limit(200);

    if (res.error) {
      console.warn('CareReviews: تعذّر تحميل التقييمات:', res.error.message);
      return [];
    }

    return (res.data || []).map(normalize).filter(Boolean);
  }

  async function load(force) {
    const fresh = cache && (Date.now() - cacheAt < CACHE_TTL_MS);
    if (fresh && !force) return cache;
    if (inflight) return inflight;

    inflight = fetchRows()
      .then(rows => {
        cache = rows;
        cacheAt = Date.now();
        inflight = null;
        return rows;
      })
      .catch(err => {
        console.warn('CareReviews: خطأ غير متوقع:', err);
        inflight = null;
        cache = cache || [];
        return cache;
      });

    return inflight;
  }

  function forProvider(providerId) {
    if (!providerId) return { avg: 0, count: 0, list: [] };
    const list = (cache || []).filter(r => r.nurse_id === providerId || r.physio_id === providerId);
    if (list.length === 0) return { avg: 0, count: 0, list: [] };
    const sum = list.reduce((acc, r) => acc + r.rating, 0);
    return {
      avg: Math.round((sum / list.length) * 10) / 10,
      count: list.length,
      list: list
    };
  }

  function latest(limit) {
    const n = Number(limit) || 3;
    return (cache || []).slice(0, n);
  }

  function clear() {
    cache = null;
    cacheAt = 0;
    inflight = null;
  }

  window.CareReviews = {
    load: load,
    forProvider: forProvider,
    latest: latest,
    clear: clear,
    cleanComment: cleanComment
  };

})(window);
