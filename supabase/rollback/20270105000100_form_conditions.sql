-- Rollback for 20270105000100_form_conditions.sql: the D230 publish, public fields and entry values.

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

create or replace function private.form_public_fields(p_institution_id uuid, p_form_key text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(jsonb_agg(jsonb_build_object('key', d.key, 'type', d.type, 'label_bn', d.label_bn, 'label_en', d.label_en,
            'help_bn', d.help_bn, 'help_en', d.help_en, 'options', coalesce(d.config -> 'options', '[]'),
            'required', coalesce((x.f ->> 'required')::boolean, false)) order by x.n), '[]')
    from public.form_layouts l,
        lateral (select f, row_number() over () n from jsonb_array_elements(l.layout -> 'sections') s,
                 jsonb_array_elements(coalesce(s -> 'fields', '[]')) f) x
    join public.custom_field_defs d on d.institution_id = p_institution_id and d.entity = 'lead' and d.key = x.f ->> 'key'
        and d.archived_at is null
        and d.type in ('text', 'long_text', 'integer', 'decimal', 'currency', 'date', 'yes_no', 'dropdown', 'multi_select',
                       'rating', 'phone', 'email', 'url')
    where l.institution_id = p_institution_id and l.form_key = p_form_key and l.level_id is null and l.status = 'published'
      and not coalesce((x.f ->> 'hidden')::boolean, false)
$$;

create or replace function private.form_custom_values(p_institution_id uuid, p_form_key text, p_custom jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    allowed text[];
    k text;
    v jsonb;
    clean jsonb := '{}';
begin
    if jsonb_typeof(p_custom) <> 'object' then
        return null;
    end if;
    allowed := array(select f ->> 'key' from jsonb_array_elements(private.form_public_fields(p_institution_id, p_form_key)) f);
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
    return nullif(clean, '{}');
end
$$;

drop function if exists private.check_form_sections(uuid, text, jsonb);
drop function if exists private.form_shows(jsonb, jsonb);
