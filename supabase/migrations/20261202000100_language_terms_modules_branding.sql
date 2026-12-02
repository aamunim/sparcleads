-- 1-F1: language (§1.31), terminology (§1.13), module toggles (§1.14), branding, What's new and
-- app version policy (§1.19). Decisions D28–D31.

-- ---------------------------------------------------------------------------
-- New permissions, and Admins get them by default (D28)
-- ---------------------------------------------------------------------------

insert into public.permissions (key, group_key, label_en, label_bn, owner_only, platform_only) values
    ('config.branding', 'config', 'Branding', 'ব্র্যান্ডিং', false, false)
on conflict (key) do nothing;

update public.roles set permissions = permissions || array['config.terminology', 'config.modules', 'config.branding', 'settings.language']
where key = 'admin' and not ('config.branding' = any (permissions));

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

-- ---------------------------------------------------------------------------
-- Language (§1.31): per person, across all their institutions
-- ---------------------------------------------------------------------------

alter table public.profiles
    add column ui_language text check (ui_language in ('bn', 'en')),
    add column digits text check (digits in ('bn', 'en')),
    add column date_style text check (date_style in ('short_en', 'long_bn', 'numeric'));

comment on column public.profiles.ui_language is 'null = follow the phone (§1.31).';

-- invoker rights: a person changes only their own row
create or replace function public.set_my_language(p_language text, p_digits text default null, p_date_style text default null)
returns void
language sql
security invoker
set search_path = ''
as $$
    update public.profiles
    set ui_language = p_language, digits = p_digits, date_style = p_date_style
    where id = auth.uid()
$$;
grant update (ui_language, digits, date_style) on public.profiles to authenticated;

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('language_defaults',
     '{"type": "object", "additionalProperties": false, "properties": {"ui": {"enum": ["phone", "bn", "en"]}, "digits": {"enum": ["language", "bn", "en"]}}}',
     '{"ui": "phone", "digits": "language"}',
     'Language and digits for members who chose none (§1.31).', 'settings.language'),
    ('comms_default_language',
     '{"enum": ["bn", "en"]}', '"bn"',
     'Language of messages when the recipient has none (§1.31).', 'settings.language'),
    ('money_format',
     '{"type": "object", "additionalProperties": false, "properties": {"symbol": {"enum": ["taka_sign", "taka_word", "tk"]}, "grouping": {"enum": ["lakh", "international"]}}}',
     '{"symbol": "taka_sign", "grouping": "lakh"}',
     '৳ 1,500 / 1,500 টাকা / Tk 1,500, and 1,00,000 or 100,000 (§1.31).', 'settings.language'),
    ('document_language',
     '{"enum": ["recipient", "bn", "en", "both"]}', '"recipient"',
     'Language of generated documents (§1.31).', 'settings.language'),
    ('ask_language_on_add_lead',
     '{"type": "boolean"}', 'false',
     'Show the language question on Add lead (§1.31).', 'settings.language');

-- The language a person reads notices in: theirs, else the institution's default, else Bangla.
create or replace function private.person_language(p_institution_id uuid, p_user_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(
        (select ui_language from public.profiles where id = p_user_id),
        nullif(private.setting(p_institution_id, 'language_defaults') ->> 'ui', 'phone'),
        'bn')
$$;

-- ---------------------------------------------------------------------------
-- Terminology (§1.13): overrides of built-in words, per institution and language
-- ---------------------------------------------------------------------------

-- Keys that may be overridden, with the built-in words (the full UI catalogue joins as screens
-- arrive; the app ships the same defaults in i18n/).
-- lint: platform-table terminology_keys
create table public.terminology_keys (
    key text primary key check (key ~ '^[a-z][a-z0-9_.]{1,79}$'),
    group_key text not null check (group_key in ('people', 'structure', 'pipeline', 'money', 'other')),
    max_length integer not null default 60 check (max_length between 1 and 400),
    en text not null,
    en_plural text,
    bn text not null,
    sort integer not null default 0
);
alter table public.terminology_keys enable row level security;
-- lint: platform-policy terminology_keys_select
create policy terminology_keys_select on public.terminology_keys for select to authenticated using (true);

insert into public.terminology_keys (key, group_key, en, en_plural, bn, sort) values
    ('term.lead', 'people', 'Lead', 'Leads', 'লিড', 10),
    ('term.applicant', 'people', 'Applicant', 'Applicants', 'আবেদনকারী', 20),
    ('term.student', 'people', 'Student', 'Students', 'শিক্ষার্থী', 30),
    ('term.guardian', 'people', 'Guardian', 'Guardians', 'অভিভাবক', 40),
    ('term.counsellor', 'people', 'Counsellor', 'Counsellors', 'কাউন্সেলর', 50),
    ('term.course', 'structure', 'Course', 'Courses', 'কোর্স', 60),
    ('term.batch', 'structure', 'Batch', 'Batches', 'ব্যাচ', 70),
    ('term.section', 'structure', 'Section', 'Sections', 'সেকশন', 80),
    ('term.branch', 'structure', 'Branch', 'Branches', 'শাখা', 90),
    ('term.roll', 'structure', 'Roll', 'Rolls', 'রোল', 100),
    ('term.stage', 'pipeline', 'Stage', 'Stages', 'ধাপ', 110),
    ('term.not_now', 'pipeline', 'Not now', 'Not now', 'এখন না', 120),
    ('term.admission', 'money', 'Admission', 'Admissions', 'ভর্তি', 130);

create table public.terminology (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    key text not null references public.terminology_keys (key) on delete cascade,
    en text check (en is null or length(btrim(en)) between 1 and 400),
    en_plural text check (en_plural is null or length(btrim(en_plural)) between 1 and 400),
    bn text check (bn is null or length(btrim(bn)) between 1 and 400),
    updated_by uuid references auth.users (id),
    updated_at timestamptz not null default now(),
    primary key (institution_id, key)
);
alter table public.terminology enable row level security;
create policy terminology_select on public.terminology for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
revoke all on public.terminology, public.terminology_keys from anon, authenticated;
grant select on public.terminology, public.terminology_keys to authenticated;

create or replace function private.placeholders(p text)
returns text[]
language sql
immutable
set search_path = ''
as $$
    select coalesce(array_agg(m[1] order by m[1]), '{}') from regexp_matches(coalesce(p, ''), '(\{[a-z_]+\})', 'g') m
$$;

-- Words of the current institution: built-in merged with overrides.
create or replace function public.get_terms()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when public.is_active_member() then coalesce(jsonb_object_agg(k.key, jsonb_build_object(
        'en', coalesce(t.en, k.en), 'en_plural', coalesce(t.en_plural, k.en_plural), 'bn', coalesce(t.bn, k.bn),
        'overridden', t.key is not null)), '{}'::jsonb) end
    from public.terminology_keys k
    left join public.terminology t on t.key = k.key and t.institution_id = public.current_institution_id()
$$;

-- Save overrides: [{key, en?, en_plural?, bn?}]. An empty or null text resets that language.
create or replace function public.set_terms(p_items jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    item jsonb;
    k public.terminology_keys;
    lang text;
    v text;
    n integer := 0;
    before jsonb;
begin
    if not public.can_write() or not public.has_permission('config.terminology') then
        raise exception 'You don''t have permission to change words.' using errcode = '42501';
    end if;
    before := (select coalesce(jsonb_object_agg(key, to_jsonb(t) - 'institution_id' - 'updated_by' - 'updated_at'), '{}')
               from public.terminology t where institution_id = inst);
    for item in select * from jsonb_array_elements(coalesce(p_items, '[]')) loop
        select * into k from public.terminology_keys where key = item ->> 'key';
        if k.key is null then
            raise exception 'Unknown word: %', item ->> 'key' using errcode = '22023';
        end if;
        foreach lang in array array['en', 'en_plural', 'bn'] loop
            v := nullif(btrim(item ->> lang), '');
            if v is not null and length(v) > k.max_length then
                raise exception '% is too long (at most % characters).', k.key, k.max_length using errcode = '22023';
            end if;
            -- placeholders of the built-in text must be kept (§1.13)
            if v is not null and private.placeholders(v) <> private.placeholders(case lang when 'bn' then k.bn when 'en' then k.en else coalesce(k.en_plural, k.en) end) then
                raise exception 'Keep % in the text.', array_to_string(private.placeholders(k.en), ' ') using errcode = '22023';
            end if;
        end loop;
        insert into public.terminology (institution_id, key, en, en_plural, bn, updated_by, updated_at)
        values (inst, k.key, nullif(btrim(item ->> 'en'), ''), nullif(btrim(item ->> 'en_plural'), ''),
                nullif(btrim(item ->> 'bn'), ''), auth.uid(), now())
        on conflict (institution_id, key) do update set en = excluded.en, en_plural = excluded.en_plural,
            bn = excluded.bn, updated_by = excluded.updated_by, updated_at = now();
        n := n + 1;
    end loop;
    delete from public.terminology where institution_id = inst and en is null and en_plural is null and bn is null;
    perform private.config_version(inst, 'terminology', 'terms', before,
        (select coalesce(jsonb_object_agg(key, to_jsonb(t) - 'institution_id' - 'updated_by' - 'updated_at'), '{}')
         from public.terminology t where institution_id = inst));
    return n;
end
$$;

-- Reset to built-in: some keys, or all (null).
create or replace function public.reset_terms(p_keys text[] default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    before jsonb;
    n integer;
begin
    if not public.can_write() or not public.has_permission('config.terminology') then
        raise exception 'You don''t have permission to change words.' using errcode = '42501';
    end if;
    before := (select coalesce(jsonb_object_agg(key, to_jsonb(t) - 'institution_id' - 'updated_by' - 'updated_at'), '{}')
               from public.terminology t where institution_id = inst);
    delete from public.terminology where institution_id = inst and (p_keys is null or key = any (p_keys));
    get diagnostics n = row_count;
    perform private.config_version(inst, 'terminology', 'terms', before,
        (select coalesce(jsonb_object_agg(key, to_jsonb(t) - 'institution_id' - 'updated_by' - 'updated_at'), '{}')
         from public.terminology t where institution_id = inst));
    return n;
end
$$;

-- One published config version per change (§1.6 additions), shared by terms, modules and more.
create or replace function private.config_version(
    p_institution_id uuid, p_kind text, p_object_key text, p_before jsonb, p_after jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    next_version integer;
begin
    select coalesce(max(version), 0) + 1 into next_version from public.config_versions
    where institution_id = p_institution_id and config_kind = p_kind and object_key = p_object_key;
    update public.config_versions set status = 'superseded'
    where institution_id = p_institution_id and config_kind = p_kind and object_key = p_object_key and status = 'published';
    insert into public.config_versions (institution_id, config_kind, object_key, version, status, before, after,
        created_by, published_by, published_at)
    values (p_institution_id, p_kind, p_object_key, next_version, 'published', p_before, p_after,
        auth.uid(), auth.uid(), now());
    perform private.audit(p_institution_id, 'config.publish', p_kind, p_object_key, p_before, p_after);
    return next_version;
end
$$;

-- ---------------------------------------------------------------------------
-- Modules (§1.14). Keys and defaults: D29.
-- ---------------------------------------------------------------------------

-- lint: platform-table modules
create table public.modules (
    key text primary key check (key ~ '^[a-z][a-z0-9_]{1,39}$'),
    name_en text not null,
    name_bn text not null,
    is_core boolean not null default false,
    default_on boolean not null default false,
    depends_on text[] not null default '{}',
    sort integer not null default 0
);
alter table public.modules enable row level security;
-- lint: platform-policy modules_select
create policy modules_select on public.modules for select to authenticated using (true);

insert into public.modules (key, name_en, name_bn, is_core, default_on, depends_on, sort) values
    ('leads', 'Leads', 'লিড', true, true, '{}', 10),
    ('calls', 'Calls', 'কল', true, true, '{}', 20),
    ('follow_ups', 'Follow-ups', 'ফলো-আপ', true, true, '{}', 30),
    ('admission', 'Admission and confirmation', 'ভর্তি ও নিশ্চিতকরণ', true, true, '{}', 40),
    ('notifications', 'Notifications', 'নোটিফিকেশন', true, true, '{}', 50),
    ('fees', 'Form and admission fees', 'ফর্ম ও ভর্তি ফি', false, true, '{}', 100),
    ('workflow_rules', 'Workflow rules', 'ওয়ার্কফ্লো নিয়ম', false, true, '{}', 110),
    ('messaging_consent', 'Messaging consent', 'মেসেজ সম্মতি', false, true, '{}', 120),
    ('help_notes', 'Help notes', 'সাহায্যের নোট', false, true, '{}', 130),
    ('practice', 'Practice mode', 'প্র্যাকটিস মোড', false, true, '{}', 140),
    ('lead_bank', 'Lead Bank', 'লিড ব্যাংক', false, true, '{}', 150),
    ('referrals', 'Referrals', 'রেফারেল', false, true, '{}', 160),
    ('credits', 'Credits and leaderboard', 'ক্রেডিট ও লিডারবোর্ড', false, true, '{}', 170),
    ('scorecard', 'Weekly scorecard', 'সাপ্তাহিক স্কোরকার্ড', false, true, '{}', 180),
    ('team_activity', 'Team activity', 'টিমের কাজ', false, true, '{}', 190),
    ('branches', 'Branches', 'শাখা', false, false, '{}', 200),
    ('sms', 'SMS Center', 'এসএমএস সেন্টার', false, false, '{}', 210),
    ('whatsapp', 'WhatsApp Cloud API', 'হোয়াটসঅ্যাপ ক্লাউড এপিআই', false, false, '{}', 220),
    ('email', 'Email', 'ইমেইল', false, false, '{}', 230),
    ('call_sync', 'Call-log sync', 'কল-লগ সিঙ্ক', false, false, '{}', 240),
    ('missed_calls', 'Missed calls and tracking numbers', 'মিসড কল ও ট্র্যাকিং নম্বর', false, false, '{}', 250),
    ('ai', 'AI', 'এআই', false, false, '{}', 260),
    ('supervisor', 'Supervisor', 'সুপারভাইজার', false, false, '{ai}', 270),
    ('voice_notes', 'Voice-note transcription', 'ভয়েস নোট লেখা', false, false, '{}', 280),
    ('events', 'Events and fair mode', 'ইভেন্ট ও মেলা মোড', false, false, '{}', 290),
    ('public_forms', 'Public forms', 'পাবলিক ফর্ম', false, false, '{}', 300),
    ('self_service', 'Applicant self-service link', 'আবেদনকারীর নিজের লিংক', false, false, '{public_forms}', 310),
    ('online_payment', 'Online payment', 'অনলাইন পেমেন্ট', false, false, '{fees}', 320),
    ('merit_offers', 'Merit list and offers', 'মেধা তালিকা ও অফার', false, false, '{}', 330),
    ('admission_tests', 'Admission tests and interviews', 'ভর্তি পরীক্ষা ও সাক্ষাৎকার', false, false, '{}', 340),
    ('lottery', 'Lottery', 'লটারি', false, false, '{}', 350),
    ('calendar_sync', 'Calendar sync', 'ক্যালেন্ডার সিঙ্ক', false, false, '{}', 360),
    ('web_console', 'Web console', 'ওয়েব কনসোল', false, false, '{}', 370);

alter table public.institutions add column web_enabled boolean not null default false;

create table public.institution_modules (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    module_key text not null references public.modules (key) on delete cascade,
    enabled boolean not null,
    plan_allowed boolean not null default true,
    changed_by uuid references auth.users (id),
    changed_at timestamptz not null default now(),
    primary key (institution_id, module_key)
);
alter table public.institution_modules enable row level security;
create policy institution_modules_select on public.institution_modules for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
revoke all on public.modules, public.institution_modules from anon, authenticated;
grant select on public.modules, public.institution_modules to authenticated;

-- Is a module on for this institution? Core modules always are (§1.14).
create or replace function private.module_enabled(p_institution_id uuid, p_key text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select case
        when m.key is null then false
        when m.is_core then true
        when m.key = 'web_console' and not coalesce((select web_enabled from public.institutions where id = p_institution_id), false) then false
        else coalesce((select im.enabled and im.plan_allowed from public.institution_modules im
                       where im.institution_id = p_institution_id and im.module_key = p_key), m.default_on)
    end
    from (select 1) one left join public.modules m on m.key = p_key
$$;

create or replace function public.module_on(p_key text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.current_institution_id() is not null and private.module_enabled(public.current_institution_id(), p_key)
$$;

create or replace function public.get_modules()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when public.is_active_member() then jsonb_agg(jsonb_build_object(
        'key', m.key, 'name_en', m.name_en, 'name_bn', m.name_bn, 'core', m.is_core,
        'on', private.module_enabled(public.current_institution_id(), m.key),
        'plan_allowed', coalesce(im.plan_allowed, true), 'depends_on', m.depends_on) order by m.sort) end
    from public.modules m
    left join public.institution_modules im on im.module_key = m.key and im.institution_id = public.current_institution_id()
$$;

create or replace function public.set_module(p_key text, p_enabled boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    m public.modules;
    was boolean;
    blocking text;
begin
    if not public.can_write() or not public.has_permission('config.modules') then
        raise exception 'You don''t have permission to turn modules on or off.' using errcode = '42501';
    end if;
    select * into m from public.modules where key = p_key;
    if m.key is null then
        raise exception 'Unknown module: %', p_key using errcode = '22023';
    end if;
    if m.is_core then
        raise exception '% is always on.', m.name_en using errcode = '22023';
    end if;
    if p_enabled and exists (select 1 from public.institution_modules
                             where institution_id = inst and module_key = p_key and not plan_allowed) then
        raise exception 'Not in your plan. Upgrade to use %.', m.name_en using errcode = '42501';
    end if;
    if p_key = 'web_console' and p_enabled and not coalesce((select web_enabled from public.institutions where id = inst), false) then
        raise exception 'Web access is not enabled for your institution.' using errcode = '42501';
    end if;
    if p_enabled then
        select string_agg(d.name_en, ', ') into blocking from public.modules d
        where d.key = any (m.depends_on) and not private.module_enabled(inst, d.key);
        if blocking is not null then
            raise exception '% needs % first.', m.name_en, blocking using errcode = '22023';
        end if;
    else
        select string_agg(d.name_en, ', ') into blocking from public.modules d
        where p_key = any (d.depends_on) and private.module_enabled(inst, d.key);
        if blocking is not null then
            raise exception 'Turn off % first.', blocking using errcode = '22023';
        end if;
    end if;

    was := private.module_enabled(inst, p_key);
    insert into public.institution_modules (institution_id, module_key, enabled, changed_by, changed_at)
    values (inst, p_key, p_enabled, auth.uid(), now())
    on conflict (institution_id, module_key) do update set enabled = excluded.enabled,
        changed_by = excluded.changed_by, changed_at = now();
    perform private.config_version(inst, 'modules', p_key, jsonb_build_object('on', was), jsonb_build_object('on', p_enabled));
    return jsonb_build_object('key', p_key, 'on', p_enabled);
end
$$;

-- Notices of a module that is off are not sent (§1.14). Kinds name their module.
alter table public.notification_kinds add column module_key text references public.modules (key);
update public.notification_kinds set module_key = case key
    when 'referral' then 'referrals'
    when 'leaderboard' then 'credits'
    when 'scorecard' then 'scorecard'
    when 'supervisor' then 'supervisor'
    when 'discount' then 'fees'
    when 'missed_call' then 'missed_calls'
    when 'sync_nudge' then 'call_sync'
    when 'training' then 'practice'
    when 'form_held' then 'public_forms'
    when 'opt_out' then 'messaging_consent'
    else null end;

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
    if k.module_key is not null and not private.module_enabled(p_institution_id, k.module_key) then
        return null;
    end if;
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

-- Bilingual notices (§1.31 notifications): {"en": {"title", "body"}, "bn": {"title", "body"}}; the
-- recipient's language wins, the other one fills in. Stored notices are not re-translated later.
create or replace function private.notify_i18n(
    p_institution_id uuid,
    p_user_id uuid,
    p_kind text,
    p_texts jsonb,
    p_data jsonb default '{}',
    p_dedupe text default null,
    p_urgent boolean default false)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    lang text := private.person_language(p_institution_id, p_user_id);
    other text := case when lang = 'bn' then 'en' else 'bn' end;
    t jsonb := coalesce(p_texts -> lang, p_texts -> other);
begin
    if t is null or coalesce(t ->> 'title', '') = '' then
        raise exception 'A notice needs a title.' using errcode = '22023';
    end if;
    return private.notify(p_institution_id, p_user_id, p_kind, t ->> 'title', coalesce(t ->> 'body', ''),
        p_data, p_dedupe, p_urgent);
end
$$;

-- ---------------------------------------------------------------------------
-- Branding (§1.19): one setting, read publicly through app_brand() (D30)
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('branding',
     '{"type": "object", "additionalProperties": false, "properties": {
        "short_name": {"type": "string", "maxLength": 20},
        "college": {"type": "string", "maxLength": 120},
        "product": {"type": "string", "maxLength": 120},
        "login_title": {"type": "string", "maxLength": 120},
        "login_footer": {"type": "string", "maxLength": 120},
        "copyright": {"type": "string", "maxLength": 120},
        "login_note": {"type": "string", "maxLength": 200},
        "web_title": {"type": "string", "maxLength": 200},
        "hero_color": {"type": "string", "pattern": "^#[0-9A-Fa-f]{6}$"},
        "web_color": {"type": "string", "pattern": "^#[0-9A-Fa-f]{6}$"},
        "accent_color": {"type": "string", "pattern": "^#[0-9A-Fa-f]{6}$"},
        "logo_path": {"type": "string", "pattern": "^logo/[A-Za-z0-9._-]{1,80}\\.(png|jpg|webp)$"},
        "web_points": {"type": "array", "maxItems": 5, "items": {"type": "object", "additionalProperties": false,
            "required": ["text"], "properties": {"icon": {"type": "string", "maxLength": 8}, "text": {"type": "string", "maxLength": 100}}}},
        "home_greeting": {"type": "boolean"},
        "home_names": {"type": "boolean"}}}',
     '{}',
     'Names, colours and logo of the institution in the app (§1.19).', 'config.branding');

-- What the login screen may show before sign-in: names, colours and the logo path only.
create or replace function public.app_brand(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_strip_nulls(jsonb_build_object(
        'institution_id', i.id,
        'name', i.name,
        'name_bn', i.name_bn,
        'short_name', b ->> 'short_name',
        'login_title', b ->> 'login_title',
        'login_note', b ->> 'login_note',
        'login_footer', b ->> 'login_footer',
        'hero_color', b ->> 'hero_color',
        'accent_color', b ->> 'accent_color',
        'logo_path', case when b ? 'logo_path' then 'branding/' || i.id || '/' || (b ->> 'logo_path') end))
    from public.institutions i
    cross join lateral (select private.setting(i.id, 'branding') as b) s
    where i.id = p_institution_id and i.status not in ('deleted', 'pending_deletion')
$$;

-- The public `branding` bucket: logos at branding/<institution_id>/logo/…, 1 MB, png/jpeg/webp.
do $$
begin
    if to_regclass('storage.buckets') is not null then
        insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
        values ('branding', 'branding', true, 1048576, array['image/png', 'image/jpeg', 'image/webp'])
        on conflict (id) do nothing;
        execute $p$
            create policy branding_write on storage.objects for insert to authenticated
            with check (bucket_id = 'branding'
                and (storage.foldername(name))[1] = (select public.current_institution_id())::text
                and (storage.foldername(name))[2] = 'logo'
                and (select public.can_write()) and (select public.has_permission('config.branding')))
        $p$;
        execute $p$
            create policy branding_update on storage.objects for update to authenticated
            using (bucket_id = 'branding'
                and (storage.foldername(name))[1] = (select public.current_institution_id())::text
                and (select public.has_permission('config.branding')))
        $p$;
        execute $p$
            create policy branding_delete on storage.objects for delete to authenticated
            using (bucket_id = 'branding'
                and (storage.foldername(name))[1] = (select public.current_institution_id())::text
                and (select public.has_permission('config.branding')))
        $p$;
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- App version policy and What's new (§1.19), platform-wide
-- ---------------------------------------------------------------------------

-- lint: platform-table platform_config
create table public.platform_config (
    key text primary key check (key ~ '^[a-z][a-z0-9_]{1,63}$'),
    value jsonb not null,
    updated_by uuid references auth.users (id),
    updated_at timestamptz not null default now()
);
alter table public.platform_config enable row level security;
revoke all on public.platform_config from anon, authenticated;

insert into public.platform_config (key, value) values
    ('min_supported_version_code', '1'),
    ('min_push_version_code', '1'),
    ('android_package', '"com.sparcleads.admissiontracker"');

-- Before sign-in too: a phone below the minimum shows the update screen (§1.19).
create or replace function public.app_version_policy()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'min_supported_version_code', (select (value)::text::int from public.platform_config where key = 'min_supported_version_code'),
        'min_push_version_code', (select (value)::text::int from public.platform_config where key = 'min_push_version_code'),
        'android_package', (select value #>> '{}' from public.platform_config where key = 'android_package'))
$$;

create or replace function public.platform_set_config(p_key text, p_value jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    before jsonb;
begin
    if not public.has_platform_permission('platform.flags') then
        raise exception 'Platform access only.' using errcode = '42501';
    end if;
    if p_key in ('min_supported_version_code', 'min_push_version_code') and jsonb_typeof(p_value) <> 'number' then
        raise exception 'A version code is a number.' using errcode = '22023';
    end if;
    select value into before from public.platform_config where key = p_key;
    insert into public.platform_config (key, value, updated_by, updated_at) values (p_key, p_value, auth.uid(), now())
    on conflict (key) do update set value = excluded.value, updated_by = excluded.updated_by, updated_at = now();
    perform private.platform_audit_write('config.update', null, p_key, jsonb_build_object('value', before),
        jsonb_build_object('value', p_value));
end
$$;

-- lint: platform-table whats_new
create table public.whats_new (
    key text primary key check (key ~ '^[a-z0-9._-]{1,40}$'),
    released_on date not null,
    min_version_code integer not null default 1,
    title_en text not null check (length(title_en) between 1 and 80),
    title_bn text not null check (length(title_bn) between 1 and 80),
    items_en text[] not null default '{}',
    items_bn text[] not null default '{}',
    created_at timestamptz not null default now()
);
alter table public.whats_new enable row level security;
-- lint: platform-policy whats_new_select
create policy whats_new_select on public.whats_new for select to authenticated using (true);

-- What a person has already seen (What's new now; help tours later, §1.32).
-- lint: platform-table user_help_state
create table public.user_help_state (
    user_id uuid not null references auth.users (id) on delete cascade,
    key text not null check (length(key) between 1 and 80),
    seen_at timestamptz not null default now(),
    primary key (user_id, key)
);
alter table public.user_help_state enable row level security;
-- lint: platform-policy user_help_state_own
create policy user_help_state_own on public.user_help_state for select to authenticated
    using (user_id = (select auth.uid()));
revoke all on public.whats_new, public.user_help_state from anon, authenticated;
grant select on public.whats_new, public.user_help_state to authenticated;

-- The newest entry this version has that the person has not seen.
create or replace function public.whats_new_for(p_version_code integer)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select to_jsonb(w) from public.whats_new w
    where w.min_version_code <= p_version_code
      and not exists (select 1 from public.user_help_state s where s.user_id = auth.uid() and s.key = 'whats_new:' || w.key)
    order by w.released_on desc, w.key desc
    limit 1
$$;

create or replace function public.mark_seen(p_key text)
returns void
language sql
security definer
set search_path = ''
as $$
    insert into public.user_help_state (user_id, key) values (auth.uid(), p_key) on conflict do nothing
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.set_my_language(text, text, text), public.get_terms(), public.set_terms(jsonb),
    public.reset_terms(text[]), public.module_on(text), public.get_modules(), public.set_module(text, boolean),
    public.app_brand(uuid), public.app_version_policy(), public.platform_set_config(text, jsonb),
    public.whats_new_for(integer), public.mark_seen(text)
    from public, anon;
grant execute on function public.set_my_language(text, text, text), public.get_terms(), public.set_terms(jsonb),
    public.reset_terms(text[]), public.module_on(text), public.get_modules(), public.set_module(text, boolean),
    public.app_brand(uuid), public.app_version_policy(), public.platform_set_config(text, jsonb),
    public.whats_new_for(integer), public.mark_seen(text)
    to authenticated;
-- The login screen and the update check run before sign-in.
grant execute on function public.app_brand(uuid), public.app_version_policy() to anon;
revoke execute on all functions in schema private from public, anon, authenticated;
