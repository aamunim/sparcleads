-- SMS through the institution's own SMS company: providers, senders, the queue, test SMS and balance (§5.2 8.1–8.3).
begin;
create extension if not exists pgtap with schema extensions;
select plan(19);
insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'dipa@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000d', 'd0000000-0000-4000-8000-00000000000d', '11111111-1111-4111-8111-111111111111');
update public.profiles set full_name = 'Kamal', whatsapp_number = '01300000999' where id = 'c0000000-0000-4000-8000-00000000000c';
update public.profiles set full_name = 'Asha' where id = 'a0000000-0000-4000-8000-00000000000a';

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

reset role;
insert into public.institution_modules (institution_id, module_key, enabled, plan_allowed)
values ('11111111-1111-4111-8111-111111111111', 'sms', true, true)
on conflict (institution_id, module_key) do update set enabled = true, plan_allowed = true;
set local role authenticated;

select is(public.sms_parts('hello'), 1, 'short English: one SMS');
select is(public.sms_parts(repeat('a', 161)), 2, '161 letters: two');
select is(public.sms_parts(repeat('ক', 71)), 2, 'Bangla over 70: two');
select is(public.sms_parts(repeat('a', 159) || '['), 2, 'a bracket counts twice');

-- a counsellor may not open SMS settings
select pg_temp.as_user('c');
select throws_ok($$select public.sms_admin_get()$$, '42501', 'Only admins can change SMS settings.', 'admins only');

select pg_temp.as_user('a');
select throws_ok($$select public.sms_provider_save(null, '{"name": "X", "send_url": "https://sms.example/send?to={number}"}')$$, '22023',
    'The send address must start with http:// or https:// and contain {number} and {message}.', 'the address needs the message');
insert into k values ('p1', public.sms_provider_save(null, '{"name": "Bulk SMS", "send_url": "https://sms.example/send?key={api_key}&from={sender_id}&to={number}&text={message}",
    "balance_url": "https://sms.example/balance?key={api_key}", "success_match": "SENT", "api_key": "secret-key-1234", "is_active": true}'));
select is(public.sms_admin_get() -> 'providers' -> 0 ->> 'key_hint', 'sec…1234', 'only a hint of the key');
select ok(position('secret-key' in public.sms_admin_get()::text) = 0, 'the key never leaves the server');
select throws_ok(format($$select public.sms_sender_save(null, '{"provider_id": "%s", "sender_id": "MuchTooLongName", "kind": "masking"}')$$, pg_temp.s('p1')),
    '22023', 'A masking sender ID is a name of up to 11 letters.', 'masking names are short');
insert into k values ('s1', public.sms_sender_save(null, jsonb_build_object('provider_id', pg_temp.s('p1'), 'sender_id', 'SPARC',
    'kind', 'masking', 'is_default', true)));

-- off until switched on; then admins may send, counsellors not
select ok(not public.sms_can_send(), 'off by default');
select public.set_setting('sms', '{"enabled": true, "send": {"all": false, "roles": ["admin"], "user_ids": []}, "per_minute": 60}', 0);
select ok(public.sms_can_send(), 'the admin may send');
select pg_temp.as_user('c');
select ok(not public.sms_can_send(), 'a counsellor may not');

-- without pg_net the test SMS fails with a clear reason
-- this server can't make web requests
reset role;
create or replace function private.web_ready() returns boolean language sql stable set search_path = '' as $$ select false $$;
create or replace function private.web_request(p_method text, p_url text, p_timeout_ms integer) returns bigint
language sql set search_path = '' as $$ select null::bigint $$;
set local role authenticated;
select pg_temp.as_user('a');
create temp table t1 as select public.sms_send_test('01300000981', 'Hello', pg_temp.s('s1')) as v;
select is(public.sms_test_result((select (v ->> 'message_id')::bigint from t1)) ->> 'error',
    'This server can''t make web requests (pg_net is off).', 'no web requests here');

-- a stand-in for pg_net
reset role;
create schema webstub;
create table webstub.requests (id bigserial primary key, url text);
create table webstub.answers (id bigint primary key, status_code integer, content text, error_msg text, timed_out boolean);
create or replace function private.web_ready() returns boolean language sql stable set search_path = '' as $$ select true $$;
create or replace function private.web_request(p_method text, p_url text, p_timeout_ms integer) returns bigint
language sql security definer set search_path = '' as $$ insert into webstub.requests (url) values (p_url) returning id $$;
create or replace function private.web_answer(p_id bigint)
returns table (status_code integer, content text, error_msg text, timed_out boolean)
language sql security definer set search_path = '' as $$ select status_code, content, error_msg, timed_out from webstub.answers where id = p_id $$;
set local role authenticated;

create temp table t2 as select public.sms_send_test('01300000982', 'হ্যালো ok', pg_temp.s('s1')) as v;
reset role;
select is((select url from webstub.requests order by id desc limit 1),
    'https://sms.example/send?key=secret-key-1234&from=SPARC&to=8801300000982&text=%E0%A6%B9%E0%A7%8D%E0%A6%AF%E0%A6%BE%E0%A6%B2%E0%A7%8B%20ok',
    'values are encoded and the number formatted');
insert into webstub.answers values ((select max(id) from webstub.requests), 200, 'SENT 1', null, false);
set local role authenticated;
select is(public.sms_test_result((select (v ->> 'message_id')::bigint from t2)) ->> 'status', 'sent', 'the answer says sent');

create temp table t3 as select public.sms_send_test('01300000983', 'Hi', pg_temp.s('s1')) as v;
reset role;
insert into webstub.answers values ((select max(id) from webstub.requests), 401, 'unauthorised', null, false);
set local role authenticated;
select is(public.sms_test_result((select (v ->> 'message_id')::bigint from t3)) ->> 'error',
    'The SMS company did not accept the API key (or this server''s IP). Check the key.', 'a refused key is explained');

-- balance
select ok((public.sms_balance_ask(true) ->> 'waiting')::boolean, 'asked for the balance');
reset role;
insert into webstub.answers values ((select max(id) from webstub.requests), 200, '{"Balance": "4820.50"}', null, false);
set local role authenticated;
select is((public.sms_balance_get() ->> 'balance')::numeric, 4820.50, 'the number is read from the answer');

-- the queue: nothing runs while nothing is open
reset role;
select is(private.sms_tick(), 0, 'an empty queue returns at once');

select * from finish();
rollback;
