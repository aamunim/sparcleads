-- Hand over with tasks (spec §2.16).
begin;
create extension if not exists pgtap with schema extensions;
select plan(33);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'dipa@test.invalid'),
    ('e0000000-0000-4000-8000-00000000000e', 'emon@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'e0000000-0000-4000-8000-00000000000e', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000d', 'd0000000-0000-4000-8000-00000000000d', '11111111-1111-4111-8111-111111111111');
update public.profiles set full_name = 'Kamal' where id = 'c0000000-0000-4000-8000-00000000000c';
update public.profiles set full_name = 'Dipa' where id = 'd0000000-0000-4000-8000-00000000000d';
-- Emon only sees CSE leads
update public.memberships set scope = '{"course_ids": ["cccccccc-0000-4000-8000-0000000000ff"]}'
where user_id = 'e0000000-0000-4000-8000-00000000000e';

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;

-- Kamal (counsellor) owns three leads
select pg_temp.as_user('c');
set local role authenticated;
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01711000001"}'));
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01711000002"}'));
reset role;
insert into public.courses (id, institution_id, name) values ('cccccccc-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'BBA');
set local role authenticated;
insert into k values ('l3', public.create_lead('{"name": "Sumi", "phone": "01711000003"}', array['cccccccc-0000-4000-8000-000000000001']::uuid[]));
select is(jsonb_array_length(public.handover_people()), 4, 'everyone active is in the picker');

-- checks
select throws_ok($$select public.hand_over_leads(array[pg_temp.s('l1')], '00000000-0000-4000-8000-000000000999')$$, '42501',
    'You cannot give leads to this person.', 'only to active members');
select throws_ok($$select public.hand_over_leads(array[pg_temp.s('l1')], 'd0000000-0000-4000-8000-00000000000d', null,
    '[{"title": "Call", "due_at": "2001-01-01T00:00:00Z"}]')$$, '22023', 'Pick a time later than now.', 'no due time in the past');
select throws_ok($$select public.hand_over_leads(array[pg_temp.s('l1')], 'd0000000-0000-4000-8000-00000000000d', null,
    (select jsonb_agg('t' || g) from generate_series(1, 11) g))$$, '22023', 'At most 10 tasks.', 'at most 10 tasks');

-- a plain hand over: no hand-over row, the usual notice
select is((public.hand_over_leads(array[pg_temp.s('l2')], 'd0000000-0000-4000-8000-00000000000d')) ->> 'done', '1', 'a plain hand over');
select is((select count(*)::int from public.lead_handovers where lead_id = pg_temp.s('l2')), 0, 'makes no hand-over row');
reset role;
select is((select count(*)::int from public.notifications where user_id = 'd0000000-0000-4000-8000-00000000000d' and dedupe like 'assigned:%'),
    1, 'and the plain notice goes to Dipa');
set local role authenticated;

-- with tasks
insert into k select 'r1', (public.hand_over_leads(array[pg_temp.s('l1'), pg_temp.s('l2')], 'd0000000-0000-4000-8000-00000000000d',
    '  Father works abroad  ', ('[" Call today ", {"title": "Send fees", "due_at": "' || (now() + interval '2 hours') || '"}, "  "]')::jsonb, true)
    -> 'handover_ids' ->> 0)::uuid;
reset role;
select is((select count(*)::int from public.lead_handovers where to_user = 'd0000000-0000-4000-8000-00000000000d'), 1,
    'the lead Dipa already has is skipped');
select is((select note || '|' || urgent from public.lead_handovers where id = pg_temp.s('r1')), 'Father works abroad|true', 'note trimmed, urgent kept');
select is((select string_agg(title, ',' order by position) from public.lead_handover_tasks where handover_id = pg_temp.s('r1')),
    'Call today,Send fees', 'empty tasks dropped, order kept');
select is((select assigned_to from public.leads where id = pg_temp.s('l1')), 'd0000000-0000-4000-8000-00000000000d'::uuid, 'the lead is Dipa''s');
select is((select count(*)::int from public.notifications where user_id = 'd0000000-0000-4000-8000-00000000000d'), 2,
    'one more notice for the hand over, not a second plain one');
select is((select urgent from public.notifications where user_id = 'd0000000-0000-4000-8000-00000000000d' and dedupe like 'ho:%'), true,
    'urgent comes at once');
select is((select details ->> 'note' from public.lead_activity where lead_id = pg_temp.s('l1') and action = 'assigned'),
    'Father works abroad', 'the note is on the timeline line');
select is((select count(*)::int from public.lead_activity where lead_id = pg_temp.s('l1') and action = 'handover_created'), 1, 'and a hand-over line');

-- the receiver
select pg_temp.as_user('d');
set local role authenticated;
select is(jsonb_array_length(public.my_handovers('to_me', 'open')), 1, 'Dipa sees it in her list');
select lives_ok($$select public.handover_seen(pg_temp.s('r1'))$$, 'she opens it');
select is((public.handover_detail(pg_temp.s('r1'))) ->> 'tasks_total', '2', 'the big screen');
select is((public.handover_ack(pg_temp.s('r1'))) ->> 'status', 'open', 'Got it keeps it open while tasks remain');
select is((public.handover_task_toggle((select id from public.lead_handover_tasks where handover_id = pg_temp.s('r1') and position = 1), true))
    ->> 'done', '1', 'a task ticked');
select is((public.handover_task_toggle((select id from public.lead_handover_tasks where handover_id = pg_temp.s('r1') and position = 2), true))
    ->> 'status', 'done', 'all ticked: done');
select is((public.handover_task_toggle((select id from public.lead_handover_tasks where handover_id = pg_temp.s('r1') and position = 2), false))
    ->> 'status', 'open', 'unticking reopens it');
select throws_ok($$select public.handover_cancel(pg_temp.s('r1'))$$, '42501', null, 'the receiver cannot cancel');
reset role;
select is((select count(*)::int from public.notifications where user_id = 'c0000000-0000-4000-8000-00000000000c'
           and (dedupe like 'ho-ack:%' or dedupe like 'ho-done:%')), 2, 'Kamal heard "got it" and "finished"');

-- someone else
select pg_temp.as_user('c');
set local role authenticated;
select throws_ok($$select public.handover_ack(pg_temp.s('r1'))$$, '42501', 'This hand over is not for you.', 'only the receiver says got it');
select lives_ok($$select public.handover_cancel(pg_temp.s('r1'))$$, 'the giver cancels');
select throws_ok($$select public.handover_cancel(pg_temp.s('r1'))$$, '55000', 'It is not open any more.', 'once');

-- reminders, reassign, deactivation
insert into k select 'r2', (public.hand_over_leads(array[pg_temp.s('l3')], 'd0000000-0000-4000-8000-00000000000d', null,
    ('[{"title": "Visit", "due_at": "' || (now() + interval '1 minute') || '"}]')::jsonb) -> 'handover_ids' ->> 0)::uuid;
reset role;
update public.lead_handover_tasks set due_at = now() - interval '1 minute' where handover_id = pg_temp.s('r2');
select is(private.handover_reminders_tick(), 1, 'a due task is reminded');
select is(private.handover_reminders_tick(), 0, 'only once');
select pg_temp.as_user('a');
set local role authenticated;
select lives_ok($$select public.update_lead(pg_temp.s('l3'), '{"assigned_to": "c0000000-0000-4000-8000-00000000000c"}',
    (select version from public.leads where id = pg_temp.s('l3')))$$, 'an admin gives the lead back another way');
reset role;
select is((select cancel_reason from public.lead_handovers where id = pg_temp.s('r2')), 'reassigned', 'the open hand over is cancelled');

select pg_temp.as_user('c');
set local role authenticated;
select is((public.hand_over_leads(array[pg_temp.s('l3')], 'e0000000-0000-4000-8000-00000000000e', 'x')) -> 'skipped' -> 0 ->> 'reason',
    'courses', 'a person who cannot see the course is skipped');
insert into k select 'r3', (public.hand_over_leads(array[pg_temp.s('l3')], 'd0000000-0000-4000-8000-00000000000d', 'Please call')
    -> 'handover_ids' ->> 0)::uuid;
reset role;
select set_config('request.jwt.claims', '', true);
update public.memberships set status = 'deactivated' where user_id = 'd0000000-0000-4000-8000-00000000000d';
select is((select cancel_reason from public.lead_handovers where id = pg_temp.s('r3')), 'deactivated', 'switching Dipa off cancels hers');

select * from finish();
rollback;
