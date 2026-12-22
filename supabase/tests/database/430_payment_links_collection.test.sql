-- Payment links (§3.18) and the Collection report (§3.10 8.7).
begin;
create extension if not exists pgtap with schema extensions;
select plan(19);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');

create temp table k (name text primary key, id uuid, t text);
grant all on k to authenticated, anon;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;

insert into public.courses (institution_id, name) values ('11111111-1111-4111-8111-111111111111', 'Class 6');
insert into k (name, id) select 'course', id from public.courses where name = 'Class 6';
insert into public.course_fees (institution_id, course_id, name, amount, sort_order) values
    ('11111111-1111-4111-8111-111111111111', pg_temp.s('course'), 'Admission fee', 5000, 1);
set local role authenticated;

select pg_temp.as_user('c');
insert into k (name, id) values ('l1', public.create_lead('{"name": "Rahim Uddin", "phone": "01300000096"}', array[pg_temp.s('course')]));
select public.start_negotiation(pg_temp.s('l1'), pg_temp.s('course'));

select is((public.lead_payment_links(pg_temp.s('l1')) ->> 'online')::boolean, false, 'no gateway yet');
select throws_ok($$select public.payment_link_create(pg_temp.s('l1'))$$, '55000',
    'Online payment is not set up for this institution yet.', 'no link without a gateway');

reset role;
insert into public.app_settings (institution_id, key, value)
values ('11111111-1111-4111-8111-111111111111', 'fees',
    (select default_value from public.setting_definitions where key = 'fees')
    || jsonb_build_object('payments', (select default_value -> 'payments' from public.setting_definitions where key = 'fees')
        || '{"gateway": {"provider": "bkash", "link_hours": 48}}'));
insert into public.institution_modules (institution_id, module_key, enabled) values ('11111111-1111-4111-8111-111111111111', 'online_payment', true);
insert into private.fee_gateway_keys (tenant_id, gateway, keys) values ('11111111-1111-4111-8111-111111111111', 'bkash', '{}');
set local role authenticated;

select is(public.lead_payment_links(pg_temp.s('l1')) ->> 'gateway', 'bKash', 'the gateway''s name');
insert into k (name, id, t) select 'link', (x ->> 'id')::uuid, x ->> 'token' from public.payment_link_create(pg_temp.s('l1'), 2000) x;
select is((select amount from public.payment_links where id = pg_temp.s('link')), 2000::numeric, 'a link for part of the fee');
select ok((select expires_at between now() + interval '47 hours' and now() + interval '49 hours' from public.payment_links
    where id = pg_temp.s('link')), 'open for the set hours');
select throws_ok($$select public.payment_link_create(pg_temp.s('l1'), 3500)$$, '22023',
    'That is more than the amount due (৳3000.00), counting open links.', 'open links count against the due');

-- the public page shows only the initial
reset role;
set local role anon;
select is((select public.payment_link_public(t) ->> 'initial' from k where name = 'link'), 'R', 'the page shows the first letter');
select ok((select public.payment_link_public(t) ->> 'institution' from k where name = 'link') = 'Test One'
    and (select not (public.payment_link_public(t) ? 'name') from k where name = 'link'), 'and no name or phone');
select is(public.payment_link_public('nope-nope-nope-nope-nope'), null, 'an unknown token shows nothing');
select throws_ok($$select private.payment_link_settle('x', 'bKash', 't', 1)$$, '42501', null, 'only the webhook settles');

-- the webhook (service role)
reset role;
select is((select private.payment_link_settle(t, 'bKash', 'TX123', 2000) ->> 'status' from k where name = 'link'), 'paid', 'paid');
select is((select private.payment_link_settle(t, 'bKash', 'TX123', 2000) ->> 'status' from k where name = 'link'), 'paid',
    'the same transaction again changes nothing');
select is((select count(*)::int from public.fee_payments where lead_id = pg_temp.s('l1')), 1, 'one payment, with a receipt');
select is((select fee_paid from public.leads where id = pg_temp.s('l1')), 2000::numeric, 'the lead''s paid amount');
select ok(exists (select 1 from public.notifications where user_id = 'c0000000-0000-4000-8000-00000000000c' and kind = 'payment_link'),
    'the person who sent it is told');

-- a wrong amount goes to review, with no receipt
set local role authenticated;
select pg_temp.as_user('c');
insert into k (name, id, t) select 'link2', (x ->> 'id')::uuid, x ->> 'token' from public.payment_link_create(pg_temp.s('l1')) x;
reset role;
select is((select private.payment_link_settle(t, 'bKash', 'TX999', 100) ->> 'status' from k where name = 'link2'), 'review', 'wrong amount: review');
select is((select count(*)::int from public.fee_payments where lead_id = pg_temp.s('l1')), 1, 'and no receipt');

-- the collection report
set local role authenticated;
select pg_temp.as_user('c');
select throws_ok($$select public.collection_report(current_date, current_date)$$, '42501',
    'Only admins and people who manage payments can see the collection.', 'admins see the collection');
select pg_temp.as_user('a');
select is((public.collection_report(current_date - 1, current_date + 1) -> 'by_method' -> 0 ->> 'net')::numeric, 2000::numeric,
    'by method');

select * from finish();
rollback;
