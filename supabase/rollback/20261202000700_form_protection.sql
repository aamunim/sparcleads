-- Rollback for 20261202000700_form_protection.sql
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('form-held-digest');
        perform cron.unschedule('form-retention');
    end if;
end
$$;
drop function if exists public.form_entries_review(uuid[], text), public.form_entries(text, timestamptz),
    public.public_verify_code(uuid, text), public.public_submit(text, jsonb, text, text), public.public_form_info(text, text),
    public.block_import(text[]), public.block_remove(text, text), public.block_add(text, text, integer, text);
drop function if exists private.form_retention(), private.form_held_digest(), private.form_entry_accepted(uuid),
    private.sms_provider_ready(uuid), private.form_token_sign(text),
    private.form_score(uuid, text, jsonb, text, numeric, jsonb), private.letter_count(text), private.form_protection(uuid, text);
drop table if exists public.form_verifications, public.public_form_entries, public.public_form_hits,
    public.disposable_email_domains, private.form_token_secret, public.blocked_words, public.blocked_contacts;
-- the messaging gate goes back to "no blocked list"
create or replace function private.is_blocked(p_institution_id uuid, p_kind text, p_value text)
returns boolean
language sql
stable
set search_path = ''
as $$
    select false
$$;
update public.roles set permissions = array(select unnest(permissions) except select unnest(array['forms.review', 'forms.block',
    'help.manage', 'practice.reset_all', 'training.view'])) where key in ('admin', 'team_leader');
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
            'security.view_staff', 'security.reset_2fa', 'security.sign_out_others', 'config.fields', 'config.forms',
            'consent.view', 'consent.manage', 'consent.reopt_in', 'consent.declare_import', 'config.messaging'], true, 'admin'),
        (new.id, 'manager', 'Manager', 'ম্যানেজার', 70, array[
            'leads.view_all', 'leads.edit_all', 'leads.assign', 'leads.merge', 'leads.export',
            'reports.view_all', 'discounts.approve_limited'], false, 'team_lead'),
        (new.id, 'team_leader', 'Team Leader', 'টিম লিডার', 60, array[
            'leads.view_team', 'leads.edit_team', 'leads.assign', 'leads.merge',
            'reports.view_team', 'discounts.approve_limited', 'consent.view'], true, 'team_lead'),
        (new.id, 'counsellor', 'Counsellor', 'কাউন্সেলর', 40, array[
            'leads.view_own', 'leads.edit_own'], true, 'caller'),
        (new.id, 'accounts', 'Accounts', 'হিসাব', 30, array[
            'leads.view_all', 'payments.manage', 'discounts.approve', 'billing.view'], false, 'caller'),
        (new.id, 'viewer', 'Viewer', 'দর্শক', 10, array['leads.view_all'], false, 'caller');
    return new;
end
$$;
