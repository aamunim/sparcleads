-- Rollback for 20261204000400_workflow.sql
drop trigger if exists app_settings_workflow on public.app_settings;
drop trigger if exists lead_papers_workflow on public.lead_papers;
drop trigger if exists leads_9_workflow_money on public.leads;
drop trigger if exists leads_9_workflow_admission on public.leads;
drop function if exists private.app_settings_workflow(), private.lead_papers_workflow(), private.leads_workflow_money(),
    private.leads_workflow_admission();
drop function if exists public.workflow_use_preset(text), public.set_course_admission_fee(uuid, numeric),
    public.set_admission_placement(uuid, uuid, uuid, uuid), public.workflow_bulk(uuid[], text, boolean),
    public.workflow_undo(uuid, text, text), public.workflow_do(uuid, text, text, jsonb), public.set_external_id(uuid, text, text),
    public.workflow_card(uuid), public.can_officer(), public.workflow_presets();
drop function if exists private.wf_set_id(public.leads, text, text), private.refresh_workflow(uuid),
    private.wf_check(uuid, jsonb, jsonb), private.wf_paid_need(public.leads, jsonb), private.wf_actor(uuid, uuid, jsonb),
    private.wf_steps(uuid), private.wf_cfg(uuid);
drop index if exists public.leads_wf_idx;
alter table public.leads drop column if exists wf_next, drop column if exists wf_next_ready, drop column if exists wf_confirmed_at;
drop table if exists public.lead_workflow_steps, public.lead_external_ids;
alter table public.courses drop column if exists admission_fee;
delete from public.app_settings where key = 'workflow';
delete from public.setting_definitions where key = 'workflow';
