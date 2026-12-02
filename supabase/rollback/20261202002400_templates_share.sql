-- Rollback for 20261202002400_templates_share.sql
drop function if exists public.log_lead_share(uuid[], uuid, text[]), public.share_people(), public.lead_share_info(uuid[]),
    private.share_check(uuid[]), public.log_template_sent(uuid, uuid, text, boolean, timestamptz), public.template_delete(uuid),
    public.template_save(uuid, jsonb, integer), public.template_context(uuid), public.templates_list(text, uuid),
    private.template_row(public.message_templates), private.can_use_templates(uuid, uuid);
drop trigger if exists institutions_seed_templates on public.institutions;
drop function if exists private.seed_templates_trigger(), private.seed_templates(uuid);
alter table public.call_logs drop constraint if exists call_logs_template_fk;
drop index if exists public.call_logs_template_idx;
drop table if exists public.message_templates;
drop trigger if exists roles_share_default on public.roles;
drop function if exists private.roles_share_default();
update public.roles set permissions = array_remove(permissions, 'leads.share');
delete from public.permissions where key = 'leads.share';
delete from public.app_settings where key = 'message_templates';
delete from public.setting_definitions where key = 'message_templates';
