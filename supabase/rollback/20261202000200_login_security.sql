-- Rollback for 20261202000200_login_security.sql
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('session-expiry');
    end if;
exception when others then
    null;
end
$$;
drop function if exists public.staff_security(), public.reset_member_two_step(uuid, boolean), public.sign_out_member(uuid),
    public.report_not_me(), public.revoke_my_sessions(uuid), public.my_sessions(),
    public.report_app_session(text, text, text, text), public.use_recovery_code(text), public.make_recovery_codes(),
    public.my_security_status();
drop function if exists private.session_expiry(), private.check_member_target(uuid, text),
    private.revoke_sessions(uuid, uuid[], text), private.request_ip_prefix(), private.user_event(uuid, text, jsonb);

-- is_active_member() and mfa_satisfied() as they were before this migration
create or replace function public.mfa_satisfied()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2'
        or not exists (
            select 1
            from public.app_settings s
            where s.institution_id = public.current_institution_id()
              and s.key = 'security_2fa_required_roles'
              and s.value ? public.current_role_key()
        )
$$;

create or replace function public.is_active_member()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.current_role_key() is not null
       and public.institution_readable()
       and public.mfa_satisfied()
$$;

drop function if exists private.mfa_required_since(uuid, uuid), private.current_session_id();
drop table if exists public.user_sessions, public.user_events, public.mfa_recovery_codes, public.mfa_session_grants;
delete from public.app_settings where key = 'security_policy';
delete from public.setting_definitions where key = 'security_policy';
update public.roles set permissions = array(select p from unnest(permissions) p
    where p not in ('security.view_staff', 'security.reset_2fa', 'security.sign_out_others')) where key = 'admin';

-- the default roles as they were before this migration
create or replace function private.seed_institution_defaults()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into public.roles (institution_id, key, name_en, name_bn, rank, permissions, is_system, acts_as)
    values
        (new.id, 'owner', 'Owner', 'মালিক', 100, array['*'], true, 'admin'),
        (new.id, 'admin', 'Admin', 'অ্যাডমিন', 90, array[
            'settings.manage', 'users.manage', 'members.invite', 'members.deactivate',
            'leads.view_all', 'leads.edit_all', 'leads.assign', 'leads.delete', 'leads.merge',
            'leads.export', 'import.run', 'reports.view_all', 'payments.manage',
            'discounts.approve', 'audit.view', 'config.branches', 'config.roles',
            'config.terminology', 'config.modules', 'config.branding', 'settings.language'], true, 'admin'),
        (new.id, 'manager', 'Manager', 'ম্যানেজার', 70, array[
            'leads.view_all', 'leads.edit_all', 'leads.assign', 'leads.merge', 'leads.export',
            'reports.view_all', 'discounts.approve_limited'], false, 'team_lead'),
        (new.id, 'team_leader', 'Team Leader', 'টিম লিডার', 60, array[
            'leads.view_team', 'leads.edit_team', 'leads.assign', 'leads.merge',
            'reports.view_team', 'discounts.approve_limited'], true, 'team_lead'),
        (new.id, 'counsellor', 'Counsellor', 'কাউন্সেলর', 40, array[
            'leads.view_own', 'leads.edit_own'], true, 'caller'),
        (new.id, 'accounts', 'Accounts', 'হিসাব', 30, array[
            'leads.view_all', 'payments.manage', 'discounts.approve', 'billing.view'], false, 'caller'),
        (new.id, 'viewer', 'Viewer', 'দর্শক', 10, array['leads.view_all'], false, 'caller');
    return new;
end
$$;
