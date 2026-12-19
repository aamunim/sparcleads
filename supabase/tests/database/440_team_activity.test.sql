-- Team activity (§4.1): app time, who sees whom, the team list, Not Now moves, leads added, the person page.
begin;
create extension if not exists pgtap with schema extensions;
select plan(20);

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

-- Kamal works: app time, a lead, a call, a Not Now move
select pg_temp.as_user('c');
select is((public.report_app_time(jsonb_build_object('id', 'e0000000-0000-4000-8000-000000000001', 'started_at', now() - interval '20 minutes',
    'last_seen_at', now(), 'active_sec', 900, 'device_label', 'Pixel 8', 'app_version', '1.4.0')) ->> 'counted')::boolean, true, 'app time is counted');
select lives_ok($$select public.report_app_time(jsonb_build_object('id', 'e0000000-0000-4000-8000-000000000001', 'started_at', now() - interval '20 minutes',
    'last_seen_at', now(), 'active_sec', 99999, 'ended', true))$$, 'a later report of the same session');
select is((select active_sec from public.app_sessions where id = 'e0000000-0000-4000-8000-000000000001'), 1260,
    'active time is capped at the session length + 60 s');
select throws_ok($$select public.report_app_time(jsonb_build_object('id', 'e0000000-0000-4000-8000-000000000002', 'started_at', now(),
    'last_seen_at', now() - interval '1 hour'))$$, '22023', 'Check the session times.', 'a session cannot end before it starts');
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000097"}', '{}'));
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01300000098"}', '{}'));
select public.log_call(pg_temp.s('l1'), 'connected', null, 120);
select public.mark_lost(pg_temp.s('l2'), (select id from public.lost_reasons where institution_id = '11111111-1111-4111-8111-111111111111' limit 1), 'Too far');

-- who sees whom
select throws_ok($$select public.team_activity(pg_temp.today(), pg_temp.today())$$, '42501',
    'Only admins and Team Leads can see team activity. (Settings → Team activity)', 'a counsellor has no team screen');
select ok(public.user_activity_detail('c0000000-0000-4000-8000-00000000000c', pg_temp.today(), pg_temp.today()) is not null,
    'but sees their own page');
select throws_ok($$select public.user_activity_detail('d0000000-0000-4000-8000-00000000000d', pg_temp.today(), pg_temp.today())$$, '42501',
    'Only admins and Team Leads can see team activity. (Settings → Team activity)', 'and not a colleague''s');
select pg_temp.as_user('b');
select is((select array_agg(e ->> 'name' order by e ->> 'name') from jsonb_array_elements(public.team_activity(pg_temp.today(), pg_temp.today()) -> 'people') e),
    array['Bina', 'Kamal'], 'a Team Lead sees their team and themselves');
select is((select count(*)::int from public.app_sessions), 1, 'and their team''s sessions');
select pg_temp.as_user('a');
select is(jsonb_array_length(public.team_activity(pg_temp.today(), pg_temp.today()) -> 'people'), 4, 'an admin sees everyone');

-- the numbers
-- yesterday and today: the session started 20 minutes ago, which is yesterday in Dhaka just after midnight
select is((pg_temp.person(public.team_activity(pg_temp.today() - 1, pg_temp.today()), 'c0000000-0000-4000-8000-00000000000c') ->> 'app_sec')::int, 1260, 'app time');
select is((pg_temp.person(public.team_activity(pg_temp.today(), pg_temp.today()), 'c0000000-0000-4000-8000-00000000000c') ->> 'calls')::int, 1, 'calls');
select is((pg_temp.person(public.team_activity(pg_temp.today(), pg_temp.today()), 'c0000000-0000-4000-8000-00000000000c') ->> 'talk_sec')::int, 120, 'talk time');
select is((pg_temp.person(public.team_activity(pg_temp.today(), pg_temp.today()), 'c0000000-0000-4000-8000-00000000000c') ->> 'leads_added')::int, 2, 'leads added');
select is((pg_temp.person(public.team_activity(pg_temp.today(), pg_temp.today()), 'c0000000-0000-4000-8000-00000000000c') ->> 'not_now')::int, 1, 'Not Now moves');
select is((public.team_lost(pg_temp.today(), pg_temp.today()) -> 'rows' -> 0 ->> 'lead'), 'Karim', 'the Not Now section names the lead');
select is((public.leads_added(pg_temp.today(), pg_temp.today()) -> 0 ->> 'total')::int, 2, 'leads added per person');
select is((public.user_activity_detail('c0000000-0000-4000-8000-00000000000c', pg_temp.today(), pg_temp.today()) -> 'calls' ->> 'answered')::int, 1,
    'the person page counts answered calls');
select is(jsonb_array_length(public.user_activity_detail('c0000000-0000-4000-8000-00000000000c', pg_temp.today(), pg_temp.today()) -> 'days'), 14,
    'and the last 14 days');
select throws_ok($$select public.team_activity(pg_temp.today(), pg_temp.today() - 1)$$, '22023', 'Choose dates up to a year apart.', 'a sane period');

select * from finish();
rollback;
