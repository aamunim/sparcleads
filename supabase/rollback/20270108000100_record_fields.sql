-- Rollback of 20270108000100_record_fields.sql: the record forms lose their own fields and the values columns
-- go (the values are lost).

drop function public.student_fields(uuid);
drop function public.student_fields_save(uuid, jsonb);
drop function public.payment_fields(uuid);
drop function public.mark_admitted(uuid, uuid, uuid, timestamptz, text, text, uuid, jsonb);

create or replace function public.mark_admitted(p_lead_id uuid, p_course_id uuid, p_batch_id uuid default null,
    p_admitted_at timestamptz default null, p_student_ref text default null, p_note text default null,
    p_section_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    miss text := private.form_missing(public.current_institution_id(), 'admission', jsonb_build_object('note', p_note));
begin
    if miss is not null then
        raise exception 'Please fill in %.', miss using errcode = '22023';
    end if;
    return private.admit_lead(p_lead_id, p_course_id, p_batch_id, p_admitted_at, p_student_ref, p_note, p_section_id);
end
$$;


grant execute on function public.mark_admitted(uuid, uuid, uuid, timestamptz, text, text, uuid) to authenticated;

create or replace function public.guardian_save(p_lead_id uuid, p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    miss text := private.form_missing(public.current_institution_id(), 'guardian', p);
begin
    if miss is not null then
        raise exception 'Please fill in %.', miss using errcode = '22023';
    end if;
    return private.guardian_write(p_lead_id, p_id, p);
end
$$;


create or replace function public.record_payment(p_lead_id uuid, p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    miss text := private.form_missing(public.current_institution_id(), 'payment', p);
begin
    if miss is not null then
        raise exception 'Please fill in %.', miss using errcode = '22023';
    end if;
    return private.payment_write(p_lead_id, p);
end
$$;


create or replace function private.guardian_row(g public.lead_guardians)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', g.id, 'relation', g.relation, 'name', g.name, 'phone', g.phone, 'whatsapp', g.whatsapp,
        'occupation', g.occupation, 'nid', g.nid, 'is_primary', g.is_primary)
$$;


update public.form_layouts set status = 'retired'
where form_key in ('admission', 'guardian', 'payment') and status = 'published'
  and exists (select 1 from jsonb_array_elements(layout -> 'sections') s, jsonb_array_elements(coalesce(s -> 'fields', '[]')) x
              where not x ->> 'key' = any (private.form_builtin_fields(form_key)));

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
        -- own fields belong to the lead forms for now; the record forms take their built-in fields only
        if p_form_key in ('admission', 'guardian', 'payment') and not f ->> 'key' = any (private.form_builtin_fields(p_form_key)) then
            raise exception 'Unknown field: %', f ->> 'key' using errcode = '22023';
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
    tbl text := case p_entity when 'lead' then 'leads' when 'guardian' then 'guardians' when 'student' then 'students'
        when 'payment' then 'fee_payments' when 'referrer' then 'referrers' when 'structure_node' then 'structure_nodes' end;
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
            || 'jsonb_object_keys(t.custom) k where t.institution_id = $1 group by k) s', tbl)
            using inst into counts;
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


drop function private.check_record_custom(uuid, text, jsonb);
drop function private.form_custom_missing(uuid, text, jsonb);
drop function private.form_entity(text);
drop function private.field_column(text);
drop function private.field_table(text);
alter table public.fee_payments drop column custom;
alter table public.lead_guardians drop column custom;
alter table public.leads drop column student_custom;
