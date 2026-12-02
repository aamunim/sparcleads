-- 1-H: custom field definitions (§1.10), form layouts (§1.11) and formula fields (§1.12), with their
-- save rules and versions. Values live in a `custom` jsonb column on each entity when the entities
-- arrive (leads in Stage 2), validated against these definitions. Decisions D42–D44.

-- ---------------------------------------------------------------------------
-- Field definitions
-- ---------------------------------------------------------------------------

create table public.custom_field_defs (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    entity text not null check (entity in ('lead', 'guardian', 'student', 'payment', 'referrer', 'structure_node')),
    key text not null check (key ~ '^[a-z][a-z0-9_]{1,39}$'),
    type text not null check (type in (
        'text', 'long_text', 'integer', 'decimal', 'currency', 'date', 'datetime', 'yes_no', 'dropdown',
        'multi_select', 'rating', 'phone', 'email', 'url', 'file', 'photo', 'signature', 'formula', 'reference')),
    label_en text not null check (length(btrim(label_en)) between 1 and 60),
    label_bn text not null check (length(btrim(label_bn)) between 1 and 60),
    help_en text check (help_en is null or length(help_en) <= 200),
    help_bn text check (help_bn is null or length(help_bn) <= 200),
    -- options, validation, required rule, unit, reference target, formula {expression, result_type, deps}
    config jsonb not null default '{}' check (jsonb_typeof(config) = 'object' and pg_column_size(config) <= 65536),
    is_unique boolean not null default false,
    is_searchable boolean not null default false,
    is_sensitive boolean not null default false,
    show_on_card boolean not null default false,
    applies_to jsonb check (applies_to is null or jsonb_typeof(applies_to) = 'object'),
    sort integer not null default 0,
    archived_at timestamptz,
    created_by uuid references auth.users (id),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    unique (institution_id, entity, key)
);
create index custom_field_defs_list_idx on public.custom_field_defs (institution_id, entity, sort);
alter table public.custom_field_defs enable row level security;
create policy custom_field_defs_select on public.custom_field_defs for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));

create trigger custom_field_defs_touch before update on public.custom_field_defs
    for each row execute function private.touch_updated_at();

-- Built-in keys a custom field may not take (§1.10 additions).
create or replace function private.reserved_field_key(p_key text)
returns boolean
language sql
immutable
set search_path = ''
as $$
    select p_key in ('id', 'institution_id', 'created_at', 'updated_at', 'created_by', 'deleted_at', 'stage', 'stage_id',
        'phone', 'alt_phone', 'extra_phones', 'whatsapp', 'name', 'email', 'status', 'assigned_to', 'branch_id', 'source',
        'course', 'batch', 'notes', 'tags', 'score', 'version', 'custom', 'today', 'true', 'false', 'null', 'and', 'or', 'not')
$$;

-- Checks a field before it is saved; returns the clean config (§1.10, §1.12).
create or replace function private.check_field(p_institution_id uuid, p_entity text, p_key text, p_type text, p_config jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    cfg jsonb := coalesce(p_config, '{}');
    opt jsonb;
    keys text[] := '{}';
    dep text;
    v_cycle text;
    v_depth integer;
begin
    if p_key !~ '^[a-z][a-z0-9_]{1,39}$' then
        raise exception 'A key uses 2–40 lowercase letters, digits and _ and starts with a letter.' using errcode = '22023';
    end if;
    if private.reserved_field_key(p_key) then
        raise exception 'This key is already used by a built-in field.' using errcode = '22023';
    end if;
    if p_type in ('dropdown', 'multi_select') then
        if jsonb_typeof(cfg -> 'options') <> 'array' or jsonb_array_length(cfg -> 'options') = 0 then
            raise exception 'Add at least one choice.' using errcode = '22023';
        end if;
        if jsonb_array_length(cfg -> 'options') > 200 then
            raise exception 'A field has at most 200 choices.' using errcode = '22023';
        end if;
        for opt in select * from jsonb_array_elements(cfg -> 'options') loop
            if coalesce(opt ->> 'key', '') !~ '^[a-z0-9_]{1,40}$' then
                raise exception 'Each choice needs a key of lowercase letters, digits and _.' using errcode = '22023';
            end if;
            if length(coalesce(opt ->> 'label_en', '')) not between 1 and 60 or length(coalesce(opt ->> 'label_bn', '')) not between 1 and 60 then
                raise exception 'Each choice needs a label in English and Bangla (at most 60 characters).' using errcode = '22023';
            end if;
            if opt ->> 'key' = any (keys) then
                raise exception 'Two choices use the key %.', opt ->> 'key' using errcode = '22023';
            end if;
            keys := keys || (opt ->> 'key');
        end loop;
    end if;
    if p_type = 'formula' then
        if length(coalesce(cfg ->> 'expression', '')) not between 1 and 1000 then
            raise exception 'A formula has 1–1,000 characters.' using errcode = '22023';
        end if;
        if coalesce(cfg ->> 'result_type', '') not in ('number', 'money', 'date', 'text', 'yes_no') then
            raise exception 'Choose what the formula gives: number, money, date, text or yes/no.' using errcode = '22023';
        end if;
        -- the app checks the expression with the shared engine and sends what it reads (D42);
        -- here every field it reads must exist and the chain may not loop or go deeper than 5
        for dep in select jsonb_array_elements_text(coalesce(cfg -> 'deps', '[]')) loop
            if not exists (select 1 from public.custom_field_defs d where d.institution_id = p_institution_id
                           and d.entity = p_entity and d.key = dep and d.archived_at is null)
               and not private.reserved_field_key(dep) then
                raise exception 'Unknown field: %', dep using errcode = '22023';
            end if;
        end loop;
        -- walk what the formula reads, through other formulas; stop at a loop back to this field
        with recursive chain(dep_key, path, lvl) as (
            select d0, array[p_key, d0], 1
            from jsonb_array_elements_text(coalesce(cfg -> 'deps', '[]')) as d0
            union all
            select d2, c.path || d2, c.lvl + 1
            from chain c
            join public.custom_field_defs f on f.institution_id = p_institution_id and f.entity = p_entity
                and f.key = c.dep_key and f.type = 'formula' and f.archived_at is null
            cross join lateral jsonb_array_elements_text(coalesce(f.config -> 'deps', '[]')) as d2
            where c.lvl < 10 and c.dep_key <> p_key
        )
        select (select array_to_string(path, ' → ') from chain where dep_key = p_key limit 1),
               -- levels of formulas below this one; this one is the next level up
               (select max(c.lvl) from chain c join public.custom_field_defs f on f.institution_id = p_institution_id
                    and f.entity = p_entity and f.key = c.dep_key and f.type = 'formula')
        into v_cycle, v_depth;
        if v_cycle is not null then
            raise exception 'This formula reads itself: %.', v_cycle using errcode = '22023';
        end if;
        if coalesce(v_depth, 0) >= 5 then
            raise exception 'Formulas can build on other formulas at most 5 levels deep.' using errcode = '22023';
        end if;
    end if;
    return cfg;
end
$$;

-- Add or change a field (§1.10). The key and the type never change once saved.
create or replace function public.save_field(
    p_entity text, p_key text, p_type text, p_label_en text, p_label_bn text, p_config jsonb default '{}',
    p_flags jsonb default '{}', p_id uuid default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    old public.custom_field_defs;
    cfg jsonb;
    v_id uuid;
begin
    if not public.can_write() or not public.has_permission('config.fields') then
        raise exception 'You don''t have permission to change fields.' using errcode = '42501';
    end if;
    if p_id is not null then
        select * into old from public.custom_field_defs where id = p_id and institution_id = inst;
        if old.id is null then
            raise exception 'This field no longer exists.' using errcode = 'P0002';
        end if;
        if old.key <> p_key then
            raise exception 'A field''s key cannot change.' using errcode = '22023';
        end if;
        if old.type <> p_type then
            raise exception 'Make a new field and archive this one.' using errcode = '22023';
        end if;
    else
        if exists (select 1 from public.custom_field_defs where institution_id = inst and entity = p_entity and key = p_key) then
            raise exception 'This key is already used by another field.' using errcode = '23505';
        end if;
        if (select count(*) from public.custom_field_defs where institution_id = inst and entity = p_entity) >= 300 then
            raise exception 'At most 300 fields per record type.' using errcode = '54000';
        end if;
    end if;
    cfg := private.check_field(inst, p_entity, p_key, p_type, p_config);
    if coalesce((p_flags ->> 'searchable')::boolean, false)
       and (select count(*) from public.custom_field_defs
            where institution_id = inst and entity = p_entity and is_searchable and archived_at is null
              and id is distinct from p_id) >= 20 then
        raise exception 'At most 20 searchable fields per record type.' using errcode = '54000';
    end if;

    insert into public.custom_field_defs as d (id, institution_id, entity, key, type, label_en, label_bn, help_en, help_bn,
        config, is_unique, is_searchable, is_sensitive, show_on_card, applies_to, sort, created_by)
    values (coalesce(p_id, gen_random_uuid()), inst, p_entity, p_key, p_type, btrim(p_label_en), btrim(p_label_bn),
        nullif(btrim(p_flags ->> 'help_en'), ''), nullif(btrim(p_flags ->> 'help_bn'), ''), cfg,
        coalesce((p_flags ->> 'unique')::boolean, false), coalesce((p_flags ->> 'searchable')::boolean, false),
        coalesce((p_flags ->> 'sensitive')::boolean, false), coalesce((p_flags ->> 'show_on_card')::boolean, false),
        p_flags -> 'applies_to', coalesce((p_flags ->> 'sort')::int, 0), auth.uid())
    on conflict (id) do update set label_en = excluded.label_en, label_bn = excluded.label_bn, help_en = excluded.help_en,
        help_bn = excluded.help_bn, config = excluded.config, is_unique = excluded.is_unique,
        is_searchable = excluded.is_searchable, is_sensitive = excluded.is_sensitive, show_on_card = excluded.show_on_card,
        applies_to = excluded.applies_to, sort = excluded.sort
    returning d.id into v_id;
    perform private.config_version(inst, 'fields', p_entity || '.' || p_key,
        case when old.id is null then null else to_jsonb(old) - 'institution_id' end,
        (select to_jsonb(d) - 'institution_id' from public.custom_field_defs d where d.id = v_id));
    return v_id;
end
$$;

-- Archive (hidden, data kept) or restore (§1.10). Formulas that read a field block its archiving.
create or replace function public.archive_field(p_id uuid, p_archived boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    f public.custom_field_defs;
    user_of text;
begin
    if not public.can_write() or not public.has_permission('config.fields') then
        raise exception 'You don''t have permission to change fields.' using errcode = '42501';
    end if;
    select * into f from public.custom_field_defs where id = p_id and institution_id = inst;
    if f.id is null then
        raise exception 'This field no longer exists.' using errcode = 'P0002';
    end if;
    if p_archived then
        select string_agg(d.label_en, ', ') into user_of from public.custom_field_defs d
        where d.institution_id = inst and d.entity = f.entity and d.type = 'formula' and d.archived_at is null
          and (d.config -> 'deps') ? f.key;
        if user_of is not null then
            raise exception 'The formula % uses this field. Change it first.', user_of using errcode = '22023';
        end if;
    end if;
    update public.custom_field_defs set archived_at = case when p_archived then now() end where id = p_id;
    perform private.config_version(inst, 'fields', f.entity || '.' || f.key,
        jsonb_build_object('archived', f.archived_at is not null), jsonb_build_object('archived', p_archived));
end
$$;

-- Delete only when no record holds a value (§1.10). Until records exist, nothing holds one.
create or replace function public.delete_field(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    f public.custom_field_defs;
begin
    if not public.can_write() or not public.has_permission('config.fields') then
        raise exception 'You don''t have permission to change fields.' using errcode = '42501';
    end if;
    select * into f from public.custom_field_defs where id = p_id and institution_id = inst;
    if f.id is null then
        raise exception 'This field no longer exists.' using errcode = 'P0002';
    end if;
    if exists (select 1 from public.custom_field_defs d where d.institution_id = inst and d.entity = f.entity
               and d.type = 'formula' and (d.config -> 'deps') ? f.key) then
        raise exception 'A formula uses this field. Change it first.' using errcode = '22023';
    end if;
    if private.field_has_values(inst, f.entity, f.key) then
        raise exception 'This field has data. Archive it instead.' using errcode = '22023';
    end if;
    delete from public.custom_field_defs where id = p_id;
    perform private.config_version(inst, 'fields', f.entity || '.' || f.key, to_jsonb(f) - 'institution_id', null);
end
$$;

-- Records of each entity keep values in `custom` jsonb; tables join as entities arrive (Stage 2+).
create or replace function private.field_has_values(p_institution_id uuid, p_entity text, p_key text)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    tbl text := case p_entity when 'lead' then 'leads' when 'guardian' then 'guardians' when 'student' then 'students'
        when 'payment' then 'fee_payments' when 'referrer' then 'referrers' when 'structure_node' then 'structure_nodes' end;
    found boolean := false;
begin
    if to_regclass('public.' || tbl) is null then
        return false;
    end if;
    execute format('select exists (select 1 from public.%I where institution_id = $1 and custom ? $2)', tbl)
        using p_institution_id, p_key into found;
    return found;
end
$$;

-- Validates a record's custom values against the definitions (§1.8 additions: "Unknown field").
-- Entity tables call this from a trigger when they arrive.
create or replace function private.check_custom_values(p_institution_id uuid, p_entity text, p_custom jsonb)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    k text;
    v jsonb;
    f public.custom_field_defs;
begin
    for k, v in select * from jsonb_each(coalesce(p_custom, '{}')) loop
        select * into f from public.custom_field_defs where institution_id = p_institution_id and entity = p_entity and key = k;
        if f.id is null then
            raise exception 'Unknown field: %', k using errcode = '22023';
        end if;
        if f.type = 'formula' then
            raise exception '% is calculated and cannot be written.', f.label_en using errcode = '22023';
        end if;
        if v = 'null'::jsonb then
            continue;
        end if;
        if (f.type in ('integer', 'decimal', 'currency', 'rating') and jsonb_typeof(v) <> 'number')
           or (f.type = 'yes_no' and jsonb_typeof(v) <> 'boolean')
           or (f.type = 'multi_select' and jsonb_typeof(v) <> 'array')
           or (f.type in ('text', 'long_text', 'date', 'datetime', 'dropdown', 'phone', 'email', 'url') and jsonb_typeof(v) <> 'string') then
            raise exception '% has a value of the wrong kind.', f.label_en using errcode = '22023';
        end if;
        if f.type = 'dropdown' and not exists (select 1 from jsonb_array_elements(f.config -> 'options') o where o ->> 'key' = v #>> '{}') then
            raise exception '% has a choice that does not exist.', f.label_en using errcode = '22023';
        end if;
        if f.type = 'phone' and public.bd_mobile(v #>> '{}') is null then
            raise exception 'Not a valid mobile number: %', v #>> '{}' using errcode = '22023';
        end if;
        if f.type = 'rating' and (v::text)::numeric not between 1 and 5 then
            raise exception '% is rated 1–5.', f.label_en using errcode = '22023';
        end if;
    end loop;
end
$$;

-- ---------------------------------------------------------------------------
-- Form layouts (§1.11): per form and level, draft / published, versioned
-- ---------------------------------------------------------------------------

create table public.form_layouts (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    form_key text not null check (form_key in (
        'add_lead', 'edit_lead', 'admission', 'guardian', 'payment', 'public_apply', 'public_refer', 'test_marks')),
    level_id uuid references public.institution_levels (id) on delete cascade,
    version integer not null default 1,
    status text not null default 'published' check (status in ('draft', 'published', 'retired')),
    layout jsonb not null check (jsonb_typeof(layout) = 'object' and pg_column_size(layout) <= 65536),
    updated_by uuid references auth.users (id),
    updated_at timestamptz not null default now()
);
-- one published layout per form and level (null level = the institution default)
create unique index form_layouts_published_key on public.form_layouts
    (institution_id, form_key, coalesce(level_id, '00000000-0000-0000-0000-000000000000'::uuid)) where status = 'published';
alter table public.form_layouts enable row level security;
create policy form_layouts_select on public.form_layouts for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
revoke all on public.custom_field_defs, public.form_layouts from anon, authenticated;
grant select on public.custom_field_defs, public.form_layouts to authenticated;

-- Fields the app needs on each form; they cannot be hidden or made optional (§1.11 additions).
create or replace function private.form_system_fields(p_form_key text)
returns text[]
language sql
immutable
set search_path = ''
as $$
    select case p_form_key
        when 'add_lead' then array['name', 'phone']
        when 'edit_lead' then array['name', 'phone']
        when 'public_apply' then array['name', 'phone']
        when 'admission' then array['course']
        when 'payment' then array['amount', 'method']
        else array[]::text[]
    end
$$;

-- Publish a layout: {"sections": [{"title_en", "title_bn", "collapsed", "fields": [{"key", "hidden",
-- "read_only", "required", "show_if"}]}], "clear_hidden_on_save": bool, ...}. expected_version
-- guards two admins (§1.6 additions).
create or replace function public.publish_form(p_form_key text, p_level_id uuid, p_layout jsonb, p_expected_version integer)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    cur public.form_layouts;
    f jsonb;
    sys text;
    keys text[] := '{}';
    next_version integer;
begin
    if not public.can_write() or not public.has_permission('config.forms') then
        raise exception 'You don''t have permission to change forms.' using errcode = '42501';
    end if;
    if jsonb_typeof(p_layout -> 'sections') <> 'array' then
        raise exception 'A form needs sections.' using errcode = '22023';
    end if;
    for f in select x from jsonb_array_elements(p_layout -> 'sections') s, jsonb_array_elements(coalesce(s -> 'fields', '[]')) x loop
        if coalesce(f ->> 'key', '') = '' then
            raise exception 'Every field on a form needs its key.' using errcode = '22023';
        end if;
        if f ->> 'key' = any (keys) then
            raise exception '% is on the form twice.', f ->> 'key' using errcode = '22023';
        end if;
        keys := keys || (f ->> 'key');
        if f ->> 'key' = any (private.form_system_fields(p_form_key))
           and (coalesce((f ->> 'hidden')::boolean, false) or (f ->> 'required') = 'false' or f ? 'show_if') then
            raise exception '% is needed by the app and cannot be hidden or made optional.', f ->> 'key' using errcode = '22023';
        end if;
        if not private.reserved_field_key(f ->> 'key') and not exists (
            select 1 from public.custom_field_defs d where d.institution_id = inst and d.key = f ->> 'key' and d.archived_at is null) then
            raise exception 'Unknown field: %', f ->> 'key' using errcode = '22023';
        end if;
    end loop;
    foreach sys in array private.form_system_fields(p_form_key) loop
        if not sys = any (keys) then
            raise exception '% is needed by the app and must stay on the form.', sys using errcode = '22023';
        end if;
    end loop;
    if (select count(distinct (form_key, level_id)) from public.form_layouts where institution_id = inst and status = 'published'
          and not (form_key = p_form_key and level_id is not distinct from p_level_id)) >= 50 then
        raise exception 'At most 50 forms.' using errcode = '54000';
    end if;

    select * into cur from public.form_layouts
    where institution_id = inst and form_key = p_form_key and level_id is not distinct from p_level_id and status = 'published'
    for update;
    if coalesce(cur.version, 0) <> p_expected_version then
        raise exception 'Someone else published a change to this form. Reload to see it.' using errcode = '40001';
    end if;
    next_version := coalesce(cur.version, 0) + 1;
    update public.form_layouts set status = 'retired' where id = cur.id;
    insert into public.form_layouts (institution_id, form_key, level_id, version, status, layout, updated_by)
    values (inst, p_form_key, p_level_id, next_version, 'published', p_layout, auth.uid());
    perform private.config_version(inst, 'forms', p_form_key || coalesce(':' || p_level_id, ''), cur.layout, p_layout);
    return next_version;
end
$$;

-- What the app renders: the level's published layout, else the institution default, plus the fields.
create or replace function public.get_form(p_form_key text, p_level_id uuid default null)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when public.is_active_member() then jsonb_build_object(
        'layout', (select jsonb_build_object('version', l.version, 'level_id', l.level_id, 'layout', l.layout)
                   from public.form_layouts l
                   where l.institution_id = public.current_institution_id() and l.form_key = p_form_key and l.status = 'published'
                     and (l.level_id = p_level_id or l.level_id is null)
                   order by l.level_id nulls last limit 1),
        'system_fields', to_jsonb(private.form_system_fields(p_form_key)),
        'fields', coalesce((select jsonb_agg(to_jsonb(d) - 'institution_id' order by d.sort, d.key)
                            from public.custom_field_defs d
                            where d.institution_id = public.current_institution_id() and d.archived_at is null), '[]')) end
$$;

revoke execute on function public.save_field(text, text, text, text, text, jsonb, jsonb, uuid), public.archive_field(uuid, boolean),
    public.delete_field(uuid), public.publish_form(text, uuid, jsonb, integer), public.get_form(text, uuid)
    from public, anon;
grant execute on function public.save_field(text, text, text, text, text, jsonb, jsonb, uuid), public.archive_field(uuid, boolean),
    public.delete_field(uuid), public.publish_form(text, uuid, jsonb, integer), public.get_form(text, uuid)
    to authenticated;
-- Admins shape fields and forms by default (D44).
update public.roles set permissions = permissions || array['config.fields', 'config.forms']
where key = 'admin' and not ('config.fields' = any (permissions));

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

revoke execute on all functions in schema private from public, anon, authenticated;
