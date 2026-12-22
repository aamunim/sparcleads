-- Moving leads off a stage that is switched off or taken off a course (D305).
begin;
create extension if not exists pgtap with schema extensions;
select plan(12);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'owner@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111');
insert into public.courses (id, institution_id, name) values
    ('c0000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'BBA'),
    ('c0000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'CSE');
insert into public.pipeline_stages (id, institution_id, key, name, kind, sort_order) values
    ('57a90000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 's_test', 'Test', 'open', 40),
    ('57a90000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 's_next', 'Next', 'open', 50);
insert into public.leads (id, institution_id, name, phone, stage_id, course_ids, pipeline_course_id) values
    ('1ead0000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Rahim', '01300000161',
     '57a90000-0000-4000-8000-000000000001', '{c0000000-0000-4000-8000-000000000001}', 'c0000000-0000-4000-8000-000000000001'),
    ('1ead0000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'Karim', '01300000162',
     '57a90000-0000-4000-8000-000000000001', '{c0000000-0000-4000-8000-000000000002}', 'c0000000-0000-4000-8000-000000000002');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true)
$$;

select pg_temp.as_user('a');
set local role authenticated;
select throws_ok($$select public.stage_retire('57a90000-0000-4000-8000-000000000001')$$, '42501', null, 'only who manages lists');

select pg_temp.as_user('b');
select throws_ok($$select public.lookup_save('pipeline_stages', '57a90000-0000-4000-8000-000000000001', '{"is_active": false}')$$,
    '55000', '2 leads are in "Test". Move them to another stage first.', 'a stage with leads cannot just be switched off');
select throws_ok($$select public.stage_retire('57a90000-0000-4000-8000-000000000001', null,
    'c0000000-0000-4000-8000-000000000001')$$, '22023', 'Choose where the 1 leads go.', 'a destination is needed');
select is(public.stage_retire('57a90000-0000-4000-8000-000000000001', '57a90000-0000-4000-8000-000000000002',
    'c0000000-0000-4000-8000-000000000001'), 1, 'one course leaves the stage');
reset role;
select is((select stage_id from public.leads where id = '1ead0000-0000-4000-8000-000000000001'),
    '57a90000-0000-4000-8000-000000000002'::uuid, 'its lead moved');
select is((select course_ids from public.pipeline_stages where id = '57a90000-0000-4000-8000-000000000001'),
    '{c0000000-0000-4000-8000-000000000002}'::uuid[], 'the other course keeps it');
set local role authenticated;
select is((select count(*)::int from jsonb_array_elements(public.pipeline_counts()) x
           where x ->> 'stage_id' = '57a90000-0000-4000-8000-000000000001'), 1, 'counts by course');
select throws_ok($$select public.stage_retire('57a90000-0000-4000-8000-000000000001', null,
    'c0000000-0000-4000-8000-000000000002')$$, '22023', null, 'the last course: switch it off instead');
select lives_ok($$select public.stage_use('57a90000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-000000000001')$$,
    'the course comes back');
reset role;
select is((select course_ids from public.pipeline_stages where id = '57a90000-0000-4000-8000-000000000001'),
    null, 'every course again');
set local role authenticated;
select is(public.stage_retire('57a90000-0000-4000-8000-000000000001', '57a90000-0000-4000-8000-000000000002'), 1,
    'switching off moves the rest');
reset role;
select is((select is_active from public.pipeline_stages where id = '57a90000-0000-4000-8000-000000000001'), false, 'and it is off');

select * from finish();
rollback;
