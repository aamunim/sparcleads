-- Own fields of the kinds file, photo and formula, for leads and students (D383, §1.10, §1.12).
-- A file field holds no value of its own: a file on the lead can belong to it (`lead_files.field_id`), so it is added, opened,
-- moved to the institution's Drive and removed like any other file (D372). `lead_files_list` offers these fields next to the
-- papers and `lead_file_add` takes their id where it takes a paper's, so the app's queue of files needs no change.
-- A formula is worked out by who shows it (the app and the website, one set of test cases); the server keeps no result.

alter table public.lead_files add column field_id uuid references public.custom_field_defs (id) on delete set null;
create index lead_files_field_idx on public.lead_files (field_id) where field_id is not null;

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
    if p_type in ('file', 'photo', 'formula') then
        if p_entity not in ('lead', 'student') then
            raise exception 'This kind of field is for leads and students.' using errcode = '22023';
        end if;
        -- a file comes after the lead is saved, and nobody types a calculated value
        cfg := cfg - 'required';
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
        if f.type in ('file', 'photo') then
            raise exception '%: add it on the Files card of the lead.', f.label_en using errcode = '22023';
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

create or replace function private.form_custom_missing(p_institution_id uuid, p_form_key text, p_custom jsonb)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select d.label_en
    from public.custom_field_defs d
    left join lateral (select x from public.form_layouts l, jsonb_array_elements(l.layout -> 'sections') s,
                           jsonb_array_elements(coalesce(s -> 'fields', '[]')) x
                       where l.institution_id = p_institution_id and l.form_key = p_form_key and l.level_id is null
                         and l.status = 'published' and x ->> 'key' = d.key limit 1) f on true
    where d.institution_id = p_institution_id and d.entity = private.form_entity(p_form_key) and d.archived_at is null
      and d.type not in ('formula', 'file', 'photo')
      and not coalesce((f.x ->> 'hidden')::boolean, false)
      and private.form_shows(f.x -> 'show_if', coalesce(p_custom, '{}'))
      and (coalesce((f.x ->> 'required')::boolean, false) or coalesce((d.config ->> 'required')::boolean, false))
      and (p_custom -> d.key is null or p_custom -> d.key = 'null'::jsonb or p_custom ->> d.key = ''
           or p_custom -> d.key = '[]'::jsonb)
    order by d.sort, d.created_at
    limit 1
$$;

create or replace function private.field_has_values(p_institution_id uuid, p_entity text, p_key text)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    tbl text := private.field_table(p_entity);
    found boolean := false;
begin
    if tbl is null or to_regclass('public.' || tbl) is null then
        return false;
    end if;
    execute format('select exists (select 1 from public.%I where institution_id = $1 and %I ? $2)', tbl, private.field_column(p_entity))
        using p_institution_id, p_key into found;
    return found or exists (select 1 from public.custom_field_defs d join public.lead_files x on x.field_id = d.id and x.deleted_at is null
        where d.institution_id = p_institution_id and d.entity = p_entity and d.key = p_key);
end
$$;

create or replace function public.fields_list(p_entity text default 'lead')
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    manage boolean := public.has_permission('config.fields');
    tbl text := private.field_table(p_entity);
    col text := private.field_column(p_entity);
    counts jsonb := '{}';
begin
    if inst is null or not public.is_active_member() then
        return '[]';
    end if;
    if tbl is null then
        raise exception 'Unknown record type.' using errcode = '22023';
    end if;
    if manage and to_regclass('public.' || tbl) is not null then
        execute format('select coalesce(jsonb_object_agg(k, n), ''{}'') from (select k, count(*) n from public.%I t, '
            || 'jsonb_object_keys(t.%I) k where t.institution_id = $1 group by k) s', tbl, col)
            using inst into counts;
        -- a file field is used by the leads that have a file for it
        select counts || coalesce(jsonb_object_agg(s.key, s.n), '{}') into counts
        from (select d.key, count(distinct f.lead_id) n from public.custom_field_defs d
              join public.lead_files f on f.field_id = d.id and f.deleted_at is null
              where d.institution_id = inst and d.entity = p_entity group by d.key) s;
    end if;
    return coalesce((
        select jsonb_agg(jsonb_build_object('id', d.id, 'key', d.key, 'type', d.type, 'label_en', d.label_en,
                'label_bn', d.label_bn, 'help_en', d.help_en, 'help_bn', d.help_bn, 'config', d.config,
                'searchable', d.is_searchable, 'show_on_card', d.show_on_card, 'sort', d.sort,
                'archived', d.archived_at is not null,
                'used', case when manage then coalesce((counts ->> d.key)::int, 0) end)
            order by d.archived_at is not null, d.sort, d.created_at)
        from public.custom_field_defs d
        where d.institution_id = inst and d.entity = p_entity), '[]');
end
$$;

create or replace function public.lead_files_list(p_lead uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    d private.drives;
    everyone boolean;
    admin boolean := public.has_permission('settings.manage');
    courses uuid[];
begin
    select * into l from public.leads where id = p_lead and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    if not private.files_on(inst) then
        return jsonb_build_object('on', false);
    end if;
    select * into d from private.drives where tenant_id = inst;
    everyone := private.files_view_all(inst);
    courses := private.paper_courses(l.id);
    return jsonb_build_object(
        'on', true,
        'drive', d.state,
        'folder', inst || '/' || l.id || '/files',
        'can_add', public.can_write() and l.deleted_at is null,
        'papers', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'name_bn', p.name_bn,
                'rule', private.paper_rule(p),
                'has_file', exists (select 1 from public.lead_files f where f.lead_id = l.id and f.paper_id = p.id and f.deleted_at is null))
                order by p.sort_order, p.name)
            from public.admission_papers p
            where p.institution_id = inst and p.is_active and (cardinality(p.course_ids) = 0 or p.course_ids && courses)), '[]')
            -- own fields that take a file (D383) are chosen like a paper; the student's once admitted
            || coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'name', o.label_en, 'name_bn', o.label_bn, 'field', o.key,
                'rule', case when o.type = 'photo' then '{"accept": "image"}'::jsonb end,
                'has_file', exists (select 1 from public.lead_files f where f.lead_id = l.id and f.field_id = o.id and f.deleted_at is null))
                order by o.entity, o.sort, o.created_at)
            from public.custom_field_defs o
            where o.institution_id = inst and o.type in ('file', 'photo') and o.archived_at is null
              and (o.entity = 'lead' or (o.entity = 'student' and l.admitted_at is not null and l.cancelled_at is null))), '[]'),
        'files', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'mime', f.mime, 'size_bytes', f.size_bytes,
                'paper', coalesce(p.name, o.label_en), 'paper_bn', coalesce(p.name_bn, o.label_bn),
                'field', o.key, 'field_of', o.entity, 'at', f.created_at, 'by', pr.full_name,
                'state', case when f.storage_path is not null then case when f.tries >= 8 then 'failed' else 'waiting' end
                              when f.drive_account <> d.account then 'elsewhere' else 'saved' end,
                'can_delete', public.can_write() and (f.uploaded_by = auth.uid() or admin)) order by f.created_at desc)
            from (select * from public.lead_files where lead_id = l.id and deleted_at is null and (uploaded_by = auth.uid() or everyone)
                  order by created_at desc limit 200) f
            left join public.admission_papers p on p.id = f.paper_id
            left join public.custom_field_defs o on o.id = f.field_id
            left join public.profiles pr on pr.id = f.uploaded_by), '[]'));
end
$$;

create or replace function public.lead_file_add(p_id uuid, p_lead uuid, p_name text, p_mime text, p_size integer, p_ext text,
    p_paper uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    f public.lead_files;
    p public.admission_papers;
    o public.custom_field_defs;
    path text := inst || '/' || p_lead || '/files/' || p_id || '.' || p_ext;
    ticked boolean := false;
begin
    select * into f from public.lead_files where id = p_id;
    if f.id is not null then
        if f.institution_id is distinct from inst or f.uploaded_by is distinct from auth.uid() then
            raise exception 'Lead not found.' using errcode = 'P0002';
        end if;
        return jsonb_build_object('id', p_id, 'paper_ticked', false);
    end if;
    l := private.call_lead(coalesce(private.media_lead(p_lead), p_lead));
    if not private.files_on(inst) then
        raise exception 'Files are turned off, or Google Drive is not connected.' using errcode = '55000';
    end if;
    if coalesce(p_ext, '') !~ '^[a-z0-9]{1,5}$' or not private.media_uploaded(path) then
        raise exception 'The file has not arrived yet.' using errcode = 'P0002', detail = 'media_missing';
    end if;
    if p_paper is not null then
        select * into p from public.admission_papers where id = p_paper and institution_id = inst;
        if p.id is null then
            -- or an own field that takes a file
            select * into o from public.custom_field_defs
            where id = p_paper and institution_id = inst and entity in ('lead', 'student') and type in ('file', 'photo');
        end if;
        if p.id is null and o.id is null then
            raise exception 'Paper not found.' using errcode = 'P0002';
        end if;
        if o.type = 'photo' and lower(p_mime) not like 'image/%' then
            raise exception '%: only a picture can be uploaded.', o.label_en using errcode = '22023';
        end if;
        -- the app checks this before it sends; an older app does not know the rule
        if p.upload_accept = 'image' and lower(p_mime) not like 'image/%' then
            raise exception '%: only a picture can be uploaded.', p.name using errcode = '22023';
        elsif p.upload_accept = 'pdf' and lower(p_mime) <> 'application/pdf' then
            raise exception '%: only a PDF can be uploaded.', p.name using errcode = '22023';
        elsif lower(p_mime) = 'application/pdf' and p_size > p.pdf_max_kb * 1024 then
            raise exception '%: a PDF can be at most % KB.', p.name, p.pdf_max_kb using errcode = '22023';
        end if;
    end if;
    insert into public.lead_files (id, institution_id, lead_id, paper_id, field_id, name, mime, size_bytes, storage_path, uploaded_by)
    values (p_id, inst, l.id, p.id, o.id, left(coalesce(nullif(btrim(p_name), ''), 'file'), 200), lower(p_mime), p_size, path, auth.uid());
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'file_added', jsonb_build_object('file_id', p_id, 'name', left(p_name, 200), 'paper', coalesce(p.name, o.label_en)));
    -- a paper with its file is a paper that was received (a copy), when this person may change the lead
    if p.id is not null and public.can_edit_lead(inst, l.assigned_to)
       and not exists (select 1 from public.lead_papers where lead_id = l.id and paper_id = p.id) then
        perform public.set_lead_paper(l.id, p.id, '{"status": "received", "copy_type": "photocopy"}');
        ticked := true;
    end if;
    perform private.drive_kick(true);
    return jsonb_build_object('id', p_id, 'paper_ticked', ticked);
end
$$;

create or replace function public.lead_card_facts(p_lead_ids uuid[])
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    design jsonb;
    wanted text[];
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    design := private.setting(inst, 'lead_card_design');
    select coalesce(array_agg(d.key), '{}') into wanted
    from public.custom_field_defs d
    where d.institution_id = inst and d.entity = 'lead' and d.show_on_card and not d.is_sensitive and d.archived_at is null
      and 'field:' || d.key in (
          select jsonb_array_elements_text(design -> 'facts')
          union all
          select b ->> 'when' from jsonb_array_elements(design -> 'badges') b);
    -- what a formula on the card reads goes along: the app works the formula out
    with recursive reads (key) as (
        select unnest(wanted)
        union
        select x from reads r
        join public.custom_field_defs f on f.institution_id = inst and f.entity = 'lead' and f.key = r.key and f.type = 'formula'
        cross join lateral jsonb_array_elements_text(coalesce(f.config -> 'deps', '[]')) x
    )
    select coalesce(array_agg(r.key), '{}') into wanted
    from reads r join public.custom_field_defs f on f.institution_id = inst and f.entity = 'lead' and f.key = r.key and not f.is_sensitive;
    return coalesce((
        select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
            'lead_id', l.id,
            'assignee', p.full_name,
            'guardian', (select coalesce(g.name, g.phone) from public.lead_guardians g
                         where g.lead_id = l.id and g.institution_id = inst
                         order by g.is_primary desc, g.sort_order, g.created_at limit 1),
            'fee', case when l.fee_paid > 0 and l.fee_due is not null and l.fee_due <= 0 then 'paid' else l.fee_status end,
            'custom', (select jsonb_object_agg(c.key, c.value) from jsonb_each(l.custom) c where c.key = any (wanted)))))
        from public.leads l
        left join public.profiles p on p.id = l.assigned_to
        where l.institution_id = inst and l.id = any (p_lead_ids[1:300])
          and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
    ), '[]'::jsonb);
end
$$;
