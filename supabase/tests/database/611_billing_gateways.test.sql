-- Gateway payments for platform invoices (§8.5.8, 8-L): begin only for an open invoice with the gateway on,
-- started records a pending payment, finish settles it once (idempotent), a mismatch stays pending and is
-- audited, and only the service role can call these.
begin;
create extension if not exists pgtap with schema extensions;
select plan(13);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status, trial_ends_at) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'grace', now() - interval '2 days');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner');
insert into public.platform_config (key, value) values ('billing', '{"vat_pct": 0, "gateways": ["bkash"]}')
on conflict (key) do update set value = excluded.value;
insert into public.invoices (id, institution_id, number, kind, total, status, pay_token, plan_version_id, period) values
    ('99999999-9999-4999-8999-999999999991', '11111111-1111-4111-8111-111111111111', 'INV-T-1', 'subscription', 2000, 'open',
     'tok-one-aaaaaaaaaaaaaaaa', (select v.id from public.plan_versions v join public.plans p on p.id = v.plan_id where p.key = 'starter'
                                 order by v.version desc limit 1), 'monthly'),
    ('99999999-9999-4999-8999-999999999992', '11111111-1111-4111-8111-111111111111', 'INV-T-2', 'manual', 500, 'open',
     'tok-two-aaaaaaaaaaaaaaaa', null, 'monthly');

set local role authenticated;
select throws_ok($$select public.billing_gateway_begin('tok-one-aaaaaaaaaaaaaaaa', 'bkash')$$, '42501', null,
    'Signed-in people can''t call the gateway functions');
reset role;
set local role service_role;
select is(public.billing_gateway_begin('tok-one-aaaaaaaaaaaaaaaa', 'bkash'), '{"number": "INV-T-1", "total": 2000}'::jsonb,
    'Begin gives the number and total of an open invoice');
select throws_ok($$select public.billing_gateway_begin('tok-one-aaaaaaaaaaaaaaaa', 'nagad')$$, '22023', null,
    'only for a gateway that is turned on');
select throws_ok($$select public.billing_gateway_begin('nope', 'bkash')$$, 'P0002', null, 'and only for a real open invoice');
select throws_ok($$select public.billing_gateway_started('tok-one-aaaaaaaaaaaaaaaa', 'bkash', 'nagad:X1', 2000)$$, '22023', null,
    'The reference must belong to the gateway');
select is(public.billing_gateway_started('tok-one-aaaaaaaaaaaaaaaa', 'bkash', 'bkash:TR0011A', 2000) ->> 'status', 'pending',
    'Started records a pending payment');
select is(public.billing_gateway_lookup('bkash:TR0011A') ->> 'token', 'tok-one-aaaaaaaaaaaaaaaa', 'The callback finds it by reference');
select is(public.billing_gateway_finish('bkash:TR0011A', 'succeeded', 2000, 'BFX1', null) ->> 'invoice_status', 'paid',
    'Finish settles it and pays the invoice');
select is(public.billing_gateway_finish('bkash:TR0011A', 'succeeded', 2000, 'BFX1', null) ->> 'again', 'true', 'Twice is harmless');
reset role;
select is((select status from public.institutions where slug = 'test-one'), 'active', 'The institution is active again');
select is((select gateway_txn || ':' || method from public.billing_payments where gateway_ref = 'bkash:TR0011A'), 'BFX1:bkash',
    'with the bKash transaction id kept');
set local role service_role;
select public.billing_gateway_started('tok-two-aaaaaaaaaaaaaaaa', 'bkash', 'bkash:TR0011B', 500);
select is(public.billing_gateway_finish('bkash:TR0011B', 'pending', 50, 'BFX2', 'Amount 50 does not match the invoice 500') ->> 'status',
    'pending', 'A mismatch stays pending');
reset role;
select ok(exists (select 1 from public.platform_audit where action = 'billing.gateway_check'), 'and is put in front of billing staff');

select * from finish();
rollback;
