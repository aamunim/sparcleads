-- Concession types (§3.17): the pack's types, stacking and the cap, the sibling suggestion.
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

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

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
create function pg_temp.ct(p text) returns uuid language sql security definer as $$
    select id from public.concession_types where institution_id = '11111111-1111-4111-8111-111111111111' and key = p $$;
grant execute on function pg_temp.ct(text) to authenticated;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;

select is((select count(*)::int from public.concession_types where institution_id = '11111111-1111-4111-8111-111111111111' and not active),
    6, 'the pack''s six types, switched off');

insert into public.courses (institution_id, name) values ('11111111-1111-4111-8111-111111111111', 'Class 6');
insert into k select 'course', id from public.courses where name = 'Class 6';
insert into public.course_fees (institution_id, course_id, name, amount, sort_order) values
    ('11111111-1111-4111-8111-111111111111', (select id from k where name = 'course'), 'Admission fee', 10000, 1);
-- an admitted older sister on the same phone
insert into public.leads (institution_id, name, phone, stage_id, admitted_at)
values ('11111111-1111-4111-8111-111111111111', 'Rina', '01300000095',
    (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'new'), now());
set local role authenticated;

select pg_temp.as_user('c');
select throws_ok($$select public.concession_type_save(null, '{"label_en": "Hafez", "basis": "percent", "value": 20}')$$, '42501',
    'Only an admin can change concession rules.', 'admins set the rules');
select pg_temp.as_user('a');
select lives_ok($$select public.concession_type_save(pg_temp.ct('sibling'), (select to_jsonb(t) || '{"active": true}'
    from public.concession_types t where t.id = pg_temp.ct('sibling')))$$, 'sibling on');
select lives_ok($$select public.concession_type_save(pg_temp.ct('early_bird'), (select to_jsonb(t) || '{"active": true}'
    from public.concession_types t where t.id = pg_temp.ct('early_bird')))$$, 'early bird on');
select lives_ok($$select public.concession_type_save(pg_temp.ct('staff_child'), (select to_jsonb(t) || '{"active": true}'
    from public.concession_types t where t.id = pg_temp.ct('staff_child')))$$, 'staff child on');
select lives_ok($$select public.concession_type_save(pg_temp.ct('merit'), (select to_jsonb(t) || '{"active": true}'
    from public.concession_types t where t.id = pg_temp.ct('merit')))$$, 'merit on');
select throws_ok($$select public.concession_type_save(null, '{"label_en": "Odd", "basis": "percent", "value": 120}')$$, '22023',
    'Check the amount or percent.', 'percent at most 100');
insert into k select 'hafez', public.concession_type_save(null, '{"label_en": "Hafez", "label_bn": "হাফেজ", "basis": "fixed", "value": 700}');
select is((select key from public.concession_types where id = pg_temp.s('hafez')), 'hafez', 'a new type gets a key from its name');

insert into k values ('l1', public.create_lead('{"name": "Rafi", "phone": "01300000095"}', array[pg_temp.s('course')]));
insert into k values ('n1', public.start_negotiation(pg_temp.s('l1'), pg_temp.s('course')));
select is(public.concessions_for(pg_temp.s('n1')) -> 0 ->> 'key', 'sibling', 'a brother or sister studies here: sibling first');
select ok((public.concessions_for(pg_temp.s('n1')) -> 0 ->> 'suggested')::boolean, 'and suggested');

-- sibling 50% + early bird ৳1,000, additive up to 60%
select is((public.request_concession(pg_temp.s('n1'), pg_temp.ct('sibling')) ->> 'amount')::numeric, 5000::numeric, 'sibling: ৳5,000');
select is((public.request_concession(pg_temp.s('n1'), pg_temp.ct('early_bird')) ->> 'amount')::numeric, 1000::numeric, 'early bird: ৳1,000');
select throws_ok($$select public.request_concession(pg_temp.s('n1'), pg_temp.ct('merit'))$$, '22023',
    'The concessions together already reach 60.00%.', 'the cap is reached');
select throws_ok($$select public.request_concession(pg_temp.s('n1'), pg_temp.ct('staff_child'))$$, '22023',
    'It cannot be used with Sibling.', 'a best-only type never stacks');
select throws_ok($$select public.request_concession(pg_temp.s('n1'), pg_temp.ct('sibling'))$$, '22023',
    'This concession is already given.', 'once each');
select is((select count(*)::int from public.fee_discounts where negotiation_id = pg_temp.s('n1') and concession_type_id is not null
    and status = 'approved'), 2, 'given as approved discounts with their type');

select * from finish();
rollback;
