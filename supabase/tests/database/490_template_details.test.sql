-- Template details from admission data and the template report (§5.1 7.3, 7.6).
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'dipa@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000d', 'd0000000-0000-4000-8000-00000000000d', '11111111-1111-4111-8111-111111111111');
update public.profiles set full_name = 'Kamal', whatsapp_number = '01300000999' where id = 'c0000000-0000-4000-8000-00000000000c';
update public.profiles set full_name = 'Asha' where id = 'a0000000-0000-4000-8000-00000000000a';

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create function pg_temp.today() returns date language sql as $$ select (now() at time zone 'Asia/Dhaka')::date $$;
grant execute on function pg_temp.today() to authenticated;

reset role;
insert into public.courses (id, institution_id, name) values
    ('c1000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'B.Ed');
insert into public.course_fees (institution_id, course_id, name, amount, sort_order) values
    ('11111111-1111-4111-8111-111111111111', 'c1000000-0000-4000-8000-000000000001', 'Admission', 5000, 1),
    ('11111111-1111-4111-8111-111111111111', 'c1000000-0000-4000-8000-000000000001', 'Form', 500, 2);
insert into public.admission_papers (institution_id, name, name_bn, sort_order) values
    ('11111111-1111-4111-8111-111111111111', 'SSC marksheet', 'এসএসসি মার্কশিট', 1);
select pg_temp.as_user('c');
set local role authenticated;
insert into k values ('l1', public.create_lead('{"name": "Rahim Uddin", "phone": "01300000081"}', array['c1000000-0000-4000-8000-000000000001'::uuid]));

create temp table v1 as select public.template_context(pg_temp.s('l1')) -> 'values' as v;
select is(jsonb_array_length(v -> 'fee_items'), 2, 'the course fee lines') from v1;
select is((v -> 'fee_items' -> 0 ->> 'amount')::numeric, 5000::numeric, 'in order') from v1;
select is(v -> 'papers_missing' ->> 0, 'এসএসসি মার্কশিট', 'papers still missing') from v1;
select ok(v -> 'student_id' = 'null'::jsonb, 'no student ID before admission') from v1;

-- a template send, then the lead calls back: replied
select public.log_template_sent(pg_temp.s('l1'), (select id from public.message_templates where is_shared and sort_order = 1
    and institution_id = '11111111-1111-4111-8111-111111111111'), 'whatsapp', false);
reset role;
insert into public.call_logs (institution_id, lead_id, user_id, outcome, direction, channel, called_at)
values ('11111111-1111-4111-8111-111111111111', pg_temp.s('l1'), 'c0000000-0000-4000-8000-00000000000c', 'connected', 'incoming', 'phone',
        now() + interval '1 minute');
set local role authenticated;
create temp table r1 as select public.template_report(pg_temp.today(), pg_temp.today()) as v;
select is((v -> 'totals' ->> 'sent')::int, 1, 'one sent') from r1;
select is((v -> 'totals' ->> 'replied')::int, 1, 'the lead answered') from r1;
select is(v -> 'templates' -> 0 ->> 'name', '👋 স্বাগতম', 'by template') from r1;
select is(v -> 'people' -> 0 ->> 'top', '👋 স্বাগতম', 'most used by the person') from r1;
select is(jsonb_array_length(v -> 'unused'), 5, 'the other shared templates were not used') from r1;

select * from finish();
rollback;
