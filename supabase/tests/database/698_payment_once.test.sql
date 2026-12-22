-- The same payment sent twice is taken once (D346).
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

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

select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000031"}', array[pg_temp.s('course')])),
    ('l2', public.create_lead('{"name": "Karim", "phone": "01300000032"}', array[pg_temp.s('course')]));
select public.start_negotiation(pg_temp.s('l1'), pg_temp.s('course')), public.start_negotiation(pg_temp.s('l2'), pg_temp.s('course'));

create temp table r (n int, v jsonb);
grant all on r to authenticated;
insert into r select 1, public.record_payment(pg_temp.s('l1'), '{"amount": 500, "method": "Cash", "request_id": "99999999-0000-4000-8000-000000000001"}');
insert into r select 2, public.record_payment(pg_temp.s('l1'), '{"amount": 500, "method": "Cash", "request_id": "99999999-0000-4000-8000-000000000001"}');
select is((select v from r where n = 2), (select v from r where n = 1), 'the second answer is the first one: same receipt, same due');
select is((select count(*) from public.fee_payments where lead_id = pg_temp.s('l1')), 1::bigint, 'and the money is there once');
select is((select v ->> 'due' from r where n = 1)::numeric, 10000::numeric, '10,500 less 500');
select isnt(public.record_payment(pg_temp.s('l1'), '{"amount": 500, "method": "Cash", "request_id": "99999999-0000-4000-8000-000000000002"}') ->> 'receipt_no',
    (select v ->> 'receipt_no' from r where n = 1), 'another id is another payment');
select lives_ok($$select public.record_payment(pg_temp.s('l1'), '{"amount": 100, "method": "Cash"}')$$, 'the app sends no id');
select lives_ok($$select public.record_payment(pg_temp.s('l1'), '{"amount": 100, "method": "Cash"}')$$, 'and may take the same amount again');
select throws_ok($$select public.record_payment(pg_temp.s('l2'), '{"amount": 500, "method": "Cash", "request_id": "99999999-0000-4000-8000-000000000001"}')$$,
    '42501', null, 'an id used for one lead gives nothing for another');
select pg_temp.as_user('a');
select throws_ok($$select public.record_payment(pg_temp.s('l1'), '{"amount": 500, "method": "Cash", "request_id": "99999999-0000-4000-8000-000000000001"}')$$,
    '42501', null, 'nor for another person');
select throws_ok($$select public.record_payment(pg_temp.s('l1'), '{"amount": 99999, "method": "Cash", "request_id": "99999999-0000-4000-8000-000000000003"}')$$,
    '22023', null, 'the usual checks still hold');

select * from finish();
rollback;
