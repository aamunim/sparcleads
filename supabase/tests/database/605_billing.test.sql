-- Billing (§8.5, 8-F): quote with coupon and VAT, checkout invoice, the public page, idempotent settlement that
-- reactivates a lapsed institution, duplicates, bank confirmation, adjustments, renewal invoices and trial notices.
begin;
create extension if not exists pgtap with schema extensions;
select plan(30);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('f0000000-0000-4000-8000-00000000000f', 'platform@test.invalid');
insert into public.institutions (id, slug, name, status, trial_ends_at) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'grace', now() - interval '2 days'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'trial', now() + interval '3 days' - interval '1 hour');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('22222222-2222-4222-8222-222222222222', 'c0000000-0000-4000-8000-00000000000c', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
insert into public.platform_admins (user_id, role) values ('f0000000-0000-4000-8000-00000000000f', 'owner');
insert into public.platform_config (key, value) values ('billing', '{"vat_pct": 5, "seller": {"name": "Platform Ltd"}, "bank": "Bank A, account 123"}')
on conflict (key) do update set value = excluded.value;
update public.plan_versions v set price_monthly_bdt = 2000, price_yearly_bdt = 20000
from public.plans p where p.id = v.plan_id and p.key = 'starter';
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal2')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create temp table t (name text primary key, v jsonb);
grant all on t to authenticated, service_role, anon;

set local role authenticated;
select pg_temp.as_user('c');
select throws_ok($$select public.billing_status()$$, '42501', null, 'A counsellor can''t see billing');
select pg_temp.as_user('f');
select lives_ok($$select public.platform_coupon_save('{"code": "WELCOME20", "kind": "percent", "value": 20, "months": 1, "plans": ["starter"]}')$$,
    'A coupon is made');
select pg_temp.as_user('a');
select ok(public.billing_status() @> '{"status": "grace", "can_manage": true}', 'The owner sees the status');
select ok(public.billing_status() -> 'plans' @> '[{"key": "starter"}]', 'and plans with a price');
select is((public.billing_quote('starter', 'monthly') ->> 'total')::numeric, 2100::numeric, 'VAT is added');
select is((public.billing_quote('starter', 'monthly', 'welcome20') ->> 'total')::numeric, 1680::numeric, 'A coupon takes 20 % off before VAT');
select throws_ok($$select public.billing_quote('growth', 'monthly', 'WELCOME20')$$, '22023', 'This code is not valid for this plan.',
    'A coupon only for its plans');
select throws_ok($$select public.billing_quote('starter', 'monthly', 'NOPE')$$, '22023', 'This code is not valid.', 'An unknown code');
insert into t values ('inv', public.billing_checkout('starter', 'monthly', 'WELCOME20', '{"legal_name": "Test One Ltd", "phone": "01300000501"}'));
select ok((select v ->> 'number' like 'INV-____-00001' from t where name = 'inv'), 'The invoice has a number');
select ok((select (v ->> 'pay_path') like '/billing/%' from t where name = 'inv'), 'and a page to pay');
select is((select v #>> '{lines,1,amount}' from t where name = 'inv'), '-400', 'The discount is a line');
insert into t values ('inv2', public.billing_checkout('starter', 'monthly'));
reset role;
select is((select status from public.invoices where id = (select (v ->> 'id')::uuid from t where name = 'inv')), 'void',
    'A new checkout voids the earlier one');

-- the public page
set local role anon;
select is(public.billing_page((select substring(v ->> 'pay_path' from 10) from t where name = 'inv2')) ->> 'institution', 'Test One',
    'The page shows the invoice to anyone with the link');
select ok(not (public.billing_page((select substring(v ->> 'pay_path' from 10) from t where name = 'inv2'))::text like '%01300000501%'),
    'without the buyer''s phone');
select is(public.billing_page('nope'), null, 'A wrong token shows nothing');
select throws_ok($$select public.billing_payment_settle('x', 'bkash', 'bkash', 'r', 'succeeded', 1)$$, '42501', null,
    'Only the server settles');

-- settlement
set local role service_role;
insert into t select 'tok', to_jsonb(substring(v ->> 'pay_path' from 10)) from t where name = 'inv2';
select is(public.billing_payment_settle((select v #>> '{}' from t where name = 'tok'), 'bkash', 'bkash', 'TRX1', 'pending', 2100) ->> 'invoice_status',
    'open', 'Pending leaves the invoice open');
select is(public.billing_payment_settle((select v #>> '{}' from t where name = 'tok'), 'bkash', 'bkash', 'TRX1', 'succeeded', 2100) ->> 'invoice_status',
    'paid', 'Success pays it');
select is((public.billing_payment_settle((select v #>> '{}' from t where name = 'tok'), 'bkash', 'bkash', 'TRX1', 'succeeded', 2100) ->> 'again')::boolean,
    true, 'The same callback again changes nothing');
select is((public.billing_payment_settle((select v #>> '{}' from t where name = 'tok'), 'nagad', 'nagad', 'TRX2', 'succeeded', 2100) ->> 'duplicate')::boolean,
    true, 'A second payment is kept as a duplicate');
reset role;
select is((select status from public.institutions where id = '11111111-1111-4111-8111-111111111111'), 'active', 'Paying reactivates');
select ok((select paid_until between now() + interval '27 days' and now() + interval '32 days' from public.institutions
           where id = '11111111-1111-4111-8111-111111111111'), 'for one month, not two');
select is((select p.key from public.subscriptions s join public.plan_versions v on v.id = s.plan_version_id join public.plans p on p.id = v.plan_id
           where s.institution_id = '11111111-1111-4111-8111-111111111111'), 'starter', 'on the plan bought');
select is((select count(*)::int from public.notifications where user_id = 'a0000000-0000-4000-8000-00000000000a' and kind = 'billing'), 1,
    'The owner is told');

-- renewal and trial notices
update public.institutions set paid_until = now() + interval '5 days' where id = '11111111-1111-4111-8111-111111111111';
select ok(private.billing_daily() >= 2, 'The daily run makes a renewal invoice and a trial reminder');
select is((select count(*)::int from public.invoices where kind = 'renewal' and institution_id = '11111111-1111-4111-8111-111111111111'), 1,
    'One renewal invoice');
select is((select count(*)::int from public.notifications where user_id = 'c0000000-0000-4000-8000-00000000000c' and kind = 'billing'
           and institution_id = '22222222-2222-4222-8222-222222222222'), 1, 'The trial owner is reminded');

-- platform
insert into t select 'renewal', to_jsonb(id) from public.invoices where kind = 'renewal';
set local role authenticated;
select pg_temp.as_user('f');
select lives_ok($$select public.platform_billing_confirm((select (v #>> '{}')::uuid from t where name = 'renewal'), 'DBBL-778899', 'Slip checked')$$,
    'A bank transfer is confirmed');
select is((public.platform_billing_adjust('22222222-2222-4222-8222-222222222222', 'extend_trial', 7, 'Asked for more time') ->> 'trial_ends_at')::timestamptz
    > now() + interval '9 days', true, 'A trial can be extended');
reset role;
select is((select count(*)::int from public.platform_audit where action in ('billing.confirm', 'billing.extend_trial', 'coupon.save')), 3,
    'Adjustments are audited');

select * from finish();
rollback;
