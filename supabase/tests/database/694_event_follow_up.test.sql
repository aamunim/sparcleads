-- D334: after the fair: next calls, the thank-you SMS, the Home card, the morning notice.
begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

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
set local role authenticated;



reset role;
insert into public.institution_modules (institution_id, module_key, enabled) values
    ('11111111-1111-4111-8111-111111111111', 'events', true);
insert into public.courses (id, institution_id, name) values
    ('c1000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'B.Ed');
set local role authenticated;

reset role;
-- 4. set up SMS
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-4000-8000-00000000000a',
    'session_id', '5e550000-0000-4000-8000-00000000000a', 'role', 'authenticated', 'aal', 'aal1')::text, true);
set local role authenticated;
insert into k values ('p1', public.sms_provider_save(null, '{"name": "Bulk SMS", "send_url": "https://sms.example/send?key={api_key}&from={sender_id}&to={number}&text={message}",
    "api_key": "secret-key-1234", "is_active": true}'));
select public.sms_sender_save(null, jsonb_build_object('provider_id', pg_temp.s('p1'), 'sender_id', 'SPARC',
    'kind', 'masking', 'is_default', true));
select public.set_setting('sms', '{"enabled": true, "send": {"all": false, "roles": ["admin"], "user_ids": []}, "per_minute": 60}', 0);
reset role;

reset role;
insert into public.institution_modules (institution_id, module_key, enabled, plan_allowed) values ('11111111-1111-4111-8111-111111111111', 'sms', true, true)
on conflict (institution_id, module_key) do update set enabled = true, plan_allowed = true;
insert into public.app_settings (institution_id, key, value) values ('11111111-1111-4111-8111-111111111111', 'sms', '{"enabled": true}')
on conflict (institution_id, key) do update set value = public.app_settings.value || excluded.value;
insert into public.message_templates (id, institution_id, name, body, channels, category, is_shared, is_active) values
    ('7e000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'After fair', 'Thanks {first_name}!', '{sms}', 'follow_up', true, true),
    ('7e000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'Mine', 'x', '{sms}', 'follow_up', false, true);
create function pg_temp.ev(p_name text, p jsonb) returns uuid language sql as $$
    select public.event_save(null, jsonb_build_object('name', p_name, 'start_at', now() - interval '1 hour', 'end_at', now() + interval '3 hours',
        'staff', jsonb_build_array('c0000000-0000-4000-8000-00000000000c')) || p) $$;
grant execute on function pg_temp.ev(text, jsonb) to authenticated;
-- moves an event into the past, visitors too
create function pg_temp.past(p uuid, p_ago interval) returns void language sql as $$
    update public.events set start_at = now() - p_ago - interval '3 hours', end_at = now() - p_ago where id = p $$;

set local role authenticated;
select pg_temp.as_user('a');
select throws_ok($$ select pg_temp.ev('Bad', '{"follow": {"sms": "7e000000-0000-4000-8000-000000000002"}}') $$, '22023', null, 'only a shared template');
select throws_ok($$ select pg_temp.ev('Bad', '{"follow": {"call_at": "25:00"}}') $$, '22023', null, 'a real time');
insert into k values ('e', pg_temp.ev('Fair', '{"assign_mode": "share", "follow": {"sms": "7e000000-0000-4000-8000-000000000001", "call_at": "10:00", "hot_today": true}}'));
insert into k values ('plain', pg_temp.ev('Old phone', '{}'));
select is(public.event_get(pg_temp.s('plain')) -> 'follow' ->> 'call_at', null, 'an older app sets nothing');
select is(public.event_get(pg_temp.s('e')) -> 'follow' ->> 'sms_name', 'After fair', 'the choice is kept');
select public.event_save(pg_temp.s('e'), jsonb_build_object('name', 'Fair', 'start_at', now() - interval '1 hour', 'end_at', now() + interval '3 hours',
    'assign_mode', 'share', 'staff', jsonb_build_array('c0000000-0000-4000-8000-00000000000c')));
select is(public.event_get(pg_temp.s('e')) -> 'follow' ->> 'call_at', '10:00', 'and an older app does not remove it');
select is((select jsonb_agg(x ->> 'name') from jsonb_array_elements(public.event_follow_options() -> 'templates') x where x ->> 'name' in ('After fair', 'Mine')), '["After fair"]'::jsonb, 'the editor offers shared templates');
select is(public.events_today(), '[]'::jsonb, 'Home: not on the staff, no card');

select pg_temp.as_user('c');
select is((select jsonb_agg(x ->> 'name' order by x ->> 'name') from jsonb_array_elements(public.events_today()) x), '["Fair", "Old phone"]'::jsonb, 'Home: the staff see today''s events');
select throws_ok($$ select public.event_follow_options() $$, '42501', null, 'settings are for managers');
insert into k select 'l1', (public.event_capture(pg_temp.s('e'), '{"name": "Rahim Uddin", "phone": "01711000011"}') ->> 'lead_id')::uuid;
insert into k select 'l2', (public.event_capture(pg_temp.s('e'), '{"name": "Hot One", "phone": "01711000012", "rating": "hot"}') ->> 'lead_id')::uuid;
insert into k select 'l3', (public.event_capture(pg_temp.s('e'), '{"name": "Has Call", "phone": "01300000013"}') ->> 'lead_id')::uuid;
select public.event_capture(pg_temp.s('e'), '{"name": "Rahim Uddin", "phone": "01711000011", "again": true}');
reset role;
insert into public.follow_ups (institution_id, lead_id, due_at) values ('11111111-1111-4111-8111-111111111111', pg_temp.s('l3'), now() + interval '9 days');

select private.event_tick();
select is((select count(*)::int from public.lead_events where follow_call is not null or follow_sms is not null), 0, 'nothing while the event is on');

select pg_temp.past(pg_temp.s('e'), interval '30 minutes');
select private.event_tick();
select is((select array_agg(follow_call order by id) from public.lead_events where event_id = pg_temp.s('e')), array['done', 'done', 'has_call', 'repeat'], 'a call for each lead once');
select is((select count(*)::int from public.sms_messages), 0, 'the SMS waits two hours');
select is((select to_char(due_at at time zone 'Asia/Dhaka', 'HH24:MI') from public.follow_ups where lead_id = pg_temp.s('l1')), '10:00', 'at the chosen time');
select ok((select private.is_working_day(institution_id, (due_at at time zone 'Asia/Dhaka')::date) and due_at > now() from public.follow_ups where lead_id = pg_temp.s('l1')), 'on a working day');
select is((select count(*)::int from public.follow_ups where lead_id = pg_temp.s('l3')), 1, 'the call that was there stays');

select pg_temp.past(pg_temp.s('e'), interval '150 minutes');
select private.event_tick();
select private.event_tick();
select is((select array_agg(body order by phone) from public.sms_messages), array['Thanks Rahim!', 'Thanks Hot!'], 'one SMS each, once; the sample number gets none');
select is((select total || ' ' || audience from public.sms_batches where event_id = pg_temp.s('e')), '2 rule', 'in one batch');
select is((select count(*)::int from public.notifications where kind = 'auto_assigned' and dedupe = 'event_assign:' || pg_temp.s('e')), 1, 'the automatic close tells about the shared leads');
set local role authenticated;
select pg_temp.as_user('a');
select is(public.event_get(pg_temp.s('e')) -> 'follow' ->> 'sent' || '/' || (public.event_get(pg_temp.s('e')) -> 'follow' ->> 'not_sent'), '2/1', 'the event page counts them');
reset role;

-- when: an event on Thursday; Friday is closed (the default week)
update public.events set start_at = '2027-01-14 10:00+06', end_at = '2027-01-14 17:00+06', closed_at = null where id = pg_temp.s('e');
create function pg_temp.due(p_hot boolean, p_now timestamptz) returns timestamptz language sql as $$
    select private.event_call_due(e, p_hot, p_now) from public.events e where e.id = pg_temp.s('e') $$;
select is(pg_temp.due(true, '2027-01-14 17:05+06'), '2027-01-14 18:00+06'::timestamptz, 'hot: the same evening');
select is(pg_temp.due(false, '2027-01-14 17:05+06'), '2027-01-16 10:00+06'::timestamptz, 'others: Saturday, after the closed Friday');
select is(pg_temp.due(true, '2027-01-16 11:00+06'), '2027-01-17 10:00+06'::timestamptz, 'a late one: the next possible day');

-- the morning
delete from public.notifications where kind = 'event';
update public.events set start_at = date_trunc('day', now() at time zone 'Asia/Dhaka') at time zone 'Asia/Dhaka',
    end_at = now() + interval '1 minute' where id = pg_temp.s('plain');
select private.event_morning();
select private.event_morning();
select is((select count(*)::int from public.notifications where kind = 'event'), 1, 'one notice a day for each of the staff');
select is((select data ->> 'event_id' from public.notifications where kind = 'event'), pg_temp.s('plain')::text, 'that opens the event');

select * from finish();
rollback;
