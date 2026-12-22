-- The platform's own SMS sender and AI keys, paid with credits (D321).
begin;
create extension if not exists pgtap with schema extensions;
select plan(38);
insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'dipa@test.invalid'),
    ('f0000000-0000-4000-8000-00000000000f', 'platform@test.invalid');
insert into public.platform_admins (user_id, role) values ('f0000000-0000-4000-8000-00000000000f', 'owner');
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
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal2')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create function pg_temp.today() returns date language sql as $$ select (now() at time zone 'Asia/Dhaka')::date $$;
grant execute on function pg_temp.today() to authenticated;

create temp table sent (id serial, method text, url text);
create or replace function private.web_ready() returns boolean language sql stable set search_path = '' as $$ select true $$;
create or replace function private.web_request(p_method text, p_url text, p_timeout_ms integer) returns bigint
language sql as $$ insert into pg_temp.sent (method, url) values (p_method, p_url) returning id::bigint $$;
create or replace function private.web_answer(p_id bigint)
returns table (status_code integer, content text, error_msg text, timed_out boolean)
language sql stable as $$ select 200, current_setting('t.answer', true), null::text, false $$;
create function pg_temp.inst() returns uuid language sql as $$ select '11111111-1111-4111-8111-111111111111'::uuid $$;
grant execute on function pg_temp.inst() to authenticated;
insert into public.institution_modules (institution_id, module_key, enabled, plan_allowed)
values ('11111111-1111-4111-8111-111111111111', 'sms', true, true), ('11111111-1111-4111-8111-111111111111', 'ai', true, true)
on conflict (institution_id, module_key) do update set enabled = true, plan_allowed = true;
set local role authenticated;


-- the console sets the service up
select pg_temp.as_user('a');
select throws_ok($$select public.platform_service_get()$$, '42501', null, 'Institutions do not see the platform''s setup');
select throws_ok($$select public.platform_service_save('{}', 'test')$$, '42501', null, 'nor change it');
select is(public.sms_admin_get() -> 'platform' ->> 'available', 'false', 'Nothing is offered at first');
select throws_ok($$select public.sms_platform_use(true)$$, '22023', 'The platform''s SMS service is not available yet.', 'so it cannot be used');
select pg_temp.as_user('f');
select throws_ok($$select public.platform_service_save('{"sms": {"on": true, "send_url": "https://p.example/s?k={api_key}&f={sender_id}&n={number}&m={message}", "sender_id": "SPARC"}}', 'test')$$,
    '22023', null, 'No key: it cannot be turned on');
select lives_ok($$select public.platform_service_save('{"sms": {"on": true, "send_url": "https://p.example/s?k={api_key}&f={sender_id}&n={number}&m={message}",
    "sender_id": "SPARC", "success_match": "SENT", "api_key": "plat-secret-77"}, "ai": {"claude": true}}', 'First setup')$$, 'Platform staff set it up');
select ok(position('plat-secret' in public.platform_service_get()::text) = 0, 'The key is never shown');
reset role;
select is((select count(*)::int from public.platform_audit where after::text like '%plat-secret%'), 0, 'and not in the audit log');

-- the institution turns it on
set local role authenticated;
select pg_temp.as_user('c');
select throws_ok($$select public.sms_platform_use(true)$$, '42501', null, 'Admins only');
select pg_temp.as_user('a');
insert into k values ('own', public.sms_provider_save(null, '{"name": "Own", "send_url": "https://own.example/s?n={number}&m={message}", "api_key": "own-key-1", "is_active": true}'));
select public.set_setting('sms', '{"enabled": true, "send": {"all": false, "roles": ["admin"], "user_ids": []}, "per_minute": 60}', 0);
select public.sms_platform_use(true);
select is(public.sms_admin_get() -> 'platform' ->> 'on', 'true', 'On');
select is(public.sms_admin_get() -> 'providers' -> 0 ->> 'is_active', 'false', 'The own company is no longer in use');
select is(jsonb_array_length(public.sms_senders_list()), 1, 'One sender ID to choose');
insert into k select 'sender', (public.sms_senders_list() -> 0 ->> 'id')::uuid;
reset role;
insert into k select 'plat', id from public.sms_providers where is_platform;
set local role authenticated;
select pg_temp.as_user('a');
select throws_ok(format($$select public.sms_provider_save('%s', '{"name": "x", "send_url": "https://x/{number}{message}"}')$$, pg_temp.s('plat')), '22023', null,
    'The platform row is not edited like a company');

-- no credit: it waits
select public.sms_send_test('01300000001', repeat('a', 200), pg_temp.s('sender'));
reset role;
select is((select error from public.sms_messages), 'Waiting for SMS credit', 'With no credit the SMS waits');
select private.credit_add(pg_temp.inst(), 'sms', 10, 'adjustment', 'gift', now() + interval '30 days');
select private.sms_tick();
select ok((select url like 'https://p.example/s?k=plat-secret-77&f=SPARC&n=8801300000001&m=aaa%' from sent order by id desc limit 1), 'It goes out through the platform');
select is(private.credit_left(pg_temp.inst(), 'sms'), 8, 'Two parts: two credits');
select is((select credits from public.sms_messages), 2, 'kept on the message');

-- refused by the company: the credit comes back
select set_config('t.answer', 'Refused 1002', true);
select private.sms_read_answers();
select is((select status from public.sms_messages), 'failed', 'The company said no');
select is(private.credit_left(pg_temp.inst(), 'sms'), 10, 'The credit came back');
select is((select remaining from public.credit_ledger where ref = 'gift'), 10, 'to its lot');

-- one ledger line for a whole send
select set_config('t.answer', 'SENT', true);
insert into public.sms_batches (id, institution_id, audience, group_key, message, sender_text, sender_kind, provider_id)
select '0b000000-0000-4000-8000-000000000001', institution_id, audience, group_key, message, sender_text, sender_kind, provider_id from public.sms_batches limit 1;
insert into public.sms_messages (institution_id, batch_id, phone, body, parts)
select pg_temp.inst(), '0b000000-0000-4000-8000-000000000001', '0130000000' || i, 'hello', 1 from generate_series(1, 4) i;
select private.sms_tick();
select is((select array_agg(delta) from public.credit_ledger where ref = 'sms:0b000000-0000-4000-8000-000000000001'), array[-4], 'One ledger line for the send');
select is(private.credit_left(pg_temp.inst(), 'sms'), 6, 'Four credits');
set local role authenticated;
select pg_temp.as_user('a');
select is((public.sms_balance_ask(true) ->> 'balance')::int, 6, 'The balance is the credit');
select public.sms_platform_use(false);
reset role;
select ok(not private.sms_platform_on(pg_temp.inst()), 'Turned off again');

-- AI with the platform's key
set local role authenticated;
select pg_temp.as_user('a');
select is(public.ai_get() -> 'claude' ->> 'state', 'no_key', 'No own key');
select public.set_setting('ai', '{"use_platform": true}', 0);
select is(public.ai_get() -> 'claude' ->> 'state', 'credit_used', 'The platform''s AI needs credit');
select is(public.ai_get() ->> 'budget_ok', 'false', 'No credit counts as no budget');
reset role;
select private.credit_add(pg_temp.inst(), 'ai', 5, 'adjustment', 'gift', now() + interval '30 days');
select ok(private.ai_provider_ready(pg_temp.inst(), 'claude') and not private.ai_provider_ready(pg_temp.inst(), 'gemini'), 'Only what the platform offers');
select is(private.ai_job_keys(pg_temp.inst(), '["claude"]'), '{"claude": "platform"}'::jsonb, 'The worker gets a stand-in, not a key');
select public.ai_worker_usage(pg_temp.inst(), 'chance', 'claude', 'claude-sonnet-5-5', 1000, 100);
select public.ai_worker_usage(pg_temp.inst(), 'chance', 'claude', 'claude-sonnet-5-5', 1000, 100);
select is(private.credit_left(pg_temp.inst(), 'ai'), 3, 'One credit per answer');
select is((select array_agg(delta) from public.credit_ledger where kind = 'ai' and reason = 'usage'), array[-2], 'on one ledger line a day');
-- own key again: nothing is spent
update public.app_settings set value = '{"use_platform": false}' where key = 'ai';
select public.ai_worker_usage(pg_temp.inst(), 'chance', 'claude', 'claude-sonnet-5-5', 1000, 100);
select is(private.credit_left(pg_temp.inst(), 'ai'), 3, 'An own key costs no credit');
-- the platform stops offering SMS
update private.platform_service set sms = sms || '{"on": false}';
update public.sms_providers set is_active = is_platform;
select ok(private.sms_ready(pg_temp.inst()) is null, 'When the platform stops, nothing is sent');

-- delivery reports for the platform's SMS come to one address (D331)
reset role;
update public.sms_messages set provider_ref = 'pr' || id, status = 'sent', delivery = null;
insert into public.sms_batches (id, institution_id, audience, group_key, message, sender_text, sender_kind, provider_id)
select '0b000000-0000-4000-8000-000000000009', institution_id, audience, group_key, message, sender_text, sender_kind, pg_temp.s('own') from public.sms_batches limit 1;
insert into public.sms_messages (institution_id, batch_id, phone, body, parts, status, provider_ref) values
    (pg_temp.inst(), '0b000000-0000-4000-8000-000000000009', '01300000077', 'own', 1, 'sent', 'own1');
create temp table rt as select report_token as t, (select min(id) from public.sms_messages where body = 'hello') as id from private.platform_service;
select is(public.sms_delivery_report((select t from rt), 'pr' || (select id from rt), 'DELIVRD', '8801300000001'), true, 'The platform company reports one');
select is((select delivery from public.sms_messages where id = (select id from rt)), 'delivered', 'it is marked');
select is(public.sms_delivery_report((select t from rt), 'own1', 'DELIVRD'), false, 'not an SMS of an own company');
select throws_ok($$select public.sms_delivery_report('0123456789abcdef0123456789abcdef', 'x', '1')$$, '42501', 'Unknown link.', 'Any other address is unknown');
set local role authenticated;
select pg_temp.as_user('f');
select ok(length(public.platform_service_get() ->> 'report_token') = 32
    and public.platform_service_get() ->> 'last_report_at' is not null, 'Platform staff see the address');
reset role;

select * from finish();
rollback;
