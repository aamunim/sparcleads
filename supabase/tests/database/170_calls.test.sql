-- Calls and the after-call rules (spec §2.37, §2.38).
begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
insert into public.app_settings (institution_id, key, value)
values ('11111111-1111-4111-8111-111111111111', 'call_sync', '{"unreachable_after": 2}');
insert into public.institution_modules (institution_id, module_key, enabled)
values ('11111111-1111-4111-8111-111111111111', 'call_sync', true)
on conflict (institution_id, module_key) do update set enabled = true;

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.k(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.k(text) to authenticated;

select set_config('request.jwt.claims',
    '{"sub": "c0000000-0000-4000-8000-00000000000c", "session_id": "5e550000-0000-4000-8000-00000000000c", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
insert into k values ('lead', public.create_lead('{"name": "Rahim", "phone": "01711000001"}'));
-- within today in Dhaka, even close to midnight
select public.schedule_follow_up(pg_temp.k('lead'), greatest(now() + interval '1 minute', least(now() + interval '1 hour',
    (date_trunc('day', now() at time zone 'Asia/Dhaka') + interval '23 hours 59 minutes') at time zone 'Asia/Dhaka')));

-- A connected call
insert into k values ('c1', public.log_call(pg_temp.k('lead'), 'connected', 'Wants hostel', 120));
select ok((select last_contacted_at is not null from public.leads where id = pg_temp.k('lead')), 'a call sets the last contact');
select is((select status from public.follow_ups where lead_id = pg_temp.k('lead') order by created_at limit 1), 'done',
    'and today''s next call is done');
select is((select next_follow_up_at from public.leads where id = pg_temp.k('lead')), null, 'so the lead has no next call');
select ok(exists (select 1 from public.lead_activity where lead_id = pg_temp.k('lead') and action = 'call_logged'), 'the timeline has the call');

-- Unanswered calls in a row
select public.log_call(pg_temp.k('lead'), 'no_answer');
select is((select call_attempts from public.leads where id = pg_temp.k('lead')), 1, 'an unanswered call counts');
select public.log_call(pg_temp.k('lead'), 'busy');
select ok((select unreachable_at is not null from public.leads where id = pg_temp.k('lead')), 'after the limit the lead is unreachable');
select is((select purpose from public.follow_ups where lead_id = pg_temp.k('lead') and status = 'pending'), 'unreachable',
    'with a try-again call');
select public.log_call(pg_temp.k('lead'), 'connected');
select is((select call_attempts from public.leads where id = pg_temp.k('lead')), 0, 'a connected call resets the count');

-- Notes and the guard
select throws_ok($$select public.add_call_note(pg_temp.k('c1'), 'Again')$$, '55000', 'This call already has a note.', 'one note per call');
insert into k values ('c2', public.log_call(pg_temp.k('lead'), 'call_back'));
select lives_ok($$select public.add_call_note(pg_temp.k('c2'), 'Call after 6')$$, 'a note added later');
select throws_ok($$select public.log_call(pg_temp.k('lead'), 'switched_off', null, null, null, 'outgoing', 'whatsapp', 'voice')$$, '22023', null,
    'WhatsApp calls are never switched off');
select ok(public.log_call(pg_temp.k('lead'), 'connected', null, null, null, 'incoming', 'whatsapp', 'message') is not null,
    'a WhatsApp message is logged as a message');
select is((select outcome from public.call_logs where channel = 'whatsapp'), 'message', 'with outcome message');

-- Phone call-log rows
insert into k values ('p1', public.save_phone_call(pg_temp.k('lead'), 'connected', 'From phone', 90, now() - interval '1 minute', 'outgoing',
    'dev-1', '555', 'SIM 1'));
select is(public.save_phone_call(pg_temp.k('lead'), 'connected', 'And more', 90, now() - interval '1 minute', 'outgoing', 'dev-1', '555'),
    pg_temp.k('p1'), 'the same phone call is saved once');
select is((select notes from public.call_logs where id = pg_temp.k('p1')), E'From phone\nAnd more', 'notes are joined');
select throws_ok($$select public.delete_call_log(pg_temp.k('p1'))$$, '42501', null, 'calls read from the phone cannot be deleted');

-- Delete and undo
select ok(public.delete_call_log(pg_temp.k('c2'), 'Wrong lead') is not null, 'a hand-written call is deleted');
select is((select count(*)::int from public.call_logs where id = pg_temp.k('c2')), 0, 'and is hidden');
select lives_ok($$select public.restore_deleted((select id from public.lead_activity where action = 'call_deleted'))$$, 'undo brings it back');
select throws_ok($$select public.restore_deleted((select id from public.lead_activity where action = 'call_deleted'))$$, '55000',
    'Already restored.', 'once');
select is(((public.lead_calls(pg_temp.k('lead'))) #>> '{stats,answered}')::int, 3, 'the calls list counts answered calls');

-- Missed calls
insert into k values ('lead2', public.create_lead('{"name": "Karim", "phone": "01711000002"}'));
reset role;
select set_config('request.jwt.claims', '', true);
update public.leads set assigned_to = 'a0000000-0000-4000-8000-00000000000a' where id = (select id from k where name = 'lead2');
select set_config('request.jwt.claims',
    '{"sub": "c0000000-0000-4000-8000-00000000000c", "session_id": "5e550000-0000-4000-8000-00000000000c", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
select public.log_call(pg_temp.k('lead2'), 'missed', null, null, null, 'missed');
select is((select purpose from public.follow_ups where lead_id = pg_temp.k('lead2') and status = 'pending'), 'missed_call',
    'a missed call adds a call-back');
reset role;
select ok(exists (select 1 from public.notifications where user_id = 'a0000000-0000-4000-8000-00000000000a' and kind = 'missed_call'),
    'and tells the owner');
select set_config('request.jwt.claims',
    '{"sub": "c0000000-0000-4000-8000-00000000000c", "session_id": "5e550000-0000-4000-8000-00000000000c", "role": "authenticated", "aal": "aal1"}', true);
select throws_ok($$update public.call_logs set outcome = 'busy' where id = (select id from k where name = 'c1')$$, '42501', null,
    'call history cannot be changed by hand');

select * from finish();
rollback;
