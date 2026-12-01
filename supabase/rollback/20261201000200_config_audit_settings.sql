-- Rollback for 20261201000200_config_audit_settings.sql
drop function if exists public.switch_institution(uuid), public.my_institutions(),
    public.set_setting(text, jsonb, integer), public.get_settings();
drop trigger if exists app_settings_validate on public.app_settings;
drop trigger if exists roles_audit on public.roles;
drop trigger if exists branches_audit on public.branches;
drop trigger if exists memberships_audit on public.memberships;
drop function if exists private.app_settings_validate(), private.audit_row(),
    private.audit(uuid, text, text, text, jsonb, jsonb);
drop table if exists public.audit_log, public.config_versions;
delete from public.app_settings;
delete from public.setting_definitions;
delete from public.permissions;
