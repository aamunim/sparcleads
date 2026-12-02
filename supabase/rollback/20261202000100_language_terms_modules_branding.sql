-- Rollback for 20261202000100_language_terms_modules_branding.sql
do $$
begin
    if to_regclass('storage.buckets') is not null then
        execute 'drop policy if exists branding_write on storage.objects';
        execute 'drop policy if exists branding_update on storage.objects';
        execute 'drop policy if exists branding_delete on storage.objects';
        delete from storage.buckets where id = 'branding';
    end if;
end
$$;
drop function if exists public.mark_seen(text), public.whats_new_for(integer), public.platform_set_config(text, jsonb),
    public.app_version_policy(), public.app_brand(uuid), public.set_module(text, boolean), public.get_modules(),
    public.module_on(text), public.reset_terms(text[]), public.set_terms(jsonb), public.get_terms(),
    public.set_my_language(text, text, text);
drop function if exists private.notify_i18n(uuid, uuid, text, jsonb, jsonb, text, boolean),
    private.module_enabled(uuid, text), private.config_version(uuid, text, text, jsonb, jsonb),
    private.placeholders(text), private.person_language(uuid, uuid);
drop table if exists public.user_help_state, public.whats_new, public.platform_config, public.institution_modules,
    public.terminology, public.terminology_keys;
alter table public.notification_kinds drop column if exists module_key;
drop table if exists public.modules;
alter table public.institutions drop column if exists web_enabled;
revoke update (ui_language, digits, date_style) on public.profiles from authenticated;
alter table public.profiles drop column if exists ui_language, drop column if exists digits, drop column if exists date_style;
delete from public.app_settings where key in ('language_defaults', 'comms_default_language', 'money_format', 'document_language', 'ask_language_on_add_lead', 'branding');
delete from public.setting_definitions where key in ('language_defaults', 'comms_default_language', 'money_format', 'document_language', 'ask_language_on_add_lead', 'branding');
update public.roles set permissions = array(select p from unnest(permissions) p
    where p not in ('config.terminology', 'config.modules', 'config.branding', 'settings.language')) where key = 'admin';
delete from public.permissions where key = 'config.branding';

-- notify() and the default roles as they were before this migration
create or replace function private.notify(
    p_institution_id uuid,
    p_user_id uuid,
    p_kind text,
    p_title text,
    p_body text default '',
    p_data jsonb default '{}',
    p_dedupe text default null,
    p_urgent boolean default false)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    k public.notification_kinds;
    settings jsonb;
    inst_name text;
    title text := btrim(p_title);
    urgent boolean := p_urgent;
    new_id uuid;
begin
    if p_user_id is null or p_institution_id is null then
        return null;
    end if;
    select * into k from public.notification_kinds where key = p_kind;
    if k.key is null then
        raise exception 'Unknown notification kind: %', p_kind using errcode = '22023';
    end if;
    -- only active members of a working institution are told anything
    if not exists (
        select 1 from public.memberships m join public.institutions i on i.id = m.institution_id
        where m.institution_id = p_institution_id and m.user_id = p_user_id and m.status = 'active'
          and i.status not in ('suspended', 'deleted', 'pending_deletion')) then
        return null;
    end if;
    if k.switchable then
        settings := private.setting(p_institution_id, 'notifications');
        if (settings -> 'kinds' ->> p_kind) = 'false' then
            return null;
        end if;
        if exists (select 1 from public.notification_prefs
                   where institution_id = p_institution_id and user_id = p_user_id and p_kind = any (muted)) then
            return null;
        end if;
        if p_kind = 'assigned' and coalesce((settings ->> 'assigned_in_quiet_hours')::boolean, false) then
            urgent := true;
        end if;
    end if;
    -- people in several institutions see which one it is from (§1.29.5)
    if (select count(*) from public.memberships where user_id = p_user_id and status = 'active') > 1 then
        select name into inst_name from public.institutions where id = p_institution_id;
        title := left(inst_name || ': ' || title, 120);
    end if;

    insert into public.notifications (institution_id, user_id, kind, title, body, data, dedupe, urgent, deliver_after)
    values (p_institution_id, p_user_id, p_kind, left(title, 120), left(coalesce(p_body, ''), 400),
            coalesce(p_data, '{}'), p_dedupe, urgent,
            case when urgent then now() else private.quiet_until(p_institution_id, now()) end)
    on conflict (institution_id, user_id, dedupe) where dedupe is not null do nothing
    returning id into new_id;

    if new_id is not null and (select deliver_after <= now() from public.notifications where id = new_id) then
        perform private.push_dispatch();
    end if;
    return new_id;
end
$$;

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
            'discounts.approve', 'audit.view', 'config.branches', 'config.roles'], true, 'admin'),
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
