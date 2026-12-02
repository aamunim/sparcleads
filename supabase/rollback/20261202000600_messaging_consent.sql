-- Rollback for 20261202000600_messaging_consent.sql
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('consent-retention');
    end if;
end
$$;
drop function if exists public.optout_page_submit(text, boolean, text, text), public.optout_page(text),
    public.inbound_link(text, boolean), public.inbound_receive(text, text, text, text, text),
    public.can_message(text, text, text, text, timestamptz), public.publish_consent_text(text, text, text, text[]),
    public.optouts_list(text, timestamptz, integer), public.consent_get(text, text),
    public.consent_record(text, text, text[], text, text, text);
drop function if exists private.consent_retention(), private.keyword_match(uuid, text), private.keyword_norm(text),
    private.message_recheck(bigint), private.message_reserve(uuid, uuid, text, text, text, text, text, timestamptz),
    private.is_blocked(uuid, text, text), private.can_message(uuid, uuid, text, text, timestamptz),
    private.cap_reached(uuid, uuid, text, text, timestamptz), private.next_window(uuid, text, timestamptz),
    private.consent_apply(uuid, uuid, text, text, text, text, uuid, uuid, text, text, text),
    private.consent_status(uuid, text), private.contact_point(uuid, text, text, boolean), private.contact_norm(text, text);
drop table if exists public.send_suppressions, public.message_ledger, public.inbound_messages, public.inbound_channels,
    public.consent_events, public.consent_texts, public.contact_consent, public.contact_points, private.institution_salts;
drop function if exists private.consent_events_append_only(), private.short_token(integer);
delete from public.app_settings where key = 'messaging_policy';
delete from public.setting_definitions where key = 'messaging_policy';
update public.roles set permissions = array(select unnest(permissions) except select unnest(array['consent.view', 'consent.manage',
    'consent.reopt_in', 'consent.declare_import', 'config.messaging'])) where key in ('admin', 'team_leader');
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
            'config.terminology', 'config.modules', 'config.branding', 'settings.language',
            'security.view_staff', 'security.reset_2fa', 'security.sign_out_others', 'config.fields', 'config.forms'], true, 'admin'),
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
