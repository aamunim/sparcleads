-- Rollback for 20261202000900_leads_core.sql
drop trigger if exists institutions_practice_lookups on public.institutions;
drop trigger if exists institutions_seed_lead_lookups on public.institutions;
drop table if exists public.lead_activity, public.lead_tags, public.lead_courses, public.leads, public.batches, public.course_fees,
    public.lead_types, public.tags, public.lost_reasons, public.pipeline_stages, public.courses, public.campaigns, public.lead_sources;
drop function if exists public.lead_get(uuid), public.delete_leads(uuid[], boolean), public.update_lead(uuid, jsonb, integer, uuid[], uuid[]),
    public.create_lead(jsonb, uuid[], uuid[], uuid), public.can_edit_lead(uuid, uuid),
    public.lead_visible(uuid, uuid, uuid, uuid[], timestamptz, uuid, timestamptz), public.lookup_delete(text, uuid),
    public.lookup_save(text, uuid, jsonb), public.normalize_wa_number(text), public.normalize_bd_phone(text);
drop function if exists private.practice_copy_lookups_trigger(), private.practice_copy_lookups(uuid, uuid),
    private.lead_insert(uuid, jsonb), private.lead_set_tags(uuid, uuid, uuid[]), private.lead_set_courses(uuid, uuid, uuid[], boolean),
    private.lead_check_refs(uuid, jsonb), private.lead_writable_columns(), private.leads_log_activity(), private.leads_assign(),
    private.leads_before_write(), private.my_acts_as(uuid), private.can_assign_to(uuid, uuid), private.my_course_scope(uuid),
    private.in_my_team(uuid, uuid), private.leads_shared(uuid), private.assignment_policy(uuid), private.seed_lead_lookups_trigger(),
    private.seed_lead_lookups(uuid), private.pipeline_stages_guard();
-- the form hook goes back to "no leads yet"
create or replace function private.form_entry_accepted(p_entry_id uuid)
returns uuid
language sql
set search_path = ''
as $$
    select null::uuid
$$;
delete from public.app_settings where key = 'assignment';
delete from public.setting_definitions where key = 'assignment';
update public.roles set permissions = array_remove(array_remove(permissions, 'leads.create'), 'config.assignment');
delete from public.permissions where key = 'leads.create';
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
            'consent.view', 'consent.manage', 'consent.reopt_in', 'consent.declare_import', 'config.messaging',
            'forms.review', 'forms.block', 'help.manage', 'practice.reset_all', 'training.view'], true, 'admin'),
        (new.id, 'manager', 'Manager', 'ম্যানেজার', 70, array[
            'leads.view_all', 'leads.edit_all', 'leads.assign', 'leads.merge', 'leads.export',
            'reports.view_all', 'discounts.approve_limited'], false, 'team_lead'),
        (new.id, 'team_leader', 'Team Leader', 'টিম লিডার', 60, array[
            'leads.view_team', 'leads.edit_team', 'leads.assign', 'leads.merge',
            'reports.view_team', 'discounts.approve_limited', 'consent.view',
            'forms.review', 'practice.reset_all', 'training.view'], true, 'team_lead'),
        (new.id, 'counsellor', 'Counsellor', 'কাউন্সেলর', 40, array[
            'leads.view_own', 'leads.edit_own'], true, 'caller'),
        (new.id, 'accounts', 'Accounts', 'হিসাব', 30, array[
            'leads.view_all', 'payments.manage', 'discounts.approve', 'billing.view'], false, 'caller'),
        (new.id, 'viewer', 'Viewer', 'দর্শক', 10, array['leads.view_all'], false, 'caller');
    return new;
end
$$;
