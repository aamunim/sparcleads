-- Teams with dated membership (Settings → Teams) and team groups in the comparative report (§4.8.1, §4.8.5).
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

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

-- only people who manage users may change teams
select pg_temp.as_user('c');
select throws_ok($$select public.team_save(null, '{"name": "X", "leader_id": "b0000000-0000-4000-8000-00000000000b"}')$$, '42501',
    'Only people who manage users can change teams.', 'counsellors may not');

select pg_temp.as_user('a');
select throws_ok($$select public.team_save(null, '{"name": "X", "leader_id": "d0000000-0000-4000-8000-00000000000d"}')$$, '22023',
    'The Team Leader must be an active Team Leader, Manager, Admin or Owner.', 'a counsellor cannot lead');
insert into k values ('t1', public.team_save(null, '{"name": "Team North", "leader_id": "b0000000-0000-4000-8000-00000000000b",
    "member_ids": ["c0000000-0000-4000-8000-00000000000c", "d0000000-0000-4000-8000-00000000000d"]}'));
select is((select jsonb_array_length(t -> 'members') from jsonb_array_elements(public.teams_list() -> 'teams') t where t ->> 'name' = 'Team North'),
    2, 'two members');
select is((select team_lead_id from public.memberships where user_id = 'd0000000-0000-4000-8000-00000000000d'),
    'b0000000-0000-4000-8000-00000000000b'::uuid, 'the leader is kept in step on the membership');
select throws_ok($$select public.team_save(null, '{"name": "team north", "leader_id": "a0000000-0000-4000-8000-00000000000a"}')$$, '23505',
    'A team with this name already exists.', 'names are unique');

-- Dipu joins a second team: he leaves the first (one team at a time)
insert into k values ('t2', public.team_save(null, '{"name": "Team South", "leader_id": "a0000000-0000-4000-8000-00000000000a",
    "member_ids": ["d0000000-0000-4000-8000-00000000000d"]}'));
select is((select count(*)::int from public.team_members where user_id = 'd0000000-0000-4000-8000-00000000000d' and valid_to is null), 1,
    'in one team at a time');
select is((select team_lead_id from public.memberships where user_id = 'd0000000-0000-4000-8000-00000000000d'),
    'a0000000-0000-4000-8000-00000000000a'::uuid, 'his leader follows');
select is((select jsonb_array_length(t -> 'members') from jsonb_array_elements(public.teams_list() -> 'teams') t where t ->> 'name' = 'Team North'),
    1, 'Team North has one member now');

-- Dipu came back to Team North, but only after his call today
select public.team_save(pg_temp.s('t1'), '{"name": "Team North", "leader_id": "b0000000-0000-4000-8000-00000000000b",
    "member_ids": ["c0000000-0000-4000-8000-00000000000c", "d0000000-0000-4000-8000-00000000000d"]}');
reset role;
update public.team_members set valid_from = now() + interval '1 minute' where valid_to is null and user_id = 'd0000000-0000-4000-8000-00000000000d';
set local role authenticated;
select pg_temp.as_user('a');
create function pg_temp.team(hist text) returns jsonb language sql as $$
    select pg_temp.row(public.compare_report(pg_temp.cfg(array[]::text[], jsonb_build_array(jsonb_build_object('kind', 'team', 'team_id', pg_temp.s('t1'))),
        array['calls', 'avg_call_sec']) || jsonb_build_object('team_history', hist)), 'Team North') $$;
grant execute on function pg_temp.team(text) to authenticated;
select is((pg_temp.team('then') -> 'a' ->> 'calls')::int, 2, 'then: only work done while in the team');
select is((pg_temp.team('current') -> 'a' ->> 'calls')::int, 3, 'current: all work of today''s members');
select is((pg_temp.team('current') -> 'avg_a' ->> 'calls')::numeric, 1.5, 'per-person average');
select is((pg_temp.team('current') -> 'avg_a' ->> 'avg_call_sec')::int, 300, 'a worked-out number is not divided');

-- archiving keeps the history and clears the leader
select public.team_archive(pg_temp.s('t2'));
select is((select team_lead_id from public.memberships where user_id = 'a0000000-0000-4000-8000-00000000000a'), null::uuid, 'archived: nobody under it');
select is((select count(*)::int from public.team_members where team_id = pg_temp.s('t2')), 1, 'history kept');

select * from finish();
rollback;
