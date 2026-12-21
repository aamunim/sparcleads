-- Institution structure (D287): departments with their classes and section A, classes follow their department's
-- branch, copying a branch (preview changes nothing, filling in keeps what is there), and member limits by
-- branch or department worked out to classes.
begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('e0000000-0000-4000-8000-00000000000e', 'emon@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'e0000000-0000-4000-8000-00000000000e', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000e', 'e0000000-0000-4000-8000-00000000000e', '11111111-1111-4111-8111-111111111111');
insert into public.branches (id, institution_id, name, code) values
    ('bbbbbbbb-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Mirpur', 'MIR'),
    ('bbbbbbbb-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'Uttara', 'UTT');
-- a class from before: for all branches
insert into public.courses (id, institution_id, name) values
    ('cccccccc-0000-4000-8000-0000000000ee', '11111111-1111-4111-8111-111111111111', 'Spoken English');

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;

select pg_temp.as_user('a');
set local role authenticated;

select is(public.structure_get() -> 'settings' ->> 'use_departments', 'false', 'departments are off until switched on');

insert into k values ('bangla', public.department_save(null, 'bbbbbbbb-0000-4000-8000-000000000001', 'বাংলা ভার্সন', 'bv',
    null, true, array['ক্লাস ৬', 'ক্লাস ৭']));
insert into k select 'c6', id from public.courses where name = 'ক্লাস ৬';
select is((select count(*)::int from public.courses where department_id = pg_temp.s('bangla')), 2, 'a department brings its classes');
select is((select code from public.departments where id = pg_temp.s('bangla')), 'BV', 'the code is kept in capitals');
select is((select count(*)::int from public.batch_sections s join public.batches b on b.id = s.batch_id
           where b.course_id in (select id from public.courses where department_id = pg_temp.s('bangla')) and s.name = 'A'),
    2, 'each new class gets section A');
select is((select branch_id::text from public.courses where id = pg_temp.s('c6')), 'bbbbbbbb-0000-4000-8000-000000000001',
    'a class is in its department''s branch');
select throws_ok($$select public.department_save(null, 'bbbbbbbb-0000-4000-8000-000000000001', 'বাংলা ভার্সন')$$,
    '23505', null, 'one name per branch');

insert into k values ('c8', public.class_save(null, 'ক্লাস ৮', null, pg_temp.s('bangla')));
select is((select branch_id::text from public.courses where id = pg_temp.s('c8')), 'bbbbbbbb-0000-4000-8000-000000000001',
    'a class added to a department takes its branch');
select lives_ok($$select public.class_section_save(null, pg_temp.s('c6'), 'B')$$, 'a section is added without picking a batch');
select is((select string_agg(s.name, ',' order by s.name) from public.batch_sections s join public.batches b on b.id = s.batch_id
           where b.course_id = pg_temp.s('c6')), 'A,B', 'the class now has sections A and B');

select is(public.structure_copy('bbbbbbbb-0000-4000-8000-000000000001', 'bbbbbbbb-0000-4000-8000-000000000002', false, true, true),
    '{"preview": true, "departments": 1, "classes": 3, "batches": 3, "sections": 4, "fees": 0}'::jsonb, 'the preview counts');
select is((select count(*)::int from public.courses where branch_id = 'bbbbbbbb-0000-4000-8000-000000000002'), 0,
    'and changes nothing');
select is(public.structure_copy('bbbbbbbb-0000-4000-8000-000000000001', 'bbbbbbbb-0000-4000-8000-000000000002', false, true, false)
    ->> 'classes', '3', 'copying adds the classes');
select is((select count(*)::int from public.departments where branch_id = 'bbbbbbbb-0000-4000-8000-000000000002'
           and name = 'বাংলা ভার্সন'), 1, 'and the department, in the other branch');
select is(public.structure_copy('bbbbbbbb-0000-4000-8000-000000000001', 'bbbbbbbb-0000-4000-8000-000000000002', false, true, false)
    ->> 'classes', '0', 'copying again adds nothing');
insert into k select 'u6', id from public.courses where name = 'ক্লাস ৬' and branch_id = 'bbbbbbbb-0000-4000-8000-000000000002';

-- limits
select is(public.member_scope_save('e0000000-0000-4000-8000-00000000000e', array['bbbbbbbb-0000-4000-8000-000000000002']::uuid[], null),
    '{"branch_ids": ["bbbbbbbb-0000-4000-8000-000000000002"]}'::jsonb, 'a member is limited to a branch');
reset role;
select ok(private.user_sees_courses('11111111-1111-4111-8111-111111111111', 'e0000000-0000-4000-8000-00000000000e',
    array[pg_temp.s('u6')]), 'they see the branch''s classes');
select ok(not private.user_sees_courses('11111111-1111-4111-8111-111111111111', 'e0000000-0000-4000-8000-00000000000e',
    array[pg_temp.s('c6')]), 'not another branch''s');
select ok(private.user_sees_courses('11111111-1111-4111-8111-111111111111', 'e0000000-0000-4000-8000-00000000000e',
    array['cccccccc-0000-4000-8000-0000000000ee']::uuid[]), 'and the classes for all branches');
set local role authenticated;
select lives_ok($$select public.member_scope_save('e0000000-0000-4000-8000-00000000000e', null, array[pg_temp.s('bangla')])$$,
    'a member is limited to a department');
reset role;
select is(array(select x::text from unnest(private.scope_courses('11111111-1111-4111-8111-111111111111',
        (select scope from public.memberships where user_id = 'e0000000-0000-4000-8000-00000000000e'))) x order by 1),
    array(select id::text from public.courses where department_id = pg_temp.s('bangla') order by 1),
    'a department limit is its classes only');
select is(private.scope_courses('11111111-1111-4111-8111-111111111111', '{"course_ids": ["cccccccc-0000-4000-8000-0000000000ee"]}'),
    array['cccccccc-0000-4000-8000-0000000000ee']::uuid[], 'a class limit works as before');
set local role authenticated;
select lives_ok($$select public.set_setting('structure', '{"use_departments": true, "show_batches": false, "staff_many_branches": false}', 0)$$,
    'the structure settings are saved');
select throws_ok($$select public.member_scope_save('e0000000-0000-4000-8000-00000000000e',
    array['bbbbbbbb-0000-4000-8000-000000000001', 'bbbbbbbb-0000-4000-8000-000000000002']::uuid[], null)$$,
    '22023', null, 'one branch only when the institution says so');

select pg_temp.as_user('e');
select throws_ok($$select public.department_save(null, null, 'Science')$$, '42501', null, 'a counsellor cannot change the structure');

select * from finish();
rollback;
