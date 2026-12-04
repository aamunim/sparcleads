-- The comparative report (§4.8) and saved reports.
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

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


-- Kamal: 2 calls (one talked 5 min), a lead added; Dipu: one call

-- Today: Kamal 2 calls (one talked 5 min) and a lead; Dipu one call and a lead. Yesterday (B): nothing.
select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000087"}', '{}'));
select public.log_call(pg_temp.s('l1'), 'connected', null, 300);
select public.log_call(pg_temp.s('l1'), 'no_answer', null, 0);
select pg_temp.as_user('d');
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01300000088"}', '{}'));
select public.log_call(pg_temp.s('l2'), 'no_answer', null, 0);

create function pg_temp.cfg(people text[], groups jsonb default '[]', metrics text[] default array['calls', 'talk_sec', 'fees', 'avg_call_sec'])
returns jsonb language sql as $$
    select jsonb_build_object('people', to_jsonb(people), 'groups', groups, 'metrics', to_jsonb(metrics),
        'a', jsonb_build_object('from', pg_temp.today(), 'to', pg_temp.today()),
        'b', jsonb_build_object('from', pg_temp.today() - 7, 'to', pg_temp.today() - 1)) $$;
grant execute on function pg_temp.cfg(text[], jsonb, text[]) to authenticated;
create function pg_temp.row(r jsonb, n text) returns jsonb language sql as $$
    select e from jsonb_array_elements(r -> 'rows') e where e ->> 'name' = n $$;
grant execute on function pg_temp.row(jsonb, text) to authenticated;

-- The owner compares Kamal and Dipu
select pg_temp.as_user('a');
create temp table r1 as select public.compare_report(pg_temp.cfg(array['c0000000-0000-4000-8000-00000000000c', 'd0000000-0000-4000-8000-00000000000d'])) as v;
select is((pg_temp.row(v, 'Kamal') -> 'a' ->> 'calls')::int, 2, 'Kamal''s calls in A') from r1;
select is((pg_temp.row(v, 'Kamal') -> 'a' ->> 'talk_sec')::int, 300, 'his talk time') from r1;
select is((pg_temp.row(v, 'Kamal') -> 'a' ->> 'avg_call_sec')::int, 300, 'average answered call') from r1;
select is((pg_temp.row(v, 'Kamal') -> 'b' ->> 'calls')::int, 0, 'nothing in B') from r1;
select is((pg_temp.row(v, 'Kamal') -> 'rank_a' ->> 'calls')::int, 1, 'first on calls') from r1;
select is((pg_temp.row(v, 'Dipu') -> 'overall_a')::int, 2, 'Dipu second overall') from r1;
select is((v -> 'total' -> 'a' ->> 'calls')::int, 3, 'total calls') from r1;
select is((v -> 'a' ->> 'days')::int || '/' || (v -> 'b' ->> 'days'), '1/7', 'unequal lengths are told') from r1;
select ok(v -> 'metrics' ? 'fees', 'the owner sees money') from r1;

-- A group: everyone, with its total and member count
select is((pg_temp.row(public.compare_report(pg_temp.cfg(array[]::text[], '[{"name": "All", "kind": "all"}]')), 'All') ->> 'members')::int,
    4, 'a group counts its members');

-- Bina (Team Leader) compares her team; Dipu is not hers and is left out
select pg_temp.as_user('b');
create temp table r2 as select public.compare_report(pg_temp.cfg(array['c0000000-0000-4000-8000-00000000000c', 'd0000000-0000-4000-8000-00000000000d'])) as v;
select is(jsonb_array_length(v -> 'rows'), 1, 'only her team') from r2;
select is((v ->> 'hidden')::int, 1, 'one person hidden') from r2;
select ok(not (v -> 'metrics' ? 'fees'), 'no money without the permission') from r2;

-- Drill-down adds up to the number
select is((public.compare_drilldown('c0000000-0000-4000-8000-00000000000c', 'calls', pg_temp.today(), pg_temp.today()) ->> 'count')::int, 2,
    'the calls behind the number');

-- A counsellor may not compare
select pg_temp.as_user('d');
select throws_ok($$select public.compare_report(pg_temp.cfg(array['d0000000-0000-4000-8000-00000000000d']))$$, '42501',
    'You may not compare people. (Settings → Roles → Compare people and periods)', 'counsellors may not compare');

-- Saved reports: Bina's own, not shared, is hers alone
select pg_temp.as_user('b');
select public.saved_report_save(null, 'My team', pg_temp.cfg(array['c0000000-0000-4000-8000-00000000000c']), false);
select pg_temp.as_user('a');
select is(jsonb_array_length(public.saved_reports_list()), 0, 'not shared, not seen');

select * from finish();
rollback;
