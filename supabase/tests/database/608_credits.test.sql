-- Credit wallets and top-ups (§8.5.8, 8-I): packs bought through an invoice, lots used in expiry order, low and empty
-- alerts once, expiry, monthly included credits, staff adjustments.
begin;
create extension if not exists pgtap with schema extensions;
select plan(19);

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

set local role authenticated;
select pg_temp.as_user('f');
select lives_ok($$select public.platform_credit_pack_save('{"key": "sms_1000", "kind": "sms", "credits": 1000, "price_bdt": 500,
    "name_en": "1,000 SMS", "name_bn": "১,০০০ SMS"}')$$, 'A pack is made');
select pg_temp.as_user('c');
select throws_ok($$select public.credit_topup_checkout('sms_1000')$$, '42501', null, 'Only the owner buys credits');
select pg_temp.as_user('a');
select ok(public.credits_status() -> 'packs' @> '[{"key": "sms_1000", "credits": 1000}]', 'The owner sees the packs');
insert into t values ('inv', public.credit_topup_checkout('sms_1000'));
select is((select (v ->> 'total')::numeric from t where name = 'inv'), 500::numeric, 'A top-up invoice');

set local role service_role;
select public.billing_payment_settle((select substring(v ->> 'pay_path' from 10) from t where name = 'inv'), 'bkash', 'bkash', 'TRX-C1', 'succeeded', 500);
reset role;
select is(pg_temp.bal('sms'), 1000, 'Paying adds the credits');
select ok((select expires_at between now() + interval '11 months' and now() + interval '13 months' from public.credit_ledger
           where reason = 'topup'), 'Bought credits last 12 months');
select is((select status from public.institutions where id = '11111111-1111-4111-8111-111111111111'), 'active', 'A top-up does not touch the plan');

-- staff adjustment, used in expiry order
set local role authenticated;
select pg_temp.as_user('f');
select throws_ok($$select public.platform_credit_adjust('11111111-1111-4111-8111-111111111111', 'sms', 100, '')$$, '22023', null, 'A reason is needed');
select is(public.platform_credit_adjust('11111111-1111-4111-8111-111111111111', 'sms', 100, 'Goodwill'), 1100, 'Staff add credits');
reset role;
update public.credit_ledger set expires_at = now() + interval '10 days' where reason = 'adjustment';
select ok(private.credit_use('11111111-1111-4111-8111-111111111111', 'sms', 150, 'sms:batch1'), 'Credits are spent');
select is((select remaining from public.credit_ledger where reason = 'adjustment' and delta > 0), 0, 'The lot that expires first goes first');
select is((select remaining from public.credit_ledger where reason = 'topup'), 950, 'then the next');
select ok(not private.credit_use('11111111-1111-4111-8111-111111111111', 'sms', 5000, 'sms:big'), 'Not enough credit: nothing is spent');
select is(pg_temp.bal('sms'), 950, 'The balance is unchanged');

-- alerts
select private.credit_use('11111111-1111-4111-8111-111111111111', 'sms', 800, 'sms:batch2');
select private.credit_use('11111111-1111-4111-8111-111111111111', 'sms', 10, 'sms:batch3');
select is((select count(*)::int from public.notifications where kind = 'billing' and dedupe like 'credit-low-%'), 1, 'Low credit is told once');
select private.credit_use('11111111-1111-4111-8111-111111111111', 'sms', 140, 'sms:batch4');
select is((select count(*)::int from public.notifications where kind = 'billing' and dedupe like 'credit-empty-%'), 1, 'and empty once');

-- included credits and expiry
update public.plan_versions v set included_credits = '{"ai": 50}' from public.plans p where p.id = v.plan_id and p.key = 'starter';
insert into public.subscriptions (institution_id, plan_version_id, period, renews_at)
select '11111111-1111-4111-8111-111111111111', v.id, 'monthly', now() + interval '20 days'
from public.plan_versions v join public.plans p on p.id = v.plan_id where p.key = 'starter' order by v.version desc limit 1
on conflict (institution_id) do update set plan_version_id = excluded.plan_version_id;
select private.credits_daily();
select is(pg_temp.bal('ai'), 50, 'The plan''s monthly AI credits arrive');
select private.credits_daily();
select is(pg_temp.bal('ai'), 50, 'only once a month');
update public.credit_wallets set included_at = now() - interval '32 days' where kind = 'ai';
select private.credit_use('11111111-1111-4111-8111-111111111111', 'ai', 20, 'ai:x');
select private.credits_daily();
select is(pg_temp.bal('ai'), 50, 'A new month: last month''s included credits expire, the new ones arrive');

select * from finish();
rollback;
