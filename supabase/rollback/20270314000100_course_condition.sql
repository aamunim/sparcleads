-- Rollback of D361: a condition cannot use the course. A form that has one keeps it until it is published again.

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
        if c ->> 'key' = 'course' and p_form_key in ('add_lead', 'edit_lead') then
            if exists (select 1 from jsonb_array_elements_text(c -> 'values') x
                       where not exists (select 1 from public.courses k where k.institution_id = p_institution_id and k.id::text = x)) then
                raise exception 'Pick a course of your institution.' using errcode = '22023';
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

