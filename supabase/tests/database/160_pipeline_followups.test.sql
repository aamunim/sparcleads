-- Pipeline moves, Not Now, reopen, follow-ups and reminders (spec §2.7, §2.25, §2.42).
begin;
create extension if not exists pgtap with schema extensions;
select plan(28);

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
update public.pipeline_stages set note_required = true where key = 'interested';
update public.pipeline_stages set ask_date = true, date_label = 'Visit date' where key = 'campus_visit';
update public.pipeline_stages set follow_up_days = 2 where key = 'follow_up';

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
insert into k select key, id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111';
insert into k select 'reason_fee', id from public.lost_reasons where name = 'Fee too high';
insert into k select 'reason_other', id from public.lost_reasons where name = 'Other';
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;

select set_config('request.jwt.claims',
    '{"sub": "c0000000-0000-4000-8000-00000000000c", "session_id": "5e550000-0000-4000-8000-00000000000c", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
insert into k values ('lead', public.create_lead('{"name": "Rahim", "phone": "01711000001"}'));
grant execute on function pg_temp.s(text) to authenticated;

-- Moving
select is((public.move_lead_stage(pg_temp.s('lead'), pg_temp.s('contacted'))) ->> 'follow_up_at', null, 'a plain move');
select throws_ok($$select public.move_lead_stage(pg_temp.s('lead'), pg_temp.s('interested'))$$, '22023',
    'A note is needed to move to "Interested".', 'a stage that needs a note');
select lives_ok($$select public.move_lead_stage(pg_temp.s('lead'), pg_temp.s('interested'), 'Wants the lab')$$, 'with a note it moves');
select throws_ok($$select public.move_lead_stage(pg_temp.s('lead'), pg_temp.s('campus_visit'))$$, '22023', null, 'a stage that asks for a date');
select throws_ok($$select public.move_lead_stage(pg_temp.s('lead'), pg_temp.s('campus_visit'), null, now() - interval '1 hour')$$, '22023',
    'The date & time must be in the future.', 'the date must be ahead');
select ok((public.move_lead_stage(pg_temp.s('lead'), pg_temp.s('campus_visit'), 'With father', now() + interval '2 days')) ->> 'follow_up_at'
    is not null, 'a date stage sets a follow-up');
select is((select next_follow_up_at > now() + interval '1 day' from public.leads where id = pg_temp.s('lead')), true,
    'and the lead''s next call follows it');
select ok((public.move_lead_stage(pg_temp.s('lead'), pg_temp.s('follow_up'))) ->> 'follow_up_at' is not null,
    'follow-up days set the next call too');
select is((select count(*)::int from public.follow_ups where lead_id = pg_temp.s('lead') and status = 'pending'), 1,
    'a lead never has two pending follow-ups');
select throws_ok($$select public.move_lead_stage(pg_temp.s('lead'), pg_temp.s('admitted'))$$, '22023', 'Please choose a normal stage.',
    'closing stages are not moves');
select throws_ok($$select public.update_lead(pg_temp.s('lead'), ('{"stage_id": "' || pg_temp.s('not_now') || '"}')::jsonb,
    (select version from public.leads where id = pg_temp.s('lead')))$$, '22023', null, 'nor edits');
select is((select count(*)::int from public.lead_stage_history where lead_id = pg_temp.s('lead')), 5, 'every move is in the history');
select is((select note from public.lead_stage_history where lead_id = pg_temp.s('lead') and to_stage_id = pg_temp.s('interested')),
    'Wants the lab', 'with its note');

-- Follow-ups by hand
-- a minute from now, so it is still today in Dhaka at any hour of the run
select ok(public.schedule_follow_up(pg_temp.s('lead'), now() + interval '1 minute', 'Call after class') is not null, 'a next call is set');
select is((select count(*)::int from public.follow_ups where lead_id = pg_temp.s('lead') and status = 'rescheduled'), 2,
    'the old one is marked rescheduled');
select throws_ok($$select public.schedule_follow_up(pg_temp.s('lead'), now() + interval '3 years')$$, '22023', null, 'within 2 years');
select is(jsonb_array_length((public.due_follow_ups()) -> 'rows'), 1, 'it is in my next calls today');
select lives_ok($$select public.cancel_follow_up(pg_temp.s('lead'))$$, 'and can be removed');
select is((select next_follow_up_at from public.leads where id = pg_temp.s('lead')), null, 'the lead has no next call then');

-- Not Now and reopen
select throws_ok($$select public.mark_lost(pg_temp.s('lead'), pg_temp.s('reason_other'))$$, '22023', null, '"Other" needs a note');
select lives_ok($$select public.mark_lost(pg_temp.s('lead'), pg_temp.s('reason_fee'), 'Too costly', now() + interval '30 days')$$,
    'moved to Not Now with a try-again date');
select is((select s.kind from public.leads l join public.pipeline_stages s on s.id = l.stage_id where l.id = pg_temp.s('lead')), 'lost',
    'the lead is in Not Now');
select is((select purpose from public.follow_ups where lead_id = pg_temp.s('lead') and status = 'pending'), 'revive', 'with a revive call');
select throws_ok($$select public.move_lead_stage(pg_temp.s('lead'), pg_temp.s('contacted'))$$, '55000', null, 'a closed lead does not move');
select throws_ok($$select public.mark_lost(pg_temp.s('lead'), pg_temp.s('reason_fee'))$$, '55000', 'This lead is already in Not Now.', 'once is enough');
select lives_ok($$select public.reopen_lead(pg_temp.s('lead'), null, 'Called back')$$, 'it reopens');
select is((select s.key || '|' || coalesce(l.lost_reason_id::text, '-') from public.leads l join public.pipeline_stages s on s.id = l.stage_id
           where l.id = pg_temp.s('lead')), 'interested|-', 'to Interested, with the Not Now details cleared');

-- Reminders
reset role;
select set_config('request.jwt.claims', '', true);
insert into public.follow_ups (institution_id, lead_id, due_at, created_by)
select '11111111-1111-4111-8111-111111111111', id, now() + interval '5 minutes', 'c0000000-0000-4000-8000-00000000000c'
from public.leads where id = pg_temp.s('lead');
select is(private.follow_up_tick(), 1, 'a reminder goes out 10 minutes before');

select * from finish();
rollback;
