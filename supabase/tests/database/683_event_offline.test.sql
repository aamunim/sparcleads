-- Leads captured at an event without internet (§6.5.4, D319).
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
set local role authenticated;



reset role;
insert into public.institution_modules (institution_id, module_key, enabled) values
    ('11111111-1111-4111-8111-111111111111', 'events', true);
insert into public.courses (id, institution_id, name) values
    ('c1000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'B.Ed');
set local role authenticated;

select pg_temp.as_user('a');
insert into k values ('e1', public.event_save(null, jsonb_build_object('name', 'Dhaka Education Fair',
    'start_at', now() - interval '3 hours', 'end_at', now() + interval '5 hours',
    'staff', jsonb_build_array('c0000000-0000-4000-8000-00000000000c'), 'assign_mode', 'share')));
create function pg_temp.cap(p_phone text, p_client text, p_ago interval) returns jsonb language sql as $$
    select public.event_capture(pg_temp.s('e1'), jsonb_build_object('phone', p_phone, 'name', 'N ' || right(p_phone, 3),
        'client_id', 'cc000000-0000-4000-8000-00000000000' || p_client, 'captured_at', now() - p_ago)) $$;
grant execute on function pg_temp.cap(text, text, interval) to authenticated;

select pg_temp.as_user('c');
select is((pg_temp.cap('01300000511', '1', interval '2 hours') ->> 'is_new')::boolean, true, 'A lead saved on the phone comes in later');
select is(pg_temp.cap('01300000511', '1', interval '2 hours') ->> 'repeat', 'true', 'Sent twice, it is counted once');
reset role;
select is((select count(*)::int from public.lead_events where event_id = pg_temp.s('e1')), 1, '... with one line');
select is((select captured_at from public.lead_events where event_id = pg_temp.s('e1')), now() - interval '2 hours', '... at the time it was written down');
set local role authenticated;
select is((pg_temp.cap('01300000511', '2', interval '2 hours') ->> 'is_new')::boolean, false,
    'The same number from another entry is met again, not stopped by the 5-minute question');
select throws_ok($$ select pg_temp.cap('01300000512', '3', interval '5 hours') $$, '22023',
    'This was saved on the phone when the event was not open.', 'Before the event it does not count');
select throws_ok($$ select pg_temp.cap('01300000512', '3', interval '-1 hour') $$, '22023', null, 'Nor from the future');
select pg_temp.as_user('d');
select throws_ok($$ select pg_temp.cap('01300000512', '3', interval '1 hour') $$, '42501', null, 'Only the staff of the event');
select pg_temp.as_user('c');
select is((public.event_capture(pg_temp.s('e1'), '{"phone": "01300000513", "name": "Online"}') ->> 'is_new')::boolean, true,
    'The old app, without an id, works as before');

-- closed: late leads still come in, and are shared out
select pg_temp.as_user('a');
select is(public.event_close(pg_temp.s('e1'), false) ->> 'closed', 'true', 'The event is closed');
select pg_temp.as_user('c');
select throws_ok($$ select public.event_capture(pg_temp.s('e1'), '{"phone": "01300000514"}') $$, '22023', 'Capture is closed for this event.',
    'New captures stop');
select is((pg_temp.cap('01300000515', '5', interval '30 minutes') ->> 'is_new')::boolean, true, 'One from before the close still comes in');
reset role;
select is((select assigned_to::text from public.leads where phone = '01300000515'), 'c0000000-0000-4000-8000-00000000000c',
    '... and goes to the event staff');
select is((select count(*)::int from public.leads where event_id = pg_temp.s('e1') and assigned_to is null), 0, '... so nothing waits unassigned');
update public.events set closed_at = now() - interval '1 hour' where id = pg_temp.s('e1');
set local role authenticated;
select throws_ok($$ select pg_temp.cap('01300000516', '6', interval '30 minutes') $$, '22023', null, 'After the close it does not count');
select is(pg_temp.cap('01300000515', '5', interval '30 minutes') ->> 'repeat', 'true', 'What is already in stays in');

select * from finish();
rollback;
