/**
 * CARAK CRM - Smart Excel/CSV Importer (SheetJS v0.18.5)
 * Supports XLSX, XLS, CSV (max 15MB) for crm_leads and crm_staff.
 * Features: Formula injection sanitization, Arabic/English auto-mapping,
 * unmapped column warnings, empty-row detection, Egyptian phone normalization,
 * 20-row status preview, Skip/Update/Stop duplicate handling, batch inserts,
 * error report download, and audit logging.
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { normalizePhone, isValidPhone } from './validation.js';
import { exportToCSV, exportToExcel } from './exporter.js';
import { hasRolePermission } from './permissions.js';
import { escapeHtml, showToast } from './app.js';

const MAX_FILE_BYTES = 15 * 1024 * 1024;
const ALLOWED_EXTS = ['xlsx', 'xls', 'csv'];
const BATCH_SIZE = 50;

const LEAD_TARGET_FIELDS = [
  { key: 'full_name', ar: 'اسم العميل *', en: 'Full Name *', aliases: ['اسم العميل', 'الاسم', 'full_name', 'name', 'customer name'] },
  { key: 'phone', ar: 'رقم الهاتف *', en: 'Phone *', aliases: ['رقم الهاتف', 'الهاتف', 'الموبايل', 'تليفون', 'phone', 'mobile', 'tel'] },
  { key: 'email', ar: 'البريد الإلكتروني', en: 'Email', aliases: ['البريد الإلكتروني', 'البريد', 'الإيميل', 'email'] },
  { key: 'lead_type', ar: 'نوع العميل', en: 'Customer Type', aliases: ['نوع العميل', 'النوع', 'customer type', 'lead_type', 'type'] },
  { key: 'source', ar: 'المصدر', en: 'Source', aliases: ['المصدر', 'مصدر العميل', 'source'] },
  { key: 'governorate', ar: 'المحافظة', en: 'Governorate', aliases: ['المحافظة', 'governorate'] },
  { key: 'city', ar: 'المدينة', en: 'City', aliases: ['المدينة', 'city'] },
  { key: 'address', ar: 'العنوان', en: 'Address', aliases: ['العنوان', 'المنطقة', 'address', 'area'] },
  { key: 'stage', ar: 'المرحلة', en: 'Stage', aliases: ['المرحلة', 'stage'] },
  { key: 'assigned_to', ar: 'المسؤول', en: 'Assigned To', aliases: ['المسؤول', 'الموظف المسؤول', 'assigned_to', 'assignee'] },
  { key: 'notes', ar: 'الملاحظات', en: 'Notes', aliases: ['الملاحظات', 'ملاحظات', 'notes', 'note'] },
];

const STAFF_TARGET_FIELDS = [
  { key: 'full_name', ar: 'الاسم الكامل *', en: 'Full Name *', aliases: ['الاسم الكامل', 'الاسم', 'full_name', 'name'] },
  { key: 'email', ar: 'البريد الإلكتروني *', en: 'Email *', aliases: ['البريد الإلكتروني', 'البريد', 'email'] },
  { key: 'phone', ar: 'رقم الهاتف', en: 'Phone', aliases: ['رقم الهاتف', 'الهاتف', 'الموبايل', 'phone', 'mobile'] },
  { key: 'role', ar: 'الدور *', en: 'Role *', aliases: ['الدور', 'الصلاحية', 'role'] },
  { key: 'department', ar: 'القسم', en: 'Department', aliases: ['القسم', 'department'] },
];

const PARTNER_TARGET_FIELDS = [
  { key: 'name', ar: 'الاسم *', en: 'Name *', aliases: ['الاسم', 'اسم الشريك', 'name', 'partner'] },
  { key: 'phone', ar: 'الهاتف *', en: 'Phone *', aliases: ['الهاتف', 'الموبايل', 'رقم الهاتف', 'phone', 'mobile'] },
  { key: 'type', ar: 'النوع', en: 'Type', aliases: ['النوع', 'نوع الشريك', 'type'] },
  { key: 'area', ar: 'المنطقة', en: 'Area', aliases: ['المنطقة', 'الحي', 'area'] },
  { key: 'governorate', ar: 'المحافظة', en: 'Governorate', aliases: ['المحافظة', 'governorate'] },
  { key: 'status', ar: 'الحالة', en: 'Status', aliases: ['الحالة', 'status'] },
  { key: 'commission_pct', ar: 'نسبة العمولة %', en: 'Commission %', aliases: ['نسبة العمولة', 'العمولة', 'commission'] },
  { key: 'email', ar: 'الإيميل', en: 'Email', aliases: ['الإيميل', 'البريد الإلكتروني', 'email'] },
  { key: 'address', ar: 'العنوان', en: 'Address', aliases: ['العنوان', 'address'] },
  { key: 'notes', ar: 'ملاحظات', en: 'Notes', aliases: ['ملاحظات', 'الملاحظات', 'notes'] },
];

const PARTNER_TYPE_MAP = {
  workshop: 'workshop', 'ورشة': 'workshop', 'ورش': 'workshop',
  parts_trader: 'parts_trader', 'تاجر قطع غيار': 'parts_trader', 'تاجر': 'parts_trader',
  tow_truck: 'tow_truck', 'ونش': 'tow_truck', 'ونش إنقاذ': 'tow_truck',
  other: 'other', 'أخرى': 'other', 'اخرى': 'other',
};

const PARTNER_STATUS_MAP = {
  prospect: 'prospect', 'محتمل': 'prospect',
  contacted: 'contacted', 'تم التواصل': 'contacted',
  active: 'active', 'شغال': 'active', 'نشط': 'active',
  paused: 'paused', 'متوقف': 'paused', 'موقوف': 'paused',
  rejected: 'rejected', 'مرفوض': 'rejected',
};

const TYPE_MAP = {
  'customer': 'customer', 'عميل': 'customer',
  'parts_trader': 'parts_trader', 'تاجر قطع غيار': 'parts_trader', 'تاجر': 'parts_trader',
  'workshop': 'workshop', 'ورشة': 'workshop',
  'tow_truck': 'tow_truck', 'ونش': 'tow_truck', 'ونش إنقاذ': 'tow_truck',
};

const SOURCE_MAP = {
  'website_form': 'website_form', 'نموذج الموقع': 'website_form', 'الموقع': 'website_form',
  'company_list': 'company_list', 'قائمة الشركة': 'company_list',
  'whatsapp': 'whatsapp', 'واتساب': 'whatsapp',
  'social_media': 'social_media', 'سوشيال ميديا': 'social_media',
  'referral': 'referral', 'ترشيح': 'referral', 'إحالة': 'referral',
  'manual_entry': 'manual_entry', 'إدخال يدوي': 'manual_entry',
};

const STAGE_MAP = {
  'new_lead': 'new_lead', 'عميل جديد': 'new_lead',
  'first_contact': 'first_contact', 'أول تواصل': 'first_contact',
  'interested': 'interested', 'مهتم': 'interested',
  'negotiation': 'negotiation', 'تفاوض': 'negotiation',
  'waiting_for_decision': 'waiting_for_decision', 'بانتظار القرار': 'waiting_for_decision',
  'converted': 'converted', 'تم التحويل': 'converted',
  'lost': 'lost', 'مفقود': 'lost',
};

const ROLE_MAP = {
  'super_admin': 'super_admin', 'مدير عام': 'super_admin',
  'admin': 'admin', 'مدير إداري': 'admin', 'مدير': 'admin',
  'sales_manager': 'sales_manager', 'مدير مبيعات': 'sales_manager',
  'sales_employee': 'sales_employee', 'موظف مبيعات': 'sales_employee',
  'customer_support': 'customer_support', 'دعم العملاء': 'customer_support',
};

/** Neutralize dangerous Excel formula prefixes (=, +, -, @, tab, CR) */
export function sanitizeCellValue(val) {
  if (val === null || val === undefined) return '';
  let str = String(val).trim();
  while (/^[=+\-@\t\r]/.test(str)) {
    str = str.slice(1).trim();
  }
  return str;
}

export function autoMapColumns(headers, targetFields) {
  const mapping = {};
  for (const tf of targetFields) {
    const match = headers.find((h) => {
      const normH = String(h || '').trim().toLowerCase();
      return tf.aliases.some((a) => normH === a.toLowerCase());
    });
    mapping[tf.key] = match || '';
  }
  return mapping;
}

function isRowEmpty(row, headers) {
  return headers.every((h) => sanitizeCellValue(row[h]) === '');
}

export function validateImportRows({ mode, rawRows, headers, mapping, existingKeysSet, staffLookupMap }) {
  const validRows = [];
  const invalidRows = [];
  const previewRows = [];
  const seenInFile = new Set();
  let emptyCount = 0;

  rawRows.forEach((row, idx) => {
    const rowNum = idx + 2;
    if (isRowEmpty(row, headers)) {
      emptyCount++;
      return;
    }

    if (mode === 'partners') {
      const name = sanitizeCellValue(row[mapping.name]);
      const rawPhone = sanitizeCellValue(row[mapping.phone]);
      const phone = normalizePhone(rawPhone);
      const rawType = sanitizeCellValue(row[mapping.type]).toLowerCase();
      const rawStatus = sanitizeCellValue(row[mapping.status]).toLowerCase();
      const pctRaw = sanitizeCellValue(row[mapping.commission_pct]).replace(/[^\d.]/g, '');
      const pct = pctRaw === '' ? 10 : Number(pctRaw);

      let status = 'valid';
      let error = '';
      if (name.length < 2 || !phone) {
        status = 'missing';
        error = 'الاسم أو الهاتف ناقص';
      } else if (seenInFile.has(phone) || existingKeysSet.has(phone)) {
        status = 'duplicate';
      } else if ((rawType && !PARTNER_TYPE_MAP[rawType]) || (rawStatus && !PARTNER_STATUS_MAP[rawStatus]) || !Number.isFinite(pct) || pct < 0 || pct > 100) {
        status = 'review';
      }
      seenInFile.add(phone);
      const item = {
        rowNum,
        name,
        identifier: phone,
        status,
        error,
        isDuplicate: status === 'duplicate',
        payload: {
          name,
          phone: rawPhone || null,
          normalized_phone: phone,
          type: PARTNER_TYPE_MAP[rawType] || 'other',
          area: sanitizeCellValue(row[mapping.area]) || null,
          governorate: sanitizeCellValue(row[mapping.governorate]) || 'الشرقية',
          status: PARTNER_STATUS_MAP[rawStatus] || 'prospect',
          commission_pct: Number.isFinite(pct) ? pct : 10,
          email: sanitizeCellValue(row[mapping.email]) || null,
          address: sanitizeCellValue(row[mapping.address]) || null,
          notes: sanitizeCellValue(row[mapping.notes]) || null,
        },
      };
      if (idx < 20) previewRows.push(item);
      if (status === 'missing') invalidRows.push({ rowNum, name, phone: rawPhone, error });
      else validRows.push(item);
      return;
    }

    if (mode === 'staff') {
      const fullName = sanitizeCellValue(row[mapping.full_name]);
      const email = sanitizeCellValue(row[mapping.email]).toLowerCase();
      const rawPhone = sanitizeCellValue(row[mapping.phone]);
      const rawRole = sanitizeCellValue(row[mapping.role]).toLowerCase();
      const role = ROLE_MAP[rawRole] || 'sales_employee';
      const department = sanitizeCellValue(row[mapping.department]) || 'sales';

      let status = 'valid';
      let error = '';

      if (fullName.length < 2 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
        status = 'missing';
        error = 'الاسم أو البريد الإلكتروني غير صالح';
      } else if (seenInFile.has(email) || existingKeysSet.has(email)) {
        status = 'duplicate';
      } else if (rawRole && !ROLE_MAP[rawRole]) {
        status = 'review';
      }

      seenInFile.add(email);
      const item = {
        rowNum,
        name: fullName,
        identifier: email,
        status,
        error,
        isDuplicate: status === 'duplicate',
        payload: {
          full_name: fullName,
          email,
          phone: rawPhone || null,
          role,
          department,
          is_active: true,
        },
      };

      if (idx < 20) previewRows.push(item);
      if (status === 'missing') invalidRows.push({ rowNum, name: fullName, phone: email, error });
      else validRows.push(item);
      return;
    }

    // Leads validation
    const name = sanitizeCellValue(row[mapping.full_name]);
    const rawPhone = sanitizeCellValue(row[mapping.phone]);
    const email = sanitizeCellValue(row[mapping.email]);
    const normalizedPhone = normalizePhone(rawPhone);

    const rawType = sanitizeCellValue(row[mapping.lead_type]).toLowerCase();
    const rawSource = sanitizeCellValue(row[mapping.source]).toLowerCase();
    const rawStage = sanitizeCellValue(row[mapping.stage]).toLowerCase();
    const rawAssignee = sanitizeCellValue(row[mapping.assigned_to]).toLowerCase();

    let status = 'valid';
    let error = '';

    if (name.length < 2) {
      status = 'missing';
      error = 'اسم العميل مفقود أو قصير جدًا';
    } else if (!isValidPhone(rawPhone)) {
      status = 'invalid_phone';
      error = 'رقم الهاتف غير صحيح';
    } else if (seenInFile.has(normalizedPhone) || existingKeysSet.has(normalizedPhone)) {
      status = 'duplicate';
    } else if ((rawAssignee && !staffLookupMap.has(rawAssignee)) || (rawStage === 'lost')) {
      status = 'review';
    }

    if (normalizedPhone) seenInFile.add(normalizedPhone);

    const areaParts = [
      sanitizeCellValue(row[mapping.governorate]),
      sanitizeCellValue(row[mapping.city]),
      sanitizeCellValue(row[mapping.address]),
    ].filter(Boolean);

    const item = {
      rowNum,
      name,
      identifier: rawPhone,
      status,
      error,
      isDuplicate: status === 'duplicate',
      payload: {
        name,
        phone: rawPhone,
        normalized_phone: normalizedPhone,
        email: email && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) ? email : null,
        type: TYPE_MAP[rawType] || 'customer',
        source: SOURCE_MAP[rawSource] || 'company_list',
        area: areaParts.join(' - ') || null,
        stage: STAGE_MAP[rawStage] || 'new_lead',
        assigned_to: staffLookupMap.get(rawAssignee) || null,
        notes: sanitizeCellValue(row[mapping.notes]) || null,
        consent_given: true,
      },
    };

    if (idx < 20) previewRows.push(item);
    if (status === 'missing' || status === 'invalid_phone') {
      invalidRows.push({ rowNum, name, phone: rawPhone, error });
    } else {
      validRows.push(item);
    }
  });

  return { validRows, invalidRows, previewRows, emptyCount };
}

function statusBadge(status, lang) {
  const map = {
    valid: { ar: 'صالح', en: 'Valid', cls: 'text-success' },
    duplicate: { ar: 'مكرر', en: 'Duplicate', cls: 'text-warning' },
    missing: { ar: 'بيانات ناقصة', en: 'Missing Data', cls: 'text-danger' },
    invalid_phone: { ar: 'هاتف غير صحيح', en: 'Invalid Phone', cls: 'text-danger' },
    review: { ar: 'يحتاج مراجعة', en: 'Needs Review', cls: 'text-warning' },
  };
  const info = map[status] || map.valid;
  return `<span class="crm-pill ${info.cls}">${escapeHtml(lang === 'ar' ? info.ar : info.en)}</span>`;
}

function renderImporterInto(container, { mode = 'leads', lang = 'ar', currentStaff = null, onComplete = null }) {
  if (!window.XLSX) {
    container.innerHTML = `<div class="crm-alert crm-alert-danger">${lang === 'ar' ? 'مكتبة SheetJS (XLSX) غير متاحة في الصفحة.' : 'SheetJS XLSX library missing.'}</div>`;
    return;
  }

  if (currentStaff) {
    const reqPerm = mode === 'staff' ? 'staff.import' : (mode === 'partners' ? 'partners.manage' : 'leads.import');
    if (!hasRolePermission(currentStaff, reqPerm) && currentStaff.role !== 'super_admin') {
      container.innerHTML = `<div class="crm-alert crm-alert-danger">${lang === 'ar' ? 'ليس لديك صلاحية استيراد هذه البيانات.' : 'Permission denied for import.'}</div>`;
      return;
    }
  }

  const state = {
    mode,
    step: 1,
    fileName: '',
    fileSize: 0,
    workbook: null,
    sheetName: '',
    headers: [],
    rawRows: [],
    mapping: {},
    ignoredHeaders: new Set(),
    validation: null,
    strategy: 'skip',
    result: null,
  };

  const getTargetFields = () => (state.mode === 'staff' ? STAFF_TARGET_FIELDS : (state.mode === 'partners' ? PARTNER_TARGET_FIELDS : LEAD_TARGET_FIELDS));
  const stepLabels = lang === 'ar'
    ? ['1. رفع الملف', '2. الشيت', '3. مطابقة الأعمدة', '4. معاينة 20 صف', '5. التنفيذ', '6. التقرير']
    : ['1. Upload', '2. Sheet', '3. Mapping', '4. Preview', '5. Execute', '6. Report'];

  function loadSheet(name) {
    state.sheetName = name;
    const ws = state.workbook.Sheets[name];
    const rows = window.XLSX.utils.sheet_to_json(ws, { defval: '' });
    state.rawRows = rows;
    state.headers = rows.length ? Object.keys(rows[0]) : [];
    state.mapping = autoMapColumns(state.headers, getTargetFields());
    state.ignoredHeaders = new Set();
  }

  async function runValidation() {
    const existingKeysSet = new Set();
    const staffLookupMap = new Map();

    if (isSupabaseConfigured()) {
      try {
        const supabase = getSupabaseClient();
        if (state.mode === 'staff') {
          const { data } = await supabase.from('crm_staff').select('email');
          (data || []).forEach((s) => existingKeysSet.add(String(s.email || '').toLowerCase()));
        } else if (state.mode === 'partners') {
          const { data } = await supabase.from('crm_partners').select('normalized_phone, phone').is('deleted_at', null);
          (data || []).forEach((p) => {
            if (p.normalized_phone) existingKeysSet.add(p.normalized_phone);
            else if (p.phone) existingKeysSet.add(normalizePhone(p.phone));
          });
        } else {
          const [leadsRes, staffRes] = await Promise.all([
            supabase.from('crm_leads').select('normalized_phone'),
            supabase.from('crm_staff').select('id, full_name, email').eq('is_active', true),
          ]);
          (leadsRes.data || []).forEach((l) => existingKeysSet.add(l.normalized_phone));
          (staffRes.data || []).forEach((s) => {
            staffLookupMap.set(String(s.full_name || '').trim().toLowerCase(), s.id);
            staffLookupMap.set(String(s.email || '').trim().toLowerCase(), s.id);
          });
        }
      } catch { /* fallback if disconnected */ }
    }

    state.validation = validateImportRows({
      mode: state.mode,
      rawRows: state.rawRows,
      headers: state.headers,
      mapping: state.mapping,
      existingKeysSet,
      staffLookupMap,
    });
  }

  async function executeImport() {
    if (!isSupabaseConfigured()) {
      showToast(lang === 'ar' ? 'الاتصال بـ Supabase غير متاح — لا يمكن الحفظ بدون قاعدة البيانات' : 'Supabase not connected', 'error');
      return;
    }

    const supabase = getSupabaseClient();
    const table = state.mode === 'staff' ? 'crm_staff' : (state.mode === 'partners' ? 'crm_partners' : 'crm_leads');
    const conflictCol = state.mode === 'staff' ? 'email' : 'normalized_phone';
    const { validRows, invalidRows } = state.validation;

    if (state.strategy === 'abort' && validRows.some((r) => r.isDuplicate)) {
      showToast(lang === 'ar' ? 'تم إيقاف الاستيراد لوجود سجلات مكررة' : 'Aborted due to duplicate rows', 'warning');
      return;
    }

    let inserted = 0;
    let updated = 0;
    let skipped = 0;
    let failed = invalidRows.length;
    const errors = [...invalidRows];

    const toInsert = [];
    const toUpdate = [];
    for (const item of validRows) {
      if (item.isDuplicate) {
        if (state.strategy === 'skip') skipped++;
        else if (state.strategy === 'update') toUpdate.push(item);
      } else {
        toInsert.push(item);
      }
    }

    const totalOps = toInsert.length + toUpdate.length;
    let doneOps = 0;
    const progBar = document.getElementById('imp-prog');
    const progText = document.getElementById('imp-prog-text');

    // Batch inserts in chunks of BATCH_SIZE with row-level fallback on error
    for (let i = 0; i < toInsert.length; i += BATCH_SIZE) {
      const batch = toInsert.slice(i, i + BATCH_SIZE);
      const { error } = await supabase.from(table).insert(batch.map((b) => b.payload));
      if (!error) {
        inserted += batch.length;
      } else {
        for (const item of batch) {
          const { error: rowErr } = await supabase.from(table).insert(item.payload);
          if (rowErr) {
            failed++;
            errors.push({ rowNum: item.rowNum, name: item.name, phone: item.identifier, error: rowErr.message });
          } else {
            inserted++;
          }
        }
      }
      doneOps += batch.length;
      if (progBar) progBar.style.width = `${totalOps ? Math.round((doneOps / totalOps) * 100) : 100}%`;
      if (progText) progText.textContent = `${doneOps} / ${totalOps}`;
    }

    for (const item of toUpdate) {
      const { error } = await supabase.from(table).update(item.payload).eq(conflictCol, item.payload[conflictCol]);
      if (error) {
        failed++;
        errors.push({ rowNum: item.rowNum, name: item.name, phone: item.identifier, error: error.message });
      } else {
        updated++;
      }
      doneOps++;
      if (progBar) progBar.style.width = `${totalOps ? Math.round((doneOps / totalOps) * 100) : 100}%`;
      if (progText) progText.textContent = `${doneOps} / ${totalOps}`;
    }

    try {
      await supabase.rpc('crm_log_import', {
        p_entity_type: table,
        p_total_rows: state.rawRows.length,
        p_inserted: inserted,
        p_updated: updated,
        p_skipped: skipped,
        p_failed: failed,
        p_strategy: state.strategy,
        p_file_name: state.fileName,
      });
    } catch { /* non-fatal if 019 not yet applied */ }

    state.result = { total: state.rawRows.length, inserted, updated, skipped, failed, errors };
    state.step = 6;
    render();
  }

  function render() {
    container.innerHTML = `
      <div class="crm-steps-bar mb-16">
        ${stepLabels.map((lbl, i) => `<span class="crm-step-pill ${state.step === i + 1 ? 'active' : ''}">${escapeHtml(lbl)}</span>`).join('')}
      </div>
      <div id="imp-step-body"></div>
    `;

    const body = container.querySelector('#imp-step-body');

    if (state.step === 1) {
      body.innerHTML = `
        <div class="crm-form-grid mb-16">
          <div class="crm-field" style="max-width:280px">
            <label>${lang === 'ar' ? 'نوع البيانات المستوردة' : 'Import Target'}</label>
            <select id="imp-mode-sel" class="crm-select">
              <option value="leads" ${state.mode === 'leads' ? 'selected' : ''}>${lang === 'ar' ? 'العملاء (crm_leads)' : 'Leads (crm_leads)'}</option>
              <option value="staff" ${state.mode === 'staff' ? 'selected' : ''}>${lang === 'ar' ? 'الموظفون (crm_staff)' : 'Staff (crm_staff)'}</option>
              <option value="partners" ${state.mode === 'partners' ? 'selected' : ''}>${lang === 'ar' ? 'الموردون والشركاء (crm_partners)' : 'Partners (crm_partners)'}</option>
            </select>
          </div>
        </div>
        <div class="crm-dropzone" id="imp-dropzone">
          <p><strong>${lang === 'ar' ? 'اسحب وأفلت ملف XLSX / XLS / CSV هنا أو اضغط للاختيار' : 'Drag & drop XLSX / XLS / CSV or click to browse'}</strong></p>
          <small class="text-muted">${lang === 'ar' ? 'الحد الأقصى 15 ميجابايت' : 'Max 15 MB'}</small>
          <input type="file" id="imp-file" accept=".xlsx,.xls,.csv" hidden />
        </div>
        <div id="imp-file-err" class="crm-alert crm-alert-danger mt-16" hidden></div>
      `;

      body.querySelector('#imp-mode-sel').addEventListener('change', (e) => { state.mode = e.target.value; });
      const dz = body.querySelector('#imp-dropzone');
      const inp = body.querySelector('#imp-file');
      const errBox = body.querySelector('#imp-file-err');

      const handleFile = async (file) => {
        errBox.hidden = true;
        const ext = (file.name.split('.').pop() || '').toLowerCase();
        if (!ALLOWED_EXTS.includes(ext)) {
          errBox.hidden = false;
          errBox.textContent = lang === 'ar' ? `صيغة غير مدعومة (.${ext}). المسموح: XLSX, XLS, CSV` : `Unsupported format (.${ext})`;
          return;
        }
        if (file.size > MAX_FILE_BYTES) {
          errBox.hidden = false;
          errBox.textContent = lang === 'ar' ? 'حجم الملف يتجاوز 15 ميجابايت' : 'File exceeds 15 MB';
          return;
        }
        const buf = await file.arrayBuffer();
        state.workbook = window.XLSX.read(buf, { type: 'array' });
        state.fileName = file.name;
        state.fileSize = file.size;
        loadSheet(state.workbook.SheetNames[0]);
        state.step = 2;
        render();
      };

      dz.addEventListener('click', () => inp.click());
      inp.addEventListener('change', (e) => { if (e.target.files[0]) handleFile(e.target.files[0]); });
      dz.addEventListener('dragover', (e) => { e.preventDefault(); dz.classList.add('drag-over'); });
      dz.addEventListener('dragleave', () => dz.classList.remove('drag-over'));
      dz.addEventListener('drop', (e) => { e.preventDefault(); dz.classList.remove('drag-over'); if (e.dataTransfer.files[0]) handleFile(e.dataTransfer.files[0]); });
    } else if (state.step === 2) {
      body.innerHTML = `
        <div class="crm-card mb-16">
          <p><strong>${lang === 'ar' ? 'الملف:' : 'File:'}</strong> ${escapeHtml(state.fileName)} (${(state.fileSize / 1024).toFixed(1)} KB) — <strong>${state.rawRows.length}</strong> ${lang === 'ar' ? 'صف' : 'rows'}</p>
          ${state.workbook.SheetNames.length > 1 ? `
            <div class="crm-field" style="max-width:300px">
              <label>${lang === 'ar' ? 'اختر ورقة العمل (Sheet)' : 'Select Sheet'}</label>
              <select id="imp-sheet" class="crm-select">${state.workbook.SheetNames.map((s) => `<option value="${escapeHtml(s)}" ${s === state.sheetName ? 'selected' : ''}>${escapeHtml(s)}</option>`).join('')}</select>
            </div>` : ''}
        </div>
        <div class="flex-gap">
          <button type="button" class="btn btn-outline" id="imp-back-1">${lang === 'ar' ? 'السابق' : 'Back'}</button>
          <button type="button" class="btn btn-primary" id="imp-next-3">${lang === 'ar' ? 'التالي: مطابقة الأعمدة' : 'Next: Column Mapping'}</button>
        </div>
      `;
      body.querySelector('#imp-sheet')?.addEventListener('change', (e) => { loadSheet(e.target.value); render(); });
      body.querySelector('#imp-back-1').addEventListener('click', () => { state.step = 1; render(); });
      body.querySelector('#imp-next-3').addEventListener('click', () => { state.step = 3; render(); });
    } else if (state.step === 3) {
      const targetFields = getTargetFields();
      const mappedHeaders = new Set(Object.values(state.mapping).filter(Boolean));
      const unmappedHeaders = state.headers.filter((h) => !mappedHeaders.has(h) && !state.ignoredHeaders.has(h));

      body.innerHTML = `
        ${unmappedHeaders.length ? `
          <div class="crm-alert crm-alert-warning mb-16" style="margin:0 0 16px">
            <strong>${lang === 'ar' ? 'أعمدة لم يتم التعرف عليها تلقائيًا:' : 'Unrecognized columns:'}</strong>
            ${unmappedHeaders.map((h) => `<code>${escapeHtml(h)}</code>`).join(' ')} —
            ${lang === 'ar' ? 'قم بمطابقتها أدناه أو اختر تجاهلها.' : 'Map them below or mark ignored.'}
          </div>` : ''}
        <div class="crm-form-grid mb-16">
          ${targetFields.map((tf) => `
            <div class="crm-field">
              <label>${escapeHtml(lang === 'ar' ? tf.ar : tf.en)}</label>
              <select class="crm-select imp-map-sel" data-target="${tf.key}">
                <option value="">— ${lang === 'ar' ? 'تجاهل / غير مطابق' : 'Ignore / Unmapped'} —</option>
                ${state.headers.map((h) => `<option value="${escapeHtml(h)}" ${state.mapping[tf.key] === h ? 'selected' : ''}>${escapeHtml(h)}</option>`).join('')}
              </select>
            </div>
          `).join('')}
        </div>
        <div class="flex-gap">
          <button type="button" class="btn btn-outline" id="imp-back-2">${lang === 'ar' ? 'السابق' : 'Back'}</button>
          <button type="button" class="btn btn-primary" id="imp-next-4">${lang === 'ar' ? 'التالي: فحص ومعاينة 20 صفًا' : 'Next: Validate & Preview'}</button>
        </div>
      `;
      body.querySelectorAll('.imp-map-sel').forEach((sel) => {
        sel.addEventListener('change', (e) => { state.mapping[sel.dataset.target] = e.target.value; });
      });
      body.querySelector('#imp-back-2').addEventListener('click', () => { state.step = 2; render(); });
      body.querySelector('#imp-next-4').addEventListener('click', async () => {
        await runValidation();
        state.step = 4;
        render();
      });
    } else if (state.step === 4) {
      const { validRows, invalidRows, previewRows, emptyCount } = state.validation;
      const dupCount = validRows.filter((r) => r.isDuplicate).length;
      body.innerHTML = `
        <div class="crm-grid crm-grid-4 mb-16">
          <div class="crm-card"><div class="crm-kpi-label">${lang === 'ar' ? 'صالح' : 'Valid'}</div><div class="crm-kpi-value text-success">${validRows.length - dupCount}</div></div>
          <div class="crm-card"><div class="crm-kpi-label">${lang === 'ar' ? 'مكرر' : 'Duplicates'}</div><div class="crm-kpi-value text-warning">${dupCount}</div></div>
          <div class="crm-card"><div class="crm-kpi-label">${lang === 'ar' ? 'غير صالح' : 'Invalid'}</div><div class="crm-kpi-value text-danger">${invalidRows.length}</div></div>
          <div class="crm-card"><div class="crm-kpi-label">${lang === 'ar' ? 'صفوف فارغة' : 'Empty Rows'}</div><div class="crm-kpi-value">${emptyCount}</div></div>
        </div>
        <div class="crm-table-wrap mb-16" style="max-height:320px">
          <table class="crm-table">
            <thead><tr><th>#</th><th>${lang === 'ar' ? 'الاسم' : 'Name'}</th><th>${lang === 'ar' ? 'المعرف (هاتف/بريد)' : 'Identifier'}</th><th>${lang === 'ar' ? 'الحالة' : 'Status'}</th><th>${lang === 'ar' ? 'ملاحظة' : 'Note'}</th></tr></thead>
            <tbody>${previewRows.map((p) => `<tr><td>${p.rowNum}</td><td>${escapeHtml(p.name)}</td><td>${escapeHtml(p.identifier)}</td><td>${statusBadge(p.status, lang)}</td><td class="text-danger">${escapeHtml(p.error)}</td></tr>`).join('')}</tbody>
          </table>
        </div>
        <div class="flex-gap">
          <button type="button" class="btn btn-outline" id="imp-back-3">${lang === 'ar' ? 'السابق' : 'Back'}</button>
          <button type="button" class="btn btn-primary" id="imp-next-5" ${validRows.length === 0 ? 'disabled' : ''}>${lang === 'ar' ? 'التالي: خيارات التكرار والتأكيد' : 'Next: Confirm'}</button>
        </div>
      `;
      body.querySelector('#imp-back-3').addEventListener('click', () => { state.step = 3; render(); });
      body.querySelector('#imp-next-5').addEventListener('click', () => { state.step = 5; render(); });
    } else if (state.step === 5) {
      body.innerHTML = `
        <div class="crm-card mb-16">
          <p><strong>${lang === 'ar' ? 'التعامل مع السجلات المكررة:' : 'Duplicate Handling:'}</strong></p>
          <label class="flex-gap mb-12"><input type="radio" name="imp-strat" value="skip" ${state.strategy === 'skip' ? 'checked' : ''} /> <span>Skip — ${lang === 'ar' ? 'تخطي البيانات المكررة' : 'Skip duplicates'}</span></label>
          <label class="flex-gap mb-12"><input type="radio" name="imp-strat" value="update" ${state.strategy === 'update' ? 'checked' : ''} /> <span>Update — ${lang === 'ar' ? 'تحديث السجل الموجود' : 'Update existing'}</span></label>
          <label class="flex-gap"><input type="radio" name="imp-strat" value="abort" ${state.strategy === 'abort' ? 'checked' : ''} /> <span>Stop — ${lang === 'ar' ? 'إيقاف الاستيراد عند وجود تكرار' : 'Stop on duplicate'}</span></label>
        </div>
        <div class="crm-progress-wrap mb-16"><div class="crm-progress-fill" id="imp-prog"></div></div>
        <div id="imp-prog-text" class="text-muted mb-12"></div>
        <div class="flex-gap">
          <button type="button" class="btn btn-outline" id="imp-back-4">${lang === 'ar' ? 'السابق' : 'Back'}</button>
          <button type="button" class="btn btn-primary" id="imp-run">${lang === 'ar' ? 'موافقة وتنفيذ الاستيراد' : 'Confirm & Import'}</button>
        </div>
      `;
      body.querySelectorAll('input[name="imp-strat"]').forEach((r) => { r.addEventListener('change', (e) => { state.strategy = e.target.value; }); });
      body.querySelector('#imp-back-4').addEventListener('click', () => { state.step = 4; render(); });
      body.querySelector('#imp-run').addEventListener('click', executeImport);
    } else if (state.step === 6) {
      const r = state.result;
      body.innerHTML = `
        <div class="crm-grid crm-grid-4 mb-16">
          <div class="crm-card"><div class="crm-kpi-label">${lang === 'ar' ? 'الإجمالي' : 'Total'}</div><div class="crm-kpi-value">${r.total}</div></div>
          <div class="crm-card"><div class="crm-kpi-label">${lang === 'ar' ? 'المضافة' : 'Inserted'}</div><div class="crm-kpi-value text-success">${r.inserted}</div></div>
          <div class="crm-card"><div class="crm-kpi-label">${lang === 'ar' ? 'المحدثة' : 'Updated'}</div><div class="crm-kpi-value text-info">${r.updated}</div></div>
          <div class="crm-card"><div class="crm-kpi-label">${lang === 'ar' ? 'متخطى / فاشل' : 'Skipped / Failed'}</div><div class="crm-kpi-value text-danger">${r.skipped} / ${r.failed}</div></div>
        </div>
        ${r.errors.length ? `
          <div class="crm-table-wrap mb-16" style="max-height:200px">
            <table class="crm-table">
              <thead><tr><th>Row</th><th>Name</th><th>Identifier</th><th>Reason</th></tr></thead>
              <tbody>${r.errors.slice(0, 50).map((e) => `<tr><td>${e.rowNum}</td><td>${escapeHtml(e.name)}</td><td>${escapeHtml(e.phone)}</td><td class="text-danger">${escapeHtml(e.error)}</td></tr>`).join('')}</tbody>
            </table>
          </div>` : ''}
        <div class="flex-gap">
          ${r.errors.length ? `
            <button type="button" class="btn btn-outline" id="imp-dl-csv">${lang === 'ar' ? 'تنزيل تقرير الأخطاء CSV' : 'Download Errors CSV'}</button>
            <button type="button" class="btn btn-outline" id="imp-dl-xlsx">${lang === 'ar' ? 'تنزيل تقرير الأخطاء Excel' : 'Download Errors Excel'}</button>` : ''}
          <button type="button" class="btn btn-primary" id="imp-done">${lang === 'ar' ? 'تم' : 'Done'}</button>
        </div>
      `;
      body.querySelector('#imp-dl-csv')?.addEventListener('click', () => exportToCSV('import_errors', ['Row', 'Name', 'Identifier', 'Error'], r.errors.map((e) => [e.rowNum, e.name, e.phone, e.error])));
      body.querySelector('#imp-dl-xlsx')?.addEventListener('click', () => exportToExcel('import_errors', ['Row', 'Name', 'Identifier', 'Error'], r.errors.map((e) => [e.rowNum, e.name, e.phone, e.error]), 'Errors'));
      body.querySelector('#imp-done').addEventListener('click', () => {
        if (onComplete) onComplete(r);
        else { state.step = 1; render(); }
      });
    }
  }

  render();
}

export function mountImportExcelPage(ctx) {
  const params = new URLSearchParams(window.location.search);
  const rawMode = params.get('mode');
  const mode = rawMode === 'staff' ? 'staff' : (rawMode === 'partners' ? 'partners' : 'leads');
  const root = document.getElementById('import-excel-root');
  if (root) renderImporterInto(root, { mode, lang: ctx.lang, currentStaff: ctx.currentStaff });
}

export function openExcelImporterModal({ mode = 'leads', lang = 'ar', currentStaff = null, onComplete = null }) {
  document.getElementById('crm-import-modal-backdrop')?.remove();
  const backdrop = document.createElement('div');
  backdrop.id = 'crm-import-modal-backdrop';
  backdrop.className = 'crm-modal-backdrop';
  backdrop.innerHTML = `
    <div class="crm-modal" role="dialog" aria-label="Smart Excel Importer">
      <div class="crm-modal-header">
        <strong>📥 ${lang === 'ar' ? 'استيراد Excel الذكي' : 'Smart Excel Import'}</strong>
        <button type="button" class="btn btn-sm btn-ghost" id="imp-modal-close">✕</button>
      </div>
      <div id="imp-modal-body"></div>
    </div>
  `;
  backdrop.querySelector('#imp-modal-close').addEventListener('click', () => backdrop.remove());
  document.body.appendChild(backdrop);
  renderImporterInto(backdrop.querySelector('#imp-modal-body'), {
    mode,
    lang,
    currentStaff,
    onComplete: (res) => {
      backdrop.remove();
      if (onComplete) onComplete(res);
    },
  });
}
