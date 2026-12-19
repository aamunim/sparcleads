-- Campus visits (spec §2.43).
begin;
create extension if not exists pgtap with schema extensions;
select plan(23);

insert into auth.users (id, email) values ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
insert into k select key, id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111';
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;

select set_config('request.jwt.claims',
    '{"sub": "c0000000-0000-4000-8000-00000000000c", "session_id": "5e550000-0000-4000-8000-00000000000c", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01711000001"}'));
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01711000002"}'));

-- planning
select throws_ok($$select public.plan_visit(pg_temp.s('l1'), null)$$, '22023', 'Please pick the visit date & time.', 'a time is needed');
select throws_ok($$select public.plan_visit(pg_temp.s('l1'), now() - interval '1 hour')$$, '22023', null, 'not in the past');
select is((public.plan_visit(pg_temp.s('l1'), now() + interval '2 days', 'With father')) ->> 'moved', 'false', 'a visit is planned');
select is((select visit_status from public.leads where id = pg_temp.s('l1')), 'planned', 'the lead shows it');
select is((public.plan_visit(pg_temp.s('l1'), now() + interval '3 days')) ->> 'moved', 'true', 'planning again moves it');
select is((select count(*)::int from public.lead_visits where lead_id = pg_temp.s('l1')), 1, 'still one visit');
select is((select note from public.lead_visits where lead_id = pg_temp.s('l1')), 'With father', 'the old note stays');
select is((select count(*)::int from public.lead_activity where lead_id = pg_temp.s('l1') and action in ('visit_planned', 'visit_moved')), 2,
    'planned and moved are on the timeline');

-- visited: New moves to Interested
select is((public.finish_visit(pg_temp.s('l1'), 'visited', 'Saw the lab')) ->> 'moved_to', 'Interested', 'visited moves a New lead');
select is((select stage_id from public.leads where id = pg_temp.s('l1')), pg_temp.s('interested'), 'to Interested');
select is((select visit_status from public.leads where id = pg_temp.s('l1')), 'visited', 'the lead shows visited');
select throws_ok($$select public.finish_visit(pg_temp.s('l1'), 'missed')$$, '55000', 'There is no planned visit.', 'nothing to miss');
select throws_ok($$select public.finish_visit(pg_temp.s('l1'), 'visited', null, now() + interval '1 hour')$$, '22023', null,
    'not visited in the future');

-- walk-in
select ok((public.finish_visit(pg_temp.s('l2'), 'visited')) ->> 'id' is not null, 'a walk-in is recorded');
select is((select status from public.lead_visits where lead_id = pg_temp.s('l2')), 'visited', 'as visited without a plan');

-- missed: a next call the next day at 10 am
select lives_ok($$select public.plan_visit(pg_temp.s('l2'), now() + interval '1 hour')$$, 'planned again');
select ok((public.finish_visit(pg_temp.s('l2'), 'missed', 'Was sick')) ->> 'follow_up_at' is not null, 'didn''t come sets a next call');
select is((select to_char(due_at at time zone 'Asia/Dhaka', 'HH24:MI') from public.follow_ups where lead_id = pg_temp.s('l2') and status = 'pending'),
    '10:00', 'at 10 am');
select is((select visit_status from public.leads where id = pg_temp.s('l2')), 'visited', 'the latest visited still shows');

-- cancel and today
select lives_ok($$select public.plan_visit(pg_temp.s('l2'), now() + interval '10 minutes')$$, 'planned for soon');
-- in today's visits, unless "soon" is already tomorrow in Dhaka (a run just before midnight)
select is(jsonb_array_length(public.today_visits()),
    case when ((now() + interval '10 minutes') at time zone 'Asia/Dhaka')::date = (now() at time zone 'Asia/Dhaka')::date
         then 1 else 0 end, 'it is in today''s visits');
reset role;
select ok(private.visit_reminders_tick() >= 1, 'an hour before, the owner is reminded');
set local role authenticated;
select lives_ok($$select public.cancel_visit(pg_temp.s('l2'))$$, 'and cancelled');

select * from finish();
rollback;
