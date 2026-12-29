/**
 * CARAK CRM - Sales Pipeline Kanban Controller (pipeline.html)
 * Supports both Desktop Drag-and-Drop and Mobile/Touch Quick-Move Dropdown.
 */

import { isSupabaseConfigured } from './supabase.js';
import { leadsService } from './leads.js?v=7';
import { PIPELINE_STAGES } from './config.js';
import { labelOf, t } from './i18n.js?v=2';
import { escapeHtml, formatCurrencyEGP, showToast } from './app.js';

export async function mountPipelinePage(ctx) {
  const { lang } = ctx;
  const board = document.getElementById('kanban-board');
  if (!isSupabaseConfigured()) {
    board.innerHTML = `<div class="crm-empty">${escapeHtml(t('common.notConnectedTitle', lang))}</div>`;
    return;
  }

  async function handleStageMove(leadId, toStage) {
    let reason = null;
    if (toStage === 'lost') {
      reason = window.prompt(lang === 'ar' ? 'يرجى إدخال سبب خسارة العميل:' : 'Enter lost reason:');
      if (!reason || !reason.trim()) {
        showToast(lang === 'ar' ? 'سبب الخسارة مطلوب' : 'Lost reason required', 'warning');
        await mountPipelinePage(ctx);
        return;
      }
    }
    try {
      const lead = (window.__pipelineLeads || []).find((l) => l.id === leadId);
      await leadsService.update(leadId, reason ? { stage: toStage, reason } : { stage: toStage }, lead?.updated_at || null);
      showToast(lang === 'ar' ? 'تم نقل العميل بنجاح' : 'Stage updated', 'success');
      await mountPipelinePage(ctx);
    } catch (err) {
      showToast(err.message, 'error');
      await mountPipelinePage(ctx);
    }
  }

  try {
    const { data: leads } = await leadsService.list({ page: 1, pageSize: 200 });
    // keep the loaded version of each card so a save cannot overwrite someone else's
    window.__pipelineLeads = leads;
    board.innerHTML = PIPELINE_STAGES.map((stage) => {
      const colLeads = leads.filter((l) => l.stage === stage.key);
      return `
        <div class="crm-kanban-col" data-stage="${stage.key}">
          <div class="crm-kanban-header">
            <span>${escapeHtml(lang === 'ar' ? stage.ar : stage.en)}</span>
            <span class="badge">${colLeads.length}</span>
          </div>
          ${colLeads.map((l) => `
            <div class="crm-kanban-card" draggable="true" data-lead-id="${escapeHtml(l.id)}">
              <a href="./customer.html?id=${escapeHtml(l.id)}"><strong>${escapeHtml(l.name)}</strong></a>
              <small>${escapeHtml(l.phone)} • ${escapeHtml(l.car_model || '—')}</small>
              <small>${escapeHtml(formatCurrencyEGP(l.estimated_value_egp, lang))}</small>
              <small class="text-muted">${lang === 'ar' ? 'أعلى مرحلة:' : 'Peak:'} ${escapeHtml(labelOf(PIPELINE_STAGES, l.highest_stage, lang))}</small>
              <select class="crm-select pipeline-quick-move" data-lead-id="${escapeHtml(l.id)}" aria-label="Move stage">
                ${PIPELINE_STAGES.map((opt) => `<option value="${opt.key}" ${opt.key === l.stage ? 'selected' : ''}>${escapeHtml(lang === 'ar' ? opt.ar : opt.en)}</option>`).join('')}
              </select>
            </div>
          `).join('')}
        </div>
      `;
    }).join('');

    let draggedLeadId = null;
    board.querySelectorAll('.crm-kanban-card').forEach((card) => {
      card.addEventListener('dragstart', () => { draggedLeadId = card.dataset.leadId; });
    });

    board.querySelectorAll('.pipeline-quick-move').forEach((sel) => {
      sel.addEventListener('change', (e) => handleStageMove(sel.dataset.leadId, e.target.value));
    });

    board.querySelectorAll('.crm-kanban-col').forEach((col) => {
      col.addEventListener('dragover', (e) => { e.preventDefault(); col.classList.add('drag-over'); });
      col.addEventListener('dragleave', () => col.classList.remove('drag-over'));
      col.addEventListener('drop', async (e) => {
        e.preventDefault();
        col.classList.remove('drag-over');
        const toStage = col.dataset.stage;
        if (!draggedLeadId || !toStage) return;
        await handleStageMove(draggedLeadId, toStage);
      });
    });
  } catch (err) {
    board.innerHTML = `<div class="crm-alert crm-alert-danger">${escapeHtml(err.message)}</div>`;
  }
}
