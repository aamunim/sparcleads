-- Institution structure (D287): branch → department → class (course) → section.
-- Branches, courses, batches and sections were already there; this adds departments, puts each class in a branch
-- (or "all branches", null, as every class was before) and optionally a department, lets the owner copy one
-- branch's structure into another, and lets a member be limited to branches or departments (memberships.scope
-- branch_ids / department_ids, next to course_ids). A limit by branch or department is worked out to the classes in
-- it each time, so a class added later counts at once. Nothing changes for an institution that does not use it.

insert into public.terminology_keys (key, group_key, en, en_plural, bn, sort) values
    ('term.department', 'structure', 'Department', 'Departments', 'বিভাগ', 85);

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('structure',
     '{"type": "object", "additionalProperties": false, "properties": {
        "use_departments": {"type": "boolean"},
        "show_batches": {"type": "boolean"},
        "staff_many_branches": {"type": "boolean"}}}',
     '{"use_departments": false, "show_batches": true, "staff_many_branches": true}',
     'Institution structure (D287): departments on or off, the batch level shown or hidden, and whether a member may be limited to more than one branch.',
     'settings.manage');

-- ---------------------------------------------------------------------------
-- Departments
-- ---------------------------------------------------------------------------

create table public.departments (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    branch_id uuid references public.branches (id) on delete cascade,
    level_id uuid references public.institution_levels (id) on delete set null,
    name text not null check (length(btrim(name)) between 1 and 80),
    code text check (code is null or code ~ '^[A-Z0-9-]{1,12}$'),
    is_active boolean not null default true,
    sort_order integer not null default 0,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);
create unique index departments_name_key on public.departments
    (institution_id, coalesce(branch_id, '00000000-0000-0000-0000-000000000000'::uuid), lower(btrim(name)));
create index departments_branch_idx on public.departments (branch_id) where branch_id is not null;

alter table public.departments enable row level security;
create policy departments_select on public.departments for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
revoke all on public.departments from anon, authenticated;
grant select on public.departments to authenticated;

alter table public.courses
    add column branch_id uuid references public.branches (id) on delete set null,
    add column department_id uuid references public.departments (id) on delete set null;
create index courses_branch_idx on public.courses (institution_id, branch_id);
-- the same class name may now be used once per branch and department (Class 6 in Mirpur and in Uttara)
drop index public.courses_name_key;
create unique index courses_name_key on public.courses (institution_id,
    coalesce(branch_id, '00000000-0000-0000-0000-000000000000'::uuid),
    coalesce(department_id, '00000000-0000-0000-0000-000000000000'::uuid), lower(name));
create index courses_department_idx on public.courses (department_id) where department_id is not null;

-- A class in a department is in that department's branch; both stay inside the institution.
create or replace function private.course_place_check()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    d public.departments;
begin
    if new.department_id is not null then
        select * into d from public.departments where id = new.department_id;
        if d.id is null or d.institution_id <> new.institution_id then
            raise exception 'Department not found.' using errcode = '22023';
        end if;
        new.branch_id := d.branch_id;
    end if;
    if new.branch_id is not null
       and not exists (select 1 from public.branches b where b.id = new.branch_id and b.institution_id = new.institution_id) then
        raise exception 'Branch not found.' using errcode = '22023';
    end if;
    return new;
end
$$;
create trigger courses_place_check before insert or update of branch_id, department_id on public.courses
    for each row execute function private.course_place_check();

-- ---------------------------------------------------------------------------
-- Member limits by branch and department
-- ---------------------------------------------------------------------------

-- The classes a scope allows, or null for no limit. course_ids as before; branch_ids add every class of those
-- branches and the classes for all branches; department_ids add the classes of those departments.
create or replace function private.scope_courses(p_institution_id uuid, p_scope jsonb)
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
    select case when coalesce(jsonb_typeof(p_scope -> 'course_ids'), '') <> 'array'
                     and coalesce(jsonb_typeof(p_scope -> 'branch_ids'), '') <> 'array'
                     and coalesce(jsonb_typeof(p_scope -> 'department_ids'), '') <> 'array' then null
           else array(
               select c.id from public.courses c
               where c.institution_id = p_institution_id
                 and ((jsonb_typeof(p_scope -> 'course_ids') = 'array'
                       and c.id::text in (select jsonb_array_elements_text(p_scope -> 'course_ids')))
                   or (jsonb_typeof(p_scope -> 'department_ids') = 'array'
                       and c.department_id::text in (select jsonb_array_elements_text(p_scope -> 'department_ids')))
                   or (jsonb_typeof(p_scope -> 'branch_ids') = 'array'
                       and (c.branch_id is null or c.branch_id::text in (select jsonb_array_elements_text(p_scope -> 'branch_ids'))))))
           end
$$;

-- The courses a person is limited to (memberships.scope), or null for all.
create or replace function private.my_course_scope(p_institution_id uuid)
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
    select private.scope_courses(p_institution_id, m.scope)
    from public.memberships m where m.institution_id = p_institution_id and m.user_id = auth.uid()
$$;

-- Could p_user see a lead with these courses once it is theirs? (course access, §2.16 review)
create or replace function private.user_sees_courses(p_institution_id uuid, p_user uuid, p_course_ids uuid[])
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((
        select case when private.scope_courses(p_institution_id, m.scope) is null then true
                    when cardinality(coalesce(p_course_ids, '{}')) = 0 then private.user_has_permission(p_institution_id, p_user, 'settings.manage')
                    else p_course_ids && private.scope_courses(p_institution_id, m.scope) end
        from public.memberships m where m.institution_id = p_institution_id and m.user_id = p_user and m.status = 'active'), false)
$$;

-- Limit a member to branches and/or departments; both empty = the whole institution. Course limits stay.
create or replace function public.member_scope_save(p_user_id uuid, p_branch_ids uuid[], p_department_ids uuid[])
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    m public.memberships;
    b uuid[] := array(select distinct x from unnest(coalesce(p_branch_ids, '{}')) x where x is not null);
    d uuid[] := array(select distinct x from unnest(coalesce(p_department_ids, '{}')) x where x is not null);
    touched integer;
    v_scope jsonb;
begin
    if not public.can_write() or not public.has_permission('users.manage') then
        raise exception 'Only people who manage users can change where a member works.' using errcode = '42501';
    end if;
    select * into m from public.memberships where institution_id = inst and user_id = p_user_id for update;
    if m.id is null then
        raise exception 'This person is not a member.' using errcode = 'P0002';
    end if;
    if cardinality(b) > 0 and (select count(*) from public.branches where institution_id = inst and id = any (b)) <> cardinality(b) then
        raise exception 'Branch not found.' using errcode = '22023';
    end if;
    if cardinality(d) > 0 and (select count(*) from public.departments where institution_id = inst and id = any (d)) <> cardinality(d) then
        raise exception 'Department not found.' using errcode = '22023';
    end if;
    touched := (select count(distinct x) from (
        select unnest(b) x
        union select branch_id from public.departments where id = any (d) and branch_id is not null) t);
    if touched > 1 and not coalesce((private.setting(inst, 'structure') ->> 'staff_many_branches')::boolean, true) then
        raise exception 'A member works in one branch only. Pick one, or allow more in Structure settings.' using errcode = '22023';
    end if;
    v_scope := coalesce(m.scope, '{}'::jsonb) - 'branch_ids' - 'department_ids';
    if cardinality(b) > 0 then
        v_scope := v_scope || jsonb_build_object('branch_ids', to_jsonb(b));
    end if;
    if cardinality(d) > 0 then
        v_scope := v_scope || jsonb_build_object('department_ids', to_jsonb(d));
    end if;
    if v_scope = '{}'::jsonb then
        v_scope := null;
    end if;
    update public.memberships set scope = v_scope, updated_at = now() where id = m.id;
    perform private.audit(inst, 'member.scope', 'membership', m.id::text, jsonb_build_object('scope', m.scope),
        jsonb_build_object('scope', v_scope));
    return coalesce(v_scope, '{}'::jsonb);
end
$$;

-- ---------------------------------------------------------------------------
-- Reading and changing the structure
-- ---------------------------------------------------------------------------

-- Everything the Structure screen and the pickers need in one answer. Seats and taken add up the class's batches.
create or replace function public.structure_get()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    with inst as (select public.current_institution_id() as id)
    select case when public.is_active_member() then jsonb_build_object(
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
                'batch_name', x.name, 'name', s.name, 'active', s.is_active,
                'taken', (select count(*) from public.leads l where l.admitted_section_id = s.id and l.admitted_at is not null
                          and l.deleted_at is null and l.merged_into is null))
                order by x.sort_order, s.sort_order, lower(s.name))
                from public.batch_sections s join public.batches x on x.id = s.batch_id
                where s.institution_id = (select id from inst)), '[]'::jsonb)) end
$$;

-- A class's batch for sections when the batch level is hidden: its only active batch, made ("Main") if it has none.
create or replace function private.class_batch(p_course public.courses)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_id uuid;
begin
    if (select count(*) from public.batches where course_id = p_course.id and is_active) > 1 then
        raise exception '% has more than one batch. Choose the batch for the section.', p_course.name using errcode = '22023';
    end if;
    select id into v_id from public.batches where course_id = p_course.id and is_active;
    if v_id is null then
        insert into public.batches (institution_id, course_id, name, sort_order)
        values (p_course.institution_id, p_course.id, 'Main', 10)
        on conflict (institution_id, course_id, name) do update set is_active = true
        returning id into v_id;
    end if;
    return v_id;
end
$$;

-- Add or change a department; p_classes adds those classes to it, each with section A.
create or replace function public.department_save(p_id uuid, p_branch_id uuid, p_name text, p_code text default null,
    p_level_id uuid default null, p_active boolean default true, p_classes text[] default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_name text := btrim(coalesce(p_name, ''));
    v_code text := nullif(upper(btrim(coalesce(p_code, ''))), '');
    before public.departments;
    v_id uuid;
    cls text;
    c public.courses;
begin
    if not public.can_write() or not public.has_permission('settings.manage') then
        raise exception 'Only an admin can change the structure.' using errcode = '42501';
    end if;
    if length(v_name) not between 1 and 80 then
        raise exception 'Write the department''s name.' using errcode = '22023';
    end if;
    if v_code is not null and v_code !~ '^[A-Z0-9-]{1,12}$' then
        raise exception 'The code is up to 12 capital letters, digits or "-".' using errcode = '22023';
    end if;
    if p_branch_id is not null and not exists (select 1 from public.branches where id = p_branch_id and institution_id = inst) then
        raise exception 'Branch not found.' using errcode = '22023';
    end if;
    if p_level_id is not null and not exists (select 1 from public.institution_levels where id = p_level_id and institution_id = inst) then
        raise exception 'Level not found.' using errcode = '22023';
    end if;
    begin
        if p_id is null then
            insert into public.departments (institution_id, branch_id, level_id, name, code, sort_order)
            values (inst, p_branch_id, p_level_id, v_name, v_code,
                    coalesce((select max(sort_order) + 10 from public.departments where institution_id = inst
                              and branch_id is not distinct from p_branch_id), 10))
            returning id into v_id;
        else
            select * into before from public.departments where id = p_id and institution_id = inst for update;
            if before.id is null then
                raise exception 'Department not found.' using errcode = 'P0002';
            end if;
            update public.departments set branch_id = p_branch_id, level_id = p_level_id, name = v_name, code = v_code,
                is_active = coalesce(p_active, true), updated_at = now()
            where id = p_id returning id into v_id;
            if before.branch_id is distinct from p_branch_id then
                update public.courses set branch_id = p_branch_id where department_id = v_id;
            end if;
        end if;
    exception when unique_violation then
        raise exception 'This branch already has a department named %.', v_name using errcode = '23505';
    end;
    foreach cls in array coalesce(p_classes, '{}') loop
        cls := btrim(cls);
        continue when cls = '';
        if length(cls) > 80 then
            raise exception 'A class name is at most 80 letters.' using errcode = '22023';
        end if;
        begin
            insert into public.courses (institution_id, name, level_id, department_id, sort_order)
            values (inst, cls, p_level_id, v_id,
                    coalesce((select max(sort_order) + 10 from public.courses where institution_id = inst), 10))
            returning * into c;
        exception when unique_violation then
            raise exception 'This department already has a class named %.', cls using errcode = '23505';
        end;
        insert into public.batch_sections (institution_id, batch_id, name, sort_order)
        values (inst, private.class_batch(c), 'A', 10);
    end loop;
    perform private.audit(inst, case when p_id is null then 'department.add' else 'department.edit' end, 'department', v_id::text,
        case when before.id is null then null else to_jsonb(before) - 'institution_id' end,
        jsonb_build_object('name', v_name, 'code', v_code, 'branch_id', p_branch_id, 'level_id', p_level_id,
                           'active', coalesce(p_active, true), 'classes', to_jsonb(coalesce(p_classes, '{}'))));
    return v_id;
end
$$;

-- Add a class, or rename, move or switch off one. A new class gets section A. Branch is taken from the department.
create or replace function public.class_save(p_id uuid, p_name text, p_branch_id uuid, p_department_id uuid,
    p_active boolean default true)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_name text := btrim(coalesce(p_name, ''));
    d public.departments;
    before public.courses;
    c public.courses;
begin
    if not public.can_write() or not public.has_permission('settings.manage') then
        raise exception 'Only an admin can change the structure.' using errcode = '42501';
    end if;
    if length(v_name) not between 1 and 80 then
        raise exception 'Write the class''s name.' using errcode = '22023';
    end if;
    if p_department_id is not null then
        select * into d from public.departments where id = p_department_id and institution_id = inst;
        if d.id is null then
            raise exception 'Department not found.' using errcode = '22023';
        end if;
    end if;
    begin
    if p_id is null then
        insert into public.courses (institution_id, name, level_id, branch_id, department_id, sort_order)
        values (inst, v_name, d.level_id, p_branch_id, p_department_id,
                coalesce((select max(sort_order) + 10 from public.courses where institution_id = inst), 10))
        returning * into c;
        insert into public.batch_sections (institution_id, batch_id, name, sort_order)
        values (inst, private.class_batch(c), 'A', 10);
    else
        select * into before from public.courses where id = p_id and institution_id = inst for update;
        if before.id is null then
            raise exception 'Class not found.' using errcode = 'P0002';
        end if;
        update public.courses set name = v_name, branch_id = p_branch_id, department_id = p_department_id,
            level_id = coalesce(d.level_id, level_id), is_active = coalesce(p_active, true), updated_at = now()
        where id = p_id returning * into c;
    end if;
    exception when unique_violation then
        raise exception 'A class named % is already there.', v_name using errcode = '23505';
    end;
    perform private.audit(inst, case when p_id is null then 'class.add' else 'class.edit' end, 'course', c.id::text,
        case when before.id is null then null
             else jsonb_build_object('name', before.name, 'branch_id', before.branch_id, 'department_id', before.department_id,
                                     'active', before.is_active) end,
        jsonb_build_object('name', c.name, 'branch_id', c.branch_id, 'department_id', c.department_id, 'active', c.is_active));
    return c.id;
end
$$;

-- Add, rename or switch off a section of a class whose batch level is hidden (its one batch).
create or replace function public.class_section_save(p_id uuid, p_class_id uuid, p_name text, p_active boolean default true)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    c public.courses;
    v_batch uuid;
begin
    if not public.can_write()
       or not (public.has_permission('settings.manage') or public.has_permission('seats.manage')) then
        raise exception 'Only an admin can change sections.' using errcode = '42501';
    end if;
    select * into c from public.courses where id = p_class_id and institution_id = inst;
    if c.id is null then
        raise exception 'Class not found.' using errcode = 'P0002';
    end if;
    if p_id is null then
        v_batch := private.class_batch(c);
    else
        select s.batch_id into v_batch from public.batch_sections s join public.batches x on x.id = s.batch_id
        where s.id = p_id and x.course_id = c.id and s.institution_id = inst;
        if v_batch is null then
            raise exception 'Section not found.' using errcode = 'P0002';
        end if;
    end if;
    return public.batch_section_save(p_id, v_batch, p_name, p_active);
end
$$;

-- Copy one branch's departments, classes, batches and sections into another; what the other already has by the
-- same name is kept and only filled in. Seats and fees come along when asked. Leads and students never do.
-- p_preview counts what would be added and changes nothing.
create or replace function public.structure_copy(p_from_branch uuid, p_to_branch uuid, p_seats boolean default false,
    p_fees boolean default true, p_preview boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    n_dept integer := 0;
    n_class integer := 0;
    n_batch integer := 0;
    n_section integer := 0;
    n_fee integer := 0;
    d record;
    c record;
    x record;
    s record;
    f record;
    to_dept uuid;
    to_class uuid;
    to_batch uuid;
    class_new boolean;
begin
    if not public.can_write() or not public.has_permission('settings.manage') then
        raise exception 'Only an admin can change the structure.' using errcode = '42501';
    end if;
    if p_from_branch is null or p_to_branch is null or p_from_branch = p_to_branch then
        raise exception 'Choose two different branches.' using errcode = '22023';
    end if;
    if (select count(*) from public.branches where institution_id = inst and id in (p_from_branch, p_to_branch)) <> 2 then
        raise exception 'Branch not found.' using errcode = '22023';
    end if;
    begin
        -- departments of the branch, then classes in them or straight in the branch
        for c in
            select co.*, de.name as dept_name, de.code as dept_code, de.level_id as dept_level, de.sort_order as dept_sort
            from public.courses co left join public.departments de on de.id = co.department_id
            where co.institution_id = inst and co.branch_id = p_from_branch and co.is_active
            order by de.sort_order nulls first, co.sort_order
        loop
            to_dept := null;
            if c.department_id is not null then
                select id into to_dept from public.departments
                where institution_id = inst and branch_id = p_to_branch and lower(btrim(name)) = lower(btrim(c.dept_name));
                if to_dept is null then
                    insert into public.departments (institution_id, branch_id, level_id, name, code, sort_order)
                    values (inst, p_to_branch, c.dept_level, c.dept_name, c.dept_code, c.dept_sort)
                    returning id into to_dept;
                    n_dept := n_dept + 1;
                end if;
            end if;
            select id into to_class from public.courses
            where institution_id = inst and branch_id = p_to_branch and department_id is not distinct from to_dept
              and lower(btrim(name)) = lower(btrim(c.name))
            order by is_active desc limit 1;
            class_new := to_class is null;
            if class_new then
                insert into public.courses (institution_id, name, name_bn, short_code, category, duration, description,
                    level_id, branch_id, department_id, sort_order)
                values (inst, c.name, c.name_bn, c.short_code, c.category, c.duration, c.description, c.level_id,
                    p_to_branch, to_dept, c.sort_order)
                returning id into to_class;
                n_class := n_class + 1;
            end if;
            for x in select * from public.batches where course_id = c.id and is_active order by sort_order loop
                select id into to_batch from public.batches where course_id = to_class and name = x.name;
                if to_batch is null then
                    insert into public.batches (institution_id, course_id, name, start_date, class_time, seat_capacity, sort_order)
                    values (inst, to_class, x.name, x.start_date, x.class_time,
                            case when coalesce(p_seats, false) then x.seat_capacity end, x.sort_order)
                    returning id into to_batch;
                    n_batch := n_batch + 1;
                end if;
                for s in select * from public.batch_sections where batch_id = x.id and is_active order by sort_order loop
                    if not exists (select 1 from public.batch_sections where batch_id = to_batch
                                   and lower(btrim(name)) = lower(btrim(s.name))) then
                        insert into public.batch_sections (institution_id, batch_id, name, sort_order)
                        values (inst, to_batch, s.name, s.sort_order);
                        n_section := n_section + 1;
                    end if;
                end loop;
            end loop;
            if coalesce(p_fees, false) then
                for f in select * from public.course_fees where course_id = c.id and is_active order by sort_order loop
                    if not exists (select 1 from public.course_fees where course_id = to_class
                                   and lower(btrim(name)) = lower(btrim(f.name))) then
                        insert into public.course_fees (institution_id, course_id, name, amount, sort_order)
                        values (inst, to_class, f.name, f.amount, f.sort_order);
                        n_fee := n_fee + 1;
                    end if;
                end loop;
            end if;
        end loop;
        if coalesce(p_preview, true) then
            raise exception using errcode = 'P0099', message = 'preview';
        end if;
    exception when sqlstate 'P0099' then
        null; -- a preview: every insert above is undone, the counts stay
    end;
    if not coalesce(p_preview, true) then
        perform private.audit(inst, 'structure.copy', 'branch', p_to_branch::text, null,
            jsonb_build_object('from', p_from_branch, 'departments', n_dept, 'classes', n_class, 'batches', n_batch,
                               'sections', n_section, 'fees', n_fee, 'seats', coalesce(p_seats, false)));
    end if;
    return jsonb_build_object('preview', coalesce(p_preview, true), 'departments', n_dept, 'classes', n_class,
        'batches', n_batch, 'sections', n_section, 'fees', n_fee);
end
$$;

revoke execute on function private.course_place_check(), private.scope_courses(uuid, jsonb),
    private.class_batch(public.courses) from public, anon, authenticated;
revoke execute on function public.structure_get(), public.member_scope_save(uuid, uuid[], uuid[]),
    public.department_save(uuid, uuid, text, text, uuid, boolean, text[]), public.class_save(uuid, text, uuid, uuid, boolean),
    public.class_section_save(uuid, uuid, text, boolean), public.structure_copy(uuid, uuid, boolean, boolean, boolean)
    from public, anon;
grant execute on function public.structure_get(), public.member_scope_save(uuid, uuid[], uuid[]),
    public.department_save(uuid, uuid, text, text, uuid, boolean, text[]), public.class_save(uuid, text, uuid, uuid, boolean),
    public.class_section_save(uuid, uuid, text, boolean), public.structure_copy(uuid, uuid, boolean, boolean, boolean)
    to authenticated;
