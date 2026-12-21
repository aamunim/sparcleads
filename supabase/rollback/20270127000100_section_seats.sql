-- Rollback of 20270127000100_section_seats.sql: sections without a seat limit.

drop trigger if exists leads_3_section_seats on public.leads;
drop function if exists private.leads_section_seats();
drop function if exists public.section_set_seats(uuid, integer);
drop function if exists private.section_taken(uuid);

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

create or replace function public.admission_batches(p_course_id uuid, p_year_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'start_date', b.start_date,
            'class_time', b.class_time, 'status', b.status, 'seat_capacity', b.seat_capacity,
            'taken', private.batch_taken(b.id), 'held', private.batch_held(b.id, null),
            'waiting', (select count(*) from public.waitlist_entries w where w.batch_id = b.id and w.status = 'waiting'),
            'left', case when b.seat_capacity is null then null
                         else greatest(b.seat_capacity - private.batch_taken(b.id) - private.batch_held(b.id, null), 0) end,
            'sections', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name) order by s.sort_order, s.name)
                                  from public.batch_sections s where s.batch_id = b.id and s.is_active), '[]'))
        order by b.start_date nulls last, b.sort_order, b.name)
        from public.batches b
        where b.course_id = p_course_id and b.institution_id = inst and b.is_active
          and (p_year_id is null or b.academic_year_id is null or b.academic_year_id = p_year_id)), '[]');
end
$$;

alter table public.batch_sections drop column if exists seat_capacity;
