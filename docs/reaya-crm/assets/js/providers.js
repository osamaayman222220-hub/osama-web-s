/**
 * REAYA CRM - Provider directory, one independent view per governorate.
 *
 * Reads the real provider records:
 *   profiles (role = nurse | physiotherapist)  -> who the person is, governorate, city, phone
 *   nurse_profiles / physiotherapist_profiles  -> verification, contract, price, experience
 *   nurse_documents / physiotherapist_documents -> uploaded documents and their review state
 *
 * The governorate list is built from the data, never from a fixed list.
 */

import { getSupabaseClient, withTimeout } from './supabase.js';
import { escapeHtml, formatEGP, formatDate, formatNumber, phoneInfo, showToast } from './app.js';
import {
  ROLE_LABELS,
  VERIFICATION_STATUS,
  CONTRACT_STATUS,
  DOCUMENT_LABELS,
  DOC_REVIEW_LABELS,
} from './config.js';

const UNASSIGNED_KEY = '__unassigned__';
const STATUS_ORDER = { approved: 0, pending: 1, rejected: 2, suspended: 3, none: 4, no_profile: 5 };

/** The 27 governorates, used only to print a clean name for a value found in the data. */
const CANONICAL_GOVERNORATES = [
  'القاهرة', 'الجيزة', 'الإسكندرية', 'الدقهلية', 'الشرقية', 'الغربية', 'المنوفية', 'القليوبية',
  'البحيرة', 'كفر الشيخ', 'دمياط', 'بورسعيد', 'الإسماعيلية', 'السويس', 'شمال سيناء', 'جنوب سيناء',
  'الفيوم', 'بني سويف', 'المنيا', 'أسيوط', 'سوهاج', 'قنا', 'الأقصر', 'أسوان', 'البحر الأحمر',
  'الوادي الجديد', 'مطروح',
];

function govKey(raw) {
  let s = String(raw == null ? '' : raw).trim();
  if (!s) return '';
  s = s
    .replace(/[\u064B-\u0652\u0640]/g, '')
    .replace(/[أإآ]/g, 'ا')
    .replace(/ى/g, 'ي')
    .replace(/ة/g, 'ه')
    .replace(/\s+/g, ' ')
    .trim();
  return s;
}

const CANON_BY_KEY = new Map(CANONICAL_GOVERNORATES.map((name) => [govKey(name), name]));

function govDisplayName(raw) {
  const key = govKey(raw);
  if (!key) return '';
  return CANON_BY_KEY.get(key) || String(raw).trim();
}

function firstNonEmpty(...values) {
  for (const value of values) {
    if (value !== null && value !== undefined && String(value).trim() !== '') return String(value).trim();
  }
  return '';
}

function groupBy(rows, key) {
  const map = new Map();
  for (const row of rows || []) {
    const id = row[key];
    if (!map.has(id)) map.set(id, []);
    map.get(id).push(row);
  }
  return map;
}

function documentSummary(rows) {
  const list = (rows || []).map((doc) => ({
    type: doc.document_type,
    label: DOCUMENT_LABELS[doc.document_type] || doc.document_type,
    status: doc.review_status || 'pending',
  }));
  return {
    list,
    total: list.length,
    approved: list.filter((d) => d.status === 'approved').length,
    pending: list.filter((d) => d.status === 'pending').length,
    rejected: list.filter((d) => d.status === 'rejected').length,
  };
}

function buildProviders({ profiles, nurses, physios, nurseDocs, physioDocs }) {
  const nurseByUser = new Map((nurses || []).map((row) => [row.user_id, row]));
  const physioByUser = new Map((physios || []).map((row) => [row.user_id, row]));
  const nurseDocsById = groupBy(nurseDocs, 'nurse_id');
  const physioDocsById = groupBy(physioDocs, 'physio_id');

  return (profiles || []).map((profile) => {
    const isPhysio = profile.role === 'physiotherapist';
    const providerRow = isPhysio ? physioByUser.get(profile.id) : nurseByUser.get(profile.id);
    const docs = isPhysio
      ? documentSummary(physioDocsById.get(providerRow?.id))
      : documentSummary(nurseDocsById.get(providerRow?.id));

    const governorate = firstNonEmpty(profile.governorate, providerRow?.governorate);
    const city = firstNonEmpty(profile.city, providerRow?.city);
    const statusKey = providerRow
      ? (VERIFICATION_STATUS[providerRow.verification_status] ? providerRow.verification_status : 'none')
      : 'no_profile';

    return {
      id: profile.id,
      name: profile.full_name || '(بدون اسم)',
      role: profile.role,
      phone: profile.phone || '',
      email: profile.email || '',
      governorate,
      govKey: govKey(governorate),
      city,
      statusKey,
      status: VERIFICATION_STATUS[statusKey],
      contractKey: providerRow?.contract_status || '',
      contractLabel: CONTRACT_STATUS[providerRow?.contract_status] || '—',
      price: isPhysio ? providerRow?.session_price : providerRow?.visit_price,
      specialization: providerRow?.specialization || '',
      experienceYears: providerRow?.experience_years,
      licenseNumber: providerRow?.license_number || '',
      qualifications: providerRow?.qualifications || '',
      rejectionReason: providerRow?.rejection_reason || '',
      archived: Boolean(providerRow?.archived_at),
      verifiedFlag: providerRow?.verified === true,
      providerActive: providerRow?.is_active,
      accountActive: profile.is_active !== false && !profile.suspended_at,
      hasProfile: Boolean(providerRow),
      joinedAt: profile.created_at,
      docs,
    };
  });
}

function groupProviders(providers) {
  const groups = new Map();
  for (const provider of providers) {
    const key = provider.govKey || UNASSIGNED_KEY;
    if (!groups.has(key)) {
      groups.set(key, {
        key,
        name: provider.govKey ? govDisplayName(provider.governorate) : 'بدون محافظة',
        providers: [],
      });
    }
    groups.get(key).providers.push(provider);
  }

  const list = [...groups.values()];
  for (const group of list) {
    group.providers.sort((a, b) => {
      const byStatus = (STATUS_ORDER[a.statusKey] ?? 9) - (STATUS_ORDER[b.statusKey] ?? 9);
      if (byStatus !== 0) return byStatus;
      return a.name.localeCompare(b.name, 'ar');
    });
    group.counts = {
      total: group.providers.length,
      nurse: group.providers.filter((p) => p.role === 'nurse').length,
      physio: group.providers.filter((p) => p.role === 'physiotherapist').length,
      approved: group.providers.filter((p) => p.statusKey === 'approved').length,
      pending: group.providers.filter((p) => p.statusKey === 'pending').length,
      rejected: group.providers.filter((p) => p.statusKey === 'rejected').length,
      suspended: group.providers.filter((p) => p.statusKey === 'suspended').length,
      noProfile: group.providers.filter((p) => p.statusKey === 'no_profile').length,
      pendingDocs: group.providers.reduce((sum, p) => sum + p.docs.pending, 0),
    };
  }

  const assigned = list.filter((g) => g.key !== UNASSIGNED_KEY).sort((a, b) => {
    if (b.counts.total !== a.counts.total) return b.counts.total - a.counts.total;
    return a.name.localeCompare(b.name, 'ar');
  });
  const unassigned = list.filter((g) => g.key === UNASSIGNED_KEY);
  return [...assigned, ...unassigned];
}

function statusPill(provider) {
  const status = provider.status || VERIFICATION_STATUS.none;
  return `<span class="status-pill ${status.cls}">${escapeHtml(status.ar)}</span>`;
}

function roleBadge(role) {
  const meta = ROLE_LABELS[role] || { short: role };
  return `<span class="role-badge ${role}">${escapeHtml(meta.short)}</span>`;
}

function docPills(docs) {
  if (!docs.total) {
    return '<span class="doc-pill no">مفيش مستندات مرفوعة</span>';
  }
  return docs.list
    .map((doc) => {
      const meta = DOC_REVIEW_LABELS[doc.status] || { ar: doc.status, cls: '' };
      return `<span class="doc-pill ${meta.cls}" title="${escapeHtml(doc.label)} — ${escapeHtml(meta.ar)}">${escapeHtml(doc.label)} · ${escapeHtml(meta.ar)}</span>`;
    })
    .join('');
}

function providerFlags(provider, duplicates) {
  const flags = [];
  if (!provider.hasProfile) flags.push('ملف مقدم الخدمة غير موجود');
  if (!provider.phone) flags.push('مفيش رقم هاتف');
  if (provider.statusKey === 'approved' && provider.providerActive === false) flags.push('معتمد لكن الحساب غير مفعّل');
  if (provider.archived) flags.push('مؤرشف');
  if (provider.phone) {
    const phoneKey = provider.phone.replace(/\D/g, '').slice(-10);
    if (phoneKey && (duplicates.get(phoneKey) || 0) > 1) flags.push('رقم هاتف مكرر');
  }
  if (provider.statusKey === 'rejected' && provider.rejectionReason) {
    flags.push(`سبب الرفض: ${provider.rejectionReason}`);
  }
  return flags;
}

function renderProviderCard(provider, duplicates) {
  const phone = phoneInfo(provider.phone);
  const flags = providerFlags(provider, duplicates);
  const priceLabel = provider.role === 'physiotherapist' ? 'سعر الجلسة' : 'سعر الزيارة';
  const lines = [];

  if (provider.specialization) {
    lines.push(`<div class="provider-line"><span class="k">التخصص</span><span class="v">${escapeHtml(provider.specialization)}</span></div>`);
  }
  lines.push(`<div class="provider-line"><span class="k">${priceLabel}</span><span class="v">${escapeHtml(formatEGP(provider.price))}</span></div>`);
  if (provider.experienceYears !== null && provider.experienceYears !== undefined) {
    lines.push(`<div class="provider-line"><span class="k">سنوات الخبرة</span><span class="v">${formatNumber(provider.experienceYears)}</span></div>`);
  }
  lines.push(`<div class="provider-line"><span class="k">الهاتف</span><span class="v">${
    phone.shown
      ? `<a href="tel:${escapeHtml(phone.tel)}" dir="ltr">${escapeHtml(phone.shown)}</a>`
      : '<span class="text-muted">—</span>'
  }</span></div>`);
  lines.push(`<div class="provider-line"><span class="k">العقد</span><span class="v">${escapeHtml(provider.contractLabel)}</span></div>`);

  return `
    <article class="provider-card role-${provider.role}">
      <div class="provider-top">
        <div>
          <div class="provider-name">${escapeHtml(provider.name)}</div>
          <div class="text-muted" style="font-size:12px">
            ${escapeHtml(provider.city || 'مدينة غير محددة')} · انضم ${escapeHtml(formatDate(provider.joinedAt))}
          </div>
        </div>
        <div style="display:flex;flex-direction:column;gap:6px;align-items:flex-end">
          ${roleBadge(provider.role)}
          ${statusPill(provider)}
        </div>
      </div>
      <div class="provider-lines">${lines.join('')}</div>
      <div class="doc-pills">${docPills(provider.docs)}</div>
      ${flags.length ? `<div class="flex-gap">${flags.map((flag) => `<span class="flag">! ${escapeHtml(flag)}</span>`).join('')}</div>` : ''}
      <div class="provider-foot">
        ${phone.tel ? `<a class="btn btn-sm btn-primary" href="tel:${escapeHtml(phone.tel)}">اتصال</a>` : ''}
        <span class="text-muted" style="font-size:11.5px">
          المستندات: ${formatNumber(provider.docs.total)}
          (${formatNumber(provider.docs.approved)} معتمد · ${formatNumber(provider.docs.pending)} قيد المراجعة)
        </span>
      </div>
    </article>`;
}

function governorateWarnings(group) {
  const warnings = [];
  const noProfile = group.providers.filter((p) => !p.hasProfile);
  const noPhone = group.providers.filter((p) => !p.phone);
  const approvedInactive = group.providers.filter((p) => p.statusKey === 'approved' && p.providerActive === false);
  const noDocs = group.providers.filter((p) => p.hasProfile && p.docs.total === 0);
  const approvedNoDocs = group.providers.filter((p) => p.statusKey === 'approved' && p.docs.approved === 0);

  if (noProfile.length) {
    warnings.push(`${formatNumber(noProfile.length)} حساب بدور مقدم خدمة لكن من غير ملف مقدم خدمة (${noProfile.map((p) => p.name).join('، ')}) — مش هيظهروا للعملاء ومش بيتحسب لهم سعر أو حالة تحقق.`);
  }
  if (noPhone.length) {
    warnings.push(`${formatNumber(noPhone.length)} حساب من غير رقم هاتف (${noPhone.map((p) => p.name).join('، ')}).`);
  }
  if (approvedInactive.length) {
    warnings.push(`${formatNumber(approvedInactive.length)} مقدم معتمد لكن حسابه مش مفعّل (is_active = false) — مش هيستقبل حجوزات.`);
  }
  if (noDocs.length) {
    warnings.push(`${formatNumber(noDocs.length)} مقدم من غير أي مستند مرفوع (${noDocs.map((p) => p.name).join('، ')}).`);
  }
  if (approvedNoDocs.length) {
    warnings.push(`${formatNumber(approvedNoDocs.length)} مقدم حالته «معتمد» من غير أي مستند معتمد.`);
  }
  return warnings;
}

function duplicatePhones(providers) {
  const counts = new Map();
  for (const provider of providers) {
    if (!provider.phone) continue;
    const key = provider.phone.replace(/\D/g, '').slice(-10);
    counts.set(key, (counts.get(key) || 0) + 1);
  }
  return counts;
}

export async function mountProvidersPage(ctx) {
  if (ctx.blocked) return;

  const supabase = getSupabaseClient();
  const state = { providers: [], groups: [], selectedKey: null, service: 'all', query: '' };

  const chipsEl = document.getElementById('gov-chips');
  const viewEl = document.getElementById('gov-view');
  const subEl = document.getElementById('gov-picker-sub');
  const searchEl = document.getElementById('provider-search');
  const updatedEl = document.getElementById('last-updated');

  function readHashKey() {
    const match = /gov=([^&]+)/.exec(window.location.hash || '');
    return match ? decodeURIComponent(match[1]) : null;
  }

  function setHashKey(key) {
    const hash = `#gov=${encodeURIComponent(key)}`;
    if (window.location.hash !== hash) {
      window.history.replaceState(null, '', hash);
    }
  }

  function renderChips() {
    if (!chipsEl) return;
    if (!state.groups.length) {
      chipsEl.innerHTML = '<div class="crm-empty">مفيش مقدمي خدمة مسجلين على المنصة لسه.</div>';
      return;
    }
    chipsEl.innerHTML = state.groups
      .map((group) => `
        <button type="button" class="gov-chip ${state.selectedKey === group.key ? 'active' : ''} ${group.key === UNASSIGNED_KEY ? 'is-unassigned' : ''}"
          data-gov="${escapeHtml(group.key)}">
          <span>${escapeHtml(group.name)}</span>
          <span class="gov-count">${formatNumber(group.counts.total)}</span>
        </button>
      `)
      .join('');

    chipsEl.querySelectorAll('.gov-chip').forEach((chip) => {
      chip.addEventListener('click', () => {
        state.selectedKey = chip.dataset.gov;
        state.service = 'all';
        state.query = '';
        if (searchEl) searchEl.value = '';
        setHashKey(state.selectedKey);
        renderChips();
        renderGovernorate();
      });
    });
  }

  function serviceCounts(group) {
    return {
      all: group.counts.total,
      nurse: group.counts.nurse,
      physiotherapist: group.counts.physio,
    };
  }

  function visibleProviders(group) {
    let list = group.providers;
    if (state.service !== 'all') list = list.filter((p) => p.role === state.service);
    const query = state.query.trim().toLowerCase();
    if (query) {
      list = list.filter((p) =>
        [p.name, p.phone, p.city, p.specialization]
          .filter(Boolean)
          .some((value) => String(value).toLowerCase().includes(query))
      );
    }
    return list;
  }

  function renderGovernorate() {
    if (!viewEl) return;
    const group = state.groups.find((g) => g.key === state.selectedKey);
    if (!group) {
      viewEl.innerHTML = '<div class="crm-card"><div class="crm-empty">اختار محافظة من فوق عشان تشوف مقدمي الخدمة بتوعها.</div></div>';
      return;
    }

    const counts = serviceCounts(group);
    const list = visibleProviders(group);
    const duplicates = duplicatePhones(group.providers);
    const warnings = governorateWarnings(group);

    viewEl.innerHTML = `
      <div class="crm-card mb-16">
        <div class="gov-head">
          <div>
            <h3>${escapeHtml(group.name)}</h3>
            <div class="gov-head-meta">
              ${formatNumber(counts.all)} مقدمي خدمة · ${formatNumber(counts.nurse)} ${escapeHtml(ROLE_LABELS.nurse.short)}
              · ${formatNumber(counts.physiotherapist)} ${escapeHtml(ROLE_LABELS.physiotherapist.short)}
            </div>
          </div>
          <div class="service-tabs" id="service-tabs">
            <button type="button" class="service-tab ${state.service === 'all' ? 'active' : ''}" data-service="all">
              الكل <span class="tab-count">${formatNumber(counts.all)}</span>
            </button>
            <button type="button" class="service-tab ${state.service === 'nurse' ? 'active' : ''}" data-service="nurse">
              ${escapeHtml(ROLE_LABELS.nurse.short)} <span class="tab-count">${formatNumber(counts.nurse)}</span>
            </button>
            <button type="button" class="service-tab ${state.service === 'physiotherapist' ? 'active' : ''}" data-service="physiotherapist">
              ${escapeHtml(ROLE_LABELS.physiotherapist.short)} <span class="tab-count">${formatNumber(counts.physiotherapist)}</span>
            </button>
          </div>
        </div>
        <div class="crm-grid gov-kpis">
          <div class="crm-card crm-kpi-card">
            <div class="crm-kpi-label">إجمالي المقدمين</div>
            <div class="crm-kpi-value">${formatNumber(counts.all)}</div>
          </div>
          <div class="crm-card crm-kpi-card">
            <div class="crm-kpi-label">معتمدون</div>
            <div class="crm-kpi-value text-success">${formatNumber(group.counts.approved)}</div>
          </div>
          <div class="crm-card crm-kpi-card">
            <div class="crm-kpi-label">قيد المراجعة</div>
            <div class="crm-kpi-value text-warning">${formatNumber(group.counts.pending)}</div>
          </div>
          <div class="crm-card crm-kpi-card">
            <div class="crm-kpi-label">مرفوض / موقوف</div>
            <div class="crm-kpi-value text-danger">${formatNumber(group.counts.rejected + group.counts.suspended)}</div>
          </div>
          <div class="crm-card crm-kpi-card">
            <div class="crm-kpi-label">مستندات بانتظار المراجعة</div>
            <div class="crm-kpi-value">${formatNumber(group.counts.pendingDocs)}</div>
          </div>
          <div class="crm-card crm-kpi-card">
            <div class="crm-kpi-label">مدن مغطاة</div>
            <div class="crm-kpi-value">${formatNumber(new Set(group.providers.map((p) => p.city).filter(Boolean)).size)}</div>
          </div>
        </div>
      </div>

      <div class="provider-grid" id="provider-grid">
        ${list.length
          ? list.map((provider) => renderProviderCard(provider, duplicates)).join('')
          : `<div class="crm-card"><div class="crm-empty">مفيش نتائج في ${escapeHtml(group.name)} بالفلتر الحالي.</div></div>`}
      </div>

      <div class="crm-card gov-warnings">
        <h3 class="crm-card-title">ملاحظات على بيانات ${escapeHtml(group.name)}</h3>
        ${warnings.length
          ? `<ul>${warnings.map((warning) => `<li>${escapeHtml(warning)}</li>`).join('')}</ul>`
          : '<p class="text-muted" style="margin:0">مفيش ملاحظات على بيانات المحافظة دي.</p>'}
      </div>
    `;

    viewEl.querySelectorAll('.service-tab').forEach((tab) => {
      tab.addEventListener('click', () => {
        state.service = tab.dataset.service;
        renderGovernorate();
      });
    });
  }

  async function reload() {
    if (chipsEl) chipsEl.innerHTML = '<div class="crm-loading">جاري تحميل مقدمي الخدمة...</div>';
    if (viewEl) viewEl.innerHTML = '';

    try {
      const [profilesRes, nursesRes, physiosRes, nurseDocsRes, physioDocsRes] = await withTimeout(
        Promise.all([
          supabase.from('profiles')
            .select('id, full_name, phone, email, role, governorate, city, is_active, suspended_at, created_at')
            .in('role', ['nurse', 'physiotherapist'])
            .order('created_at', { ascending: true }),
          supabase.from('nurse_profiles')
            .select('id, user_id, governorate, city, specialization, verification_status, verified, is_active, contract_status, visit_price, experience_years, license_number, qualifications, rejection_reason, archived_at'),
          supabase.from('physiotherapist_profiles')
            .select('id, user_id, governorate, city, specialization, verification_status, verified, is_active, accepting_bookings, contract_status, session_price, experience_years, license_number, qualifications, rejection_reason, archived_at'),
          supabase.from('nurse_documents').select('nurse_id, document_type, review_status'),
          supabase.from('physiotherapist_documents').select('physio_id, document_type, review_status'),
        ]),
        20000
      );

      const firstError = [profilesRes, nursesRes, physiosRes, nurseDocsRes, physioDocsRes].find((res) => res.error);
      if (firstError) throw firstError.error;

      state.providers = buildProviders({
        profiles: profilesRes.data || [],
        nurses: nursesRes.data || [],
        physios: physiosRes.data || [],
        nurseDocs: nurseDocsRes.data || [],
        physioDocs: physioDocsRes.data || [],
      });
      state.groups = groupProviders(state.providers);

      const hashKey = readHashKey();
      const stillExists = state.groups.some((group) => group.key === hashKey);
      state.selectedKey = stillExists
        ? hashKey
        : (state.selectedKey && state.groups.some((g) => g.key === state.selectedKey) ? state.selectedKey : state.groups[0]?.key || null);

      if (state.selectedKey) setHashKey(state.selectedKey);

      const assignedCount = state.groups.filter((g) => g.key !== UNASSIGNED_KEY).length;
      if (subEl) {
        subEl.textContent = `${formatNumber(assignedCount)} محافظة فيها مقدمي خدمة · ${formatNumber(state.providers.length)} مقدم خدمة إجمالاً`;
      }
      if (updatedEl) {
        updatedEl.textContent = `آخر تحديث ${new Date().toLocaleTimeString('ar-EG-u-nu-latn', { hour: '2-digit', minute: '2-digit' })}`;
      }

      renderChips();
      renderGovernorate();
    } catch (err) {
      if (chipsEl) chipsEl.innerHTML = `<div class="crm-empty text-danger">تعذر تحميل البيانات: ${escapeHtml(err.message || String(err))}</div>`;
      showToast(`تعذر تحميل البيانات: ${err.message || err}`, 'error');
    }
  }

  searchEl?.addEventListener('input', () => {
    state.query = searchEl.value || '';
    renderGovernorate();
  });

  document.getElementById('btn-refresh')?.addEventListener('click', reload);
  window.addEventListener('hashchange', () => {
    const key = readHashKey();
    if (key && state.groups.some((group) => group.key === key)) {
      state.selectedKey = key;
      renderChips();
      renderGovernorate();
    }
  });

  await reload();
}
