-- Scheduled reports (D311): once a month, and a copy by email.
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

-- Asha's report: this month's leads by course
select pg_temp.as_user('a');
insert into k values ('r', public.builder_save(null, 'Leads by course', '{"source": "leads", "measure": "count", "group_by": ["course"], "period": "today"}', true));
create function pg_temp.sched(p jsonb) returns uuid language sql as $$
    select public.report_schedule_save(null, jsonb_build_object('report_id', pg_temp.s('r'),
        'hour', extract(hour from now() at time zone 'Asia/Dhaka')::int,
        'recipients', jsonb_build_array('a0000000-0000-4000-8000-00000000000a', 'b0000000-0000-4000-8000-00000000000b',
            'd0000000-0000-4000-8000-00000000000d')) || p) $$;
grant execute on function pg_temp.sched(jsonb) to authenticated;

select throws_ok($$ select pg_temp.sched('{"frequency": "monthly"}') $$, '22023', null, 'monthly needs a day');
select throws_ok($$ select pg_temp.sched('{"frequency": "monthly", "month_day": 32}') $$, '22023', null, 'days go to 31');
select throws_ok($$ select pg_temp.sched('{"frequency": "daily", "by_email": true}') $$, '22023',
    'Email is off for this institution. An admin sets it in Settings → Email.', 'no email copy while email is off');

insert into k values ('p', public.email_provider_save(null, '{"kind": "resend", "from_name": "Test One", "from_address": "office@example.org",
    "api_key": "test-key-1234", "is_active": true}'));
select public.set_setting('email', '{"enabled": true, "per_minute": 60, "daily_cap": 500, "free_text": true}', 0);

insert into k values ('today', pg_temp.sched(jsonb_build_object('frequency', 'monthly', 'month_day', extract(day from pg_temp.today())::int, 'by_email', true)));
insert into k values ('other', pg_temp.sched(jsonb_build_object('frequency', 'monthly',
    'month_day', case when extract(day from pg_temp.today()) = 10 then 11 else 10 end)));
insert into k values ('last', pg_temp.sched('{"frequency": "monthly", "month_day": 31}'));
select is((select e ->> 'month_day' from jsonb_array_elements(public.report_schedules_list(pg_temp.s('r'))) e where e ->> 'id' = pg_temp.s('today')::text),
    extract(day from pg_temp.today())::int::text, 'the day is listed');
select is((select e ->> 'by_email' from jsonb_array_elements(public.report_schedules_list(pg_temp.s('r'))) e where e ->> 'id' = pg_temp.s('today')::text),
    'true', 'and the email choice');

-- Asha and Dipu have confirmed addresses, Bina does not; Dipu muted these notices
reset role;
update auth.users set email_confirmed_at = now() where id in ('a0000000-0000-4000-8000-00000000000a', 'd0000000-0000-4000-8000-00000000000d');
insert into public.notification_prefs (institution_id, user_id, muted) values
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', '{report}')
on conflict (institution_id, user_id) do update set muted = excluded.muted;
select private.report_schedule_tick();
select isnt((select last_sent_at from public.report_schedules where id = pg_temp.s('today')), null, 'sent on its day');
select is((select last_sent_at from public.report_schedules where id = pg_temp.s('other')), null, 'not on another day');
select is((select last_sent_at is not null from public.report_schedules where id = pg_temp.s('last')),
    extract(day from pg_temp.today() + 1) = 1, 'day 31 means the last day of the month');
select is((select count(*)::int from public.notifications where kind = 'report' and user_id = 'b0000000-0000-4000-8000-00000000000b'
    and dedupe like 'report:' || pg_temp.s('today') || ':%'), 1, 'Bina gets the notice');
select results_eq($$ select to_email::text from public.email_messages $$, $$ values ('asha@test.invalid') $$,
    'the email goes only to a confirmed address of someone who did not mute it');
select ok((select body like '%Leads by course%' and body like '%B.Ed: 3%' from public.email_messages), 'with the rows as Asha sees them');
select private.report_schedule_tick();
select is((select count(*)::int from public.email_messages), 1, 'once');

-- the text
select is(private.report_key('weekday', '5', null, false), 'Friday', 'weekdays in words');
select is(private.report_key('hour', '09', null, true), '09:00', 'hours as a time');
select is(private.report_key('course', 'x', '{"name": "B.Ed", "name_bn": "বিএড"}', true), 'বিএড', 'Bangla names');
select is(private.report_value('12.5', 'rate'), '12.5%', 'rates with a percent sign');

select * from finish();
rollback;
