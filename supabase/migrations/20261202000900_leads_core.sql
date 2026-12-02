-- 2-A1: leads core data model (§2.1, §2.2, §2.3, §2.10, §2.12, §2.15, §2.21): lookup lists, the
-- leads table and its links, who sees and edits which lead, the write rules (phones, stage, source
-- lock, assignment), the timeline, and the create / update / delete / restore RPCs. Decisions D57–D62.

create extension if not exists pg_trgm with schema extensions;

-- ---------------------------------------------------------------------------
-- Rights and settings
-- ---------------------------------------------------------------------------

insert into public.permissions (key, group_key, label_en, label_bn, owner_only, platform_only) values
    ('leads.create', 'leads', 'Add leads', 'লিড যোগ করা', false, false)
on conflict (key) do nothing;

-- every role but Viewer and Accounts adds leads (§2.10 additions)
update public.roles set permissions = permissions || array['leads.create']
where key not in ('owner', 'viewer', 'accounts') and not ('leads.create' = any (permissions));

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
            'forms.review', 'forms.block', 'help.manage', 'practice.reset_all', 'training.view',
            'leads.create', 'config.assignment'], true, 'admin'),
        (new.id, 'manager', 'Manager', 'ম্যানেজার', 70, array[
            'leads.view_all', 'leads.edit_all', 'leads.assign', 'leads.merge', 'leads.export',
            'reports.view_all', 'discounts.approve_limited', 'leads.create'], false, 'team_lead'),
        (new.id, 'team_leader', 'Team Leader', 'টিম লিডার', 60, array[
            'leads.view_team', 'leads.edit_team', 'leads.assign', 'leads.merge',
            'reports.view_team', 'discounts.approve_limited', 'consent.view',
            'forms.review', 'practice.reset_all', 'training.view', 'leads.create'], true, 'team_lead'),
        (new.id, 'counsellor', 'Counsellor', 'কাউন্সেলর', 40, array[
            'leads.view_own', 'leads.edit_own', 'leads.create'], true, 'caller'),
        (new.id, 'accounts', 'Accounts', 'হিসাব', 30, array[
            'leads.view_all', 'payments.manage', 'discounts.approve', 'billing.view'], false, 'caller'),
        (new.id, 'viewer', 'Viewer', 'দর্শক', 10, array['leads.view_all'], false, 'caller');
    return new;
end
$$;
update public.roles set permissions = permissions || array['config.assignment']
where key = 'admin' and not ('config.assignment' = any (permissions));

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('assignment',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"}, "visibility": {"enum": ["assigned", "everyone"]},
        "see_unassigned": {"type": "boolean"}, "admin_auto": {"type": "boolean"},
        "admin_auto_user_id": {"type": ["string", "null"], "format": "uuid"},
        "caller_self": {"type": "boolean"}, "team_lead_assign": {"type": "boolean"}, "team_lead_self": {"type": "boolean"}}}',
     '{"enabled": true, "visibility": "assigned", "see_unassigned": false, "admin_auto": false, "admin_auto_user_id": null,
       "caller_self": true, "team_lead_assign": true, "team_lead_self": true}',
     'Who gets new leads and who sees which leads (§2.15).', 'config.assignment');

-- ---------------------------------------------------------------------------
-- Lookup lists (§2.1.3, §2.12): is_active, sort_order, updated_at; written by settings.manage
-- ---------------------------------------------------------------------------

create table public.lead_sources (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    key text check (key ~ '^[a-z][a-z0-9_]{1,39}$'),
    name text not null check (length(btrim(name)) between 1 and 60),
    name_bn text check (length(btrim(name_bn)) between 1 and 60),
    is_active boolean not null default true,
    sort_order integer not null default 0,
    updated_at timestamptz not null default now(),
    unique (institution_id, key)
);
create unique index lead_sources_name_key on public.lead_sources (institution_id, lower(name));

create table public.campaigns (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    source_id uuid references public.lead_sources (id) on delete set null,
    name text not null check (length(btrim(name)) between 1 and 80),
    cost numeric(12, 2) check (cost >= 0),
    start_date date,
    end_date date check (end_date is null or start_date is null or end_date >= start_date),
    is_active boolean not null default true,
    sort_order integer not null default 0,
    updated_at timestamptz not null default now()
);

create table public.courses (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 80),
    name_bn text check (length(btrim(name_bn)) between 1 and 80),
    short_code text check (length(short_code) <= 12),
    category text check (length(category) <= 60),
    duration text check (length(duration) <= 40),
    description text check (length(description) <= 1000),
    level_id uuid references public.institution_levels (id) on delete set null,
    is_active boolean not null default true,
    sort_order integer not null default 0,
    updated_at timestamptz not null default now()
);
create unique index courses_name_key on public.courses (institution_id, lower(name));

create table public.pipeline_stages (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    key text not null check (key ~ '^[a-z][a-z0-9_]{1,39}$'),
    name text not null check (length(btrim(name)) between 1 and 40),
    name_bn text check (length(btrim(name_bn)) between 1 and 40),
    kind text not null default 'open' check (kind in ('open', 'won', 'lost', 'cancelled')),
    color text check (color ~ '^#[0-9A-Fa-f]{6}$'),
    is_system boolean not null default false,
    ask_date boolean not null default false,
    date_label text check (length(date_label) <= 40),
    follow_up_days integer check (follow_up_days between 0 and 365),
    note_required boolean not null default false,
    course_ids uuid[],
    is_active boolean not null default true,
    sort_order integer not null default 0,
    updated_at timestamptz not null default now(),
    unique (institution_id, key)
);

create table public.lost_reasons (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 60),
    name_bn text check (length(btrim(name_bn)) between 1 and 60),
    is_active boolean not null default true,
    sort_order integer not null default 0,
    updated_at timestamptz not null default now()
);

create table public.tags (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 40),
    color text check (color ~ '^#[0-9A-Fa-f]{6}$'),
    is_active boolean not null default true,
    sort_order integer not null default 0,
    updated_at timestamptz not null default now()
);
create unique index tags_name_key on public.tags (institution_id, lower(name));

create table public.lead_types (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 60),
    is_active boolean not null default true,
    sort_order integer not null default 0,
    updated_at timestamptz not null default now()
);
create unique index lead_types_name_key on public.lead_types (institution_id, lower(name));

create table public.course_fees (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    course_id uuid not null references public.courses (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 60),
    amount numeric(12, 2) not null check (amount >= 0),
    is_active boolean not null default true,
    sort_order integer not null default 0,
    updated_at timestamptz not null default now()
);

create table public.batches (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    course_id uuid not null references public.courses (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 60),
    start_date date,
    class_time text check (length(class_time) <= 60),
    seat_capacity integer check (seat_capacity >= 0),
    status text not null default 'open' check (status in ('open', 'closed', 'full')),
    is_active boolean not null default true,
    sort_order integer not null default 0,
    updated_at timestamptz not null default now(),
    unique (institution_id, course_id, name)
);

alter table public.lead_sources enable row level security;
create policy lead_sources_select on public.lead_sources for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
create trigger lead_sources_touch before update on public.lead_sources for each row execute function private.touch_updated_at();
alter table public.campaigns enable row level security;
create policy campaigns_select on public.campaigns for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
create trigger campaigns_touch before update on public.campaigns for each row execute function private.touch_updated_at();
alter table public.courses enable row level security;
create policy courses_select on public.courses for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
create trigger courses_touch before update on public.courses for each row execute function private.touch_updated_at();
alter table public.pipeline_stages enable row level security;
create policy pipeline_stages_select on public.pipeline_stages for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
create trigger pipeline_stages_touch before update on public.pipeline_stages for each row execute function private.touch_updated_at();
alter table public.lost_reasons enable row level security;
create policy lost_reasons_select on public.lost_reasons for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
create trigger lost_reasons_touch before update on public.lost_reasons for each row execute function private.touch_updated_at();
alter table public.tags enable row level security;
create policy tags_select on public.tags for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
create trigger tags_touch before update on public.tags for each row execute function private.touch_updated_at();
alter table public.lead_types enable row level security;
create policy lead_types_select on public.lead_types for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
create trigger lead_types_touch before update on public.lead_types for each row execute function private.touch_updated_at();
alter table public.course_fees enable row level security;
create policy course_fees_select on public.course_fees for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
create trigger course_fees_touch before update on public.course_fees for each row execute function private.touch_updated_at();
alter table public.batches enable row level security;
create policy batches_select on public.batches for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
create trigger batches_touch before update on public.batches for each row execute function private.touch_updated_at();
revoke all on public.lead_sources, public.campaigns, public.courses, public.pipeline_stages, public.lost_reasons, public.tags, public.lead_types, public.course_fees, public.batches from anon, authenticated;
grant select on public.lead_sources, public.campaigns, public.courses, public.pipeline_stages, public.lost_reasons, public.tags, public.lead_types, public.course_fees, public.batches to authenticated;

-- System stages keep their key and kind and cannot go (§2.1.3).
create or replace function private.pipeline_stages_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if current_setting('app.tenant_delete', true) = 'on' then
        return coalesce(new, old);
    end if;
    if tg_op = 'DELETE' then
        if old.is_system then
            raise exception 'A built-in stage cannot be removed.' using errcode = '42501';
        end if;
        return old;
    end if;
    if old.is_system and (new.key <> old.key or new.kind <> old.kind or not new.is_active) then
        raise exception 'A built-in stage can be renamed and recoloured, nothing more.' using errcode = '42501';
    end if;
    return new;
end
$$;
create trigger pipeline_stages_guard before update or delete on public.pipeline_stages
    for each row execute function private.pipeline_stages_guard();

-- Default lists for an institution (§2.1.3 seed values).
create or replace function private.seed_lead_lookups(p_institution_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into public.pipeline_stages (institution_id, key, name, name_bn, kind, color, is_system, sort_order) values
        (p_institution_id, 'new', 'New', 'নতুন', 'open', '#64748B', true, 10),
        (p_institution_id, 'contacted', 'Contacted', 'যোগাযোগ হয়েছে', 'open', '#0EA5E9', false, 20),
        (p_institution_id, 'interested', 'Interested', 'আগ্রহী', 'open', '#6366F1', false, 30),
        (p_institution_id, 'campus_visit', 'Campus visit', 'ক্যাম্পাস ভিজিট', 'open', '#8B5CF6', false, 40),
        (p_institution_id, 'follow_up', 'Follow-up', 'ফলো-আপ', 'open', '#F59E0B', false, 50),
        (p_institution_id, 'papers_pending', 'Papers pending', 'কাগজ বাকি', 'open', '#F97316', false, 60),
        (p_institution_id, 'ready', 'Ready for admission', 'ভর্তির জন্য প্রস্তুত', 'open', '#10B981', false, 70),
        (p_institution_id, 'admitted', 'Admitted', 'ভর্তি হয়েছে', 'won', '#16A34A', true, 80),
        (p_institution_id, 'not_now', 'Not Now', 'এখন না', 'lost', '#EF4444', true, 90),
        (p_institution_id, 'cancelled', 'Admission cancelled', 'ভর্তি বাতিল', 'cancelled', '#991B1B', true, 100)
    on conflict (institution_id, key) do nothing;
    insert into public.lead_sources (institution_id, key, name, name_bn, sort_order)
    select p_institution_id, s.key, s.name, s.name_bn, s.ord
    from (values ('facebook', 'Facebook', 'ফেসবুক', 10), ('website', 'Website', 'ওয়েবসাইট', 20),
                 ('walk_in', 'Walk-in', 'সরাসরি এসেছেন', 30), ('referral', 'Referral', 'রেফারেল', 40),
                 ('incoming_call', 'Incoming call', 'ইনকামিং কল', 50), ('sms_campaign', 'SMS campaign', 'এসএমএস ক্যাম্পেইন', 60),
                 ('seminar', 'Seminar', 'সেমিনার', 70), ('old_records', 'Old records', 'পুরনো রেকর্ড', 80),
                 ('phone_contact', 'Phone contact', 'ফোনের কন্টাক্ট', 90)) as s(key, name, name_bn, ord)
    on conflict do nothing;
    insert into public.lost_reasons (institution_id, name, name_bn, sort_order)
    select p_institution_id, r.name, r.name_bn, r.ord
    from (values ('Fee too high', 'ফি বেশি', 10), ('Admitted elsewhere', 'অন্য জায়গায় ভর্তি', 20),
                 ('Not interested', 'আগ্রহ নেই', 30), ('Unreachable', 'যোগাযোগ করা যায়নি', 40), ('Too far', 'অনেক দূরে', 50),
                 ('Wrong number', 'ভুল নম্বর', 60), ('Other', 'অন্যান্য', 70)) as r(name, name_bn, ord)
    where not exists (select 1 from public.lost_reasons x where x.institution_id = p_institution_id);
end
$$;

create or replace function private.seed_lead_lookups_trigger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform private.seed_lead_lookups(new.id);
    return new;
end
$$;
create trigger institutions_seed_lead_lookups after insert on public.institutions
    for each row execute function private.seed_lead_lookups_trigger();
do $$
begin
    perform private.seed_lead_lookups(id) from public.institutions where status <> 'deleted';
end
$$;

-- Save one lookup row: {table, id?, row}. Unknown columns are refused by the table itself.
create or replace function public.lookup_save(p_table text, p_id uuid, p_row jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    allowed jsonb := '{
        "lead_sources": ["name", "name_bn", "is_active", "sort_order"],
        "campaigns": ["source_id", "name", "cost", "start_date", "end_date", "is_active", "sort_order"],
        "courses": ["name", "name_bn", "short_code", "category", "duration", "description", "level_id", "is_active", "sort_order"],
        "pipeline_stages": ["name", "name_bn", "kind", "color", "ask_date", "date_label", "follow_up_days", "note_required",
                            "course_ids", "is_active", "sort_order"],
        "lost_reasons": ["name", "name_bn", "is_active", "sort_order"],
        "tags": ["name", "color", "is_active", "sort_order"],
        "lead_types": ["name", "is_active", "sort_order"],
        "course_fees": ["course_id", "name", "amount", "is_active", "sort_order"],
        "batches": ["course_id", "name", "start_date", "class_time", "seat_capacity", "status", "is_active", "sort_order"]}';
    cols text[];
    k text;
    sets text := '';
    v_id uuid;
begin
    if not public.can_write() or not public.has_permission('settings.manage') then
        raise exception 'You don''t have permission to change lists.' using errcode = '42501';
    end if;
    if not allowed ? p_table then
        raise exception 'Unknown list.' using errcode = '22023';
    end if;
    select array_agg(x) into cols from jsonb_object_keys(p_row) x;
    foreach k in array coalesce(cols, '{}') loop
        if not (allowed -> p_table) ? k then
            raise exception 'Unknown field: %', k using errcode = '22023';
        end if;
    end loop;
    -- references must stay inside the institution
    if (p_row ? 'source_id' and p_row ->> 'source_id' is not null
            and not exists (select 1 from public.lead_sources where id = (p_row ->> 'source_id')::uuid and institution_id = inst))
       or (p_row ? 'course_id'
            and not exists (select 1 from public.courses where id = (p_row ->> 'course_id')::uuid and institution_id = inst)) then
        raise exception 'Unknown reference.' using errcode = '22023';
    end if;
    if p_id is null then
        -- new stages get a key from their name
        if p_table = 'pipeline_stages' then
            p_row := p_row || jsonb_build_object('key', 's_' || substr(md5(random()::text), 1, 10));
            cols := cols || 'key';
        end if;
        execute format('insert into public.%I (institution_id, %s) select $1, %s from jsonb_populate_record(null::public.%I, $2) r returning id',
            p_table, (select string_agg(format('%I', c), ', ') from unnest(cols) c),
            (select string_agg(format('r.%I', c), ', ') from unnest(cols) c), p_table)
            using inst, p_row into v_id;
    else
        foreach k in array coalesce(cols, '{}') loop
            sets := sets || case when sets = '' then '' else ', ' end || format('%I = r.%I', k, k);
        end loop;
        if sets = '' then
            return p_id;
        end if;
        execute format('update public.%I t set %s from jsonb_populate_record(null::public.%I, $2) r where t.id = $3 and t.institution_id = $1 returning t.id',
            p_table, sets, p_table)
            using inst, p_row, p_id into v_id;
        if v_id is null then
            raise exception 'This item no longer exists.' using errcode = 'P0002';
        end if;
    end if;
    perform private.config_version(inst, 'lookups', p_table || ':' || v_id, null, p_row);
    return v_id;
end
$$;

-- Removing a lookup: stages with leads cannot go; others are switched off instead when used.
create or replace function public.lookup_delete(p_table text, p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    n integer;
    stage_name text;
begin
    if not public.can_write() or not public.has_permission('settings.manage') then
        raise exception 'You don''t have permission to change lists.' using errcode = '42501';
    end if;
    if p_table = 'pipeline_stages' then
        select count(*), max(s.name) into n, stage_name from public.leads l join public.pipeline_stages s on s.id = l.stage_id
        where l.stage_id = p_id and l.institution_id = inst;
        if n > 0 then
            raise exception '% leads are in "%". Move them to another stage first.', n, stage_name using errcode = '23503';
        end if;
    end if;
    if p_table not in ('lead_sources', 'campaigns', 'courses', 'pipeline_stages', 'lost_reasons', 'tags', 'lead_types',
                       'course_fees', 'batches') then
        raise exception 'Unknown list.' using errcode = '22023';
    end if;
    begin
        execute format('delete from public.%I where id = $1 and institution_id = $2', p_table) using p_id, inst;
    exception when foreign_key_violation then
        execute format('update public.%I set is_active = false where id = $1 and institution_id = $2', p_table) using p_id, inst;
    end;
    perform private.config_version(inst, 'lookups', p_table || ':' || p_id, null, null);
end
$$;

-- ---------------------------------------------------------------------------
-- Leads (§2.1.1)
-- ---------------------------------------------------------------------------

create table public.leads (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    branch_id uuid references public.branches (id) on delete set null,
    name text not null check (length(name) between 1 and 120),
    phone text check (length(phone) <= 20),
    alt_phone text check (length(alt_phone) <= 20),
    extra_phones text[] not null default '{}',
    extra_phones_text text,
    phone_hash text,
    alt_phone_hash text,
    extra_phone_hashes text[] not null default '{}',
    whatsapp_number text check (whatsapp_number ~ '^(01[3-9][0-9]{8}|\+[1-9][0-9]{7,14})$'),
    whatsapp_username text check (whatsapp_username ~ '^(?=.*[a-z])[a-z0-9._]{3,35}$'),
    email text check (length(email) <= 254 and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
    area text check (length(area) <= 120),
    workplace text check (length(workplace) <= 120),
    workplace_key text generated always as (nullif(regexp_replace(lower(coalesce(workplace, '')), '[^[:alnum:]ঀ-৿]+', '', 'g'), '')) stored,
    guardian_name text check (length(guardian_name) <= 120),
    guardian_phone text check (length(guardian_phone) <= 20),
    guardian_relation text check (length(guardian_relation) <= 40),
    preferred_language text check (preferred_language in ('bn', 'en')),
    lead_type_id uuid references public.lead_types (id) on delete set null,
    source_id uuid references public.lead_sources (id) on delete set null,
    campaign_id uuid references public.campaigns (id) on delete set null,
    referred_by text check (length(referred_by) <= 120),
    rating text check (rating in ('hot', 'warm', 'cold')),
    score integer check (score between 0 and 100),
    score_reasons jsonb,
    score_at timestamptz,
    custom jsonb not null default '{}' check (jsonb_typeof(custom) = 'object'),
    notes text check (length(notes) <= 20000),
    stage_id uuid not null references public.pipeline_stages (id),
    pipeline_course_id uuid references public.courses (id) on delete set null,
    course_ids uuid[] not null default '{}',
    lost_reason_id uuid references public.lost_reasons (id) on delete set null,
    lost_at timestamptz,
    lost_by uuid references auth.users (id),
    lost_note text check (length(lost_note) <= 1000),
    closed_at timestamptz,
    next_follow_up_at timestamptz,
    last_contacted_at timestamptz,
    call_attempts integer not null default 0,
    unreachable_at timestamptz,
    assigned_to uuid references auth.users (id),
    assignment_method text check (assignment_method in ('manual', 'rule', 'self', 'admin_auto', 'import', 'form', 'system')),
    created_by uuid references auth.users (id),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    version integer not null default 1,
    deleted_at timestamptz,
    deleted_by uuid references auth.users (id),
    banked_at timestamptz,
    merged_into uuid references public.leads (id),
    merged_at timestamptz,
    import_batch_id uuid,
    request_id uuid,
    is_demo boolean not null default false
);
create unique index leads_request_key on public.leads (institution_id, request_id) where request_id is not null;
create index leads_phone_idx on public.leads (institution_id, phone);
create index leads_alt_phone_idx on public.leads (institution_id, alt_phone);
create index leads_guardian_phone_idx on public.leads (institution_id, guardian_phone);
create index leads_whatsapp_idx on public.leads (institution_id, whatsapp_number);
create index leads_extra_phones_idx on public.leads using gin (extra_phones);
create index leads_assigned_idx on public.leads (institution_id, assigned_to);
create index leads_stage_idx on public.leads (institution_id, stage_id);
create index leads_source_idx on public.leads (institution_id, source_id);
create index leads_follow_up_idx on public.leads (institution_id, next_follow_up_at);
create index leads_created_idx on public.leads (institution_id, created_at desc);
create index leads_score_idx on public.leads (institution_id, score desc) where deleted_at is null;
create index leads_custom_idx on public.leads using gin (custom);
create index leads_course_ids_idx on public.leads using gin (course_ids);
create index leads_notes_trgm_idx on public.leads using gin (notes extensions.gin_trgm_ops);
create index leads_name_trgm_idx on public.leads using gin (name extensions.gin_trgm_ops);

create table public.lead_courses (
    lead_id uuid not null references public.leads (id) on delete cascade,
    course_id uuid not null references public.courses (id) on delete cascade,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    added_at timestamptz not null default now(),
    primary key (lead_id, course_id)
);
create table public.lead_tags (
    lead_id uuid not null references public.leads (id) on delete cascade,
    tag_id uuid not null references public.tags (id) on delete cascade,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    primary key (lead_id, tag_id)
);
create table public.lead_activity (
    id bigint generated always as identity primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    user_id uuid references auth.users (id),
    action text not null check (action ~ '^[a-z_]{2,40}$'),
    details jsonb not null default '{}',
    created_at timestamptz not null default now()
);
create index lead_activity_lead_idx on public.lead_activity (lead_id, created_at desc);
create index lead_activity_user_idx on public.lead_activity (institution_id, user_id, created_at desc);

-- ---------------------------------------------------------------------------
-- Who sees and edits which lead (§2.2)
-- ---------------------------------------------------------------------------

create or replace function private.assignment_policy(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select private.setting(p_institution_id, 'assignment')
$$;

-- Shared mode: assignment off, or everyone sees every lead.
create or replace function private.leads_shared(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((p ->> 'enabled')::boolean, true) = false or p ->> 'visibility' = 'everyone'
    from (select private.assignment_policy(p_institution_id) as p) x
$$;

create or replace function private.in_my_team(p_institution_id uuid, p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select p_user is not null and exists (select 1 from public.memberships m
        where m.institution_id = p_institution_id and m.user_id = p_user and m.team_lead_id = auth.uid())
$$;

-- The courses a person is limited to (memberships.scope.course_ids), or null for all.
create or replace function private.my_course_scope(p_institution_id uuid)
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
    select case when jsonb_typeof(m.scope -> 'course_ids') = 'array'
                then array(select jsonb_array_elements_text(m.scope -> 'course_ids'))::uuid[] end
    from public.memberships m where m.institution_id = p_institution_id and m.user_id = auth.uid()
$$;

-- Read rule (§2.2.2): owner / team / all, shared mode, the creator, see-unassigned; then courses.
create or replace function public.lead_visible(
    p_institution_id uuid, p_assigned_to uuid, p_created_by uuid, p_course_ids uuid[], p_deleted_at timestamptz,
    p_merged_into uuid, p_banked_at timestamptz)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    -- coalesce: an unassigned lead makes some tests null, and null must mean "no"
    select coalesce((p_deleted_at is null or public.has_permission('leads.delete'))
       and p_merged_into is null
       and (p_banked_at is null or public.has_permission('settings.manage'))
       and (public.has_permission('leads.view_all')
            or (p_assigned_to = auth.uid())
            or (public.has_permission('leads.view_team') and private.in_my_team(p_institution_id, p_assigned_to))
            or private.leads_shared(p_institution_id)
            or p_created_by = auth.uid()
            or (p_assigned_to is null and coalesce((private.assignment_policy(p_institution_id) ->> 'see_unassigned')::boolean, false)))
       and (private.my_course_scope(p_institution_id) is null
            or p_course_ids && private.my_course_scope(p_institution_id)
            or (cardinality(p_course_ids) = 0 and (public.has_permission('settings.manage') or p_created_by = auth.uid()))), false)
$$;

create or replace function public.can_edit_lead(p_institution_id uuid, p_assigned_to uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(public.can_write() and (
        public.has_permission('leads.edit_all')
        or (p_assigned_to = auth.uid() and public.has_permission('leads.edit_own'))
        or (public.has_permission('leads.edit_team') and private.in_my_team(p_institution_id, p_assigned_to))
        or (private.leads_shared(p_institution_id) and public.has_permission('leads.edit_own'))), false)
$$;

-- May the current person give a lead to p_target? (§2.2, check_lead_reassign)
create or replace function private.can_assign_to(p_institution_id uuid, p_target uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select p_target is null
        or (exists (select 1 from public.memberships m where m.institution_id = p_institution_id and m.user_id = p_target
                    and m.status = 'active')
            and (public.has_permission('leads.view_all')
                 or (coalesce((private.assignment_policy(p_institution_id) ->> 'team_lead_assign')::boolean, true)
                     and (p_target = auth.uid() or private.in_my_team(p_institution_id, p_target)))))
$$;

create or replace function private.my_acts_as(p_institution_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select r.acts_as from public.memberships m join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
    where m.institution_id = p_institution_id and m.user_id = auth.uid()
$$;

alter table public.leads enable row level security;
alter table public.lead_courses enable row level security;
alter table public.lead_tags enable row level security;
alter table public.lead_activity enable row level security;
create policy leads_select on public.leads for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and public.lead_visible(institution_id, assigned_to, created_by, course_ids, deleted_at, merged_into, banked_at));
create policy lead_courses_select on public.lead_courses for select to authenticated
    using (institution_id = (select public.current_institution_id())
           and exists (select 1 from public.leads l where l.id = lead_id));
create policy lead_tags_select on public.lead_tags for select to authenticated
    using (institution_id = (select public.current_institution_id())
           and exists (select 1 from public.leads l where l.id = lead_id));
create policy lead_activity_select on public.lead_activity for select to authenticated
    using (institution_id = (select public.current_institution_id())
           and exists (select 1 from public.leads l where l.id = lead_id));
revoke all on public.leads, public.lead_courses, public.lead_tags, public.lead_activity from anon, authenticated;
grant select on public.leads, public.lead_courses, public.lead_tags, public.lead_activity to authenticated;

-- ---------------------------------------------------------------------------
-- Write rules (§2.3.3, §2.10.6)
-- ---------------------------------------------------------------------------

-- A valid mobile becomes 01XXXXXXXXX; anything else keeps its digits after the 880 fixes. Never dropped.
create or replace function public.normalize_bd_phone(p_text text)
returns text
language sql
immutable
set search_path = ''
as $$
    select coalesce(public.bd_mobile(p_text),
        nullif(regexp_replace(regexp_replace(regexp_replace(translate(coalesce(p_text, ''), '০১২৩৪৫৬৭৮৯', '0123456789'),
            '[^0-9]', '', 'g'), '^00', ''), '^880', '0'), ''))
$$;

-- WhatsApp: a Bangladesh mobile as 01…, unless typed with + and another country code; else +digits.
create or replace function public.normalize_wa_number(p_text text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
    t text := btrim(translate(coalesce(p_text, ''), '০১২৩৪৫৬৭৮৯', '0123456789'));
    digits text := regexp_replace(t, '[^0-9]', '', 'g');
begin
    if digits = '' then
        return null;
    end if;
    if (t like '+%' or t like '00%') and regexp_replace(digits, '^00', '') !~ '^880' then
        return '+' || regexp_replace(digits, '^00', '');
    end if;
    return coalesce(public.bd_mobile(t), '+' || regexp_replace(digits, '^00', ''));
end
$$;

create or replace function private.leads_before_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    mobiles text[];
    extra text[];
    e text;
    other_numbers text[] := '{}';
    pol jsonb;
    st public.pipeline_stages;
    system_write boolean := auth.uid() is null or current_setting('app.lead_system_write', true) = 'on';
begin
    -- 1. split phones: the Phone box keeps the first mobile, the next goes to Alt, more to extra
    if new.phone is not null and new.phone !~ '^01[3-9][0-9]{8}$' then
        mobiles := public.bd_mobiles(new.phone);
        if cardinality(mobiles) > 0 then
            new.phone := mobiles[1];
            if cardinality(mobiles) > 1 then
                if new.alt_phone is null or btrim(new.alt_phone) = '' then
                    new.alt_phone := mobiles[2];
                    new.extra_phones := new.extra_phones || mobiles[3:];
                else
                    new.extra_phones := new.extra_phones || mobiles[2:];
                end if;
            end if;
        else
            other_numbers := other_numbers || new.phone;
            new.phone := null;
        end if;
    end if;
    -- 2. clean everything
    new.name := regexp_replace(btrim(new.name), '\s+', ' ', 'g');
    if new.name = '' then
        raise exception 'Lead name is required' using errcode = '23514';
    end if;
    new.phone := nullif(public.normalize_bd_phone(new.phone), '');
    new.alt_phone := nullif(public.normalize_bd_phone(new.alt_phone), '');
    new.guardian_phone := nullif(public.normalize_bd_phone(new.guardian_phone), '');
    new.whatsapp_number := public.normalize_wa_number(new.whatsapp_number);
    new.whatsapp_username := nullif(lower(regexp_replace(btrim(coalesce(new.whatsapp_username, '')), '^@', '')), '');
    new.email := nullif(lower(btrim(coalesce(new.email, ''))), '');
    if new.whatsapp_number is not null and new.whatsapp_number !~ '^(01[3-9][0-9]{8}|\+[1-9][0-9]{7,14})$' then
        raise exception 'Not a valid WhatsApp number. Other countries: start with + and the country code.' using errcode = '22023';
    end if;
    if new.whatsapp_username is not null and new.whatsapp_username !~ '^(?=.*[a-z])[a-z0-9._]{3,35}$' then
        raise exception '3–35 letters, numbers, "." or "_".' using errcode = '22023';
    end if;
    extra := '{}';
    foreach e in array coalesce(new.extra_phones, '{}') loop
        e := public.bd_mobile(e);
        if e is not null and e is distinct from new.phone and e is distinct from new.alt_phone and not e = any (extra) then
            extra := extra || e;
        end if;
    end loop;
    new.extra_phones := extra;
    new.extra_phones_text := nullif(array_to_string(extra, ' '), '');
    if cardinality(other_numbers) > 0 then
        new.notes := concat_ws(E'\n\n', new.notes, 'Other number: ' || array_to_string(other_numbers, ', '));
    end if;
    if new.phone is null and new.whatsapp_number is null and new.whatsapp_username is null then
        raise exception 'A phone number, WhatsApp number or WhatsApp username is required' using errcode = '23514';
    end if;
    -- 3. hashes for the caller card and call-log matching
    new.phone_hash := case when new.phone is not null then private.sha256_hex(new.phone) end;
    new.alt_phone_hash := case when new.alt_phone is not null then private.sha256_hex(new.alt_phone) end;
    new.extra_phone_hashes := array(select private.sha256_hex(x) from unnest(new.extra_phones) x);
    -- 4. custom values follow the field definitions (§1.10)
    if tg_op = 'INSERT' or new.custom is distinct from old.custom then
        perform private.check_custom_values(new.institution_id, 'lead', new.custom);
    end if;
    -- 5. stage: default, must be this institution's and fit the pipeline course
    if new.stage_id is null then
        select id into new.stage_id from public.pipeline_stages
        where institution_id = new.institution_id and is_active and kind = 'open'
          and (course_ids is null or new.pipeline_course_id = any (course_ids))
        order by (key = 'new') desc, sort_order limit 1;
    end if;
    select * into st from public.pipeline_stages where id = new.stage_id and institution_id = new.institution_id;
    if st.id is null then
        raise exception 'Unknown stage.' using errcode = '22023';
    end if;
    if st.course_ids is not null and new.pipeline_course_id is not null and not new.pipeline_course_id = any (st.course_ids) then
        raise exception 'This stage is not part of the lead''s course pipeline.' using errcode = '22023';
    end if;
    if st.kind <> 'open' then
        new.closed_at := coalesce(case when tg_op = 'UPDATE' and old.stage_id = new.stage_id then old.closed_at end, now());
    else
        new.closed_at := null;
    end if;
    if tg_op = 'INSERT' then
        new.created_by := case when system_write then new.created_by else auth.uid() end;
        new.created_at := now();
        new.version := 1;
    else
        -- 6. what never changes, and the source lock
        if new.created_by is distinct from old.created_by or new.created_at <> old.created_at
           or new.institution_id <> old.institution_id then
            raise exception 'Who added a lead and when cannot change.' using errcode = '42501';
        end if;
        if old.source_id is not null and new.source_id is distinct from old.source_id and not system_write
           and not public.has_permission('leads.edit_all') then
            raise exception 'The original source of a lead cannot be changed' using errcode = '42501';
        end if;
        if (new.deleted_at is distinct from old.deleted_at) and not system_write and not public.has_permission('leads.delete') then
            raise exception 'You do not have permission to delete or restore leads.' using errcode = '42501';
        end if;
        -- a score-only write does not count as a change
        if (to_jsonb(new) - array['score', 'score_reasons', 'score_at', 'updated_at', 'version'])
           is distinct from (to_jsonb(old) - array['score', 'score_reasons', 'score_at', 'updated_at', 'version']) then
            new.updated_at := now();
            new.version := old.version + 1;
        end if;
    end if;
    return new;
end
$$;
create trigger leads_0_before_write before insert or update on public.leads
    for each row execute function private.leads_before_write();

-- Who gets a new lead (§2.15.2) and who may change the owner (§2.2).
create or replace function private.leads_assign()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    pol jsonb := private.assignment_policy(new.institution_id);
    acts text;
begin
    if auth.uid() is null or current_setting('app.lead_system_write', true) = 'on'
       or current_setting('app.lead_reassign_bypass', true) = 'on' then
        return new;
    end if;
    if tg_op = 'INSERT' then
        acts := private.my_acts_as(new.institution_id);
        if not coalesce((pol ->> 'enabled')::boolean, true) then
            new.assigned_to := null;
            new.assignment_method := null;
        elsif new.assignment_method = 'manual' and public.has_permission('leads.assign') then
            if not private.can_assign_to(new.institution_id, new.assigned_to) then
                raise exception 'You cannot give leads to this person.' using errcode = '42501';
            end if;
        elsif acts = 'caller' and coalesce((pol ->> 'caller_self')::boolean, true) then
            new.assigned_to := auth.uid(); new.assignment_method := 'self';
        elsif acts = 'team_lead' and coalesce((pol ->> 'team_lead_self')::boolean, true) then
            new.assigned_to := auth.uid(); new.assignment_method := 'self';
        elsif acts = 'admin' and coalesce((pol ->> 'admin_auto')::boolean, false) and exists (
                select 1 from public.memberships m where m.institution_id = new.institution_id
                and m.user_id = (pol ->> 'admin_auto_user_id')::uuid and m.status = 'active') then
            new.assigned_to := (pol ->> 'admin_auto_user_id')::uuid; new.assignment_method := 'admin_auto';
        elsif not public.has_permission('leads.assign') and not public.has_permission('leads.view_all') and acts = 'admin' then
            new.assigned_to := auth.uid(); new.assignment_method := 'self';
        else
            new.assigned_to := null; new.assignment_method := null;
        end if;
        return new;
    end if;
    if new.assigned_to is distinct from old.assigned_to then
        if not coalesce((pol ->> 'enabled')::boolean, true) then
            raise exception 'Lead assignment is turned off in Settings.' using errcode = '42501';
        end if;
        if not public.has_permission('leads.assign') or not private.can_assign_to(new.institution_id, new.assigned_to) then
            raise exception 'You cannot give this lead to that person.' using errcode = '42501';
        end if;
        new.assignment_method := 'manual';
    end if;
    return new;
end
$$;
create trigger leads_1_assign before insert or update of assigned_to on public.leads
    for each row execute function private.leads_assign();

-- Timeline lines (§2.9): created, stage, rating, assigned, name / phone, deleted / restored, fields.
create or replace function private.leads_log_activity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    who uuid := auth.uid();
    changed jsonb := '{}';
    k text;
begin
    if tg_op = 'INSERT' then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.id, who, 'created',
            jsonb_build_object('source_id', new.source_id, 'stage_id', new.stage_id, 'assigned_to', new.assigned_to,
                               'method', new.assignment_method));
        if new.assigned_to is not null and new.assigned_to is distinct from who then
            perform private.notify_i18n(new.institution_id, new.assigned_to, 'auto_assigned',
                jsonb_build_object('en', jsonb_build_object('title', '👥 A new lead for you', 'body', new.name || coalesce(' · ' || new.phone, '')),
                                   'bn', jsonb_build_object('title', '👥 আপনার জন্য নতুন লিড', 'body', new.name || coalesce(' · ' || new.phone, ''))),
                jsonb_build_object('lead_id', new.id), 'assigned:' || new.id, false);
        end if;
        return new;
    end if;
    if new.stage_id is distinct from old.stage_id then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.id, who, 'stage', jsonb_build_object('from', old.stage_id, 'to', new.stage_id));
    end if;
    if new.rating is distinct from old.rating then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.id, who, 'rating', jsonb_build_object('from', old.rating, 'to', new.rating));
    end if;
    if new.assigned_to is distinct from old.assigned_to then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.id, who, 'assigned', jsonb_build_object('from', old.assigned_to, 'to', new.assigned_to));
        if new.assigned_to is not null and new.assigned_to is distinct from who then
            perform private.notify_i18n(new.institution_id, new.assigned_to, 'assigned',
                jsonb_build_object('en', jsonb_build_object('title', '👥 ' || coalesce((select full_name from public.profiles where id = who), 'Someone')
                                       || ' gave you a lead', 'body', new.name || coalesce(' · ' || new.phone, '')),
                                   'bn', jsonb_build_object('title', '👥 ' || coalesce((select full_name from public.profiles where id = who), 'একজন')
                                       || ' আপনাকে একটি লিড দিয়েছেন', 'body', new.name || coalesce(' · ' || new.phone, ''))),
                jsonb_build_object('lead_id', new.id), 'assigned:' || new.id || ':' || new.version, false);
        end if;
    end if;
    if new.deleted_at is distinct from old.deleted_at then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.id, who, case when new.deleted_at is null then 'restored' else 'deleted' end, '{}');
    end if;
    foreach k in array array['name', 'phone', 'alt_phone', 'extra_phones', 'whatsapp_number', 'whatsapp_username', 'email', 'area',
                             'workplace', 'guardian_name', 'guardian_phone', 'guardian_relation', 'source_id', 'campaign_id',
                             'lead_type_id', 'referred_by', 'preferred_language', 'custom'] loop
        if to_jsonb(new) -> k is distinct from to_jsonb(old) -> k then
            changed := changed || jsonb_build_object(k, jsonb_build_object('from', to_jsonb(old) -> k, 'to', to_jsonb(new) -> k));
        end if;
    end loop;
    if changed <> '{}' then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.id, who, 'fields', changed);
    end if;
    return new;
end
$$;
create trigger leads_9_log_activity after insert or update on public.leads
    for each row execute function private.leads_log_activity();

-- ---------------------------------------------------------------------------
-- RPCs (§2.10, §2.21)
-- ---------------------------------------------------------------------------

-- Columns a client may write through create_lead / update_lead.
create or replace function private.lead_writable_columns()
returns text[]
language sql
immutable
set search_path = ''
as $$
    select array['name', 'phone', 'alt_phone', 'extra_phones', 'whatsapp_number', 'whatsapp_username', 'email', 'area',
        'workplace', 'guardian_name', 'guardian_phone', 'guardian_relation', 'preferred_language', 'lead_type_id', 'source_id',
        'campaign_id', 'referred_by', 'rating', 'custom', 'notes', 'stage_id', 'pipeline_course_id', 'assigned_to',
        'assignment_method', 'branch_id']
$$;

-- References in a lead row must belong to the institution.
create or replace function private.lead_check_refs(p_institution_id uuid, p_row jsonb)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if (p_row ->> 'source_id' is not null and not exists (select 1 from public.lead_sources where id = (p_row ->> 'source_id')::uuid
            and institution_id = p_institution_id))
       or (p_row ->> 'campaign_id' is not null and not exists (select 1 from public.campaigns where id = (p_row ->> 'campaign_id')::uuid
            and institution_id = p_institution_id))
       or (p_row ->> 'lead_type_id' is not null and not exists (select 1 from public.lead_types where id = (p_row ->> 'lead_type_id')::uuid
            and institution_id = p_institution_id))
       or (p_row ->> 'pipeline_course_id' is not null and not exists (select 1 from public.courses
            where id = (p_row ->> 'pipeline_course_id')::uuid and institution_id = p_institution_id))
       or (p_row ->> 'branch_id' is not null and not exists (select 1 from public.branches where id = (p_row ->> 'branch_id')::uuid
            and institution_id = p_institution_id)) then
        raise exception 'Unknown reference.' using errcode = '22023';
    end if;
end
$$;

create or replace function private.lead_set_courses(p_institution_id uuid, p_lead uuid, p_course_ids uuid[], p_replace boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    scope uuid[] := private.my_course_scope(p_institution_id);
begin
    if exists (select 1 from unnest(p_course_ids) c where not exists (
            select 1 from public.courses x where x.id = c and x.institution_id = p_institution_id)) then
        raise exception 'Unknown course.' using errcode = '22023';
    end if;
    insert into public.lead_courses (lead_id, course_id, institution_id)
    select p_lead, c, p_institution_id from unnest(p_course_ids) c on conflict do nothing;
    if p_replace then
        -- courses the person cannot see are never removed
        delete from public.lead_courses lc where lc.lead_id = p_lead and not lc.course_id = any (p_course_ids)
          and (scope is null or lc.course_id = any (scope));
    end if;
    if exists (select 1 from public.courses where institution_id = p_institution_id and is_active)
       and not exists (select 1 from public.lead_courses where lead_id = p_lead) then
        raise exception 'Please choose an interested course.' using errcode = '23514', hint = 'course_required';
    end if;
    perform set_config('app.lead_system_write', 'on', true);
    update public.leads set course_ids = array(select course_id from public.lead_courses where lead_id = p_lead order by added_at),
        pipeline_course_id = coalesce(pipeline_course_id, (select course_id from public.lead_courses where lead_id = p_lead
                                                           order by added_at limit 1))
    where id = p_lead;
    perform set_config('app.lead_system_write', 'off', true);
end
$$;

create or replace function private.lead_set_tags(p_institution_id uuid, p_lead uuid, p_tag_ids uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if exists (select 1 from unnest(p_tag_ids) t where not exists (
            select 1 from public.tags x where x.id = t and x.institution_id = p_institution_id)) then
        raise exception 'Unknown tag.' using errcode = '22023';
    end if;
    delete from public.lead_tags where lead_id = p_lead and not tag_id = any (p_tag_ids);
    insert into public.lead_tags (lead_id, tag_id, institution_id)
    select p_lead, t, p_institution_id from unnest(p_tag_ids) t on conflict do nothing;
end
$$;

-- Inserts a lead with only the columns given; used by create_lead, forms and imports.
create or replace function private.lead_insert(p_institution_id uuid, p_row jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    cols text[];
    v_id uuid;
begin
    select array_agg(k) into cols from jsonb_object_keys(p_row) k where k = any (private.lead_writable_columns() || array['request_id',
        'created_by', 'is_demo', 'import_batch_id']);
    perform private.lead_check_refs(p_institution_id, p_row);
    execute format('insert into public.leads (institution_id, %s) select $1, %s from jsonb_populate_record(null::public.leads, $2) r returning id',
        (select string_agg(format('%I', c), ', ') from unnest(cols) c),
        (select string_agg(format('r.%I', c), ', ') from unnest(cols) c))
        using p_institution_id, p_row into v_id;
    return v_id;
end
$$;

-- Add a lead with its courses and tags in one go (§2.10.5). Idempotent on request_id.
create or replace function public.create_lead(p_row jsonb, p_course_ids uuid[] default '{}', p_tag_ids uuid[] default '{}',
    p_request_id uuid default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_id uuid;
    bad text;
begin
    if not public.can_write() or not public.has_permission('leads.create') then
        raise exception 'Your role cannot add leads.' using errcode = '42501';
    end if;
    if p_request_id is not null then
        select id into v_id from public.leads where institution_id = inst and request_id = p_request_id;
        if v_id is not null then
            return v_id;
        end if;
    end if;
    select string_agg(k, ', ') into bad from jsonb_object_keys(p_row) k where not k = any (private.lead_writable_columns());
    if bad is not null then
        raise exception 'Unknown field: %', bad using errcode = '22023';
    end if;
    if p_row ->> 'stage_id' is not null and (select kind from public.pipeline_stages where id = (p_row ->> 'stage_id')::uuid) <> 'open' then
        raise exception 'Admitted and Not Now are set from the lead page.' using errcode = '22023';
    end if;
    v_id := private.lead_insert(inst, p_row || jsonb_build_object('request_id', p_request_id));
    perform private.lead_set_courses(inst, v_id, coalesce(p_course_ids, '{}'), false);
    perform private.lead_set_tags(inst, v_id, coalesce(p_tag_ids, '{}'));
    return v_id;
end
$$;

-- Change a lead (§2.10.5 + additions): only the fields sent, guarded by the version loaded.
-- Returns {ok, version} or {conflict, current}. Courses change by difference; tags are replaced.
create or replace function public.update_lead(p_id uuid, p_changes jsonb, p_version integer,
    p_course_ids uuid[] default null, p_tag_ids uuid[] default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    bad text;
    sets text;
begin
    select * into l from public.leads where id = p_id and institution_id = inst for update;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'This lead no longer exists.' using errcode = 'P0002';
    end if;
    if not public.can_edit_lead(inst, l.assigned_to) then
        raise exception 'You cannot change this lead.' using errcode = '42501';
    end if;
    if l.version <> p_version then
        return jsonb_build_object('conflict', true, 'current', to_jsonb(l) - 'institution_id',
            'by', (select p.full_name from public.lead_activity a join public.profiles p on p.id = a.user_id
                   where a.lead_id = p_id order by a.created_at desc, a.id desc limit 1));
    end if;
    select string_agg(k, ', ') into bad from jsonb_object_keys(p_changes) k where not k = any (private.lead_writable_columns());
    if bad is not null then
        raise exception 'Unknown field: %', bad using errcode = '22023';
    end if;
    if p_changes ? 'stage_id' and (select kind from public.pipeline_stages where id = (p_changes ->> 'stage_id')::uuid) <> 'open' then
        raise exception 'Admitted and Not Now are set from the lead page.' using errcode = '22023';
    end if;
    perform private.lead_check_refs(inst, p_changes);
    select string_agg(format('%I = r.%I', k, k), ', ') into sets from jsonb_object_keys(p_changes) k;
    if sets is not null then
        execute format('update public.leads t set %s from jsonb_populate_record(null::public.leads, $1) r where t.id = $2', sets)
            using p_changes, p_id;
    end if;
    if p_course_ids is not null then
        perform private.lead_set_courses(inst, p_id, p_course_ids, true);
    end if;
    if p_tag_ids is not null then
        perform private.lead_set_tags(inst, p_id, p_tag_ids);
    end if;
    return jsonb_build_object('ok', true, 'version', (select version from public.leads where id = p_id));
end
$$;

-- Soft delete and restore (§2.21): leads.delete, even in shared mode.
create or replace function public.delete_leads(p_ids uuid[], p_restore boolean default false)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    n integer;
begin
    if not public.can_write() or not public.has_permission('leads.delete') then
        raise exception 'You do not have permission to delete or restore leads.' using errcode = '42501';
    end if;
    update public.leads set deleted_at = case when p_restore then null else now() end,
        deleted_by = case when p_restore then null else auth.uid() end
    where institution_id = inst and id = any (p_ids) and (deleted_at is null) = not p_restore;
    get diagnostics n = row_count;
    return n;
end
$$;

-- The lead page in one call: the row, courses, tags, the last 50 timeline lines and what I may do.
create or replace function public.lead_get(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    select * into l from public.leads where id = p_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        -- a merged lead opens the lead it went into
        if l.merged_into is not null then
            return jsonb_build_object('redirect', l.merged_into);
        end if;
        raise exception 'This lead no longer exists.' using errcode = 'P0002';
    end if;
    return jsonb_build_object(
        'lead', to_jsonb(l) - 'institution_id',
        'courses', coalesce((select jsonb_agg(c.course_id order by c.added_at) from public.lead_courses c where c.lead_id = p_id), '[]'),
        'tags', coalesce((select jsonb_agg(t.tag_id) from public.lead_tags t where t.lead_id = p_id), '[]'),
        'activity', coalesce((select jsonb_agg(jsonb_build_object('action', a.action, 'details', a.details, 'at', a.created_at,
                                  'by', p.full_name) order by a.created_at desc, a.id desc)
                              from (select * from public.lead_activity where lead_id = p_id order by created_at desc, id desc limit 50) a
                              left join public.profiles p on p.id = a.user_id), '[]'),
        'can_edit', public.can_edit_lead(inst, l.assigned_to),
        'can_delete', public.can_write() and public.has_permission('leads.delete'),
        'can_assign', public.can_write() and public.has_permission('leads.assign'));
end
$$;

-- ---------------------------------------------------------------------------
-- Hooks from Stage 1
-- ---------------------------------------------------------------------------

-- An accepted public form entry becomes a lead (§1.28, §6.3); a known number gets a timeline line.
create or replace function private.form_entry_accepted(p_entry_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    e public.public_form_entries;
    existing uuid;
    v_id uuid;
    course uuid;
begin
    select * into e from public.public_form_entries where id = p_entry_id;
    if e.id is null or e.form_key <> 'public_apply' then
        return null;
    end if;
    select id into existing from public.leads
    where institution_id = e.institution_id and deleted_at is null and merged_into is null
      and (phone = e.phone_norm or alt_phone = e.phone_norm or e.phone_norm = any (extra_phones))
    order by created_at limit 1;
    if existing is not null then
        insert into public.lead_activity (institution_id, lead_id, action, details)
        values (e.institution_id, existing, 'web_form', jsonb_build_object('again', true, 'entry_id', e.id,
            'reviewed_by', e.reviewed_by, 'note', left(e.fields ->> 'note', 500)));
        return existing;
    end if;
    perform set_config('app.lead_system_write', 'on', true);
    v_id := private.lead_insert(e.institution_id, jsonb_strip_nulls(jsonb_build_object(
        'name', left(coalesce(nullif(btrim(e.fields ->> 'name'), ''), 'Web applicant'), 120),
        'phone', e.phone_norm, 'email', nullif(lower(btrim(e.fields ->> 'email')), ''),
        'area', left(e.fields ->> 'area', 120), 'notes', left(e.fields ->> 'note', 5000),
        'source_id', (select id from public.lead_sources where institution_id = e.institution_id and key = 'website'),
        'assignment_method', 'form')));
    course := (select id from public.courses where institution_id = e.institution_id and is_active
               and id::text = e.fields ->> 'course_id');
    if course is not null then
        insert into public.lead_courses (lead_id, course_id, institution_id) values (v_id, course, e.institution_id);
        update public.leads set course_ids = array[course], pipeline_course_id = course where id = v_id;
    end if;
    perform set_config('app.lead_system_write', 'off', true);
    insert into public.lead_activity (institution_id, lead_id, action, details)
    values (e.institution_id, v_id, 'web_form', jsonb_build_object('entry_id', e.id, 'reviewed_by', e.reviewed_by));
    return v_id;
end
$$;

-- Practice spaces also get the lead lists (stages, sources, courses …) of the live institution.
create or replace function private.practice_copy_lookups(p_live uuid, p_practice uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    delete from public.lead_sources where institution_id = p_practice;
    insert into public.lead_sources (institution_id, key, name, name_bn, is_active, sort_order)
    select p_practice, key, name, name_bn, is_active, sort_order from public.lead_sources where institution_id = p_live;
    delete from public.lost_reasons where institution_id = p_practice;
    insert into public.lost_reasons (institution_id, name, name_bn, is_active, sort_order)
    select p_practice, name, name_bn, is_active, sort_order from public.lost_reasons where institution_id = p_live;
    insert into public.courses (institution_id, name, name_bn, short_code, category, duration, description, is_active, sort_order)
    select p_practice, name, name_bn, short_code, category, duration, description, is_active, sort_order
    from public.courses where institution_id = p_live
    on conflict do nothing;
    insert into public.tags (institution_id, name, color, is_active, sort_order)
    select p_practice, name, color, is_active, sort_order from public.tags where institution_id = p_live
    on conflict do nothing;
    update public.pipeline_stages p set name = l.name, name_bn = l.name_bn, color = l.color, sort_order = l.sort_order
    from public.pipeline_stages l where l.institution_id = p_live and p.institution_id = p_practice and p.key = l.key;
    insert into public.pipeline_stages (institution_id, key, name, name_bn, kind, color, ask_date, date_label, follow_up_days,
        note_required, is_active, sort_order)
    select p_practice, key, name, name_bn, kind, color, ask_date, date_label, follow_up_days, note_required, is_active, sort_order
    from public.pipeline_stages where institution_id = p_live and not is_system
    on conflict (institution_id, key) do nothing;
end
$$;

create or replace function private.practice_copy_lookups_trigger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform private.practice_copy_lookups(new.practice_of, new.id);
    return new;
end
$$;
create trigger institutions_practice_lookups after insert on public.institutions
    for each row when (new.practice_of is not null) execute function private.practice_copy_lookups_trigger();

revoke execute on function public.lookup_save(text, uuid, jsonb), public.lookup_delete(text, uuid),
    public.lead_visible(uuid, uuid, uuid, uuid[], timestamptz, uuid, timestamptz), public.can_edit_lead(uuid, uuid),
    public.create_lead(jsonb, uuid[], uuid[], uuid), public.update_lead(uuid, jsonb, integer, uuid[], uuid[]),
    public.delete_leads(uuid[], boolean), public.lead_get(uuid)
    from public, anon;
grant execute on function public.lookup_save(text, uuid, jsonb), public.lookup_delete(text, uuid),
    public.lead_visible(uuid, uuid, uuid, uuid[], timestamptz, uuid, timestamptz), public.can_edit_lead(uuid, uuid),
    public.create_lead(jsonb, uuid[], uuid[], uuid), public.update_lead(uuid, jsonb, integer, uuid[], uuid[]),
    public.delete_leads(uuid[], boolean), public.lead_get(uuid)
    to authenticated;
grant execute on function public.normalize_bd_phone(text), public.normalize_wa_number(text) to anon, authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
