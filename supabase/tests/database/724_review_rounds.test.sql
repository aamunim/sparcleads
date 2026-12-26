-- Who may see and change what, and the same save sent twice (D395).
begin;
create extension if not exists pgtap with schema extensions;
select plan(20);

insert into auth.users (id, email) select (x || '0000000-0000-4000-8000-00000000000' || x)::uuid, x || '@test.invalid' from unnest(array['a', 'c', 'd', 'e', 'f']) x;
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'), ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'e0000000-0000-4000-8000-00000000000e', 'viewer'),
    ('22222222-2222-4222-8222-222222222222', 'f0000000-0000-4000-8000-00000000000f', 'owner');
insert into public.session_context (session_id, user_id, institution_id)
select ('5e550000-0000-4000-8000-00000000000' || left(user_id::text, 1))::uuid, user_id, institution_id from public.memberships;
update public.profiles set full_name = 'Kamal' where id = 'c0000000-0000-4000-8000-00000000000c';

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
insert into public.courses (institution_id, name) values ('11111111-1111-4111-8111-111111111111', 'Class 6');
insert into k select 'course', id from public.courses where name = 'Class 6';
insert into public.course_fees (institution_id, course_id, name, amount, sort_order)
values ('11111111-1111-4111-8111-111111111111', pg_temp.s('course'), 'Admission fee', 5000, 1);

set local role authenticated;
select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000001"}', array[pg_temp.s('course')]));

-- a hand over whose giver has no account any more
reset role;
insert into public.lead_handovers (institution_id, batch_id, lead_id, from_user, to_user)
values ('11111111-1111-4111-8111-111111111111', gen_random_uuid(), pg_temp.s('l1'), null, 'c0000000-0000-4000-8000-00000000000c');
insert into k select 'h', id from public.lead_handovers;
set local role authenticated;
select pg_temp.as_user('d');
select throws_ok($$select public.handover_detail(pg_temp.s('h'))$$, 'P0002', null, 'a colleague does not see a hand over with no giver');
select pg_temp.as_user('c');
select lives_ok($$select public.handover_detail(pg_temp.s('h'))$$, 'its receiver does');

-- names stay inside the institution
select pg_temp.as_user('f');
select is(public.credit_breakdown('c0000000-0000-4000-8000-00000000000c', current_date, current_date) ->> 'name', null, 'no name of another institution''s person');
select is(public.contrib_person('c0000000-0000-4000-8000-00000000000c', current_date, current_date) ->> 'name', null, 'nor from the admission shares');
select pg_temp.as_user('c');
select is(public.credit_breakdown('c0000000-0000-4000-8000-00000000000c', current_date, current_date) ->> 'name', 'Kamal', 'their own name is there');

-- the Viewer looks
select pg_temp.as_user('e');
select lives_ok($$select public.lead_calls(pg_temp.s('l1'))$$, 'a viewer reads the calls');
select throws_ok($$select public.log_call(pg_temp.s('l1'), 'connected')$$, '42501', null, 'and logs none');
select throws_ok($$select public.schedule_follow_up(pg_temp.s('l1'), now() + interval '1 day')$$, '42501', null, 'sets no next call');
select throws_ok($$select public.cancel_follow_up(pg_temp.s('l1'))$$, '42501', null, 'cancels none');
select throws_ok($$select public.plan_visit(pg_temp.s('l1'), now() + interval '1 day')$$, '42501', null, 'plans no visit');
select is(public.can_take_payment(), false, 'and takes no money');
select pg_temp.as_user('c');
select is(public.can_take_payment(), true, 'a counsellor still does');
select lives_ok($$select public.schedule_follow_up(pg_temp.s('l1'), now() + interval '1 day')$$, 'and still sets the next call');

-- the same call saved again
insert into k values ('call', public.log_call(pg_temp.s('l1'), 'no_answer', p_device_id => 'req:1'));
select is(public.log_call(pg_temp.s('l1'), 'no_answer', p_device_id => 'req:1'), pg_temp.s('call'), 'the same save gives back the first call');
select isnt(public.log_call(pg_temp.s('l1'), 'no_answer', p_device_id => 'req:2'), pg_temp.s('call'), 'another save is another call');
select is((select count(*) from public.call_logs where lead_id = pg_temp.s('l1')), 2::bigint, 'two calls in all');

-- the same refund sent again
select pg_temp.as_user('a');
select public.start_negotiation(pg_temp.s('l1'), pg_temp.s('course'));
select public.record_payment(pg_temp.s('l1'), '{"amount": 3000, "method": "Cash"}');
insert into k select 'r', (public.record_refund(pg_temp.s('l1'),
    '{"amount": 1000, "method": "Cash", "reason": "left", "request_id": "99999999-0000-4000-8000-000000000001"}') ->> 'id')::uuid;
select is((public.record_refund(pg_temp.s('l1'),
    '{"amount": 1000, "method": "Cash", "reason": "left", "request_id": "99999999-0000-4000-8000-000000000001"}') ->> 'id')::uuid, pg_temp.s('r'), 'the same refund gives back the first');
reset role;
select is(private.lead_paid(pg_temp.s('l1')), 2000::numeric, 'the money went back once');
set local role authenticated;
select isnt((public.record_refund(pg_temp.s('l1'),
    '{"amount": 1000, "method": "Cash", "reason": "left", "request_id": "99999999-0000-4000-8000-000000000002"}') ->> 'id')::uuid, pg_temp.s('r'), 'another refund is another');
reset role;
select is((select count(*) from public.fee_payments where kind = 'refund'), 2::bigint, 'two refunds in all');
select * from finish();
rollback;
