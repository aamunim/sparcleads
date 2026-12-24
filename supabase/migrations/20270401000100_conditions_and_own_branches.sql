-- Several conditions on an own field, and forms that offer only the branches a member works in (D388, D389).

-- {"key": k, "values": [..]} as before, and with more than one: "match" (all, or any) and "more", a list of the others.
-- An app from before this reads the first one.
create function private.condition_parts(p_show_if jsonb)
returns jsonb
language sql
immutable
set search_path = ''
as $$
    select jsonb_build_array(p_show_if - 'more' - 'match')
        || case when jsonb_typeof(p_show_if -> 'more') = 'array' then p_show_if -> 'more' else '[]' end
$$;

create function private.condition_holds(p_part jsonb, p_values jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
    select case
        when jsonb_typeof(p_values -> (p_part ->> 'key')) = 'array' then exists (
            select 1 from jsonb_array_elements_text(p_values -> (p_part ->> 'key')) v
            where v in (select jsonb_array_elements_text(p_part -> 'values')))
        when jsonb_typeof(p_values -> (p_part ->> 'key')) in ('string', 'boolean', 'number') then
            (p_values -> (p_part ->> 'key')) #>> '{}' in (select jsonb_array_elements_text(p_part -> 'values'))
        else false
    end
$$;

create or replace function private.form_shows(p_show_if jsonb, p_values jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
    select case
        when p_show_if is null or jsonb_typeof(p_show_if) <> 'object' then true
        else (select case when p_show_if ->> 'match' = 'any' then bool_or(private.condition_holds(x, p_values))
                          else bool_and(private.condition_holds(x, p_values)) end
              from jsonb_array_elements(private.condition_parts(p_show_if)) x)
    end
$$;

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
        if jsonb_typeof(c) <> 'object' or coalesce(c ->> 'match', 'all') not in ('all', 'any')
           or coalesce(jsonb_typeof(c -> 'more'), 'array') <> 'array'
           or jsonb_array_length(private.condition_parts(c)) > 5 then
            raise exception 'A field takes 1 to 5 conditions, all or any of them: %', f ->> 'key' using errcode = '22023';
        end if;
        if (select count(*) <> count(distinct x ->> 'key') from jsonb_array_elements(private.condition_parts(c)) x) then
            raise exception 'Use a field once in the conditions of %', f ->> 'key' using errcode = '22023';
        end if;
        for c in select x from jsonb_array_elements(private.condition_parts(c)) x loop
            if jsonb_typeof(c) <> 'object' or coalesce(c ->> 'match', 'all') not in ('all', 'any')
           or coalesce(jsonb_typeof(c -> 'more'), 'array') <> 'array'
           or jsonb_array_length(private.condition_parts(c)) > 5 then
            raise exception 'A field takes 1 to 5 conditions, all or any of them: %', f ->> 'key' using errcode = '22023';
        end if;
        if (select count(*) <> count(distinct x ->> 'key') from jsonb_array_elements(private.condition_parts(c)) x) then
            raise exception 'Use a field once in the conditions of %', f ->> 'key' using errcode = '22023';
        end if;
        for c in select x from jsonb_array_elements(private.condition_parts(c)) x loop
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
                if c ->> 'key' = any (private.form_condition_fields(p_form_key)) then
                    perform private.check_condition_values(p_institution_id, c ->> 'key',
                        array(select jsonb_array_elements_text(c -> 'values')));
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
        end loop;
    end loop;
end
$$;

-- The branches the signed-in member works in; null when there is no limit.
create function public.my_branches()
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
    select private.scope_branches(m.scope) from public.memberships m
    where m.institution_id = public.current_institution_id() and m.user_id = auth.uid() and m.role_key <> 'owner'
$$;
revoke execute on function public.my_branches() from public, anon;
grant execute on function public.my_branches() to authenticated;

create or replace function public.structure_get()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    with inst as (select public.current_institution_id() as id)
    select case when public.is_active_member() then jsonb_build_object(
        'mine', to_jsonb(public.my_branches()),
        'mine', to_jsonb(public.my_branches()),
        'settings', private.setting((select id from inst), 'structure'),
        'branches', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'code', b.code, 'active', b.is_active)
                order by b.is_active desc, lower(b.name)) from public.branches b where b.institution_id = (select id from inst)), '[]'::jsonb),
        'departments', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'branch_id', d.branch_id, 'level_id', d.level_id,
                'name', d.name, 'code', d.code, 'active', d.is_active, 'sort', d.sort_order) order by d.sort_order, lower(d.name))
                from public.departments d where d.institution_id = (select id from inst)), '[]'::jsonb),
        'classes', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'name_bn', c.name_bn,
                'branch_id', c.branch_id, 'department_id', c.department_id, 'level_id', c.level_id, 'active', c.is_active,
                'sort', c.sort_order,
                'batches', (select count(*) from public.batches x where x.course_id = c.id and x.is_active),
                'seats', (select sum(x.seat_capacity) from public.batches x where x.course_id = c.id and x.is_active),
                'taken', (select count(*) from public.leads l where l.institution_id = c.institution_id
                          and l.admitted_batch_id in (select x.id from public.batches x where x.course_id = c.id)
                          and l.admitted_at is not null and l.deleted_at is null and l.merged_into is null))
                order by c.sort_order, lower(c.name))
                from public.courses c where c.institution_id = (select id from inst)), '[]'::jsonb),
        'sections', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'class_id', x.course_id, 'batch_id', s.batch_id,
                'batch_name', x.name, 'name', s.name, 'active', s.is_active, 'seats', s.seat_capacity,
                'taken', private.section_taken(s.id))
                order by x.sort_order, s.sort_order, lower(s.name))
                from public.batch_sections s join public.batches x on x.id = s.batch_id
                where s.institution_id = (select id from inst)), '[]'::jsonb)) end
$$;

create or replace function public.admission_form(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    cfg jsonb;
    st jsonb;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or l.deleted_at is not null or l.merged_into is not null
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    cfg := coalesce(private.setting(inst, 'admission'), '{}');
    st := coalesce(private.setting(inst, 'structure'), '{}');
    return jsonb_build_object(
        'can_mark', public.can_mark_admitted() and public.can_edit_lead(inst, l.assigned_to),
        'batch_required', coalesce((cfg ->> 'batch_required')::boolean, false),
        'allow_overbooking', coalesce((cfg ->> 'allow_overbooking')::boolean, false),
        'id_mode', coalesce(cfg -> 'student_id' ->> 'mode', 'auto'),
        'papers_on_admit', coalesce(cfg ->> 'papers_on_admit', 'warn'),
        'kept_ref', l.student_ref,
        'branch_id', l.branch_id,
        'show_batches', coalesce((st ->> 'show_batches')::boolean, true),
        -- with two or more branches the sheet offers the lead's branch's classes first (D290)
        -- a member of some branches is offered those only (D389)
        -- with departments on, the sheet asks for one between the branch and the class (D293)
        'departments', case when coalesce((st ->> 'use_departments')::boolean, false) then
            (select jsonb_agg(jsonb_build_object('id', d.id, 'name', d.name, 'branch_id', d.branch_id) order by d.sort_order, d.name)
             from public.departments d where d.institution_id = inst and d.is_active
               and private.user_sees_branch(inst, auth.uid(), d.branch_id)) end,
        'branches', (select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name) order by b.name)
                     from public.branches b where b.institution_id = inst and b.is_active
                       and private.user_sees_branch(inst, auth.uid(), b.id)
                     having count(*) > 1),
        'year', (select jsonb_build_object('id', y.id, 'name', y.name, 'status', y.status)
                 from public.academic_years y where y.id = l.academic_year_id),
        'courses', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'name_bn', c.name_bn,
                        'short_code', c.short_code, 'branch_id', c.branch_id,
                        'department_id', c.department_id, 'interested', c.id = any (l.course_ids))
                    order by (c.id = any (l.course_ids)) desc, c.sort_order, c.name)
                from public.courses c where c.institution_id = inst and c.is_active
                  and private.user_sees_branch(inst, auth.uid(), c.branch_id)), '[]'));
end
$$;
