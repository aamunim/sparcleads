-- Billing adjustments (§8.5.9, 8-H): coupon redemptions and limits, a one-off discount, write-off and refund credit
-- notes, deposit slips, and the invoice page link.
begin;
create extension if not exists pgtap with schema extensions;
select plan(22);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('f0000000-0000-4000-8000-00000000000f', 'platform@test.invalid');
insert into public.institutions (id, slug, name, status, trial_ends_at) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'trial', now() + interval '5 days');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
insert into public.platform_admins (user_id, role) values ('f0000000-0000-4000-8000-00000000000f', 'owner');
insert into public.platform_config (key, value) values ('billing', '{"vat_pct": 10}')
on conflict (key) do update set value = excluded.value;
update public.plan_versions v set price_monthly_bdt = 1000, price_yearly_bdt = 10000
from public.plans p where p.id = v.plan_id and p.key = 'starter';
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal2')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create temp table t (name text primary key, v jsonb);
grant all on t to authenticated, service_role, anon;

set local role authenticated;
select pg_temp.as_user('f');
select lives_ok($$select public.platform_coupon_save('{"code": "TWICE", "kind": "fixed", "value": 100, "max_per_institution": 2}')$$,
    'A coupon with a per-institution limit');
select pg_temp.as_user('a');
insert into t values ('inv', public.billing_checkout('starter', 'monthly', 'TWICE'));
select ok((select v ->> 'page_path' = v ->> 'pay_path' from t where name = 'inv'), 'An open invoice has its page');

-- settle it: a redemption is recorded
set local role service_role;
select public.billing_payment_settle((select substring(v ->> 'pay_path' from 10) from t where name = 'inv'), 'bkash', 'bkash', 'TRX7', 'succeeded', 990);
reset role;
select is((select count(*)::int from public.coupon_redemptions), 1, 'Paying records the redemption');
set local role authenticated;
select pg_temp.as_user('a');
select ok((select (i ->> 'page_path') is not null and (i ->> 'pay_path') is null from jsonb_array_elements(public.billing_status() -> 'invoices') i
           where i ->> 'status' = 'paid'), 'A paid invoice keeps its page but can''t be paid');
insert into t values ('inv2', public.billing_checkout('starter', 'monthly', 'TWICE'));
reset role;
update public.invoices set status = 'paid', paid_at = now() where id = (select (v ->> 'id')::uuid from t where name = 'inv2');
set local role authenticated;
select pg_temp.as_user('a');
select throws_ok($$select public.billing_quote('starter', 'monthly', 'TWICE')$$, '22023', 'This code has already been used.',
    'The per-institution limit holds');

-- discount
insert into t values ('inv3', public.billing_checkout('starter', 'yearly'));
select pg_temp.as_user('f');
select throws_ok($$select public.platform_invoice_discount((select (v ->> 'id')::uuid from t where name = 'inv3'), 20000, 'Too much')$$,
    '22023', null, 'At most the price');
select is((public.platform_invoice_discount((select (v ->> 'id')::uuid from t where name = 'inv3'), 2000, 'Founding customer') ->> 'total')::numeric,
    8800::numeric, 'VAT is worked out again after the discount');
reset role;
select ok((select lines @> '[{"text": "Discount", "amount": -2000}]' from public.invoices where id = (select (v ->> 'id')::uuid from t where name = 'inv3')),
    'The discount is a line');

-- slips (anon, on the page)
insert into t select 'tok3', to_jsonb(pay_token) from public.invoices where id = (select (v ->> 'id')::uuid from t where name = 'inv3');
set local role anon;
select ok(public.billing_slip_folder_ok((select v #>> '{}' from t where name = 'tok3') || '/slip-1.jpg'), 'The open invoice''s folder takes a slip');
select ok(not public.billing_slip_folder_ok((select v #>> '{}' from t where name = 'tok3') || '/x.exe'), 'Not any file type');
select ok(not public.billing_slip_folder_ok('nope/slip.jpg'), 'Not a wrong token');
select throws_ok($$select public.billing_slip_add((select v #>> '{}' from t where name = 'tok3'), 'other/slip.jpg')$$, '22023', null,
    'The path must be in the invoice folder');
select is((public.billing_slip_add((select v #>> '{}' from t where name = 'tok3'),
    (select v #>> '{}' from t where name = 'tok3') || '/slip-1.jpg', 'DBBL deposit') ->> 'slips')::int, 1, 'A slip is recorded');
select is((public.billing_page((select v #>> '{}' from t where name = 'tok3')) ->> 'slips')::int, 1, 'The page says a slip was sent');

-- write-off and refund
set local role authenticated;
select pg_temp.as_user('f');
select ok((select (i -> 'slips') @> '[{"note": "DBBL deposit"}]' from jsonb_array_elements(public.platform_invoices('open')) i),
    'Billing staff see the slip');
select is(public.platform_invoice_write_off((select (v ->> 'id')::uuid from t where name = 'inv3'), 'Closed the deal'),
    'CN-' || extract(year from now() at time zone 'Asia/Dhaka') || '-00001', 'A write-off makes a credit note');
reset role;
select is((select status from public.invoices where id = (select (v ->> 'id')::uuid from t where name = 'inv3')), 'uncollectible', 'and closes the invoice');
insert into t select 'pay', to_jsonb(id) from public.billing_payments where gateway_ref = 'TRX7';
set local role authenticated;
select pg_temp.as_user('f');
select throws_ok($$select public.platform_payment_refund((select (v #>> '{}')::uuid from t where name = 'pay'), 5000, 'Too much')$$,
    '22023', null, 'At most what was paid');
select lives_ok($$select public.platform_payment_refund((select (v #>> '{}')::uuid from t where name = 'pay'), 400, 'Part refund', 'BK-R1')$$,
    'A part refund');
select lives_ok($$select public.platform_payment_refund((select (v #>> '{}')::uuid from t where name = 'pay'), 590, 'The rest')$$,
    'and the rest');
reset role;
select is((select status from public.billing_payments where gateway_ref = 'TRX7'), 'refunded', 'Fully refunded');
select is((select count(*)::int from public.platform_audit where action in ('billing.discount', 'billing.write_off', 'billing.refund', 'billing.slip')),
    5, 'All audited');

select * from finish();
rollback;
