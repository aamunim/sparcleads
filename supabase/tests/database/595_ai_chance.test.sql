-- AI lead chance (§7.1 6.4, 7-B): who sees it, the queue (check, automatic, groups), the worker's claim and
-- answer, the masked input, the daily limit and budget, closing, the leads list and Home.
begin;
create extension if not exists pgtap with schema extensions;
select plan(22);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create temp table t (name text primary key, v jsonb);
grant all on t to authenticated, service_role;

insert into public.leads (id, institution_id, name, phone, stage_id, assigned_to, notes) values
    ('1ead0000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Rahim Uddin', '01300000101',
     (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'new'),
     'c0000000-0000-4000-8000-00000000000c', 'Father said call 01300000199 after 6 pm'),
    ('1ead0000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'Karim Mia', '01300000102',
     (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'new'),
     'c0000000-0000-4000-8000-00000000000c', null);

set local role authenticated;
select pg_temp.as_user('c');
select ok(not public.ai_chance_can_view(), 'Without the AI module nobody sees the chance');
reset role;
insert into public.institution_modules (institution_id, module_key, enabled) values ('11111111-1111-4111-8111-111111111111', 'ai', true);
set local role authenticated;
select pg_temp.as_user('c');
select ok(public.ai_chance_can_view(), 'With the module on, everyone sees it by default');
select throws_ok($$ select public.ai_chance_request('1ead0000-0000-4000-8000-000000000001') $$, '22023', null,
    'Check now is refused while no AI is ready');
select throws_ok($$ select public.ai_chance_counts() $$, '42501', null, 'Only admins see the chance numbers');

-- Claude ready
reset role;
with s as (insert into public.ai_provider_status (institution_id, provider, test_state, last_ok_at)
    values ('11111111-1111-4111-8111-111111111111', 'claude', 'ok', now()) returning id)
insert into private.ai_keys select id, 'sk-ant-api03-ABCDEFGHIJKLMNOPQRSTUVWXYZabcd' from s;

set local role authenticated;
select pg_temp.as_user('c');
insert into t values ('req', public.ai_chance_request('1ead0000-0000-4000-8000-000000000001'));
select is((select v ->> 'status' from t where name = 'req'), 'pending', 'Check now puts the lead in the queue at once');

-- a note on the other lead: an automatic look in 3 minutes
reset role;
insert into public.lead_activity (institution_id, lead_id, user_id, action, details) values
    ('11111111-1111-4111-8111-111111111111', '1ead0000-0000-4000-8000-000000000002', 'c0000000-0000-4000-8000-00000000000c',
     'note_added', '{"text": "Wants hostel, mother worried about fee"}');
select is((select queue_kind || ':' || (due_at > now() + interval '2 minutes')::text from public.lead_chances
           where lead_id = '1ead0000-0000-4000-8000-000000000002'), 'auto:true', 'A note queues an automatic look a few minutes later');
insert into public.lead_activity (institution_id, lead_id, user_id, action, details) values
    ('11111111-1111-4111-8111-111111111111', '1ead0000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-00000000000c',
     'note_added', '{"text": "Call his brother on 01300000177 or mail rahim@example.com"}');
select is((select queue_kind from public.lead_chances where lead_id = '1ead0000-0000-4000-8000-000000000001'), 'check',
    '... and does not demote a waiting check');

set local role service_role;
insert into t values ('claim', public.ai_chance_claim(3));
select is((select jsonb_array_length(v) from t where name = 'claim'), 1, 'Only the due look is claimed (the automatic one waits)');
select is((select v -> 0 ->> 'lead_id' from t where name = 'claim'), '1ead0000-0000-4000-8000-000000000001', '... the checked lead');
select is((select v -> 0 #>> '{keys,claude}' from t where name = 'claim'), 'sk-ant-api03-ABCDEFGHIJKLMNOPQRSTUVWXYZabcd', 'The worker gets the key');
select ok((select (v -> 0 -> 'input')::text !~ '0130000|rahim@|Rahim' from t where name = 'claim'),
    'The input has no phone numbers, e-mails or the name');
select is((select v -> 0 #>> '{input,events,-1,by}' from t where name = 'claim'), 'P1', 'People are codes');

-- something new while working → looked at again afterwards
reset role;
select private.ai_chance_enqueue('11111111-1111-4111-8111-111111111111', '1ead0000-0000-4000-8000-000000000001', 'auto', now());
set local role service_role;
select public.ai_chance_save('1ead0000-0000-4000-8000-000000000001', 'claude',
    '{"chance": 72, "summary": "Keen", "good": ["Answers"], "risks": [], "objections": [{"kind": "fee", "detail": "Fee"}],
      "actions": [{"action": "Send fee details", "why": "Fee doubt"}], "script": [], "best_time": "After 6 pm",
      "next_call_days": 2, "next_call_why": "Give time"}', 'claude-sonnet-5-5');
reset role;
select is((select chance || ':' || level || ':' || status from public.lead_chances where lead_id = '1ead0000-0000-4000-8000-000000000001'),
    '72:hot:pending', 'The answer is saved (72% hot) and the lead is looked at again because something came while working');
select is((select count(*)::int from public.lead_chance_answers where lead_id = '1ead0000-0000-4000-8000-000000000001'), 1,
    'Each AI''s answer is kept apart');

-- fail three times → failed
update public.lead_chances set status = 'working', tries = 3 where lead_id = '1ead0000-0000-4000-8000-000000000001';
set local role service_role;
select public.ai_chance_fail('1ead0000-0000-4000-8000-000000000001', 'Bad JSON');
reset role;
select is((select status || ':' || chance from public.lead_chances where lead_id = '1ead0000-0000-4000-8000-000000000001'),
    'failed:72', 'After 3 tries it gives up and keeps the last answer');

-- the list: chip and sort
set local role authenticated;
select pg_temp.as_user('c');
select is(public.leads_list('{"sort": "ai_chance"}') #>> '{rows,0,ai_chance}', '72', 'The list carries the chance, highest first');
select is(jsonb_array_length(public.leads_list('{"ai_levels": ["hot"]}') -> 'rows'), 1, 'The AI Hot chip keeps only hot leads');
select is(jsonb_array_length(public.ai_chance_today(5)), 1, 'Home "Call these first" lists my hot lead');
reset role;
insert into public.app_settings (institution_id, key, value) values ('11111111-1111-4111-8111-111111111111', 'ai_chance',
    '{"view": {"all": false, "roles": [], "people": []}}');
set local role authenticated;
select pg_temp.as_user('c');
select is(public.leads_list('{"sort": "ai_chance"}') #>> '{rows,0,ai_chance}', null, 'Someone not in "who sees" gets no chance');
select pg_temp.as_user('a');
select is((public.ai_chance_counts() ->> 'waiting')::int, 1, 'Admins see the queue');

-- budget used up: an automatic look waits, Claude is not asked
reset role;
update public.app_settings set value = '{"monthly_budget": 1}' where key = 'ai' and institution_id = '11111111-1111-4111-8111-111111111111';
insert into public.app_settings (institution_id, key, value) select '11111111-1111-4111-8111-111111111111', 'ai', '{"monthly_budget": 1}'
where not exists (select 1 from public.app_settings where key = 'ai' and institution_id = '11111111-1111-4111-8111-111111111111');
select public.ai_worker_usage('11111111-1111-4111-8111-111111111111', 'chance', 'claude', 'claude-sonnet-5-5', 600000, 20000);
update public.lead_chances set due_at = now() - interval '1 minute' where lead_id = '1ead0000-0000-4000-8000-000000000002';
set local role service_role;
select is(jsonb_array_length(public.ai_chance_claim(3)), 0, 'With the budget used up, automatic looks wait');

-- closing the lead takes it out of the queue
reset role;
select set_config('app.pipeline_action', 'on', true);
update public.leads set stage_id = (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and kind = 'lost' order by sort_order limit 1), lost_reason_id = (select id from public.lost_reasons where institution_id = '11111111-1111-4111-8111-111111111111' limit 1) where id = '1ead0000-0000-4000-8000-000000000002';
select is((select count(*)::int from public.lead_chances where lead_id = '1ead0000-0000-4000-8000-000000000002'), 0,
    'A closed lead with no answer leaves the queue');

select * from finish();
rollback;
