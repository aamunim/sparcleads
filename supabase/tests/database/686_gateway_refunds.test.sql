-- Refunds through the gateway, and asking again about payments whose payer never came back (D324).
begin;
begin;
create extension if not exists pgtap with schema extensions;
select plan(26);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('f0000000-0000-4000-8000-00000000000f', 'platform@test.invalid');
insert into public.institutions (id, slug, name, status, paid_until) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active', now() + interval '20 days');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
insert into public.platform_admins (user_id, role) values ('f0000000-0000-4000-8000-00000000000f', 'owner');
insert into public.platform_config (key, value) values ('billing', '{"vat_pct": 0}')
on conflict (key) do update set value = excluded.value;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal2')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create temp table t (name text primary key, v jsonb);
grant all on t to authenticated, service_role, anon;
create function pg_temp.bal(k text) returns integer language sql as $$
    select balance from public.credit_wallets where institution_id = '11111111-1111-4111-8111-111111111111' and kind = k $$;


insert into public.invoices (id, institution_id, number, kind, lines, subtotal, discount, vat_rate, vat_amount, total, due_at, buyer, seller, status)
values ('1f000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'INV-T-1', 'manual', '[]', 1000, 0, 0, 0, 1000, now(), '{}', '{}', 'paid');
insert into public.billing_payments (id, institution_id, invoice_id, method, gateway, gateway_ref, gateway_txn, amount, status) values
    ('9a000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', '1f000000-0000-4000-8000-000000000001', 'bkash', 'bkash', 'bkash:PAY1', 'TRX1', 1000, 'succeeded'),
    ('9a000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', '1f000000-0000-4000-8000-000000000001', 'nagad', 'nagad', 'nagad:N1', 'TRX2', 500, 'succeeded'),
    ('9a000000-0000-4000-8000-000000000003', '11111111-1111-4111-8111-111111111111', '1f000000-0000-4000-8000-000000000001', 'card', 'sslcommerz', 'sslcommerz:S1', null, 700, 'pending'),
    ('9a000000-0000-4000-8000-000000000004', '11111111-1111-4111-8111-111111111111', '1f000000-0000-4000-8000-000000000001', 'bkash', 'bkash', 'bkash:NEW', null, 700, 'pending');
update public.billing_payments set created_at = now() - interval '20 minutes' where gateway_ref = 'sslcommerz:S1';
create function pg_temp.pay() returns uuid language sql as $$ select '9a000000-0000-4000-8000-000000000001'::uuid $$;
grant execute on function pg_temp.pay() to authenticated, service_role;

set local role authenticated;
select pg_temp.as_user('a');
select throws_ok($$select public.platform_gateway_refund(pg_temp.pay(), 100, 'please')$$, '42501', null, 'Institutions cannot refund');
select throws_ok($$select public.gateway_refund_claim(1)$$, '42501', null, 'nor take a refund job');
select pg_temp.as_user('f');
select throws_ok($$select public.platform_gateway_refund('9a000000-0000-4000-8000-000000000002', 100, 'by mistake')$$, '22023', null, 'Nagad is refunded by hand');
select throws_ok($$select public.platform_gateway_refund(pg_temp.pay(), 1001, 'too much')$$, '22023', null, 'Not more than was paid');
select lives_ok($$select public.platform_gateway_refund(pg_temp.pay(), 400, 'Wrong plan')$$, 'A part goes to the gateway');
select throws_ok($$select public.platform_gateway_refund(pg_temp.pay(), 100, 'again')$$, '22023', null, 'one at a time');
select throws_ok($$select public.platform_payment_refund(pg_temp.pay(), 100, 'by hand')$$, '22023', null, 'and not by hand meanwhile');

set local role service_role;
insert into t values ('job', public.gateway_refund_claim(5) -> 0);
select is((select v - 'id' from t where name = 'job'), '{"gateway": "bkash", "payment_id": "PAY1", "txn": "TRX1", "amount": 400, "reason": "Wrong plan", "number": "INV-T-1"}'::jsonb
    || jsonb_build_object('amount', 400.00), 'The worker gets what bKash needs');
select is(public.gateway_refund_claim(5), '[]'::jsonb, 'and never twice');
select public.gateway_refund_done((select (v ->> 'id')::uuid from t where name = 'job'), 'done', 'RF9');
reset role;
select is((select via || ' ' || reference || ' ' || amount from public.credit_notes), 'gateway RF9 400.00', 'A credit note through the gateway');
select is((select status from public.billing_payments where id = pg_temp.pay()), 'succeeded', 'A part back: the payment still stands');
select throws_ok($$select public.gateway_refund_done((select (v ->> 'id')::uuid from t where name = 'job'), 'done', 'RF9')$$, '22023', null, 'It is closed once');

-- no clear answer
set local role authenticated;
select pg_temp.as_user('f');
select public.platform_gateway_refund(pg_temp.pay(), 600, 'The rest');
reset role;
update private.gateway_refunds set status = 'working', started_at = now() - interval '11 minutes' where status = 'queued';
set local role service_role;
select is(public.gateway_refund_claim(5), '[]'::jsonb, 'A refund that may have gone is not sent again');
set local role authenticated;
select pg_temp.as_user('f');
insert into t select 'open', x from jsonb_array_elements(public.platform_invoices()) i, jsonb_array_elements(i -> 'payments') x where x ->> 'id' = pg_temp.pay()::text;
select is((select v #>> '{gateway_refund,status}' from t where name = 'open'), 'unknown', 'Staff see that it needs a look');
select ok(not (select v::text like '%can_gateway": false%' from t where name = 'open'), 'and what the gateway can do');
select throws_ok($$select public.platform_gateway_refund(pg_temp.pay(), 1, 'more')$$, '22023', null, 'Nothing new until then');
select ok(public.platform_gateway_refund_resolve((select (v #>> '{gateway_refund,id}')::uuid from t where name = 'open'), true, 'RF10', 'Seen in the panel') like 'CN-%',
    'They say it went: a credit note');
select throws_ok($$select public.platform_gateway_refund_resolve((select (v #>> '{gateway_refund,id}')::uuid from t where name = 'open'), true, 'RF10', 'Again')$$, '22023', null, 'once');
reset role;
select is((select status from public.billing_payments where id = pg_temp.pay()), 'refunded', 'All of it back');
select is((select count(*)::int from public.platform_audit where action like 'billing.gateway_refund%'), 3, 'All of it in the audit log');

-- payers who never came back
select is((select array_agg(ref) from private.gateway_pending()), array['sslcommerz:S1'], 'Asked about after 10 minutes');
set local role service_role;
select is(public.gateway_pending_claim(), '[{"scope": "bill", "ref": "sslcommerz:S1", "gateway": "sslcommerz"}]'::jsonb, 'The worker asks');
select is(public.gateway_pending_claim(), '[]'::jsonb, 'and then waits');
reset role;
update private.gateway_asks set last_at = now() - interval '41 minutes';
select is((select count(*)::int from private.gateway_pending()), 1, 'It asks again later');
update private.gateway_asks set asked = 5, last_at = now() - interval '3 days';
select is((select count(*)::int from private.gateway_pending()), 0, 'but not for ever');
select is(private.billing_worker_kick(), 'idle', 'With nothing to do nobody is woken');
select * from finish();
rollback;
