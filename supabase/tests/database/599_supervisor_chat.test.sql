-- Supervisor chat (§7.3 7.8, 7-F): Super Admins only, the daily limit, the worker's claim, reads, save
-- (only real links and actions), actions once with yes/no, retry without a copy, rename / pin / delete.
begin;
create extension if not exists pgtap with schema extensions;
select plan(29);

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
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner', null),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'admin', null),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor', null);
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
insert into public.leads (id, institution_id, name, phone, stage_id, assigned_to) values
    ('1ead0000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Rahim Uddin', '01300000101',
     (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'new'),
     'c0000000-0000-4000-8000-00000000000c');
set local session_replication_role = replica;
update public.leads set assigned_to = 'c0000000-0000-4000-8000-00000000000c' where id = '1ead0000-0000-4000-8000-000000000001';
insert into public.call_logs (institution_id, lead_id, user_id, called_at, outcome, duration_sec, notes) values
    ('11111111-1111-4111-8111-111111111111', '1ead0000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-00000000000c',
     now() - interval '1 day', 'connected', 120, 'Father asked about the fee, his number 01300000199');
set local session_replication_role = origin;

set local role authenticated;
select pg_temp.as_user('a');
select is(public.supervisor_chat_list() ->> 'ready', 'false', 'No chat while no AI is ready');
select pg_temp.as_user('b');
select throws_ok($$select public.supervisor_chat_send(null, 'How are we doing?')$$, '42501', null, 'Only a Super Admin may chat');
reset role;
with s as (insert into public.ai_provider_status (institution_id, provider, test_state, last_ok_at)
    values ('11111111-1111-4111-8111-111111111111', 'claude', 'ok', now()) returning id)
insert into private.ai_keys select id, 'sk-ant-api03-ABCDEFGHIJKLMNOPQRSTUVWXYZabcd' from s;

set local role authenticated;
select pg_temp.as_user('a');
insert into t values ('send', public.supervisor_chat_send(null, 'Rahim-er ki obostha?'));
select is((select (v ->> 'chat_id') is not null and (v ->> 'message_id') is not null from t where name = 'send'), true,
    'A first question starts a chat');
select is(public.supervisor_chat_list() #>> '{chats,0,title}', 'Rahim-er ki obostha?', 'The chat is named after the question');
select is((public.supervisor_chat_list() ->> 'used')::int, 1, 'The question counts against today''s limit');
select throws_ok($$select public.supervisor_chat_send((select (v ->> 'chat_id')::uuid from t where name = 'send'), 'আরও?')$$,
    '55000', null, 'No new question while the answer is coming');
reset role;
select ok(private.ai_has_work(), 'A waiting reply wakes the worker');

set local role service_role;
insert into t values ('claim', public.sup_chat_claim(3));
select is((select jsonb_array_length(v) from t where name = 'claim'), 1, 'The worker claims the reply');
select is((select v #>> '{0,context,history,-1,text}' from t where name = 'claim'), 'Rahim-er ki obostha?',
    'The context ends with the question');
select ok((select v #> '{0,context,people}' @> '[{"name": "Kamal"}]' from t where name = 'claim'), 'People go by first name');
insert into t values ('read', public.sup_chat_read((select (v #>> '{0,id}')::uuid from t where name = 'claim'),
    '[{"kind": "made_up"}, {"kind": "lead", "query": "Rahim"}, {"kind": "overview"}, {"kind": "team"}, {"kind": "pipeline"}]'));
select is((select jsonb_array_length(v) from t where name = 'read'), 3, 'At most 3 reads, unknown kinds left out');
select is((select v #>> '{0,data,0,name}' from t where name = 'read'), 'Rahim Uddin', 'A lead is found by name');
select ok((select (v)::text !~ '0130000' from t where name = 'read'), 'Phones are masked in the reads');
select public.sup_chat_save((select (v #>> '{0,id}')::uuid from t where name = 'claim'), 'claude', 'claude-sonnet-5-5',
    jsonb_build_object('answer', 'রহিমের বাবা ফি নিয়ে প্রশ্ন করেছিলেন। কাল ফোন করুন।',
        'links', jsonb_build_array(
            jsonb_build_object('type', 'lead', 'id', '1ead0000-0000-4000-8000-000000000001', 'name', 'wrong name'),
            jsonb_build_object('type', 'lead', 'id', '1ead0000-0000-4000-8000-0000000000ff', 'name', 'Ghost'),
            jsonb_build_object('type', 'person', 'id', 'c0000000-0000-4000-8000-00000000000c', 'name', 'K')),
        'actions', jsonb_build_array(
            jsonb_build_object('type', 'follow_up', 'lead_id', '1ead0000-0000-4000-8000-000000000001',
                               'due_at', to_char(now() + interval '2 days', 'YYYY-MM-DD') || ' 10:00', 'note', 'ফি নিয়ে কথা'),
            jsonb_build_object('type', 'follow_up', 'lead_id', '1ead0000-0000-4000-8000-0000000000ff', 'due_at', '2099-01-01 10:00'),
            jsonb_build_object('type', 'message', 'to', 'c0000000-0000-4000-8000-00000000000c', 'text', 'রহিমকে কাল ফোন দিন'),
            jsonb_build_object('type', 'hand_over', 'lead_ids', jsonb_build_array('1ead0000-0000-4000-8000-000000000001'),
                               'to', 'b0000000-0000-4000-8000-00000000000b', 'note', 'দেখুন'))),
    '["lead", "overview", "team"]');
reset role;

set local role authenticated;
select pg_temp.as_user('a');
insert into t values ('get', public.supervisor_chat_get((select (v ->> 'chat_id')::uuid from t where name = 'send')));
select is((select v #>> '{messages,1,status}' from t where name = 'get'), 'done', 'The answer is saved');
select is((select v #> '{messages,1,data,links}' from t where name = 'get'),
    '[{"id": "1ead0000-0000-4000-8000-000000000001", "name": "Rahim Uddin", "type": "lead"},
      {"id": "c0000000-0000-4000-8000-00000000000c", "name": "Kamal Hossain", "type": "person"}]'::jsonb,
    'Only real links are kept, with names from the database');
select is((select jsonb_array_length(v #> '{messages,1,data,actions}') from t where name = 'get'), 3,
    'An action about a lead that does not exist is dropped');
select is((select (v #>> '{messages,1,data,actions,0,due_at}')::timestamptz from t where name = 'get'),
    ((current_date + 2)::timestamp + interval '10 hours') at time zone 'Asia/Dhaka', 'A time without a zone is Dhaka time');
select is(public.supervisor_chat_act((select (v #>> '{messages,1,id}')::uuid from t where name = 'get'), 0, true) ->> 'state', 'yes',
    'Yes plans the follow-up');
reset role;
select is((select count(*)::int from public.follow_ups where lead_id = '1ead0000-0000-4000-8000-000000000001' and status = 'pending'), 1,
    'The follow-up is there');
set local role authenticated;
select pg_temp.as_user('a');
select throws_ok($$select public.supervisor_chat_act((select (v #>> '{messages,1,id}')::uuid from t where name = 'get'), 0, true)$$,
    '55000', null, 'An action is decided once');
select is(public.supervisor_chat_act((select (v #>> '{messages,1,id}')::uuid from t where name = 'get'), 1, false) ->> 'state', 'no',
    'No leaves the message unsent');
select is((public.supervisor_chat_get((select (v ->> 'chat_id')::uuid from t where name = 'send'))
           #>> '{messages,1,data,actions,1,state}'), 'no', 'The choice is kept on the answer');

-- a failed answer, then the same question again: no copy of the question
select public.supervisor_chat_send((select (v ->> 'chat_id')::uuid from t where name = 'send'), 'Ar ke pichone?');
reset role;
set local role service_role;
insert into t values ('claim2', public.sup_chat_claim(3));
select public.sup_chat_fail((select (v #>> '{0,id}')::uuid from t where name = 'claim2'), 'boom', false);
reset role;
set local role authenticated;
select pg_temp.as_user('a');
select public.supervisor_chat_send((select (v ->> 'chat_id')::uuid from t where name = 'send'), 'Ar ke pichone?');
reset role;
select is((select count(*)::int from public.supervisor_chat_messages where role = 'user' and body = 'Ar ke pichone?'), 1,
    'A retry after a failure does not save the question twice');
select is((select status from public.supervisor_chat_messages where role = 'assistant' order by created_at desc limit 1), 'pending',
    'The failed reply waits again');

-- the daily limit
insert into public.app_settings (institution_id, key, value) values ('11111111-1111-4111-8111-111111111111', 'supervisor',
    '{"ai": {"chat_daily": 3}}');
update public.supervisor_chat_messages set status = 'done' where status = 'pending';
set local role authenticated;
select pg_temp.as_user('a');
select throws_ok($$select public.supervisor_chat_send(null, 'Aar ekta?')$$, '54000', null, 'Over the daily limit');

-- rename, pin, delete; others never see it
select public.supervisor_chat_edit((select (v ->> 'chat_id')::uuid from t where name = 'send'), 'রহিম', true);
select is(public.supervisor_chat_list() #>> '{chats,0,title}', 'রহিম', 'A chat can be renamed');
select is(public.supervisor_chat_list() #>> '{chats,0,pinned}', 'true', 'and pinned');
select pg_temp.as_user('c');
select throws_ok($$select public.supervisor_chat_get((select (v ->> 'chat_id')::uuid from t where name = 'send'))$$, '42501', null,
    'Nobody else reads the chat');
select pg_temp.as_user('a');
select public.supervisor_chat_edit((select (v ->> 'chat_id')::uuid from t where name = 'send'), null, null, true);
select is(jsonb_array_length(public.supervisor_chat_list() -> 'chats'), 0, 'A chat can be deleted');
reset role;

select * from finish();
rollback;
