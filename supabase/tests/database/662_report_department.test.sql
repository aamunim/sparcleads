-- Department in reports (D296): the Report Builder groups and filters by a row's class department.
begin;
create extension if not exists pgtap with schema extensions;
select plan(5);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
insert into public.departments (id, institution_id, name) values
    ('de000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Bangla version');
insert into public.courses (id, institution_id, name, department_id) values
    ('cccccccc-0000-4000-8000-000000000006', '11111111-1111-4111-8111-111111111111', 'Class Six', 'de000000-0000-4000-8000-000000000001'),
    ('cccccccc-0000-4000-8000-000000000007', '11111111-1111-4111-8111-111111111111', 'Spoken English', null);

select set_config('request.jwt.claims', '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
select public.create_lead('{"name": "Ayaan", "phone": "01300000081"}', array['cccccccc-0000-4000-8000-000000000006'::uuid]);
select public.create_lead('{"name": "Borna", "phone": "01300000082"}', array['cccccccc-0000-4000-8000-000000000006'::uuid]);
select public.create_lead('{"name": "Chandni", "phone": "01300000083"}', array['cccccccc-0000-4000-8000-000000000007'::uuid]);
reset role;
create function pg_temp.rep(p_group jsonb, p_filters jsonb) returns jsonb language sql as $$
    select public.builder_report(jsonb_build_object('source', 'leads', 'measure', 'count', 'group_by', p_group,
        'from', current_date - 1, 'to', current_date + 1, 'filters', p_filters)) $$;
grant execute on function pg_temp.rep(jsonb, jsonb) to authenticated;
set local role authenticated;

select is((select jsonb_agg(jsonb_build_array(r -> 'l1' ->> 'name', (r ->> 'n')::int) order by r ->> 'k1' nulls last)
    from jsonb_array_elements(pg_temp.rep('["department"]', '{}') -> 'rows') r),
    '[["Bangla version", 2], ["—", 1]]'::jsonb, 'grouped by department; a class without one goes under —');
select is((pg_temp.rep('[]', '{"department_ids": ["de000000-0000-4000-8000-000000000001"]}') -> 'total' ->> 'n')::int, 2,
    'a department filter keeps its classes'' rows');
select is(pg_temp.rep('[]', '{"department_ids": ["de000000-0000-4000-8000-000000000001", "nope"]}') -> 'filters' -> 'department_ids',
    '["de000000-0000-4000-8000-000000000001"]'::jsonb, 'the result names the departments it used');
select is((select count(*)::int from jsonb_array_elements(pg_temp.rep('["department", "course"]', '{}') -> 'rows')), 2,
    'department with a second grouping');
select is((pg_temp.rep('["course"]', '{}') -> 'total' ->> 'n')::int, 3, 'without a department filter every row counts');

select * from finish();
rollback;
