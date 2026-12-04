-- Fees: fee talk, discounts and limits, the lock at admission, payments, receipts, voids, refunds (spec §3.9–3.10).
begin;
create extension if not exists pgtap with schema extensions;
select plan(38);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('e0000000-0000-4000-8000-00000000000e', 'era@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'e0000000-0000-4000-8000-00000000000e', 'team_leader');
insert into public.memberships (institution_id, user_id, role_key, team_lead_id) values
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor', 'e0000000-0000-4000-8000-00000000000e');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000e', 'e0000000-0000-4000-8000-00000000000e', '11111111-1111-4111-8111-111111111111');
update public.profiles set full_name = 'Kamal' where id = 'c0000000-0000-4000-8000-00000000000c';

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create function pg_temp.lead(p text) returns public.leads language sql as $$ select * from public.leads where id = pg_temp.s(p) $$;
grant execute on function pg_temp.lead(text) to authenticated;

reset role;
insert into public.courses (institution_id, name) values ('11111111-1111-4111-8111-111111111111', 'HSC Science'),
    ('11111111-1111-4111-8111-111111111111', 'Diploma');
insert into k select 'course', id from public.courses where name = 'HSC Science';
insert into k select 'diploma', id from public.courses where name = 'Diploma';
insert into public.course_fees (institution_id, course_id, name, amount, sort_order) values
    ('11111111-1111-4111-8111-111111111111', (select id from k where name = 'course'), 'Admission fee', 10000, 1),
    ('11111111-1111-4111-8111-111111111111', (select id from k where name = 'course'), 'Form fee', 500, 2);
insert into k select 'adm_fee', id from public.course_fees where name = 'Admission fee';
set local role authenticated;

-- fee talk
select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000031"}', array[pg_temp.s('course')]));
select throws_ok($$select public.start_negotiation(pg_temp.s('l1'), pg_temp.s('diploma'))$$, '55000',
    'There is no fee list for Diploma. Add it in Settings → Courses first.', 'a course needs a fee list');
insert into k values ('n1', public.start_negotiation(pg_temp.s('l1'), pg_temp.s('course')));
select is((select key from public.pipeline_stages where id = (pg_temp.lead('l1')).stage_id), 'interested', 'New moves to Interested');
select is((pg_temp.lead('l1')).fee_status, 'negotiating', 'the lead shows Negotiating');
select is((pg_temp.lead('l1')).fee_full, 10500.00, 'the full fee is the course list');
select lives_ok($$select public.add_negotiation_event(pg_temp.s('n1'), 'lead_asked', 9000, 'can pay in 2 parts')$$, 'what was said');
select throws_ok($$select public.add_negotiation_event(pg_temp.s('n1'), 'offer', null)$$, '22023', null, 'an offer needs an amount');

-- discounts: the counsellor's limit is 0, so it waits; the team lead's is 10%
select throws_ok($$select public.request_discount(pg_temp.s('n1'), '{"kind": "amount", "value": 500}')$$, '22023',
    'Please choose a reason.', 'a reason is needed');
select is(public.request_discount(pg_temp.s('n1'), '{"kind": "amount", "value": 1000, "reason": "Sibling"}') ->> 'status',
    'pending', 'over the limit: waits');
insert into k select 'd1', id from public.fee_discounts where lead_id = pg_temp.s('l1');
select is((pg_temp.lead('l1')).fee_status, 'discount_waiting', 'the lead shows Discount waiting');
select throws_ok($$select public.request_discount(pg_temp.s('n1'), '{"kind": "amount", "value": 20000, "reason": "Other"}')$$,
    '22023', null, 'not more than the fee');
select throws_ok($$select public.request_discount(pg_temp.s('n1'),
    jsonb_build_object('fee_id', pg_temp.s('adm_fee'), 'kind', 'percent', 'value', 101, 'reason', 'Other'))$$,
    '22023', null, 'percent at most 100');

select pg_temp.as_user('e');
select is(public.discounts_to_answer(), 1, 'the team lead sees one to answer');
select is(jsonb_array_length(public.discount_queue() -> 'rows'), 1, 'the queue lists it');
select lives_ok($$select public.decide_discount(pg_temp.s('d1'), true, 'ok')$$, 'approved within 10%');
select is((pg_temp.lead('l1')).fee_final, 9500.00, 'the final fee drops');
select ok((select expires_at > now() + interval '6 days' from public.fee_discounts where id = pg_temp.s('d1')), 'valid for 7 days');
select throws_ok($$select public.decide_discount(pg_temp.s('d1'), true)$$, '55000', null, 'answered once');
select is(public.request_discount(pg_temp.s('n1'), '{"kind": "amount", "value": 2000, "reason": "Merit"}') ->> 'status',
    'pending', '(1000 + 2000) / 10500 > 10%: waits even for the team lead');
insert into k select 'd2', id from public.fee_discounts where lead_id = pg_temp.s('l1') and amount = 2000;
select throws_ok($$select public.decide_discount(pg_temp.s('d2'), true)$$, '42501', null, 'the team lead cannot approve over 10%');

-- payments before admission (the form fee)
select pg_temp.as_user('c');
select is(public.record_payment(pg_temp.s('l1'), '{"amount": 500, "method": "Cash"}') ->> 'receipt_no',
    'RCP-' || extract(year from now() at time zone 'Asia/Dhaka') || '-00001', 'the first receipt number');
select throws_ok($$select public.record_payment(pg_temp.s('l1'), '{"amount": 100, "method": "bKash"}')$$, '22023',
    'Please type the transaction ID for bKash.', 'bKash needs a transaction ID');
select throws_ok($$select public.record_payment(pg_temp.s('l1'), '{"amount": 99999, "method": "Cash"}')$$, '22023', null,
    'not more than the due');
select throws_ok($$select public.record_payment(pg_temp.s('l1'),
    jsonb_build_object('amount', 100, 'method', 'Cash', 'paid_at', now() - interval '30 days'))$$, '42501', null,
    'only admins go far back');

-- the lock at admission: the pending discount is cancelled, the snapshot kept
select pg_temp.as_user('a');
select lives_ok($$select public.mark_admitted(pg_temp.s('l1'), pg_temp.s('course'))$$, 'admitted');
select is((select status from public.fee_discounts where id = pg_temp.s('d2')), 'cancelled', 'pending discount cancelled');
select is((select final_total from public.lead_negotiations where id = pg_temp.s('n1')), 9500.00, 'locked at list − discounts');
select is((pg_temp.lead('l1')).fee_status, 'final', 'the lead shows Final');
select is((pg_temp.lead('l1')).fee_due, 9000.00, 'due after the form fee');
select throws_ok($$select public.add_negotiation_event(pg_temp.s('n1'), 'note', null, 'x')$$, '55000',
    'This lead is admitted: the fee is final now.', 'no fee talk after admission');
select throws_ok($$select public.set_final_fee(pg_temp.s('l1'), 400, 'oops')$$, '55000', null, 'not below what is paid');
select lives_ok($$select public.set_final_fee(pg_temp.s('l1'), 9000, 'Merit scholarship')$$, 'the officer changes the fee');

-- void and refund
insert into k select 'p1', id from public.fee_payments where lead_id = pg_temp.s('l1');
select throws_ok($$select public.record_refund(pg_temp.s('l1'), '{"amount": 100, "method": "Cash", "reason": "x"}')$$, '55000',
    'The student is still admitted. Cancel the admission first, or void a wrong payment.', 'no refund while admitted');
select lives_ok($$select public.cancel_admission(pg_temp.s('l1'), 'Left for another college')$$, 'admission cancelled');
select is((public.record_refund(pg_temp.s('l1'), '{"amount": 500, "method": "Cash", "reason": "left the course"}') ->> 'paid')::numeric,
    0::numeric, 'refunded; nothing paid now');
select is(public.payment_receipt(pg_temp.s('p1')) ->> 'student', 'Rahim', 'the receipt text has the student');
select throws_ok($$select public.void_payment(pg_temp.s('p1'), 'typed twice')$$, '55000', null, 'refunded money: void the refund first');
select lives_ok($$select public.void_payment((select id from public.fee_payments where kind = 'refund'), 'wrong')$$, 'a refund can be voided');
select is((pg_temp.lead('l1')).fee_paid, 500.00, 'a void refund no longer counts');

select * from finish();
rollback;
