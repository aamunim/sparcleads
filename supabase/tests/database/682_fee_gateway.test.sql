-- Applicants pay with the institution's own gateway account (§6.4.4 6, §3.18, D318).
begin;
create extension if not exists pgtap with schema extensions;
select plan(39);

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

insert into public.institution_modules (institution_id, module_key, enabled) values
    ('11111111-1111-4111-8111-111111111111', 'self_service', true), ('11111111-1111-4111-8111-111111111111', 'online_payment', true);
insert into public.courses (id, institution_id, name) values
    ('c0a00000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Science');
insert into public.course_fees (institution_id, course_id, name, amount, sort_order) values
    ('11111111-1111-4111-8111-111111111111', 'c0a00000-0000-4000-8000-000000000001', 'Admission fee', 5000, 1);
create temp table t (name text primary key, v text);
grant all on t to authenticated, anon, service_role;
set local role authenticated;
select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Afsana Akter", "phone": "01300000401"}', array['c0a00000-0000-4000-8000-000000000001'::uuid]));
select public.start_negotiation(pg_temp.s('l1'), 'c0a00000-0000-4000-8000-000000000001');
insert into t values ('tok', public.self_link_issue(pg_temp.s('l1')) ->> 'token');
reset role;
insert into public.self_service_sessions (institution_id, link_id, session_hash, expires_at)
select x.institution_id, x.id, private.sha256_hex('session-secret'), now() + interval '1 day' from public.self_service_links x;
create function pg_temp.info() returns jsonb language sql as $$ select public.self_info((select v from t where name = 'tok'), 'session-secret') $$;
create function pg_temp.start(p text default 'session-secret') returns jsonb language sql as $$ select public.self_pay_start((select v from t where name = 'tok'), p) $$;
create function pg_temp.pay() returns text language sql as $$ select v from t where name = 'pay' $$;
grant execute on all functions in schema pg_temp to anon, authenticated, service_role;

-- Settings
set local role authenticated;
select throws_ok($$ select public.fee_gateway_get() $$, '42501', null, 'a counsellor cannot see the settings');
select pg_temp.as_user('a');
select is(public.fee_gateway_get() -> 'provider', 'null'::jsonb, 'nothing is set at first');
select is(public.fee_gateway_get() #>> '{gateways,0,key}', 'bkash', 'bKash can be chosen');
select throws_ok($$ select public.fee_gateway_save('{"provider": "shurjopay"}') $$, '22023', null, 'a gateway without an adapter is refused');
select throws_ok($$ select public.fee_gateway_save('{"provider": "bkash", "keys": {"app_key": "a"}}') $$, '22023', 'Please fill in every key.', 'every key is needed');
select lives_ok($$ select public.fee_gateway_save('{"provider": "bkash", "live": false, "keys": {"app_key": "app-1234", "app_secret": "s", "username": "u", "password": "p"}}') $$, 'saved for a test');
select is(public.fee_gateway_get() ->> 'ready', 'true', 'ready');
select ok(position('app-1234' in public.fee_gateway_get()::text) = 0 and public.fee_gateway_get() #>> '{gateways,0,hint}' = '…1234', 'the keys are never read back');
select throws_ok($$ select public.fee_pay_begin('x') $$, '42501', null, 'only the server gets the keys');
select throws_ok($$ select * from private.fee_gateway_keys $$, '42501', null, 'nor from the table');

-- Test mode: the applicant is not asked to pay
set local role anon;
select set_config('request.jwt.claims', '', true);
select is(pg_temp.info() -> 'payment', null, 'no payment on the page in test mode');
select is(pg_temp.start() ->> 'error', 'closed', 'and none can be started');
set local role authenticated;
select pg_temp.as_user('a');
select lives_ok($$ select public.fee_gateway_save('{"provider": "bkash", "live": true, "link_hours": 24}') $$, 'going live keeps the keys');
set local role anon;
select set_config('request.jwt.claims', '', true);
select is(pg_temp.info() #>> '{payment,amount}', '5000.00', 'the page shows what is due');
select is(pg_temp.info() #>> '{payment,can_start}', 'true', 'and it can be paid');
select is(pg_temp.start('nope') ->> 'error', 'code', 'only in an unlocked browser');
insert into t select 'pay', pg_temp.start() ->> 'pay';
select is(pg_temp.start() ->> 'pay', pg_temp.pay(), 'pressing again uses the same link');
select is(public.payment_link_public(pg_temp.pay()) ->> 'gateway_ready', 'true', 'the pay page can hand over');
select is(public.payment_link_public(pg_temp.pay()) ->> 'test', 'false', 'for real money');

-- The server side
set local role service_role;
insert into t select 'number', public.fee_pay_begin(pg_temp.pay()) ->> 'number';
select ok((select v from t where name = 'number') ~ '^PL[0-9A-F]{14}$', 'a number for the gateway');
select is(public.fee_pay_begin(pg_temp.pay()) #>> '{keys,app_key}', 'app-1234', 'with the keys');
select public.fee_pay_started(pg_temp.pay(), 'bkash', true, 'bkash:P1', 5000);
select public.fee_pay_started(pg_temp.pay(), 'bkash', true, 'bkash:P2', 5000);
select is(public.fee_pay_lookup('bkash:P1') ->> 'token', pg_temp.pay(), 'the payer coming back is found');
select is(public.fee_pay_lookup('bkash:P9'), null, 'an unknown payment is not');
select is(public.fee_pay_finish('bkash:P1', 'failed', null, null, 'Cancelled'), 'failed', 'a cancelled try');
select is(public.payment_link_public(pg_temp.pay()) ->> 'status', 'open', 'leaves the link open');
select is(public.fee_pay_finish('bkash:P1', 'succeeded', 5000, 'TX1', null), 'succeeded', 'then the money came');
select is(public.payment_link_public(pg_temp.pay()) ->> 'status', 'paid', 'and the link is paid');
select is(public.fee_pay_finish('bkash:P1', 'failed', null, null, null), 'succeeded', 'a late failure changes nothing');
select is(public.fee_pay_finish('bkash:P2', 'succeeded', 5000, 'TX2', null), 'succeeded', 'the money came twice');
reset role;
select is((select count(*)::int from public.fee_payments where lead_id = pg_temp.s('l1')), 1, 'only one receipt');
select is((select reason from public.payment_attempts where ref = 'bkash:P2'), 'Paid twice: this link was already paid.', 'the second is marked');
select ok(exists (select 1 from public.notifications where user_id = 'a0000000-0000-4000-8000-00000000000a' and kind = 'payment_link'), 'and the admin is told');
set local role anon;
select is(pg_temp.info() -> 'payment', null, 'nothing more to pay');
set local role authenticated;
select pg_temp.as_user('a');
select is(jsonb_array_length(public.fee_gateway_get() -> 'recent'), 2, 'the settings screen lists the tries');
select public.fee_gateway_save('{"provider": null}');
select is(public.fee_gateway_get() ->> 'ready', 'false', 'turned off, the keys are gone');
-- Nagad (D322)
select is(public.fee_gateway_get() #> '{gateways,1}', '{"key": "nagad", "name": "Nagad", "fields": ["merchant_id", "public_key", "private_key"], "hint": null}'::jsonb,
    'Nagad asks for its own keys');
select public.fee_gateway_save('{"provider": "nagad", "live": true, "keys": {"merchant_id": "683002007", "public_key": "PUB", "private_key": "PRIV"}}');
select is(public.fee_gateway_get() ->> 'ready', 'true', 'Nagad is connected');
select ok(position('PRIV' in public.fee_gateway_get()::text) = 0, 'and its private key is not shown');
select is(public.fee_gateway_get() #> '{gateways,2,fields}', '["store_id", "store_password"]'::jsonb, 'and SSLCommerz for its own (D323)');

select * from finish();
rollback;
