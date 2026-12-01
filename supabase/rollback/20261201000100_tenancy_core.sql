-- Rollback for 20261201000100_tenancy_core.sql
drop trigger if exists on_auth_user_created on auth.users;
drop table if exists public.session_context, public.memberships, public.branches, public.roles,
    public.app_settings, public.setting_definitions, public.platform_admins, public.permissions,
    public.profiles, public.institutions cascade;
drop function if exists public.can_write(), public.has_permission(text), public.is_active_member(),
    public.mfa_satisfied(), public.current_role_key(), public.institution_writable(),
    public.institution_readable(), public.institution_status(), public.current_institution_id(),
    public.is_platform_admin(), public.is_fake_mobile(text), public.bd_mobile(text),
    public.bd_mobiles(text);
drop function if exists private.memberships_guard(), private.roles_guard(), private.handle_new_user(),
    private.profiles_normalise(), private.touch_updated_at(), private.seed_institution_defaults(),
    private.bd_mobile_part(text), private.bd_mobile_one(text);
