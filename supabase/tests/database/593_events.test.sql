-- Fair / event mode (§6.5, 6-D).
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

select pg_temp.as_user('c');
select throws_ok($$ select public.event_save(null, '{"name": "X", "start_at": "2026-12-05T04:00:00Z", "end_at": "2026-12-05T11:00:00Z"}') $$,
    '42501', null, 'A counsellor cannot create events');

select pg_temp.as_user('a');
insert into k values ('e1', public.event_save(null, jsonb_build_object('name', 'Dhaka Education Fair',
    'start_at', now() - interval '1 hour', 'end_at', now() + interval '5 hours',
    'course_ids', jsonb_build_array('c1000000-0000-4000-8000-000000000001'),
    'staff', jsonb_build_array('c0000000-0000-4000-8000-00000000000c', 'd0000000-0000-4000-8000-00000000000d'),
    'assign_mode', 'share', 'cost', 3000)));
select throws_ok($$ select public.event_save(null, jsonb_build_object('name', 'dhaka education fair', 'start_at', now(), 'end_at', now())) $$,
    '23505', null, 'Event names are unique within a year');
select is((select (select key from public.lead_sources s where s.id = e.source_id) from public.events e where e.id = pg_temp.s('e1')),
    'education_fair', 'The "Education fair" source is made on first use');

-- Kamal captures at the stall
select public.create_lead('{"name": "Old Lead", "phone": "01300000502"}', array['c1000000-0000-4000-8000-000000000001'::uuid]);
select pg_temp.as_user('c');
select is((public.event_capture(pg_temp.s('e1'), '{"phone": "01300000501", "name": "Rina", "course_id": "c1000000-0000-4000-8000-000000000001", "rating": "hot"}') ->> 'is_new')::boolean,
    true, 'A new number becomes a lead');
select is((public.event_capture(pg_temp.s('e1'), '{"phone": "01300000501", "name": "Rina"}') -> 'recent' ->> 'by'), 'Kamal',
    'The same number again within 5 minutes is stopped');
select is((public.event_capture(pg_temp.s('e1'), '{"phone": "01300000502", "name": "Someone"}') ->> 'is_new')::boolean, false,
    'A known number gets "Met at the event" instead of a second lead');
reset role;
select is((select count(*)::int from public.leads where phone = '01300000502'), 1, '... so there is still one lead');
select is((select row(l.assigned_to is null, l.event_id = pg_temp.s('e1'), l.rating)::text from public.leads l where l.phone = '01300000501'),
    '(t,t,hot)', 'With "share at close" the new lead waits unassigned, tagged with the event');
set local role authenticated;


-- QR self-registration (anon)
reset role;
create temp table q (code text);
grant all on q to anon;
insert into q select code from public.events where id = pg_temp.s('e1');
set local role anon;
select is(public.public_event_info((select code from q)) ->> 'event', 'Dhaka Education Fair', 'The QR page shows the event');
select is(public.public_event_register((select code from q), '{"name": "Visitor", "phone": "01300000504"}') ->> 'ok', 'true',
    'A visitor registers by QR');
select is(public.public_event_register((select code from q), '{"name": "", "phone": "01300000505"}') ->> 'error', 'invalid',
    'A name is needed');
reset role;
select is((select channel from public.lead_events x join public.leads l on l.id = x.lead_id where l.phone = '01300000504'), 'qr',
    '... and shows as a QR lead');
set local role authenticated;

-- close shares the pool among the staff, then capture stops
select pg_temp.as_user('a');
select is(jsonb_array_length(public.event_close(pg_temp.s('e1'), true) -> 'plan'), 2, 'The preview shares 2 new leads between 2 staff');
select public.event_close(pg_temp.s('e1'));
reset role;
select is((select count(*)::int from public.leads where event_id = pg_temp.s('e1') and assigned_to is null), 0, 'Closing gives every pool lead a person');
set local role authenticated;
select pg_temp.as_user('a');
select is((public.event_report(pg_temp.s('e1')) ->> 'cost_per_lead')::numeric, 1000.00, 'Cost per lead: ৳3000 / 3 meetings');
select pg_temp.as_user('c');
select throws_ok($$ select public.event_capture(pg_temp.s('e1'), '{"phone": "01300000506", "name": "Late"}') $$, '22023',
    'Capture is closed for this event.', 'A closed event takes no more captures');

select * from finish();
rollback;
