-- 1-B: permission catalogue, settings definitions, config versioning, audit log, and the
-- first RPCs: my_institutions(), switch_institution(), get_settings(), set_setting().
-- Spec: §1.6 additions (config_versions), §1.8, §1.17, §1.24, §1.29.5.

-- ---------------------------------------------------------------------------
-- Permission catalogue (§1.8 §2.1, §1.24 and its additions)
-- ---------------------------------------------------------------------------

insert into public.permissions (key, group_key, label_en, label_bn, owner_only, platform_only) values
    ('*', 'admin', 'Everything (Owner)', 'সবকিছু (মালিক)', false, false),
    ('leads.view_own', 'leads', 'See own leads', 'নিজের লিড দেখা', false, false),
    ('leads.edit_own', 'leads', 'Change own leads', 'নিজের লিড বদলানো', false, false),
    ('leads.view_team', 'leads', 'See the team''s leads', 'টিমের লিড দেখা', false, false),
    ('leads.edit_team', 'leads', 'Change the team''s leads', 'টিমের লিড বদলানো', false, false),
    ('leads.view_all', 'leads', 'See all leads', 'সব লিড দেখা', false, false),
    ('leads.edit_all', 'leads', 'Change all leads', 'সব লিড বদলানো', false, false),
    ('leads.assign', 'leads', 'Give leads to people', 'লিড কাউকে দেওয়া', false, false),
    ('leads.delete', 'leads', 'Delete leads', 'লিড মুছে ফেলা', false, false),
    ('leads.merge', 'leads', 'Merge leads (same person)', 'একই ব্যক্তির লিড একসাথে করা', false, false),
    ('leads.export', 'leads', 'Export to Excel', 'এক্সেলে এক্সপোর্ট', false, false),
    ('import.run', 'leads', 'Import leads', 'লিড ইমপোর্ট', false, false),
    ('reports.view_team', 'reports', 'Team reports', 'টিমের রিপোর্ট', false, false),
    ('reports.view_all', 'reports', 'All reports', 'সব রিপোর্ট', false, false),
    ('payments.manage', 'fees', 'Payments (void, refund)', 'পেমেন্ট (বাতিল, ফেরত)', false, false),
    ('discounts.approve_limited', 'fees', 'Approve small discounts', 'ছোট ছাড় অনুমোদন', false, false),
    ('discounts.approve', 'fees', 'Approve any discount', 'যেকোনো ছাড় অনুমোদন', false, false),
    ('website.manage', 'admin', 'Website: publish', 'ওয়েবসাইট প্রকাশ', false, false),
    ('settings.manage', 'admin', 'Settings', 'সেটিংস', false, false),
    ('users.manage', 'admin', 'Users', 'ইউজার', false, false),
    ('members.invite', 'team', 'Invite members', 'সদস্য আমন্ত্রণ', false, false),
    ('members.deactivate', 'team', 'Switch off members', 'সদস্য বন্ধ করা', false, false),
    ('config.fields', 'config', 'Custom fields', 'কাস্টম ফিল্ড', false, false),
    ('config.forms', 'config', 'Forms', 'ফর্ম', false, false),
    ('config.pipeline', 'config', 'Stages', 'ধাপ', false, false),
    ('config.rules', 'config', 'Automations', 'অটোমেশন', false, false),
    ('config.assignment', 'config', 'Assignment rules', 'লিড ভাগের নিয়ম', false, false),
    ('config.approvals', 'config', 'Approvals', 'অনুমোদন', false, false),
    ('config.scoring', 'config', 'Lead scoring', 'লিড স্কোর', false, false),
    ('config.templates', 'config', 'Message templates', 'মেসেজ টেমপ্লেট', false, false),
    ('config.documents', 'config', 'Required papers', 'প্রয়োজনীয় কাগজ', false, false),
    ('config.ids', 'config', 'ID patterns', 'আইডি প্যাটার্ন', false, false),
    ('config.terminology', 'config', 'Words and translation', 'শব্দ ও অনুবাদ', false, false),
    ('config.fees', 'config', 'Fee plans', 'ফি প্ল্যান', false, false),
    ('config.payments', 'config', 'Payment methods', 'পেমেন্ট পদ্ধতি', false, false),
    ('config.reports', 'config', 'Report setup', 'রিপোর্ট সেটআপ', false, false),
    ('config.roles', 'config', 'Roles', 'রোল', false, false),
    ('config.modules', 'config', 'Modules', 'মডিউল', false, false),
    ('config.providers', 'config', 'Providers (SMS, AI)', 'প্রোভাইডার (এসএমএস, এআই)', false, false),
    ('config.webhooks', 'config', 'Webhooks and API keys', 'ওয়েবহুক ও এপিআই কী', false, false),
    ('config.retention', 'config', 'Data keeping', 'ডেটা রাখার মেয়াদ', false, false),
    ('config.messaging', 'config', 'Messaging rules', 'মেসেজের নিয়ম', false, false),
    ('config.branches', 'config', 'Branches', 'শাখা', false, false),
    ('audit.view', 'admin', 'Change log', 'পরিবর্তনের লগ', false, false),
    ('data.export', 'admin', 'Export data', 'ডেটা এক্সপোর্ট', false, false),
    ('consent.view', 'messaging', 'See message consent', 'মেসেজ সম্মতি দেখা', false, false),
    ('consent.manage', 'messaging', 'Change message consent', 'মেসেজ সম্মতি বদলানো', false, false),
    ('consent.reopt_in', 'messaging', 'Record a new opt-in', 'নতুন সম্মতি নেওয়া', false, false),
    ('consent.declare_import', 'messaging', 'Declare consent on import', 'ইমপোর্টে সম্মতি ঘোষণা', false, false),
    ('consent.override_send', 'messaging', 'Send despite limits', 'সীমা পেরিয়ে পাঠানো', false, false),
    ('consent.override_class', 'messaging', 'Change message class', 'মেসেজের ধরন বদলানো', false, false),
    ('security.manage', 'security', 'Security policy', 'নিরাপত্তা নীতি', false, false),
    ('security.view_staff', 'security', 'See staff security', 'স্টাফের নিরাপত্তা দেখা', false, false),
    ('security.reset_2fa', 'security', 'Reset two-step sign-in', 'দুই ধাপের সাইন-ইন রিসেট', false, false),
    ('security.sign_out_others', 'security', 'Sign others out', 'অন্যদের সাইন-আউট করা', false, false),
    ('institution.export', 'admin', 'Export the institution', 'প্রতিষ্ঠান এক্সপোর্ট', true, false),
    ('institution.close', 'admin', 'Close the institution', 'প্রতিষ্ঠান বন্ধ করা', true, false),
    ('institution.transfer_owner', 'admin', 'Transfer ownership', 'মালিকানা হস্তান্তর', true, false),
    ('forms.review', 'forms', 'Review form entries', 'ফর্মের এন্ট্রি দেখা', false, false),
    ('forms.block', 'forms', 'Block numbers and words', 'নম্বর ও শব্দ ব্লক', false, false),
    ('onboarding.manage', 'admin', 'Setup wizard', 'সেটআপ উইজার্ড', false, false),
    ('settings.language', 'admin', 'Language settings', 'ভাষার সেটিংস', false, false),
    ('help.manage', 'help', 'Help content', 'সাহায্যের লেখা', false, false),
    ('practice.reset_all', 'help', 'Reset practice for everyone', 'সবার প্র্যাকটিস রিসেট', false, false),
    ('training.view', 'help', 'Training progress', 'প্রশিক্ষণের অগ্রগতি', false, false),
    ('web.access', 'admin', 'Web console', 'ওয়েব কনসোল', false, false),
    ('billing.view', 'billing', 'See billing', 'বিল দেখা', false, false),
    ('billing.manage', 'billing', 'Manage billing', 'বিল পরিচালনা', false, false),
    ('platform.packs', 'platform', 'Configuration packs', 'কনফিগারেশন প্যাক', false, true),
    ('platform.sandbox', 'platform', 'Sandbox', 'স্যান্ডবক্স', false, true),
    ('platform.plans', 'platform', 'Plans and limits', 'প্ল্যান ও সীমা', false, true),
    ('platform.flags', 'platform', 'Feature flags', 'ফিচার ফ্ল্যাগ', false, true),
    ('platform.support', 'platform', 'Support mode', 'সাপোর্ট মোড', false, true),
    ('platform.help', 'platform', 'Platform help', 'প্ল্যাটফর্মের সাহায্য', false, true),
    ('platform.institutions', 'platform', 'Institutions', 'প্রতিষ্ঠান', false, true),
    ('platform.delete', 'platform', 'Delete institutions', 'প্রতিষ্ঠান মুছে ফেলা', false, true);

-- ---------------------------------------------------------------------------
-- First settings (more arrive with their features; each needs a schema).
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('time_zone',
     '{"type": "string", "enum": ["Asia/Dhaka"]}', '"Asia/Dhaka"',
     'Time zone for dates, reminders and reports.', 'settings.manage'),
    ('default_language',
     '{"type": "string", "enum": ["bn", "en"]}', '"bn"',
     'Language for new members and messages (§1.31).', 'settings.language'),
    ('invite_default_expiry_days',
     '{"type": "integer", "enum": [1, 3, 7, 30]}', '7',
     'Default expiry of an invitation (§1.29.9).', 'users.manage'),
    ('allow_join_requests',
     '{"type": "boolean"}', 'false',
     'People with the join code may ask to join (§1.29.4).', 'users.manage'),
    ('security_2fa_required_roles',
     '{"type": "array", "items": {"type": "string", "pattern": "^[a-z][a-z0-9_]{1,39}$"}, "uniqueItems": true, "maxItems": 50}',
     '[]',
     'Roles that must use two-step sign-in (§1.26.3).', 'security.manage');

-- ---------------------------------------------------------------------------
-- Config versions (§1.6 additions) and audit log
-- ---------------------------------------------------------------------------

create table public.config_versions (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    config_kind text not null check (config_kind ~ '^[a-z_]+(:[a-z0-9_]+)?$'),
    object_key text not null,
    version integer not null check (version >= 1),
    status text not null default 'published' check (status in ('draft', 'published', 'superseded', 'rolled_back')),
    before jsonb,
    after jsonb,
    diff jsonb,
    label text check (label is null or length(label) <= 120),
    created_by uuid references auth.users (id),
    published_by uuid references auth.users (id),
    published_at timestamptz,
    by_platform boolean not null default false,
    created_at timestamptz not null default now(),
    unique (institution_id, config_kind, object_key, version)
);
create index config_versions_recent_idx on public.config_versions (institution_id, created_at desc);
alter table public.config_versions enable row level security;

create table public.audit_log (
    id bigint generated always as identity primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    actor_id uuid references auth.users (id),
    action text not null check (action ~ '^[a-z_]+\.[a-z_]+$'),
    object_kind text not null,
    object_id text,
    before jsonb,
    after jsonb,
    by_platform boolean not null default false,
    at timestamptz not null default now()
);
create index audit_log_recent_idx on public.audit_log (institution_id, at desc);
alter table public.audit_log enable row level security;

create policy config_versions_select on public.config_versions for select to authenticated
    using (institution_id = (select public.current_institution_id())
           and ((select public.has_permission('audit.view')) or (select public.has_permission('settings.manage'))));

create policy audit_log_select on public.audit_log for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('audit.view')));

revoke all on public.config_versions, public.audit_log from anon, authenticated;
grant select on public.config_versions, public.audit_log to authenticated;

create or replace function private.audit(
    p_institution_id uuid, p_action text, p_object_kind text, p_object_id text,
    p_before jsonb, p_after jsonb)
returns void
language sql
security definer
set search_path = ''
as $$
    insert into public.audit_log (institution_id, actor_id, action, object_kind, object_id, before, after, by_platform)
    values (p_institution_id, auth.uid(), p_action, p_object_kind, p_object_id, p_before, p_after,
            public.is_platform_admin() and public.current_role_key() is null)
$$;

-- Audit every change to roles, branches and memberships.
create or replace function private.audit_row()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    rec jsonb := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
begin
    -- rows removed together with their institution leave no audit line
    if not exists (select 1 from public.institutions i where i.id = (rec ->> 'institution_id')::uuid) then
        return null;
    end if;
    perform private.audit(
        (rec ->> 'institution_id')::uuid,
        tg_table_name || '.' || lower(tg_op),
        tg_table_name,
        rec ->> 'id',
        case when tg_op = 'INSERT' then null else to_jsonb(old) end,
        case when tg_op = 'DELETE' then null else to_jsonb(new) end);
    return null;
end
$$;

create trigger roles_audit after insert or update or delete on public.roles
    for each row execute function private.audit_row();
create trigger branches_audit after insert or update or delete on public.branches
    for each row execute function private.audit_row();
create trigger memberships_audit after insert or update or delete on public.memberships
    for each row execute function private.audit_row();

-- ---------------------------------------------------------------------------
-- Settings validation (pg_jsonschema) and RPCs
-- ---------------------------------------------------------------------------

create extension if not exists pg_jsonschema with schema extensions;

create or replace function private.app_settings_validate()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    def_schema jsonb;
begin
    select d.schema into def_schema from public.setting_definitions d where d.key = new.key;
    if def_schema is null then
        raise exception 'Unknown setting: %', new.key using errcode = '22023';
    end if;
    if not extensions.jsonb_matches_schema(def_schema::json, new.value) then
        raise exception 'Settings could not be saved: % is not valid.', new.key using errcode = '22023';
    end if;
    return new;
end
$$;

create trigger app_settings_validate before insert or update on public.app_settings
    for each row execute function private.app_settings_validate();

-- Settings of the current institution: every key, with the default where none is stored.
create or replace function public.get_settings()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when public.is_active_member() then
        coalesce(jsonb_object_agg(d.key, jsonb_build_object(
            'value', coalesce(s.value, d.default_value),
            'version', coalesce(s.version, 0))), '{}'::jsonb)
    end
    from public.setting_definitions d
    left join public.app_settings s
        on s.institution_id = public.current_institution_id() and s.key = d.key
$$;

-- Change one setting. expected_version guards against two admins overwriting each other
-- (§1.6 additions): 0 means "never saved".
create or replace function public.set_setting(p_key text, p_value jsonb, p_expected_version integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    def public.setting_definitions;
    cur public.app_settings;
    next_version integer;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Open an institution first.' using errcode = '42501';
    end if;
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    select * into def from public.setting_definitions where key = p_key;
    if not found then
        raise exception 'Unknown setting: %', p_key using errcode = '22023';
    end if;
    if not public.has_permission(def.write_permission) then
        raise exception 'You don''t have permission to change this setting.' using errcode = '42501';
    end if;

    select * into cur from public.app_settings where institution_id = inst and key = p_key for update;
    if coalesce(cur.version, 0) <> p_expected_version then
        raise exception 'Someone else changed this setting at %. Reload to see it.',
            coalesce(to_char(cur.updated_at at time zone 'Asia/Dhaka', 'HH12:MI AM'), 'the same time')
            using errcode = '40001';
    end if;
    next_version := coalesce(cur.version, 0) + 1;

    insert into public.app_settings (institution_id, key, value, version, updated_by, updated_at)
    values (inst, p_key, p_value, next_version, auth.uid(), now())
    on conflict (institution_id, key) do update
        set value = excluded.value, version = excluded.version,
            updated_by = excluded.updated_by, updated_at = excluded.updated_at;

    update public.config_versions set status = 'superseded'
    where institution_id = inst and config_kind = 'settings:' || p_key and status = 'published';

    insert into public.config_versions (institution_id, config_kind, object_key, version, status,
        before, after, created_by, published_by, published_at)
    values (inst, 'settings:' || p_key, p_key, next_version, 'published',
        coalesce(cur.value, def.default_value), p_value, auth.uid(), auth.uid(), now());

    perform private.audit(inst, 'settings.update', 'setting', p_key,
        coalesce(cur.value, def.default_value), p_value);

    return jsonb_build_object('key', p_key, 'value', p_value, 'version', next_version);
end
$$;

-- ---------------------------------------------------------------------------
-- Institutions of the signed-in person, and switching (§1.29.5)
-- ---------------------------------------------------------------------------

create or replace function public.my_institutions()
returns table (
    institution_id uuid, slug text, name text, name_bn text, status text,
    role_key text, is_current boolean)
language sql
stable
security definer
set search_path = ''
as $$
    select i.id, i.slug, i.name, i.name_bn, i.status, m.role_key,
           i.id is not distinct from public.current_institution_id()
    from public.memberships m
    join public.institutions i on i.id = m.institution_id
    where m.user_id = auth.uid()
      and m.status = 'active'
      and i.status <> 'deleted'
    order by i.name
$$;

-- Enter an institution for this session and return the bootstrap the app renders from.
create or replace function public.switch_institution(p_institution_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    uid uuid := auth.uid();
    sid uuid := nullif(auth.jwt() ->> 'session_id', '')::uuid;
    m public.memberships;
    inst public.institutions;
begin
    if uid is null or sid is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    select * into m from public.memberships
    where institution_id = p_institution_id and user_id = uid and status = 'active';
    select * into inst from public.institutions where id = p_institution_id;
    if m.id is null or inst.id is null
       or inst.status = 'deleted'
       or (inst.status = 'pending_deletion' and inst.account_owner_id is distinct from uid) then
        raise exception 'You are not a member of this institution.' using errcode = '42501';
    end if;
    if inst.status = 'suspended' then
        raise exception '% is suspended. Contact support.', inst.name using errcode = '42501';
    end if;

    insert into public.session_context (session_id, user_id, institution_id, entered_at)
    values (sid, uid, p_institution_id, now())
    on conflict (session_id) do update
        set institution_id = excluded.institution_id, user_id = excluded.user_id, entered_at = now();

    update public.profiles set last_institution_id = p_institution_id where id = uid;

    return jsonb_build_object(
        'institution', jsonb_build_object(
            'id', inst.id, 'slug', inst.slug, 'name', inst.name, 'name_bn', inst.name_bn,
            'status', inst.status, 'time_zone', inst.time_zone,
            'writable', inst.status in ('trial', 'active', 'past_due', 'grace')),
        'role_key', m.role_key,
        'is_account_owner', inst.account_owner_id = uid,
        'mfa_required', not public.mfa_satisfied(),
        'permissions', (
            select coalesce(jsonb_agg(p.key order by p.key), '[]'::jsonb)
            from public.permissions p
            where not p.platform_only and p.key <> '*' and public.has_permission(p.key)),
        'settings', public.get_settings());
end
$$;

revoke execute on function public.get_settings(), public.set_setting(text, jsonb, integer),
    public.my_institutions(), public.switch_institution(uuid) from public, anon;
grant execute on function public.get_settings(), public.set_setting(text, jsonb, integer),
    public.my_institutions(), public.switch_institution(uuid) to authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
