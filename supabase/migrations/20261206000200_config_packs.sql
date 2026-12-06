-- 8-B: configuration packs, config versions with diff and rollback, and the practice space as a sandbox whose
-- changes can be promoted to live (§8.2 items 1–3). D211.
--
-- A pack is {format: 1, parts: {<part>: [rows]}}: each part is one configuration table, each row its natural key and
-- settings columns (never ids, people, counts or anything that reaches outside). Course ids are written as course
-- names so a pack moves between institutions.

-- lint: platform-table platform_packs
create table public.platform_packs (
    id uuid primary key default gen_random_uuid(),
    name text not null check (length(btrim(name)) between 1 and 80),
    version integer not null default 1,
    note text check (length(note) <= 500),
    source_institution uuid references public.institutions (id) on delete set null,
    json jsonb not null,
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    unique (name, version)
);
alter table public.platform_packs enable row level security;
revoke all on public.platform_packs from anon, authenticated;

-- ---------------------------------------------------------------------------
-- The parts
-- ---------------------------------------------------------------------------

create or replace function private.pack_parts()
returns table (part text, tbl text, keys text[], cols text[], filter text)
language sql
immutable
set search_path = ''
as $$
    values
        ('settings', 'app_settings', array['key'], array['value'], ''),
        ('modules', 'institution_modules', array['module_key'], array['enabled'], ''),
        ('terminology', 'terminology', array['key'], array['en', 'en_plural', 'bn'], ''),
        ('roles', 'roles', array['key'], array['name_en', 'name_bn', 'description', 'rank', 'permissions', 'acts_as'], 'and t.key <> ''owner'''),
        ('fields', 'custom_field_defs', array['entity', 'key'], array['type', 'label_en', 'label_bn', 'help_en', 'help_bn', 'config',
            'is_unique', 'is_searchable', 'is_sensitive', 'show_on_card', 'sort', 'archived_at'], ''),
        ('courses', 'courses', array['name'], array['name_bn', 'short_code', 'category', 'duration', 'description', 'is_active',
            'sort_order', 'admission_fee'], ''),
        ('stages', 'pipeline_stages', array['key'], array['name', 'name_bn', 'kind', 'color', 'ask_date', 'date_label', 'follow_up_days',
            'note_required', 'course_ids', 'is_active', 'sort_order', 'counts_as_interested', 'counts_as_ready'], ''),
        ('sources', 'lead_sources', array['key'], array['name', 'name_bn', 'is_active', 'sort_order', 'is_referral'], ''),
        ('not_now_reasons', 'lost_reasons', array['name'], array['name_bn', 'is_active', 'sort_order', 'group_key', 'asks_competitor',
            'note_required', 'suggest_revive_months', 'course_ids'], 'and t.parent_id is null'),
        ('tags', 'tags', array['name'], array['color', 'is_active', 'sort_order'], ''),
        ('templates', 'message_templates', array['name', 'lang'], array['is_shared', 'body', 'subject', 'channels', 'category', 'course_ids',
            'sort_order', 'is_active'], 'and t.is_shared'),
        ('concessions', 'concession_types', array['key'], array['label_en', 'label_bn', 'basis', 'value', 'max_amount', 'fee_name',
            'course_ids', 'eligibility_note', 'stacking', 'cap_percent', 'suggest', 'valid_from', 'valid_to', 'active', 'sort_order'], ''),
        ('numbers', 'number_patterns', array['doc_type'], array['pattern', 'scope', 'start_value', 'reserved'], ''),
        ('documents', 'document_templates', array['doc_type', 'language'], array['page', 'blocks', 'copies'], ''),
        ('approvals', 'approval_flows', array['subject_kind'], array['conditions', 'steps', 'timeout_hours', 'active'], '')
$$;

create or replace function private.pack_course_names(p_inst uuid, p_ids uuid[])
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when p_ids is not null then
        (select coalesce(jsonb_agg(c.name order by c.name), '[]') from public.courses c where c.institution_id = p_inst and c.id = any (p_ids)) end
$$;

create or replace function private.pack_course_ids(p_inst uuid, p_names jsonb)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when jsonb_typeof(p_names) = 'array' then
        (select coalesce(jsonb_agg(c.id), '[]') from public.courses c
         where c.institution_id = p_inst and c.name in (select jsonb_array_elements_text(p_names))) end
$$;

-- One part of an institution's configuration, keyed rows in a stable order.
create or replace function private.pack_export_part(p_inst uuid, p_part text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    p record;
    sel text;
    rows_ jsonb;
begin
    select * into p from private.pack_parts() x where x.part = p_part;
    if not found then
        return '[]';
    end if;
    select string_agg(case when c = 'course_ids' then format('private.pack_course_names(t.institution_id, t.course_ids) as course_ids')
                           else format('t.%I', c) end, ', ')
    into sel from unnest(p.keys || p.cols) c;
    execute format('select coalesce(jsonb_agg(to_jsonb(x) order by %s), ''[]'') from (select %s from public.%I t where t.institution_id = $1 %s) x',
                   (select string_agg(format('x.%I', k), ', ') from unnest(p.keys) k), sel, p.tbl, p.filter)
    into rows_ using p_inst;
    return rows_;
end
$$;

create or replace function private.pack_export(p_inst uuid, p_parts text[] default null)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('format', 1, 'parts',
        coalesce(jsonb_object_agg(x.part, private.pack_export_part(p_inst, x.part)), '{}'))
    from private.pack_parts() x where p_parts is null or x.part = any (p_parts)
$$;

create or replace function private.pack_row_key(p_keys text[], p_row jsonb)
returns text
language sql
immutable
set search_path = ''
as $$
    select string_agg(coalesce(p_row ->> k, ''), ' · ' order by i) from unnest(p_keys) with ordinality as u(k, i)
$$;

-- What applying [p_pack] to [p_inst] would do, per part: rows added, rows changed (with the fields), rows the same.
create or replace function private.pack_diff(p_inst uuid, p_pack jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    p record;
    mine jsonb;
    theirs jsonb;
    r jsonb;
    k text;
    cur jsonb;
    added jsonb;
    changed jsonb;
    same integer;
    out_ jsonb := '{}';
begin
    for p in select * from private.pack_parts() loop
        continue when jsonb_typeof(p_pack #> array['parts', p.part]) is distinct from 'array';
        theirs := p_pack #> array['parts', p.part];
        select coalesce(jsonb_object_agg(private.pack_row_key(p.keys, e), e), '{}') into mine
        from jsonb_array_elements(private.pack_export_part(p_inst, p.part)) e;
        added := '[]';
        changed := '[]';
        same := 0;
        for r in select * from jsonb_array_elements(theirs) loop
            continue when jsonb_typeof(r) <> 'object';
            k := private.pack_row_key(p.keys, r);
            cur := mine -> k;
            if cur is null then
                added := added || to_jsonb(k);
            elsif (select bool_and(cur -> c is not distinct from r -> c) from unnest(p.cols) c where r ? c) then
                same := same + 1;
            else
                changed := changed || jsonb_build_array(jsonb_build_object('key', k,
                    'fields', (select coalesce(jsonb_agg(c), '[]') from unnest(p.cols) c
                               where r ? c and cur -> c is distinct from r -> c)));
            end if;
        end loop;
        out_ := out_ || jsonb_build_object(p.part, jsonb_build_object('added', added, 'changed', changed, 'same', same));
    end loop;
    return out_;
end
$$;

-- Applies a pack: new rows are added; rows that differ are changed only with [p_overwrite]. Nothing is deleted.
-- Returns {added, changed} counts. The caller records the config version.
create or replace function private.pack_apply(p_inst uuid, p_pack jsonb, p_overwrite boolean, p_parts text[] default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    p record;
    r jsonb;
    cols text[];
    n integer;
    n_added integer := 0;
    n_changed integer := 0;
    keyw text;
begin
    for p in select * from private.pack_parts() x where p_parts is null or x.part = any (p_parts) loop
        continue when jsonb_typeof(p_pack #> array['parts', p.part]) is distinct from 'array';
        keyw := (select string_agg(format('t.%I is not distinct from x.%I', k, k), ' and ') from unnest(p.keys) k);
        for r in select * from jsonb_array_elements(p_pack #> array['parts', p.part]) loop
            continue when jsonb_typeof(r) <> 'object' or exists (select 1 from unnest(p.keys) k where not r ? k);
            continue when p.part = 'roles' and r ->> 'key' = 'owner';
            continue when p.part = 'modules' and not exists (select 1 from public.modules m where m.key = r ->> 'module_key');
            continue when p.part = 'settings' and not exists (select 1 from public.setting_definitions d where d.key = r ->> 'key');
            if r ? 'course_ids' then
                r := r || jsonb_build_object('course_ids', private.pack_course_ids(p_inst, r -> 'course_ids'));
            end if;
            cols := array(select c from unnest(p.cols) c where r ? c);
            execute format('select count(*)::int from public.%I t, jsonb_populate_record(null::public.%I, $2) x where t.institution_id = $1 and %s %s',
                           p.tbl, p.tbl, keyw, p.filter)
            into n using p_inst, r;
            if n = 0 then
                execute format('insert into public.%I (institution_id, %s) select $1, %s from jsonb_populate_record(null::public.%I, $2) x',
                               p.tbl, (select string_agg(format('%I', c), ', ') from unnest(p.keys || cols) c),
                               (select string_agg(format('x.%I', c), ', ') from unnest(p.keys || cols) c), p.tbl)
                using p_inst, r;
                n_added := n_added + 1;
            elsif p_overwrite and cardinality(cols) > 0 then
                execute format('update public.%I t set (%s) = (select %s from jsonb_populate_record(null::public.%I, $2) x)%s '
                               'from jsonb_populate_record(null::public.%I, $2) x where t.institution_id = $1 and %s and (%s) is distinct from (%s) %s',
                               p.tbl, (select string_agg(format('%I', c), ', ') from unnest(cols) c),
                               (select string_agg(format('x.%I', c), ', ') from unnest(cols) c), p.tbl,
                               case when p.tbl = 'app_settings' then ', version = t.version + 1, updated_at = now()' else '' end,
                               p.tbl, keyw,
                               (select string_agg(format('t.%I', c), ', ') from unnest(cols) c),
                               (select string_agg(format('x.%I', c), ', ') from unnest(cols) c), p.filter)
                using p_inst, r;
                get diagnostics n = row_count;
                n_changed := n_changed + n;
            end if;
        end loop;
    end loop;
    return jsonb_build_object('added', n_added, 'changed', n_changed);
end
$$;

-- Apply and record one config version holding the touched parts before and after.
create or replace function private.pack_apply_versioned(p_inst uuid, p_pack jsonb, p_overwrite boolean, p_parts text[], p_label text,
    p_by_platform boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    parts text[] := coalesce(p_parts, array(select jsonb_object_keys(coalesce(p_pack -> 'parts', '{}'))));
    before_ jsonb := private.pack_export(p_inst, parts);
    res jsonb;
    v integer;
begin
    res := private.pack_apply(p_inst, p_pack, p_overwrite, parts);
    v := private.config_version(p_inst, 'pack_apply', 'pack', before_, private.pack_export(p_inst, parts));
    update public.config_versions set label = left(p_label, 120), by_platform = p_by_platform
    where institution_id = p_inst and config_kind = 'pack_apply' and object_key = 'pack' and version = v;
    return res || jsonb_build_object('version', v);
end
$$;

-- ---------------------------------------------------------------------------
-- Platform: save, preview and apply packs (§8.2 item 1)
-- ---------------------------------------------------------------------------

create or replace function private.pack_require()
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.institutions') then
        raise exception 'You don''t have permission to manage packs.' using errcode = '42501';
    end if;
end
$$;

create or replace function public.platform_pack_save(p_institution uuid, p_name text, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    nm text := btrim(coalesce(p_name, ''));
    v integer;
    id_ uuid;
    j jsonb;
begin
    perform private.pack_require();
    if nm = '' then
        raise exception 'Give the pack a name.' using errcode = '22023';
    end if;
    if not exists (select 1 from public.institutions where id = p_institution) then
        raise exception 'That institution is gone.' using errcode = 'P0002';
    end if;
    j := private.pack_export(p_institution);
    select coalesce(max(version), 0) + 1 into v from public.platform_packs where name = left(nm, 80);
    insert into public.platform_packs (name, version, note, source_institution, json, created_by)
    values (left(nm, 80), v, left(nullif(btrim(p_note), ''), 500), p_institution, j, auth.uid())
    returning id into id_;
    perform private.platform_audit_write('pack.save', p_institution, null, null, jsonb_build_object('pack', id_, 'name', nm, 'version', v));
    return jsonb_build_object('id', id_, 'name', left(nm, 80), 'version', v);
end
$$;

create or replace function public.platform_packs_list()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    perform private.pack_require();
    return jsonb_build_object(
        'packs', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'version', p.version, 'note', p.note,
                      'source', (select i.name from public.institutions i where i.id = p.source_institution),
                      'by', private.person_name(p.created_by), 'created_at', p.created_at,
                      'rows', (select jsonb_object_agg(k, jsonb_array_length(v)) from jsonb_each(p.json -> 'parts') as e(k, v)))
                      order by p.name, p.version desc), '[]') from public.platform_packs p),
        'official', (select coalesce(jsonb_agg(jsonb_build_object('pack_id', c.pack_id, 'version', c.version, 'name', c.name_en)
                         order by c.pack_id, c.version), '[]') from public.config_packs c));
end
$$;

create or replace function public.platform_pack_preview(p_pack uuid, p_institution uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    j jsonb;
begin
    perform private.pack_require();
    select json into j from public.platform_packs where id = p_pack;
    if j is null then
        raise exception 'That pack is gone.' using errcode = 'P0002';
    end if;
    return private.pack_diff(p_institution, j);
end
$$;

create or replace function public.platform_pack_apply(p_pack uuid, p_institution uuid, p_overwrite boolean, p_reason text,
    p_parts text[] default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    pk public.platform_packs;
    res jsonb;
begin
    perform private.pack_require();
    if length(btrim(coalesce(p_reason, ''))) < 3 then
        raise exception 'Write a reason.' using errcode = '22023';
    end if;
    select * into pk from public.platform_packs where id = p_pack;
    if not found then
        raise exception 'That pack is gone.' using errcode = 'P0002';
    end if;
    if not exists (select 1 from public.institutions where id = p_institution and status not in ('deleting', 'deleted')) then
        raise exception 'That institution is gone.' using errcode = 'P0002';
    end if;
    res := private.pack_apply_versioned(p_institution, pk.json, coalesce(p_overwrite, false), p_parts,
        'Pack ' || pk.name || ' v' || pk.version, true);
    perform private.platform_audit_write('pack.apply', p_institution, btrim(p_reason), null,
        jsonb_build_object('pack', pk.id, 'name', pk.name, 'version', pk.version, 'overwrite', coalesce(p_overwrite, false)) || res);
    return res;
end
$$;

create or replace function public.platform_pack_delete(p_pack uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    pk public.platform_packs;
begin
    perform private.pack_require();
    delete from public.platform_packs where id = p_pack returning * into pk;
    if pk.id is not null then
        perform private.platform_audit_write('pack.delete', pk.source_institution, null, jsonb_build_object('name', pk.name, 'version', pk.version), null);
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- The institution: history, diff and rollback (§8.2 item 3)
-- ---------------------------------------------------------------------------

create or replace function private.config_require()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() or not public.has_permission('settings.manage') then
        raise exception 'Only admins can see configuration history.' using errcode = '42501';
    end if;
    return inst;
end
$$;

-- Top-level differences of two values: for objects the keys that differ, else the whole value.
create or replace function private.json_diff(p_before jsonb, p_after jsonb)
returns jsonb
language sql
immutable
set search_path = ''
as $$
    select case
        when jsonb_typeof(p_before) = 'object' and jsonb_typeof(p_after) = 'object' then
            (select coalesce(jsonb_agg(jsonb_build_object('field', k, 'before', p_before -> k, 'after', p_after -> k) order by k), '[]')
             from (select jsonb_object_keys(p_before) k union select jsonb_object_keys(p_after)) ks
             where p_before -> k is distinct from p_after -> k)
        when p_before is not distinct from p_after then '[]'::jsonb
        else jsonb_build_array(jsonb_build_object('field', null, 'before', p_before, 'after', p_after))
    end
$$;

create or replace function public.config_history(p_kind text default null, p_limit integer default 50, p_before timestamptz default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.config_require();
begin
    return (select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'kind', v.config_kind, 'object_key', v.object_key,
                'version', v.version, 'status', v.status, 'label', v.label, 'by', private.person_name(v.created_by),
                'by_platform', v.by_platform, 'at', coalesce(v.published_at, v.created_at),
                'can_roll_back', private.config_can_roll_back(v)) order by v.created_at desc, v.version desc), '[]')
            from (select * from public.config_versions v where v.institution_id = inst
                    and (p_kind is null or v.config_kind = p_kind or v.config_kind like p_kind || ':%')
                    and (p_before is null or v.created_at < p_before)
                  order by v.created_at desc, v.version desc limit least(greatest(coalesce(p_limit, 50), 1), 200)) v);
end
$$;

create or replace function private.config_can_roll_back(v public.config_versions)
returns boolean
language sql
stable
set search_path = ''
as $$
    select v.before is not null and v.status = 'published'
       and (v.config_kind like 'settings:%' or v.config_kind = 'pack_apply')
$$;

create or replace function public.config_version_get(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.config_require();
    v public.config_versions;
begin
    select * into v from public.config_versions where id = p_id and institution_id = inst;
    if not found then
        raise exception 'That version is gone.' using errcode = 'P0002';
    end if;
    return jsonb_build_object('id', v.id, 'kind', v.config_kind, 'object_key', v.object_key, 'version', v.version,
        'status', v.status, 'label', v.label, 'by', private.person_name(v.created_by), 'by_platform', v.by_platform,
        'at', coalesce(v.published_at, v.created_at), 'can_roll_back', private.config_can_roll_back(v),
        'diff', case when v.config_kind = 'pack_apply'
                     then (select coalesce(jsonb_agg(jsonb_build_object('part', k, 'changes',
                               private.json_diff(v.before #> array['parts', k], v.after #> array['parts', k]))), '[]')
                           from jsonb_object_keys(coalesce(v.after -> 'parts', '{}')) k
                           where v.before #> array['parts', k] is distinct from v.after #> array['parts', k])
                     else private.json_diff(v.before, v.after) end);
end
$$;

-- Puts back what was there before a change: a setting's earlier value, or the rows a pack changed (rows a pack added
-- stay). The rollback is itself a new version.
create or replace function public.config_rollback(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.config_require();
    v public.config_versions;
    k text;
    cur public.app_settings;
    res jsonb;
begin
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    select * into v from public.config_versions where id = p_id and institution_id = inst for update;
    if not found then
        raise exception 'That version is gone.' using errcode = 'P0002';
    end if;
    if not private.config_can_roll_back(v) then
        raise exception 'This change cannot be rolled back here.' using errcode = '55000';
    end if;
    if v.config_kind like 'settings:%' then
        k := substr(v.config_kind, 10);
        select * into cur from public.app_settings where institution_id = inst and key = k;
        return public.set_setting(k, v.before, coalesce(cur.version, 0));
    end if;
    res := private.pack_apply_versioned(inst, v.before, true, null, 'Rolled back version ' || v.version, false);
    update public.config_versions set status = 'rolled_back' where id = v.id;
    return res;
end
$$;

-- ---------------------------------------------------------------------------
-- The practice space as a sandbox (§8.2 item 2): change the configuration there, then promote it to live.
-- ---------------------------------------------------------------------------

create or replace function private.sandbox_of(p_inst uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
    select id from public.institutions where practice_of = p_inst order by created_at limit 1
$$;

create or replace function private.sandbox_require()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.config_require();
begin
    if exists (select 1 from public.institutions where id = inst and is_practice) then
        raise exception 'Open the live institution to promote practice changes.' using errcode = '22023';
    end if;
    if private.sandbox_of(inst) is null then
        raise exception 'There is no practice space yet. Open Practice once first.' using errcode = 'P0002';
    end if;
    return inst;
end
$$;

-- What promoting would change in live: added and changed rows per part.
create or replace function public.sandbox_promote_preview()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sandbox_require();
begin
    return private.pack_diff(inst, private.pack_export(private.sandbox_of(inst)));
end
$$;

create or replace function public.sandbox_promote(p_parts text[])
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sandbox_require();
    parts text[] := array(select x.part from private.pack_parts() x where x.part = any (coalesce(p_parts, '{}')));
begin
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    if cardinality(parts) = 0 then
        raise exception 'Choose what to promote.' using errcode = '22023';
    end if;
    return private.pack_apply_versioned(inst, private.pack_export(private.sandbox_of(inst), parts), true, parts,
        'Promoted from practice', false);
end
$$;

revoke execute on function public.platform_pack_save(uuid, text, text), public.platform_packs_list(),
    public.platform_pack_preview(uuid, uuid), public.platform_pack_apply(uuid, uuid, boolean, text, text[]), public.platform_pack_delete(uuid),
    public.config_history(text, integer, timestamptz), public.config_version_get(uuid), public.config_rollback(uuid),
    public.sandbox_promote_preview(), public.sandbox_promote(text[])
    from public, anon;
grant execute on function public.platform_pack_save(uuid, text, text), public.platform_packs_list(),
    public.platform_pack_preview(uuid, uuid), public.platform_pack_apply(uuid, uuid, boolean, text, text[]), public.platform_pack_delete(uuid),
    public.config_history(text, integer, timestamptz), public.config_version_get(uuid), public.config_rollback(uuid),
    public.sandbox_promote_preview(), public.sandbox_promote(text[])
    to authenticated;
