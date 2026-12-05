-- Supervisor AI parts (§7.3 7.6, 7-E): the note reader and the promise rule, the queue (claim, answer,
-- fail), the tip, the coach page, questions, reports, targets and the forecast, objections with the playbook.
begin;
create extension if not exists pgtap with schema extensions;
select plan(25);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'bina@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.profiles (id, full_name) values
    ('a0000000-0000-4000-8000-00000000000a', 'Asha Khan'), ('b0000000-0000-4000-8000-00000000000b', 'Bina Das'),
    ('c0000000-0000-4000-8000-00000000000c', 'Kamal Hossain')
on conflict (id) do update set full_name = excluded.full_name;
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key, team_lead_id) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin', null),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'team_leader', null),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor', 'b0000000-0000-4000-8000-00000000000b');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create temp table t (name text primary key, v jsonb);
grant all on t to authenticated, service_role;

insert into public.institution_modules (institution_id, module_key, enabled) values
    ('11111111-1111-4111-8111-111111111111', 'ai', true), ('11111111-1111-4111-8111-111111111111', 'supervisor', true);

set local role authenticated;
select pg_temp.as_user('c');
select is(public.supervisor_tip() ->> 'status', 'off', 'No tip while no AI is ready');
reset role;
with s as (insert into public.ai_provider_status (institution_id, provider, test_state, last_ok_at)
    values ('11111111-1111-4111-8111-111111111111', 'claude', 'ok', now()) returning id)
insert into private.ai_keys select id, 'sk-ant-api03-ABCDEFGHIJKLMNOPQRSTUVWXYZabcd' from s;

-- Kamal's lead and two notes: a promise for today (written two days ago) and the same note copied
insert into public.leads (id, institution_id, name, phone, stage_id, assigned_to) values
    ('1ead0000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Rahim', '01300000101',
     (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'new'),
     'c0000000-0000-4000-8000-00000000000c');
set local session_replication_role = replica;
update public.leads set assigned_to = 'c0000000-0000-4000-8000-00000000000c' where id = '1ead0000-0000-4000-8000-000000000001';
set local session_replication_role = origin;
insert into public.lead_activity (institution_id, lead_id, user_id, action, details, created_at) values
    ('11111111-1111-4111-8111-111111111111', '1ead0000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-00000000000c',
     'note_added', '{"text": "Father will come with the fee on Friday, call 01300000199"}', now() - interval '1 day'),
    ('11111111-1111-4111-8111-111111111111', '1ead0000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-00000000000c',
     'note_added', '{"text": "Father will come with the fee on Friday, call 01300000199"}', now() - interval '1 day'),
    ('11111111-1111-4111-8111-111111111111', '1ead0000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-00000000000c',
     'note_added', '{"text": "ok sir"}', now() - interval '1 day');

select is(private.sup_notes_collect('11111111-1111-4111-8111-111111111111'), 3, 'New notes wait to be read');
select private.sup_ai_enqueue('11111111-1111-4111-8111-111111111111', 'notes', null, null, current_date);
select ok(private.ai_has_work(), 'A waiting job wakes the worker');

set local role service_role;
insert into t values ('claim', public.sup_ai_claim(3));
select is((select jsonb_array_length(v -> 0 #> '{input,notes}') from t where name = 'claim'), 2,
    'A note copied twice is read once (2 different texts)');
select ok((select (v -> 0 -> 'input')::text !~ '0130000' from t where name = 'claim'), 'Phone numbers are masked');
select is((select v -> 0 #>> '{input,user}' from t where name = 'claim'), 'Kamal', 'Notes are one person''s, by first name');
select public.sup_ai_save((select (v -> 0 ->> 'id')::uuid from t where name = 'claim'), 'claude',
    jsonb_build_object('notes', jsonb_build_array(
        jsonb_build_object('ref', (select k from t, jsonb_each_text(v -> 0 -> 'refs') e(k, h) where name = 'claim'
                                   and h = md5(lower('Father will come with the fee on Friday, call 01300000199'))),
                           'promise_date', to_char(current_date, 'YYYY-MM-DD'), 'promise_text', 'Father brings the fee',
                           'objections', jsonb_build_array('fee', 'made_up'), 'interest', 1, 'quality', 'good', 'tip', 'Confirm the time'))),
    'claude-sonnet-5-5', (select v -> 0 -> 'refs' from t where name = 'claim'));
reset role;
select is((select count(*)::int from public.note_insights where status = 'done' and promise_on = current_date), 2,
    'The answer is saved for both copies');
select is((select objections from public.note_insights where status = 'done' limit 1), array['fee'], 'Unknown objection kinds are dropped');
select is((select status || ':' || tries from public.note_insights where text_hash = md5('ok sir')), 'pending:1',
    'A note the answer left out waits again');

select private.supervisor_run('11111111-1111-4111-8111-111111111111', true);
select is((select rule from public.supervisor_findings where rule = 'promise'), 'promise', 'A promise for today with nothing planned is a finding');
insert into public.follow_ups (institution_id, lead_id, due_at, created_by) values
    ('11111111-1111-4111-8111-111111111111', '1ead0000-0000-4000-8000-000000000001', now() + interval '2 hours',
     'c0000000-0000-4000-8000-00000000000c');
select private.supervisor_run('11111111-1111-4111-8111-111111111111', true);
select is((select status from public.supervisor_findings where rule = 'promise'), 'fixed', '... and a follow-up for that day fixes it');

-- tip, coach, ask
set local role authenticated;
select pg_temp.as_user('c');
select is(public.supervisor_tip() ->> 'status', 'pending', 'The tip is asked for');
select is(public.supervisor_tip() ->> 'status', 'pending', '... once a day');
select throws_ok($$ select public.supervisor_coach('b0000000-0000-4000-8000-00000000000b', true) $$, '42501', null,
    'A caller cannot ask for a coach page');
select pg_temp.as_user('b');
select is(public.supervisor_coach('c0000000-0000-4000-8000-00000000000c', true) ->> 'status', 'pending', 'A Team Lead asks about their person');
select throws_ok($$ select public.supervisor_coach('b0000000-0000-4000-8000-00000000000b', true) $$, '42501', null, '... not about themselves');
select pg_temp.as_user('c');
insert into t values ('ask', to_jsonb(public.supervisor_ask('আমার আজকের কাজ কেমন হলো?')));

set local role service_role;
insert into t values ('claim2', public.sup_ai_claim(10));
select is((select string_agg(e ->> 'kind', ',' order by e ->> 'kind') from t, jsonb_array_elements(v) e where name = 'claim2'),
    'ask,coach,tip', 'Questions, coach pages and tips are claimed first');
select public.sup_ai_save((e ->> 'id')::uuid, 'claude',
    case e ->> 'kind' when 'ask' then '{"answer": "ভালো", "points": ["১০টি কল"]}'::jsonb
                      when 'tip' then '{"tip": "আগে নতুন লিডে কল করুন", "why": "দ্রুত কল ভালো"}'::jsonb
                      else '{"summary": "ভালো চলছে", "strengths": [], "improve": [], "talk_points": [], "goal": "২০ কল"}'::jsonb end,
    'claude-sonnet-5-5')
from t, jsonb_array_elements(v) e where name = 'claim2';
reset role;
set local role authenticated;
select pg_temp.as_user('c');
select is(public.supervisor_tip() #>> '{data,tip}', 'আগে নতুন লিডে কল করুন', 'The tip is there');
select is(public.supervisor_asks_list() #>> '{asks,0,answer,answer}', 'ভালো', 'The question has its answer');
select pg_temp.as_user('b');
select is(public.supervisor_coach('c0000000-0000-4000-8000-00000000000c') #>> '{data,goal}', '২০ কল', 'The coach page is there');

-- reports
reset role;
select private.sup_ai_enqueue('11111111-1111-4111-8111-111111111111', 'daily', null, null, current_date);
set local role service_role;
insert into t values ('claim3', public.sup_ai_claim(3));
select ok((select v -> 0 #> '{input,team}' ? 'calls' from t where name = 'claim3'), 'The day report gets the team''s numbers');
select public.sup_ai_save((select (v -> 0 ->> 'id')::uuid from t where name = 'claim3'), 'claude',
    '{"headline": "ভালো দিন", "points": [], "people": [], "next_steps": []}', 'claude-sonnet-5-5');
reset role;
select is((select count(*)::int from public.notifications where kind = 'supervisor' and user_id = 'a0000000-0000-4000-8000-00000000000a'),
    1, 'Admins hear about the day report');
set local role authenticated;
select pg_temp.as_user('a');
select is(public.supervisor_reports_latest() #>> '{daily,data,headline}', 'ভালো দিন', 'The admin reads it');

-- targets and the forecast
insert into t values ('course', to_jsonb((select id from public.courses where institution_id = '11111111-1111-4111-8111-111111111111' limit 1)));
reset role;
insert into public.courses (institution_id, name) select '11111111-1111-4111-8111-111111111111', 'BBA'
where not exists (select 1 from public.courses where institution_id = '11111111-1111-4111-8111-111111111111');
set local role authenticated;
select pg_temp.as_user('a');
select public.supervisor_targets_set(current_date, jsonb_build_array(jsonb_build_object('course_id',
    (select id from public.courses where institution_id = '11111111-1111-4111-8111-111111111111' order by name limit 1), 'target', 30)));
select is((select (e ->> 'target')::int from jsonb_array_elements(public.supervisor_forecast() -> 'courses') e limit 1), 30,
    'The forecast shows the target');
select pg_temp.as_user('c');
select is((select (e ->> 'count')::int from jsonb_array_elements(public.supervisor_objections(30) -> 'kinds') e where e ->> 'kind' = 'fee'),
    2, 'Objections are counted from the read notes');

select * from finish();
rollback;
