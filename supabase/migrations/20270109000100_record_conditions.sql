-- D259: sections and conditions on the record forms (Admission, Guardian, Payment). Their own fields may
-- split into titled sections and show only when another own choice or yes/no field of the same record holds
-- chosen values, as the lead forms do since D255. A field its condition hides is not required on save.

-- ---------------------------------------------------------------------------
-- Conditions use the fields of the form's own record (replaces D255)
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
        where institution_id = p_institution_id and entity = private.form_entity(p_form_key) and key = c ->> 'key'
          and archived_at is null;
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
-- Publish: the record forms take sections and conditions (replaces D258)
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
        if f ->> 'key' = any (private.form_show_only_fields(p_form_key)) and coalesce((f ->> 'required')::boolean, false) then
            raise exception '% can be shown or hidden, not required.', f ->> 'key' using errcode = '22023';
        end if;
        if not f ->> 'key' = any (private.form_builtin_fields(p_form_key)) and not private.reserved_field_key(f ->> 'key')
           and not exists (select 1 from public.custom_field_defs d where d.institution_id = inst and d.entity = private.form_entity(p_form_key)
                           and d.key = f ->> 'key' and d.archived_at is null) then
            raise exception 'Unknown field: %', f ->> 'key' using errcode = '22023';
        end if;
    end loop;
    foreach sys in array private.form_system_fields(p_form_key) loop
        if not sys = any (keys) then
            raise exception '% is needed by the app and must stay on the form.', sys using errcode = '22023';
        end if;
    end loop;
    if p_form_key = 'guardian' and (select count(*) from jsonb_array_elements(p_layout -> 'sections') s,
            jsonb_array_elements(coalesce(s -> 'fields', '[]')) x
            where x ->> 'key' in ('name', 'phone') and coalesce((x ->> 'hidden')::boolean, false)) = 2 then
        raise exception 'A guardian needs a name or a phone number: keep one of them.' using errcode = '22023';
    end if;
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
-- Saving a record: a field its condition hides is not needed (replaces D258)
-- ---------------------------------------------------------------------------

-- (D259) a field its condition hides is not needed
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
      and d.type <> 'formula'
      and not coalesce((f.x ->> 'hidden')::boolean, false)
      and private.form_shows(f.x -> 'show_if', coalesce(p_custom, '{}'))
      and (coalesce((f.x ->> 'required')::boolean, false) or coalesce((d.config ->> 'required')::boolean, false))
      and (p_custom -> d.key is null or p_custom -> d.key = 'null'::jsonb or p_custom ->> d.key = ''
           or p_custom -> d.key = '[]'::jsonb)
    order by d.sort, d.created_at
    limit 1
$$;
