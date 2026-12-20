-- D255: form sections and conditional fields. A layout may split its own fields into titled sections
-- (built-in fields stay in the first one), and an own field may show only when another field holds one of
-- chosen values (`show_if`: {"key", "values"}). Publishing checks both; the public page gets each field's
-- condition and section; a public entry keeps only the values of fields its answers show.

-- ---------------------------------------------------------------------------
-- Does a condition hold for these values (a missing condition always holds)
-- ---------------------------------------------------------------------------

create or replace function private.form_shows(p_show_if jsonb, p_values jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
    select case
        when p_show_if is null or jsonb_typeof(p_show_if) <> 'object' then true
        when jsonb_typeof(p_values -> (p_show_if ->> 'key')) = 'array' then exists (
            select 1 from jsonb_array_elements_text(p_values -> (p_show_if ->> 'key')) v
            where v in (select jsonb_array_elements_text(p_show_if -> 'values')))
        when jsonb_typeof(p_values -> (p_show_if ->> 'key')) in ('string', 'boolean', 'number') then
            (p_values -> (p_show_if ->> 'key')) #>> '{}' in (select jsonb_array_elements_text(p_show_if -> 'values'))
        else false
    end
$$;

-- ---------------------------------------------------------------------------
-- Sections and conditions of a layout
-- ---------------------------------------------------------------------------

create or replace function private.check_form_sections(p_institution_id uuid, p_form_key text, p_layout jsonb)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    s jsonb;
    i integer := 0;
    f jsonb;
    c jsonb;
    ctl jsonb;
    d public.custom_field_defs;
    v text;
    fields jsonb := '{}';
begin
    if jsonb_array_length(p_layout -> 'sections') not between 1 and 20 then
        raise exception 'A form has 1 to 20 sections.' using errcode = '22023';
    end if;
    if p_layout ? 'clear_hidden_on_save' and jsonb_typeof(p_layout -> 'clear_hidden_on_save') <> 'boolean' then
        raise exception 'Clear hidden answers must be yes or no.' using errcode = '22023';
    end if;
    for s in select x from jsonb_array_elements(p_layout -> 'sections') x loop
        i := i + 1;
        if jsonb_typeof(s) <> 'object' then
            raise exception 'Each section must be an object.' using errcode = '22023';
        end if;
        if length(coalesce(s ->> 'title_en', '')) > 60 or length(coalesce(s ->> 'title_bn', '')) > 60 then
            raise exception 'A section title is at most 60 letters.' using errcode = '22023';
        end if;
        if s ? 'collapsed' and jsonb_typeof(s -> 'collapsed') <> 'boolean' then
            raise exception 'Collapsed must be yes or no.' using errcode = '22023';
        end if;
        if i > 1 then
            if btrim(coalesce(s ->> 'title_en', '')) = '' and btrim(coalesce(s ->> 'title_bn', '')) = '' then
                raise exception 'Give section % a title.', i using errcode = '22023';
            end if;
            if jsonb_array_length(coalesce(s -> 'fields', '[]')) = 0 then
                raise exception 'Section % has no fields.', i using errcode = '22023';
            end if;
            if exists (select 1 from jsonb_array_elements(s -> 'fields') x
                       where x ->> 'key' = any (private.form_builtin_fields(p_form_key))) then
                raise exception 'Built-in fields stay in the first section.' using errcode = '22023';
            end if;
        end if;
        for f in select x from jsonb_array_elements(coalesce(s -> 'fields', '[]')) x loop
            fields := fields || jsonb_build_object(f ->> 'key', f);
        end loop;
    end loop;

    for f in select value from jsonb_each(fields) loop
        c := f -> 'show_if';
        continue when c is null or c = 'null'::jsonb;
        if f ->> 'key' = any (private.form_builtin_fields(p_form_key)) then
            raise exception 'Only own fields can show on a condition: %', f ->> 'key' using errcode = '22023';
        end if;
        if coalesce((f ->> 'hidden')::boolean, false) then
            raise exception 'A hidden field cannot have a condition: %', f ->> 'key' using errcode = '22023';
        end if;
        if jsonb_typeof(c) <> 'object' or coalesce(c ->> 'key', '') = '' or jsonb_typeof(c -> 'values') <> 'array'
           or jsonb_array_length(c -> 'values') not between 1 and 30
           or exists (select 1 from jsonb_array_elements(c -> 'values') x
                      where jsonb_typeof(x) <> 'string' or length(x #>> '{}') not between 1 and 200) then
            raise exception 'A condition needs a field and 1 to 30 values: %', f ->> 'key' using errcode = '22023';
        end if;
        if c ->> 'key' = f ->> 'key' then
            raise exception 'A field cannot depend on itself: %', f ->> 'key' using errcode = '22023';
        end if;
        ctl := fields -> (c ->> 'key');
        if ctl is null or coalesce((ctl ->> 'hidden')::boolean, false) then
            raise exception 'The field a condition uses must be on the form and shown: %', c ->> 'key' using errcode = '22023';
        end if;
        if ctl ? 'show_if' and ctl -> 'show_if' <> 'null'::jsonb then
            raise exception 'The field a condition uses cannot have a condition itself: %', c ->> 'key' using errcode = '22023';
        end if;
        if c ->> 'key' = 'rating' and p_form_key in ('add_lead', 'edit_lead') then
            if exists (select 1 from jsonb_array_elements_text(c -> 'values') x where x not in ('hot', 'warm', 'cold')) then
                raise exception 'Pick hot, warm or cold.' using errcode = '22023';
            end if;
            continue;
        end if;
        select * into d from public.custom_field_defs
        where institution_id = p_institution_id and entity = 'lead' and key = c ->> 'key' and archived_at is null;
        if d.id is null or d.type not in ('dropdown', 'multi_select', 'yes_no') then
            raise exception 'A condition can use a choice or yes/no field: %', c ->> 'key' using errcode = '22023';
        end if;
        for v in select jsonb_array_elements_text(c -> 'values') loop
            if d.type = 'yes_no' and v not in ('true', 'false') then
                raise exception 'Pick yes or no.' using errcode = '22023';
            end if;
            if d.type <> 'yes_no' and not exists (select 1 from jsonb_array_elements(d.config -> 'options') o where o ->> 'key' = v) then
                raise exception 'Unknown choice % of %', v, d.key using errcode = '22023';
            end if;
        end loop;
    end loop;
end
$$;

-- ---------------------------------------------------------------------------
-- Publish: also checks sections and conditions (replaces D230)
-- ---------------------------------------------------------------------------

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
    if jsonb_typeof(p_layout) <> 'object' or jsonb_typeof(p_layout -> 'sections') <> 'array' then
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
        if not f ->> 'key' = any (private.form_builtin_fields(p_form_key)) and not private.reserved_field_key(f ->> 'key')
           and not exists (select 1 from public.custom_field_defs d where d.institution_id = inst and d.entity = 'lead'
                           and d.key = f ->> 'key' and d.archived_at is null) then
            raise exception 'Unknown field: %', f ->> 'key' using errcode = '22023';
        end if;
    end loop;
    foreach sys in array private.form_system_fields(p_form_key) loop
        if not sys = any (keys) then
            raise exception '% is needed by the app and must stay on the form.', sys using errcode = '22023';
        end if;
    end loop;
    perform private.check_form_protection(inst, p_form_key, p_layout -> 'protection');
    perform private.check_form_texts(p_form_key, p_layout -> 'texts');
    perform private.check_form_sections(inst, p_form_key, p_layout);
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

-- ---------------------------------------------------------------------------
-- The public page: each own field with its condition and its section (replaces D230)
-- ---------------------------------------------------------------------------

create or replace function private.form_public_fields(p_institution_id uuid, p_form_key text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('key', d.key, 'type', d.type, 'label_bn', d.label_bn,
            'label_en', d.label_en, 'help_bn', d.help_bn, 'help_en', d.help_en, 'options', coalesce(d.config -> 'options', '[]'),
            'required', coalesce((x.f ->> 'required')::boolean, false),
            'show_if', nullif(x.f -> 'show_if', 'null'::jsonb),
            'section', case when x.sn > 1 then x.sn end,
            'section_bn', case when x.sn > 1 then nullif(x.s ->> 'title_bn', '') end,
            'section_en', case when x.sn > 1 then nullif(x.s ->> 'title_en', '') end)) order by x.n), '[]')
    from public.form_layouts l,
        lateral (select s.value s, s.ordinality sn, f.value f, row_number() over () n
                 from jsonb_array_elements(l.layout -> 'sections') with ordinality s,
                      jsonb_array_elements(coalesce(s.value -> 'fields', '[]')) f) x
    join public.custom_field_defs d on d.institution_id = p_institution_id and d.entity = 'lead' and d.key = x.f ->> 'key'
        and d.archived_at is null
        and d.type in ('text', 'long_text', 'integer', 'decimal', 'currency', 'date', 'yes_no', 'dropdown', 'multi_select',
                       'rating', 'phone', 'email', 'url')
    where l.institution_id = p_institution_id and l.form_key = p_form_key and l.level_id is null and l.status = 'published'
      and not coalesce((x.f ->> 'hidden')::boolean, false)
$$;

-- ---------------------------------------------------------------------------
-- A public entry keeps only values its own answers show (replaces D230)
-- ---------------------------------------------------------------------------

create or replace function private.form_custom_values(p_institution_id uuid, p_form_key text, p_custom jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    allowed text[];
    shown jsonb := '{}';
    pf jsonb;
    k text;
    v jsonb;
    clean jsonb := '{}';
begin
    if jsonb_typeof(p_custom) <> 'object' then
        return null;
    end if;
    pf := private.form_public_fields(p_institution_id, p_form_key);
    allowed := array(select f ->> 'key' from jsonb_array_elements(pf) f);
    for k, v in select * from jsonb_each(p_custom) loop
        continue when not k = any (allowed) or v = 'null'::jsonb;
        if jsonb_typeof(v) = 'string' then
            continue when btrim(v #>> '{}') = '';
            v := to_jsonb(left(btrim(v #>> '{}'), 2000));
        end if;
        begin
            perform private.check_custom_values(p_institution_id, 'lead', jsonb_build_object(k, v));
            clean := clean || jsonb_build_object(k, v);
        exception when others then
            null;
        end;
    end loop;
    -- a field whose condition the answers do not meet is not on the form
    for k in select f ->> 'key' from jsonb_array_elements(pf) f
             where clean ? (f ->> 'key') and private.form_shows(f -> 'show_if', clean) loop
        shown := shown || jsonb_build_object(k, clean -> k);
    end loop;
    return nullif(shown, '{}');
end
$$;


revoke all on function private.form_shows(jsonb, jsonb), private.check_form_sections(uuid, text, jsonb)
    from public, anon, authenticated;
