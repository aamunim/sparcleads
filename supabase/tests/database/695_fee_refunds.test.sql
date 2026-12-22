-- D335: an applicant's online payment goes back through the gateway.
begin;
create extension if not exists pgtap with schema extensions;
select plan(33);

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
reset role;
insert into private.fee_gateway_keys (tenant_id, gateway, keys, hint) values ('11111111-1111-4111-8111-111111111111', 'bkash', '{"app_key": "k1"}', '…k1');
-- a link of the lead that was paid online
create function pg_temp.paid(p_name text, p_amount numeric, p_gateway text, p_live boolean default true, p_txn text default null) returns void language plpgsql as $$
declare v_link uuid;
begin
    insert into public.payment_links (institution_id, lead_id, course_id, amount, head, token, expires_at)
    values ('11111111-1111-4111-8111-111111111111', pg_temp.s('l1'), 'c0a00000-0000-4000-8000-000000000001', p_amount, 'Fee',
        replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''), now() + interval '1 day') returning id into v_link;
    insert into public.payment_attempts (institution_id, link_id, gateway, live, ref, amount)
    values ('11111111-1111-4111-8111-111111111111', v_link, p_gateway, p_live, p_gateway || ':PAY-' || p_name, p_amount);
    perform public.fee_pay_finish(p_gateway || ':PAY-' || p_name, 'succeeded', p_amount, coalesce(p_txn, 'TRX-' || p_name), null);
    insert into k select p_name, payment_id from public.payment_links where id = v_link and payment_id is not null;
    insert into k values (p_name || '-link', v_link);
end $$;
select pg_temp.paid('one', 3000, 'bkash');
select pg_temp.paid('nagad', 500, 'nagad');
select is((select sum(amount)::int from public.fee_payments), 3500, 'two payments came in online');
select set_config('app.lead_system_write', 'on', true);
update public.leads set stage_id = (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and kind = 'lost' order by sort_order limit 1),
    lost_at = now() where id = pg_temp.s('l1');
select set_config('app.lead_system_write', 'off', true);
create function pg_temp.back(p_amount numeric, p_pay text default 'one') returns jsonb language sql as $$
    select public.record_refund(pg_temp.s('l1'), jsonb_build_object('amount', p_amount, 'reason', 'Changed their mind', 'online_payment', pg_temp.s(p_pay))) $$;
grant execute on function pg_temp.back(numeric, text) to authenticated;

set local role authenticated;
select pg_temp.as_user('c');
select throws_ok($$ select pg_temp.back(100) $$, '42501', null, 'a counsellor cannot');
select is(public.fee_refund_info(pg_temp.s('l1')) -> 'online', '[]'::jsonb, 'and is offered nothing');
select pg_temp.as_user('a');
select is(jsonb_path_query_array(public.fee_refund_info(pg_temp.s('l1')) -> 'online', '$[*].left')::text, '[3000.00]', 'only what bKash can return; Nagad stays by hand');
select throws_ok($$ select pg_temp.back(100, 'nagad') $$, '55000', null, 'Nagad is refused');
select throws_ok($$ select pg_temp.back(3001) $$, '22023', null, 'not more than that payment');
select is(pg_temp.back(1000) ->> 'status', 'sending', 'sent');
select is((select count(*)::int from public.fee_payments where kind = 'refund'), 0, 'no receipt before the gateway says yes');
select throws_ok($$ select pg_temp.back(100) $$, '55000', null, 'one at a time');
select throws_ok($$ select public.record_refund(pg_temp.s('l1'), '{"amount": 100, "method": "Cash", "reason": "x"}') $$, '55000', null, 'nor by hand meanwhile');
select throws_ok($$ select public.void_payment(pg_temp.s('one'), 'x') $$, '55000', null, 'nor void');
select throws_ok($$ select public.fee_refund_claim() $$, '42501', null, 'only the worker takes them');

reset role;
set local role service_role;
insert into t select 'claim', public.fee_refund_claim()::text;
select is((select v::jsonb -> 0 ->> 'payment_id' || '/' || (v::jsonb -> 0 ->> 'txn') from t where name = 'claim'), 'PAY-one/TRX-one', 'the gateway''s own numbers');
select is((select v::jsonb -> 0 #>> '{keys,app_key}' from t where name = 'claim'), 'k1', 'with the institution''s keys');
select is(public.fee_refund_claim(), '[]'::jsonb, 'handed out once');
select public.fee_refund_done((select (v::jsonb -> 0 ->> 'id')::uuid from t where name = 'claim'), 'done', 'RF1');
select throws_ok($$ select public.fee_refund_done((select (v::jsonb -> 0 ->> 'id')::uuid from t where name = 'claim'), 'done', 'RF1') $$, '22023', null, 'closed once');
reset role;
select is((select amount::int || ' ' || method || ' ' || txn_id from public.fee_payments where kind = 'refund'), '1000 bKash RF1', 'now it has a receipt');
select is(private.lead_paid(pg_temp.s('l1'))::int, 2500, 'and counts');
select is((select count(*)::int from public.notifications where kind = 'payment_link' and dedupe like 'fee-refund:%'), 1, 'the person who asked is told');
set local role authenticated;
select throws_ok($$ select public.void_payment((select id from public.fee_payments where kind = 'refund'), 'x') $$, '55000', null, 'money that really went cannot be voided');
select throws_ok($$ select pg_temp.back(2001) $$, '22023', null, 'the rest of that payment is 2000');

-- no clear answer
select pg_temp.back(500);
reset role;
select public.fee_refund_claim();
update private.fee_gateway_refunds set started_at = now() - interval '11 minutes' where status = 'working';
select is(public.fee_refund_claim(), '[]'::jsonb, 'never sent again by itself');
set local role authenticated;
select is(public.fee_refund_info(pg_temp.s('l1')) #>> '{last,status}', 'unknown', 'it waits for a person');
select throws_ok($$ select pg_temp.back(100) $$, '55000', null, 'and blocks another one');
select public.fee_refund_resolve((public.fee_refund_info(pg_temp.s('l1')) #>> '{last,id}')::uuid, false);
select is((select count(*)::int from public.fee_payments where kind = 'refund'), 1, 'it had not gone: nothing recorded');
select throws_ok($$ select public.fee_refund_resolve((public.fee_refund_info(pg_temp.s('l1')) #>> '{last,id}')::uuid, true) $$, '22023', null, 'answered once');

-- money without a receipt: the same link paid twice, a test, another amount
reset role;
insert into public.payment_attempts (institution_id, link_id, gateway, live, ref, amount) values
    ('11111111-1111-4111-8111-111111111111', pg_temp.s('one-link'), 'bkash', true, 'bkash:PAY-twice', 3000),
    ('11111111-1111-4111-8111-111111111111', pg_temp.s('one-link'), 'bkash', false, 'bkash:PAY-test', 3000);
select public.fee_pay_finish('bkash:PAY-twice', 'succeeded', 3000, 'TRX-twice', null), public.fee_pay_finish('bkash:PAY-test', 'succeeded', 3000, 'TRX-test', null);
insert into k select 'twice', id from public.payment_attempts where ref = 'bkash:PAY-twice';
insert into k select 'test', id from public.payment_attempts where ref = 'bkash:PAY-test';
insert into k select 'normal', id from public.payment_attempts where ref = 'bkash:PAY-one';
set local role authenticated;
select is((select jsonb_agg(x ->> 'id') from jsonb_array_elements(public.fee_gateway_get() -> 'recent') x where (x ->> 'loose')::boolean), jsonb_build_array(pg_temp.s('twice')), 'only the second payment is loose');
select throws_ok($$ select public.fee_attempt_refund(pg_temp.s('normal'), 'x') $$, '55000', null, 'one with a receipt goes by the lead page');
select throws_ok($$ select public.fee_attempt_refund(pg_temp.s('test'), 'x') $$, '55000', null, 'a test has no money');
select is(public.fee_attempt_refund(pg_temp.s('twice'), 'Paid twice') ->> 'status', 'sending', 'the second payment goes back');
reset role;
select public.fee_refund_done((public.fee_refund_claim() -> 0 ->> 'id')::uuid, 'done', 'RF2');
select is((select count(*)::int from public.fee_payments where kind = 'refund'), 1, 'it had no receipt, so the refund has none');
set local role authenticated;
select throws_ok($$ select public.fee_attempt_refund(pg_temp.s('twice'), 'again') $$, '55000', null, 'and cannot go twice');
select pg_temp.as_user('b');
select throws_ok($$ select public.fee_attempt_refund(pg_temp.s('twice'), 'x') $$, '42501', null, 'only who manages settings');

select * from finish();
rollback;
