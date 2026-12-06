-- Plan changes and dunning (§8.5.3, §8.5.7, 8-J): prorated upgrade, scheduled downgrade used by the renewal,
-- auto-renew off, past due → grace → read-only with one notice per step, and a paid-ahead plan starting on its date.
begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'babul@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status, paid_until) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active', now() + interval '5 days'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active', now() - interval '1 hour'),
    ('33333333-3333-4333-8333-333333333333', 'test-three', 'Test Three', 'active', now() + interval '20 days');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('22222222-2222-4222-8222-222222222222', 'b0000000-0000-4000-8000-00000000000b', 'owner'),
    ('33333333-3333-4333-8333-333333333333', 'b0000000-0000-4000-8000-00000000000b', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
insert into public.platform_config (key, value) values ('billing', '{"vat_pct": 5}')
on conflict (key) do update set value = excluded.value;
update public.plan_versions v set price_monthly_bdt = 2000, price_yearly_bdt = 20000 from public.plans p where p.id = v.plan_id and p.key = 'starter';
update public.plan_versions v set price_monthly_bdt = 4000, price_yearly_bdt = 40000 from public.plans p where p.id = v.plan_id and p.key = 'growth';
create function pg_temp.ver(p text) returns uuid language sql as $$
    select v.id from public.plan_versions v join public.plans pl on pl.id = v.plan_id where pl.key = p order by v.version desc limit 1 $$;
insert into public.subscriptions (institution_id, plan_version_id, period)
select i, pg_temp.ver('starter'), 'monthly'
from unnest(array['11111111-1111-4111-8111-111111111111', '22222222-2222-4222-8222-222222222222',
                  '33333333-3333-4333-8333-333333333333']::uuid[]) i;
update public.subscriptions set next_plan_version_id = pg_temp.ver('growth'), next_period = 'monthly', next_at = now() - interval '1 minute'
where institution_id = '33333333-3333-4333-8333-333333333333';
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal2')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create temp table t (name text primary key, v jsonb);
grant all on t to authenticated;

set local role authenticated;
select pg_temp.as_user('c');
select throws_ok($$select public.billing_auto_renew(false)$$, '42501', null, 'A counsellor can''t change renewal');
select pg_temp.as_user('a');
insert into t values ('q', public.billing_quote('growth', 'monthly'));
select is((select v ->> 'mode' from t where name = 'q'), 'upgrade', 'A dearer plan for the same period is an upgrade');
select ok((select (v ->> 'subtotal')::numeric between 250 and 400 from t where name = 'q'), 'charged for the days left only');
select is((select (v ->> 'total')::numeric - (v ->> 'subtotal')::numeric from t where name = 'q'),
    (select round((v ->> 'subtotal')::numeric * 0.05) from t where name = 'q'), 'with VAT');
insert into t values ('up', public.billing_checkout('growth', 'monthly'));
select is((select v ->> 'kind' from t where name = 'up'), 'upgrade', 'Checkout makes an upgrade invoice');
reset role;
insert into t values ('until', to_jsonb((select paid_until from public.institutions where slug = 'test-one')));
select private.invoice_paid((select (v ->> 'id')::uuid from t where name = 'up'));
select is((select plan_version_id from public.subscriptions where institution_id = '11111111-1111-4111-8111-111111111111'),
    pg_temp.ver('growth'), 'Paying it moves the plan up at once');
select is((select to_jsonb(paid_until) from public.institutions where slug = 'test-one'), (select v from t where name = 'until'),
    'and the paid period stays');

set local role authenticated;
select is(public.billing_quote('starter', 'monthly') ->> 'mode', 'scheduled', 'A cheaper plan waits for the period end');
select is((public.billing_checkout('starter', 'monthly') ->> 'period_start')::timestamptz,
    (select paid_until from public.institutions where slug = 'test-one'), 'or paid ahead from the end of the paid period');
select is(public.billing_quote('growth', 'yearly') ->> 'mode', 'scheduled', 'and so does another period');
select lives_ok($$select public.billing_plan_schedule('starter', 'monthly')$$, 'The owner schedules it');
select ok(public.billing_status() -> 'subscription' @> '{"plan": "growth", "next_plan": "starter", "auto_renew": true}',
    'The app shows the plan and the change to come');
reset role;
select private.billing_daily();
select is((select plan_version_id from public.invoices where institution_id = '11111111-1111-4111-8111-111111111111'
           and kind = 'renewal' and status = 'open'), pg_temp.ver('starter'), 'The renewal uses the scheduled plan');
set local role authenticated;
select public.billing_plan_schedule_cancel();
reset role;
select is((select count(*)::int from public.invoices where institution_id = '11111111-1111-4111-8111-111111111111'
           and kind = 'renewal' and status = 'open'), 0, 'Cancelling the change voids that renewal');
set local role authenticated;
select public.billing_auto_renew(false);
select ok(public.billing_status() -> 'subscription' @> '{"auto_renew": false}', 'Auto-renew can be turned off');
reset role;
select private.billing_daily();
select is((select count(*)::int from public.invoices where institution_id = '11111111-1111-4111-8111-111111111111'
           and kind = 'renewal' and status = 'open'), 0, 'and then no renewal is made');

-- the hourly lifecycle
update public.institutions set paid_until = now() - interval '1 hour' where slug = 'test-one';
select private.subscription_lifecycle();
select is((select status from public.institutions where slug = 'test-one'), 'grace', 'With auto-renew off the plan ends in grace');
select is((select status from public.institutions where slug = 'test-two'), 'past_due', 'An unpaid period end is past due');
select is((select count(*)::int from public.notifications where institution_id = '22222222-2222-4222-8222-222222222222'
           and dedupe like 'past-due-%'), 1, 'and the owner is told');
select is((select plan_version_id from public.subscriptions where institution_id = '33333333-3333-4333-8333-333333333333'),
    pg_temp.ver('growth'), 'A plan paid ahead starts on its date');
select private.subscription_lifecycle();
select is((select status from public.institutions where slug = 'test-two'), 'past_due', 'Past due lasts past_due_days');
update public.institutions set status_changed_at = now() - interval '8 days' where slug = 'test-two';
select private.subscription_lifecycle();
select is((select status from public.institutions where slug = 'test-two'), 'grace', 'then grace');
update public.institutions set status_changed_at = now() - interval '15 days' where slug = 'test-two';
select private.subscription_lifecycle();
select is((select status from public.institutions where slug = 'test-two'), 'read_only', 'then read-only');
select is((select count(*)::int from public.notifications where institution_id = '22222222-2222-4222-8222-222222222222'
           and kind = 'billing'), 3, 'one notice per step');

select * from finish();
rollback;
