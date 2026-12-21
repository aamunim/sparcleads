-- Rollback for 20270121000100_structure.sql. Member limits go back to classes only (course_ids); branch and
-- department limits are taken off memberships.scope. Departments go, and classes lose their branch and department
-- (they are for all branches again). Classes, batches and sections the structure tools added stay.

-- The courses a person is limited to (memberships.scope.course_ids), or null for all.
create or replace function private.my_course_scope(p_institution_id uuid)
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
    select case when jsonb_typeof(m.scope -> 'course_ids') = 'array'
                then array(select jsonb_array_elements_text(m.scope -> 'course_ids'))::uuid[] end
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
        select case when jsonb_typeof(m.scope -> 'course_ids') <> 'array' or m.scope -> 'course_ids' is null then true
                    when cardinality(coalesce(p_course_ids, '{}')) = 0 then private.user_has_permission(p_institution_id, p_user, 'settings.manage')
                    else p_course_ids && array(select jsonb_array_elements_text(m.scope -> 'course_ids'))::uuid[] end
        from public.memberships m where m.institution_id = p_institution_id and m.user_id = p_user and m.status = 'active'), false)
$$;

update public.memberships set scope = nullif(scope - 'branch_ids' - 'department_ids', '{}'::jsonb)
where scope ? 'branch_ids' or scope ? 'department_ids';

drop function public.structure_copy(uuid, uuid, boolean, boolean, boolean);
drop function public.class_section_save(uuid, uuid, text, boolean);
drop function public.class_save(uuid, text, uuid, uuid, boolean);
drop function public.department_save(uuid, uuid, text, text, uuid, boolean, text[]);
drop function private.class_batch(public.courses);
drop function public.structure_get();
drop function public.member_scope_save(uuid, uuid[], uuid[]);
drop function private.scope_courses(uuid, jsonb);

drop trigger courses_place_check on public.courses;
drop function private.course_place_check();
-- one name per institution again: a name used in several branches gets the branch's code (or name) added
update public.courses c set name = left(c.name || ' · ' || coalesce(b.code, b.name), 80)
from public.branches b
where b.id = c.branch_id
  and exists (select 1 from public.courses o where o.institution_id = c.institution_id and lower(o.name) = lower(c.name)
              and o.id <> c.id and o.branch_id is distinct from c.branch_id);
drop index public.courses_name_key;
alter table public.courses drop column department_id, drop column branch_id;
create unique index courses_name_key on public.courses (institution_id, lower(name));
drop table public.departments;

delete from public.app_settings where key = 'structure';
delete from public.setting_definitions where key = 'structure';
delete from public.terminology_keys where key = 'term.department';
