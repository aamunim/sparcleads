-- Scheduled reports (§4.7): saving, who may get them, and the hourly send worked out as each person.
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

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
    ('c1000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'B.Ed');
set local role authenticated;

-- Kamal adds two leads; Dipu adds one
select pg_temp.as_user('c');
select public.create_lead('{"name": "Rahim", "phone": "01300000096"}', array['c1000000-0000-4000-8000-000000000001'::uuid]);
select public.create_lead('{"name": "Karim", "phone": "01300000097"}', array['c1000000-0000-4000-8000-000000000001'::uuid]);
select pg_temp.as_user('d');
select public.create_lead('{"name": "Salma", "phone": "01300000098"}', array['c1000000-0000-4000-8000-000000000001'::uuid]);

-- Asha saves a report and schedules it daily at this hour for herself and Dipu
select pg_temp.as_user('a');
insert into k values ('r', public.builder_save(null, 'Leads by course', '{"source": "leads", "measure": "count", "group_by": ["course"], "period": "today"}', true));
insert into k values ('s', public.report_schedule_save(null, jsonb_build_object('report_id', pg_temp.s('r'), 'frequency', 'daily',
    'hour', extract(hour from now() at time zone 'Asia/Dhaka')::int,
    'recipients', jsonb_build_array('a0000000-0000-4000-8000-00000000000a', 'd0000000-0000-4000-8000-00000000000d', '99999999-0000-4000-8000-000000000009'))));
select is(jsonb_array_length(public.report_schedules_list(pg_temp.s('r')) -> 0 -> 'recipients'), 2, 'only members are kept');
select throws_ok($$ select public.report_schedule_save(null, jsonb_build_object('report_id', pg_temp.s('r'), 'frequency', 'weekly', 'hour', 9,
    'recipients', jsonb_build_array('a0000000-0000-4000-8000-00000000000a'))) $$, '22023', null, 'weekly needs a weekday');

-- a counsellor may schedule only for themselves
select pg_temp.as_user('d');
insert into k values ('rd', public.builder_save(null, 'Mine', '{"source": "leads"}', false));
select lives_ok($$ select public.report_schedule_save(null, jsonb_build_object('report_id', pg_temp.s('rd'), 'frequency', 'daily', 'hour', 21,
    'recipients', jsonb_build_array('d0000000-0000-4000-8000-00000000000d'))) $$, 'to myself');
select throws_ok($$ select public.report_schedule_save(null, jsonb_build_object('report_id', pg_temp.s('rd'), 'frequency', 'daily', 'hour', 21,
    'recipients', jsonb_build_array('a0000000-0000-4000-8000-00000000000a'))) $$, '42501', null, 'not to others');

-- the hourly send: each person gets their own view
reset role;
select private.report_schedule_tick();
select alike((select body from public.notifications where user_id = 'a0000000-0000-4000-8000-00000000000a' and kind = 'report'),
    '% 3 · B.Ed 3', 'the owner sees all three leads');
-- (Dipu's own 21:00 schedule also fires when the test runs between 21:00 and 22:00 Dhaka time)
select alike((select body from public.notifications where user_id = 'd0000000-0000-4000-8000-00000000000d' and kind = 'report'
        and data ->> 'report_id' = pg_temp.s('r')::text),
    '% 1 · B.Ed 1', 'Dipu sees only his lead');
select is((select data ->> 'report_id' from public.notifications where user_id = 'a0000000-0000-4000-8000-00000000000a' and kind = 'report'),
    pg_temp.s('r')::text, 'a tap opens the report');
select private.report_schedule_tick();
select is((select count(*)::int from public.notifications where kind = 'report' and data ->> 'report_id' = pg_temp.s('r')::text), 2,
    'sent once a day');
select is((select count(*)::int from public.session_context where user_id = 'd0000000-0000-4000-8000-00000000000d'
    and session_id <> '5e550000-0000-4000-8000-00000000000d'), 0, 'no session is left behind');

select * from finish();
rollback;
