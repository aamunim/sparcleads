-- Report filters by course, source and branch (§4.8.1 4), in the report and its drill-down.
begin;
create extension if not exists pgtap with schema extensions;
select plan(8);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'bina@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'dipu@test.invalid');
insert into public.profiles (id, full_name) values
    ('a0000000-0000-4000-8000-00000000000a', 'Asha'), ('b0000000-0000-4000-8000-00000000000b', 'Bina'),
    ('c0000000-0000-4000-8000-00000000000c', 'Kamal'), ('d0000000-0000-4000-8000-00000000000d', 'Dipu')
on conflict (id) do update set full_name = excluded.full_name;
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
-- Bina leads a team of Kamal; Dipu is on no team
insert into public.memberships (institution_id, user_id, role_key, team_lead_id) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner', null),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'team_leader', null),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor', 'b0000000-0000-4000-8000-00000000000b'),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor', null);
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000d', 'd0000000-0000-4000-8000-00000000000d', '11111111-1111-4111-8111-111111111111');

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create function pg_temp.today() returns date language sql as $$ select (now() at time zone 'Asia/Dhaka')::date $$;
grant execute on function pg_temp.today() to authenticated;
create function pg_temp.person(p jsonb, u text) returns jsonb language sql as $$
    select e from jsonb_array_elements(p -> 'people') e where e ->> 'user_id' = u $$;
grant execute on function pg_temp.person(jsonb, text) to authenticated;
set local role authenticated;


reset role;
insert into public.courses (id, institution_id, name) values
    ('c1000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'B.Ed'),
    ('c1000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'M.Ed');
insert into public.branches (id, institution_id, name) values
    ('b1000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Uttara');
set local role authenticated;

-- Kamal: a B.Ed lead with 2 calls and an M.Ed lead with 1 call
select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000087"}', array['c1000000-0000-4000-8000-000000000001'::uuid]));
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01300000088"}', array['c1000000-0000-4000-8000-000000000002'::uuid]));
select public.log_call(pg_temp.s('l1'), 'connected', null, 300);
select public.log_call(pg_temp.s('l1'), 'no_answer', null, 0);
select public.log_call(pg_temp.s('l2'), 'no_answer', null, 0);
reset role;
update public.leads set branch_id = 'b1000000-0000-4000-8000-000000000001' where id = pg_temp.s('l2');
set local role authenticated;

create function pg_temp.kamal(f jsonb) returns jsonb language sql as $$
    select e from jsonb_array_elements(public.compare_report(jsonb_build_object('people', jsonb_build_array('c0000000-0000-4000-8000-00000000000c'),
        'metrics', jsonb_build_array('calls', 'leads_added', 'app_sec'), 'filters', f,
        'a', jsonb_build_object('from', pg_temp.today(), 'to', pg_temp.today()),
        'b', jsonb_build_object('from', pg_temp.today() - 1, 'to', pg_temp.today() - 1))) -> 'rows') e $$;
grant execute on function pg_temp.kamal(jsonb) to authenticated;

select pg_temp.as_user('a');
select is((pg_temp.kamal('{}') -> 'a' ->> 'calls')::int, 3, 'no filter: all his calls');
select is((pg_temp.kamal('{"course_ids": ["c1000000-0000-4000-8000-000000000001"]}') -> 'a' ->> 'calls')::int, 2, 'B.Ed only');
select is((pg_temp.kamal('{"course_ids": ["c1000000-0000-4000-8000-000000000001"]}') -> 'a' ->> 'leads_added')::int, 1, 'B.Ed leads added');
select is((pg_temp.kamal('{"branch_ids": ["b1000000-0000-4000-8000-000000000001"]}') -> 'a' ->> 'calls')::int, 1, 'Uttara branch only');
select is((pg_temp.kamal('{"course_ids": ["99999999-0000-4000-8000-000000000001"]}') -> 'a' ->> 'calls')::int, 3,
    'an id from elsewhere is dropped, not applied');
select is(public.compare_report(jsonb_build_object('people', jsonb_build_array('c0000000-0000-4000-8000-00000000000c'),
        'metrics', jsonb_build_array('calls', 'app_sec'), 'filters', '{"course_ids": ["c1000000-0000-4000-8000-000000000001"]}'::jsonb,
        'a', jsonb_build_object('from', pg_temp.today(), 'to', pg_temp.today()),
        'b', jsonb_build_object('from', pg_temp.today() - 1, 'to', pg_temp.today() - 1))) -> 'unfiltered', '["app_sec"]'::jsonb,
    'app time is told as not filtered');

-- the drill-down uses the same filters, so it adds up
select is((public.compare_drilldown('c0000000-0000-4000-8000-00000000000c', 'calls', pg_temp.today(), pg_temp.today(), 0,
    '{"course_ids": ["c1000000-0000-4000-8000-000000000001"]}') ->> 'count')::int, 2, 'drill-down matches the filtered number');
select is((public.compare_drilldown('c0000000-0000-4000-8000-00000000000c', 'calls', pg_temp.today(), pg_temp.today()) ->> 'count')::int, 3,
    'without filters as before');

select * from finish();
rollback;
