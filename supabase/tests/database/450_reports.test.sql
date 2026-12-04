-- Reports (§4.2): who may see them, Home numbers, the lead report, the heatmap and the day-by-day trend.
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
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin', null),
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


-- Kamal adds two leads, calls one and moves the other to Not Now
select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000097"}', '{}'));
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01300000098"}', '{}'));
select public.log_call(pg_temp.s('l1'), 'connected', null, 120);
select public.mark_lost(pg_temp.s('l2'), (select id from public.lost_reasons where institution_id = '11111111-1111-4111-8111-111111111111' limit 1), 'Too far');
-- Dipu adds one
select pg_temp.as_user('d');
insert into k values ('l3', public.create_lead('{"name": "Salma", "phone": "01300000099"}', '{}'));

-- Home numbers
select pg_temp.as_user('c');
select is(public.home_summary() ->> 'scope', 'you', 'a counsellor''s Home shows their own numbers');
select is((public.home_summary() ->> 'calls')::int, 1, 'their calls today');
select is((public.home_summary() ->> 'leads_today')::int, 2, 'their new leads today');
select ok(public.home_summary() -> 'taken_today' = 'null'::jsonb, 'no money without payments access');
select pg_temp.as_user('a');
select is(public.home_summary() ->> 'scope', 'team', 'an admin sees the whole team');
select is((public.home_summary() ->> 'leads_today')::int, 3, 'and every new lead');
select is((public.home_summary() ->> 'taken_today')::numeric, 0::numeric, 'and the money taken');

-- the lead report follows lead visibility
select is((public.lead_report(pg_temp.today(), pg_temp.today()) -> 'summary' ->> 'new')::int, 3, 'an admin counts every lead');
select is((public.lead_report(pg_temp.today(), pg_temp.today()) -> 'summary' ->> 'not_now')::int, 1, 'Not Now in the period');
select is(jsonb_array_length(public.lead_report(pg_temp.today(), pg_temp.today()) -> 'lost_reasons'), 1, 'why leads are Not Now');
select ok(jsonb_array_length(public.lead_report(pg_temp.today(), pg_temp.today()) -> 'team') >= 2, 'the Team part for admins');
select pg_temp.as_user('c');
select is((public.lead_report(pg_temp.today(), pg_temp.today()) -> 'summary' ->> 'new')::int, 2, 'a counsellor counts only their leads');

-- Settings → Reports: only some roles
select pg_temp.as_user('a');
select lives_ok($$select public.set_setting('reports', '{"who": "roles", "roles": ["team_leader"]}', 0)$$, 'limit reports to Team Leads');
select pg_temp.as_user('c');
select throws_ok($$select public.lead_report(pg_temp.today(), pg_temp.today())$$, '42501',
    'Reports are not open to you. Ask an admin (Settings → Reports).', 'a counsellor is now kept out');
select pg_temp.as_user('b');
select is(jsonb_array_length(public.call_heatmap(pg_temp.today(), pg_temp.today())), 1, 'a Team Lead sees the heatmap');
select is((public.dashboard_trend(pg_temp.today() - 6, pg_temp.today()) -> 'now' ->> 'leads')::int, 2,
    'the trend counts the leads the Team Lead may see');

select * from finish();
rollback;
