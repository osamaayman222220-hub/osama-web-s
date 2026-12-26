/**
 * CARAK CRM - Staff Management Service & Page Controller (staff.html)
 */

import { getSupabaseClient, isSupabaseConfigured } from './supabase.js';
import { STAFF_ROLES } from './config.js';
import { labelOf, t } from './i18n.js';
import { escapeHtml, showToast, withSubmitLock } from './app.js';
import { openExcelImporterModal } from './excel-importer.js';

async function invokeStaffAccountFunction(body) {
  const supabase = getSupabaseClient();
  const response = await supabase.functions.invoke('manage-staff-account', { body });

  if (response.error) {
    let msg = response.error.message || 'فشل الاتصال بخدمة إدارة الحسابات.';
    if (response.error.context && typeof response.error.context.json === 'function') {
      try {
        const parsed = await response.error.context.json();
        if (parsed?.error) msg = parsed.error;
      } catch { /* ignore */ }
    }
    if (/Failed to send a request to the Edge Function/i.test(msg)) {
      msg = 'تعذر الاتصال بخدمة إدارة الموظفين (manage-staff-account). تأكد من نشر الـ Edge Function على مشروع Supabase وتوفر الاتصال.';
    }
    throw new Error(msg);
  }

  let data = response.data;
  if (typeof data === 'string') {
    try {
      data = JSON.parse(data);
    } catch {
      throw new Error('استجابة غير صالحة من خادم إدارة الموظفين.');
    }
  }

  if (!data || typeof data !== 'object') {
    throw new Error('لم يرجع الخادم أي بيانات.');
  }
  if (data.error) throw new Error(data.error);

  if (body.action === 'reset_password') {
    if (data.success !== true && data.ok !== true) {
      throw new Error('لم يتم تأكيد تحديث كلمة المرور من الخادم.');
    }
    return data;
  }

  if (data.success !== true || !data.staff?.id) {
    throw new Error('لم يتم حفظ الموظف: استجابة الخادم لا تحتوي على سجل الموظف (تأكد من نشر كود manage-staff-account الصحيح على Supabase).');
  }

  return data;
}

function codeErrorMessage(err, lang) {
  const msg = String(err?.message || '');
  if (err?.code === '23505' || /duplicate key|unique/i.test(msg)) {
    return lang === 'ar' ? 'الكود ده مستخدم بالفعل لموظف تاني — اختار كود مختلف.' : 'That code is already used by another employee.';
  }
  return msg;
}


// The staff-account edge function still validates roles against the original five keys,
// so a role change made there comes back as "الدور الوظيفي غير صالح" and the row keeps
// its old role. The profile row is therefore written straight to crm_staff (RLS and the
// guard trigger still apply), and the function is called afterwards only to keep the
// auth account in step.
const LEGACY_FN_ROLES = ['super_admin', 'admin', 'sales_manager', 'sales_employee', 'customer_support'];

async function writeStaffRow(staffId, fields) {
  const supabase = getSupabaseClient();
  const { error } = await supabase.from('crm_staff').update(fields).eq('id', staffId);
  if (error) throw error;
}

function syncAccountBestEffort(staffId, payload) {
  const body = { ...payload };
  if (body.role && !LEGACY_FN_ROLES.includes(body.role)) delete body.role;
  staffService.updateAccount(staffId, body).catch((err) => {
    console.warn('[staff] account sync skipped:', err?.message || err);
  });
}

export const staffService = {
  async list() {
    const supabase = getSupabaseClient();
    const { data, error } = await supabase
      .from('crm_staff')
      .select('*, manager:manager_id(id, full_name)')
      .order('created_at', { ascending: false });
    if (error) throw error;
    return data || [];
  },

  async createWithAccount(payload) {
    return invokeStaffAccountFunction({ action: 'create_staff', ...payload });
  },

  async updateAccount(staffId, updates) {
    return invokeStaffAccountFunction({ action: 'update_staff', staff_id: staffId, ...updates });
  },

  async toggleActive(staffId, isActive) {
    return invokeStaffAccountFunction({ action: 'toggle_active', staff_id: staffId, is_active: isActive });
  },

  async resetPassword(staffId, password) {
    return invokeStaffAccountFunction({ action: 'reset_password', staff_id: staffId, password });
  },
};

export async function mountStaffPage(ctx) {
  const { lang, currentStaff } = ctx;
  const isSuperAdmin = currentStaff?.role === 'super_admin';

  const createCard = document.getElementById('staff-create-card');
  const noticeEl = document.getElementById('staff-superadmin-notice');
  if (createCard) createCard.hidden = !isSuperAdmin;
  if (noticeEl) noticeEl.hidden = isSuperAdmin;

  document.getElementById('btn-import-staff')?.addEventListener('click', () => {
    openExcelImporterModal({ mode: 'staff', lang, currentStaff });
  });

  const roleSel = document.getElementById('staff-role');
  const mgrSel = document.getElementById('staff-manager');
  const editRoleSel = document.getElementById('edit-role');
  const editMgrSel = document.getElementById('edit-manager');
  const listEl = document.getElementById('staff-list');
  const perfEl = document.getElementById('staff-perf');

  if (isSuperAdmin) {
    getSupabaseClient().rpc('crm_staff_next_code').then(({ data }) => {
      const input = document.getElementById('staff-code');
      if (input && data) input.placeholder = `${lang === 'ar' ? 'اتركه فاضي ويتولد تلقائيًا' : 'Leave empty to auto-generate'} (${data})`;
    }).catch(() => {});
  }

  STAFF_ROLES.forEach((r) => {
    const opt = `<option value="${r.key}">${escapeHtml(lang === 'ar' ? r.ar : r.en)}</option>`;
    roleSel?.insertAdjacentHTML('beforeend', opt);
    editRoleSel?.insertAdjacentHTML('beforeend', opt);
  });

  if (!isSupabaseConfigured()) {
    listEl.innerHTML = `<div class="crm-empty">${escapeHtml(t('common.notConnectedTitle', lang))}</div>`;
    if (perfEl) perfEl.innerHTML = `<div class="crm-empty">${escapeHtml(t('common.notConnectedTitle', lang))}</div>`;
    return;
  }

  try {
    const supabase = getSupabaseClient();
    const [staffList, perfRes, permsRes] = await Promise.all([
      staffService.list(),
      supabase.from('crm_v_staff_performance').select('*').order('converted_leads', { ascending: false }),
      isSuperAdmin ? supabase.from('crm_permissions').select('permission_key, description_ar, description_en').order('module') : Promise.resolve({ data: [] }),
    ]);

    const extraPermsEl = document.getElementById('staff-extra-perms');
    if (extraPermsEl && isSuperAdmin) {
      const perms = permsRes.data || [];
      extraPermsEl.innerHTML = perms.length
        ? perms.map((p) => `<label class="crm-pill" style="cursor:pointer"><input type="checkbox" name="extra_permissions" value="${escapeHtml(p.permission_key)}" /> ${escapeHtml(lang === 'ar' ? (p.description_ar || p.permission_key) : (p.description_en || p.permission_key))}</label>`).join('')
        : `<span class="text-muted">${lang === 'ar' ? 'لا توجد صلاحيات إضافية متاحة' : 'No extra permissions available'}</span>`;
    }

    const perfList = perfRes.data || [];
    if (perfEl) {
      perfEl.innerHTML = perfList.length
        ? `<div class="crm-table-wrap"><table class="crm-table"><thead><tr><th>${lang === 'ar' ? 'الموظف' : 'Staff'}</th><th>${lang === 'ar' ? 'العملاء' : 'Leads'}</th><th>${lang === 'ar' ? 'محول' : 'Converted'}</th><th>${lang === 'ar' ? 'مفقود' : 'Lost'}</th><th>${lang === 'ar' ? 'الأنشطة' : 'Activities'}</th><th>${lang === 'ar' ? 'مهام مكتملة' : 'Done Tasks'}</th></tr></thead><tbody>${perfList.map((p) => `<tr><td><strong>${escapeHtml(p.full_name)}</strong></td><td>${p.assigned_leads}</td><td>${p.converted_leads}</td><td>${p.lost_leads}</td><td>${p.total_activities}</td><td>${p.completed_tasks}</td></tr>`).join('')}</tbody></table></div>`
        : `<div class="crm-empty">${escapeHtml(t('common.noData', lang))}</div>`;
    }

    const managers = staffList.filter((s) => ['super_admin', 'admin', 'sales_manager'].includes(s.role));
    managers.forEach((m) => {
      const opt = `<option value="${escapeHtml(m.id)}">${escapeHtml(m.full_name)}</option>`;
      mgrSel?.insertAdjacentHTML('beforeend', opt);
      editMgrSel?.insertAdjacentHTML('beforeend', opt);
    });

    listEl.innerHTML = staffList.length
      ? `<div class="crm-table-wrap"><table class="crm-table"><thead><tr><th>${lang === 'ar' ? 'الاسم' : 'Name'}</th><th>${lang === 'ar' ? 'البريد' : 'Email'}</th><th>${lang === 'ar' ? 'الدور' : 'Role'}</th><th>${lang === 'ar' ? 'الحساب' : 'Auth'}</th><th>${lang === 'ar' ? 'الحالة' : 'Status'}</th><th>${t('common.actions', lang)}</th></tr></thead><tbody>
        ${staffList.map((s) => `<tr>
          <td><a href="./staff-work.html?id=${escapeHtml(s.id)}"><strong>${escapeHtml(s.full_name)}</strong></a>
            ${s.staff_code ? `<br><small class="text-muted">${escapeHtml(s.staff_code)}</small>` : ''}
            ${s.manager?.full_name ? `<br><small class="text-muted">${lang === 'ar' ? 'المدير:' : 'Mgr:'} ${escapeHtml(s.manager.full_name)}</small>` : ''}</td>
          <td>${escapeHtml(s.email)}</td>
          <td>${isSuperAdmin
            ? `<select class="crm-select st-role" data-id="${escapeHtml(s.id)}">${STAFF_ROLES.map((r) => `<option value="${r.key}" ${s.role === r.key ? 'selected' : ''}>${escapeHtml(lang === 'ar' ? r.ar : r.en)}</option>`).join('')}</select>`
            : escapeHtml(labelOf(STAFF_ROLES, s.role, lang))}</td>
          <td><span class="crm-pill">${s.user_id ? (lang === 'ar' ? 'مرتبط' : 'Linked') : (lang === 'ar' ? 'غير مرتبط' : 'Unlinked')}</span></td>
          <td><span class="crm-pill">${s.is_active ? (lang === 'ar' ? 'نشط' : 'Active') : (lang === 'ar' ? 'معطل' : 'Disabled')}</span></td>
          <td>${isSuperAdmin ? `<div class="flex-gap">
            <button type="button" class="btn btn-sm btn-outline st-edit" data-id="${escapeHtml(s.id)}">${lang === 'ar' ? 'تعديل' : 'Edit'}</button>
            <button type="button" class="btn btn-sm btn-outline st-pw" data-id="${escapeHtml(s.id)}" data-name="${escapeHtml(s.full_name)}" ${s.user_id ? '' : 'disabled'}>${lang === 'ar' ? 'كلمة المرور' : 'Password'}</button>
            <button type="button" class="btn btn-sm btn-outline st-toggle" data-id="${escapeHtml(s.id)}" data-active="${s.is_active}">${s.is_active ? (lang === 'ar' ? 'تعطيل' : 'Disable') : (lang === 'ar' ? 'تفعيل' : 'Enable')}</button>
          </div>` : '—'}</td>
        </tr>`).join('')}
      </tbody></table></div>`
      : `<div class="crm-empty">${escapeHtml(t('common.noData', lang))}</div>`;

    const staffSearch = document.getElementById('staff-search');
    staffSearch?.addEventListener('input', (e) => {
      const q = e.target.value.trim().toLowerCase();
      listEl.querySelectorAll('tbody tr').forEach((tr) => {
        tr.hidden = q ? !tr.innerText.toLowerCase().includes(q) : false;
      });
    });

    if (isSuperAdmin) {
      const staffById = new Map(staffList.map((s) => [s.id, s]));

      listEl.querySelectorAll('.st-role').forEach((sel) => {
        sel.addEventListener('change', async (e) => {
          const role = e.target.value;
          try {
            await writeStaffRow(sel.dataset.id, { role });
            syncAccountBestEffort(sel.dataset.id, { role });
            showToast(lang === 'ar' ? 'تم تحديث الدور الوظيفي' : 'Role updated', 'success');
            setTimeout(() => window.location.reload(), 700);
          } catch (err) {
            showToast(err.message, 'error');
            window.location.reload();
          }
        });
      });

      listEl.querySelectorAll('.st-toggle').forEach((btn) => {
        btn.addEventListener('click', async () => {
          try {
            await staffService.toggleActive(btn.dataset.id, btn.dataset.active !== 'true');
            showToast(lang === 'ar' ? 'تم تحديث حالة الحساب' : 'Account status updated', 'success');
            window.location.reload();
          } catch (err) { showToast(err.message, 'error'); }
        });
      });

      // Edit Modal
      const editModal = document.getElementById('staff-edit-modal');
      const closeEditModal = () => { editModal.style.display = 'none'; };
      document.getElementById('edit-modal-close')?.addEventListener('click', closeEditModal);
      document.getElementById('edit-modal-cancel')?.addEventListener('click', closeEditModal);

      listEl.querySelectorAll('.st-edit').forEach((btn) => {
        btn.addEventListener('click', () => {
          const s = staffById.get(btn.dataset.id);
          if (!s) return;
          document.getElementById('edit-staff-id').value = s.id;
          document.getElementById('edit-full-name').value = s.full_name || '';
          document.getElementById('edit-phone').value = s.phone || '';
          document.getElementById('edit-staff-code').value = s.staff_code || '';
          document.getElementById('edit-role').value = s.role;
          document.getElementById('edit-manager').value = s.manager_id || '';
          editModal.style.display = 'flex';
        });
      });

      document.getElementById('staff-edit-form')?.addEventListener('submit', async (e) => {
        e.preventDefault();
        const fd = new FormData(e.target);
        await withSubmitLock('staff-edit', e.target.querySelector('button[type="submit"]'), async () => {
          try {
            const newCode = String(fd.get('staff_code') || '').trim();
            const profile = {
              full_name: fd.get('full_name'),
              phone: fd.get('phone') || null,
              role: fd.get('role'),
              manager_id: fd.get('manager_id') || null,
              staff_code: newCode || null,
            };
            try {
              await writeStaffRow(fd.get('staff_id'), profile);
            } catch (profileErr) {
              showToast(codeErrorMessage(profileErr, lang), 'error');
              return;
            }
            syncAccountBestEffort(fd.get('staff_id'), {
              full_name: profile.full_name,
              phone: profile.phone,
              role: profile.role,
              manager_id: profile.manager_id,
            });
            showToast(lang === 'ar' ? 'تم تحديث بيانات الموظف' : 'Staff updated', 'success');
            setTimeout(() => window.location.reload(), 900);
          } catch (err) { showToast(err.message, 'error'); }
        });
      });

      // Reset Password Modal
      const pwModal = document.getElementById('staff-pw-modal');
      const closePwModal = () => { pwModal.style.display = 'none'; document.getElementById('staff-pw-form')?.reset(); };
      document.getElementById('pw-modal-close')?.addEventListener('click', closePwModal);
      document.getElementById('pw-modal-cancel')?.addEventListener('click', closePwModal);

      listEl.querySelectorAll('.st-pw').forEach((btn) => {
        btn.addEventListener('click', () => {
          document.getElementById('pw-staff-id').value = btn.dataset.id;
          document.getElementById('pw-modal-staff-name').textContent = btn.dataset.name || '';
          pwModal.style.display = 'flex';
        });
      });

      document.getElementById('staff-pw-form')?.addEventListener('submit', async (e) => {
        e.preventDefault();
        const fd = new FormData(e.target);
        const pw = String(fd.get('password') || '');
        const confirmPw = String(fd.get('confirm_password') || '');
        if (pw !== confirmPw) {
          showToast(lang === 'ar' ? 'كلمتا المرور غير متطابقتين' : 'Passwords do not match', 'error');
          return;
        }
        await withSubmitLock('staff-pw', e.target.querySelector('button[type="submit"]'), async () => {
          try {
            await staffService.resetPassword(fd.get('staff_id'), pw);
            showToast(lang === 'ar' ? 'تم تحديث كلمة المرور بنجاح' : 'Password updated', 'success');
            closePwModal();
          } catch (err) { showToast(err.message, 'error'); }
        });
      });

      // Create Staff + Auth Account Form
      document.getElementById('staff-form')?.addEventListener('submit', async (e) => {
        e.preventDefault();
        const fd = new FormData(e.target);
        const password = String(fd.get('password') || '');
        const confirmPassword = String(fd.get('confirm_password') || '');
        if (password !== confirmPassword) {
          showToast(lang === 'ar' ? 'كلمتا المرور غير متطابقتين' : 'Passwords do not match', 'error');
          return;
        }
        const submitBtn = e.target.querySelector('button[type="submit"]');
        const prevBtnText = submitBtn ? submitBtn.textContent : '';
        if (submitBtn) submitBtn.textContent = lang === 'ar' ? 'جاري الإنشاء...' : 'Creating...';
        try {
          await withSubmitLock('staff-add', submitBtn, async () => {
            try {
              const extraPermissions = Array.from(e.target.querySelectorAll('input[name="extra_permissions"]:checked')).map((el) => el.value);
              const wantedRole = String(fd.get('role') || '');
              const res = await staffService.createWithAccount({
                full_name: String(fd.get('full_name') || '').trim(),
                email: String(fd.get('email') || '').trim().toLowerCase(),
                phone: fd.get('phone') ? String(fd.get('phone')).trim() : null,
                role: LEGACY_FN_ROLES.includes(wantedRole) ? wantedRole : 'sales_employee',
                manager_id: fd.get('manager_id') || null,
                password,
                extra_permissions: extraPermissions,
              });
              if (!res?.staff?.id || !res?.staff?.user_id) {
                throw new Error('لم يتم التحقق من ربط الموظف بحساب Auth في قاعدة البيانات.');
              }
              const wantedCode = String(fd.get('staff_code') || '').trim();
              const postCreate = {};
              if (wantedCode) postCreate.staff_code = wantedCode;
              if (wantedRole && wantedRole !== res.staff.role && !LEGACY_FN_ROLES.includes(wantedRole)) postCreate.role = wantedRole;
              if (Object.keys(postCreate).length) {
                try {
                  await writeStaffRow(res.staff.id, postCreate);
                } catch (codeErr) {
                  showToast(codeErrorMessage(codeErr, lang), 'error');
                  window.location.reload();
                  return;
                }
              }
              showToast(lang === 'ar' ? 'تم إنشاء حساب الموظف وربطه بنجاح' : 'Staff account created and linked', 'success');
              window.location.reload();
            } catch (err) { showToast(err.message, 'error'); }
          });
        } finally {
          if (submitBtn) submitBtn.textContent = prevBtnText;
        }
      });
    }
  } catch (err) {
    listEl.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
  }
}
