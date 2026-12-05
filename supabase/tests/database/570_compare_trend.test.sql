-- The comparative report's chart data (§4.8.5): per-bucket values for A and B, totals and the weekday × hour calls.
begin;
create extension if not exists pgtap with schema extensions;
select plan(7);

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
set local role authenticated;

-- Kamal: two calls today (one connected), one yesterday
select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000095"}', array['c1000000-0000-4000-8000-000000000001'::uuid]));
select public.log_call(pg_temp.s('l1'), 'connected', null, 60);
select public.log_call(pg_temp.s('l1'), 'no_answer', null, 0);
select public.log_call(pg_temp.s('l1'), 'busy', null, 0);
reset role;
set local session_replication_role = replica;
update public.call_logs set called_at = now() - interval '1 day'
where id = (select id from public.call_logs where lead_id = pg_temp.s('l1') and outcome = 'busy');
set local session_replication_role = origin;
set local role authenticated;

create function pg_temp.t(m text) returns jsonb language sql as $$
    select public.compare_trend(jsonb_build_object('people', jsonb_build_array('c0000000-0000-4000-8000-00000000000c', 'd0000000-0000-4000-8000-00000000000d'),
        'a', jsonb_build_object('from', pg_temp.today() - 1, 'to', pg_temp.today()),
        'b', jsonb_build_object('from', pg_temp.today() - 3, 'to', pg_temp.today() - 2)), m) $$;
grant execute on function pg_temp.t(text) to authenticated;

select pg_temp.as_user('a');
select is(pg_temp.t('calls') -> 'people' -> 0 -> 'a', '[1, 2]'::jsonb, 'Kamal''s calls per day in A');
select is(pg_temp.t('calls') -> 'total' -> 'a', '[1, 2]'::jsonb, 'the total per day');
select is(pg_temp.t('calls') -> 'people' -> 1 -> 'b', '[0, 0]'::jsonb, 'B is aligned by day');
select is((pg_temp.t('calls') ->> 'step')::int, 1, 'days for short periods');
select is((select sum((h ->> 'n')::int) from jsonb_array_elements(pg_temp.t('calls') -> 'hours') h)::int, 3, 'calls by weekday and hour');
select throws_ok($$ select pg_temp.t('nonsense') $$, '22023', null, 'an unknown activity is refused');

select pg_temp.as_user('d');
select throws_ok($$ select pg_temp.t('calls') $$, '42501', null, 'only people who may compare');

select * from finish();
rollback;
