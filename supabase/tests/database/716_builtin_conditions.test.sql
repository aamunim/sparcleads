-- Conditions of own fields on more of a form's built-in fields (D384).
begin;
create extension if not exists pgtap with schema extensions;
select plan(19);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.courses (id, institution_id, name) values
    ('c0a00000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Science'),
    ('c0a00000-0000-4000-8000-000000000002', '22222222-2222-4222-8222-222222222222', 'Theirs');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
insert into public.branches (id, institution_id, name) values
    ('b0000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Mirpur'),
    ('b0000000-0000-4000-8000-000000000002', '22222222-2222-4222-8222-222222222222', 'Theirs');
insert into public.departments (id, institution_id, name) values
    ('de000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Science');
create function pg_temp.layout(p_field text, p_key text, p_value text, p_builtin text default '{}') returns jsonb language sql as $$
    select jsonb_build_object('sections', jsonb_build_array(jsonb_build_object('fields', (select jsonb_agg(x) from (
        select jsonb_build_object('key', k) || case when k = p_key then p_builtin::jsonb else '{}' end x
        from unnest(array['name', 'phone', 'course', 'source', 'branch', 'department', 'amount', 'method']) k
        where k = p_key or (p_field = 'extra' and k in ('name', 'phone')) or (p_field = 'slip' and k in ('amount', 'method'))
        union all
        select jsonb_build_object('key', p_field, 'required', true, 'show_if',
            jsonb_build_object('key', p_key, 'values', jsonb_build_array(p_value)))) y))))
$$;
set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-4000-8000-00000000000a',
    'session_id', '5e550000-0000-4000-8000-00000000000a', 'role', 'authenticated', 'aal', 'aal1')::text, true);
select public.save_field('lead', 'extra', 'text', 'Extra', 'বাড়তি');
select public.save_field('student', 'lab', 'text', 'Lab group', 'ল্যাব গ্রুপ');
select public.save_field('payment', 'slip', 'text', 'Slip number', 'স্লিপ নম্বর');
create function pg_temp.pub(p_form text, p_layout jsonb) returns integer language sql as $$
    select public.publish_form(p_form, null, p_layout, coalesce((select max(version) from public.form_layouts where form_key = p_form), 0)) $$;

select ok(pg_temp.pub('add_lead', pg_temp.layout('extra', 'source', (select id::text from public.lead_sources limit 1))) > 0, 'A source can decide');
select ok(pg_temp.pub('add_lead', pg_temp.layout('extra', 'branch', 'b0000000-0000-4000-8000-000000000001')) > 0, 'a branch');
select ok(pg_temp.pub('admission', pg_temp.layout('lab', 'course', 'c0a00000-0000-4000-8000-000000000001')) > 0, 'the class at admission');
select ok(pg_temp.pub('payment', pg_temp.layout('slip', 'method', 'Bank')) > 0, 'the way to pay');
select ok(pg_temp.pub('public_apply', pg_temp.layout('extra', 'branch', 'b0000000-0000-4000-8000-000000000001')) > 0, 'the branch online');
select ok(pg_temp.pub('public_refer', pg_temp.layout('extra', 'course', 'c0a00000-0000-4000-8000-000000000001')) > 0, 'the course of a referral');
select throws_ok($$select pg_temp.pub('add_lead', pg_temp.layout('extra', 'branch', 'b0000000-0000-4000-8000-000000000002'))$$, '22023',
    'Pick a branch of your institution.', 'Not a branch of somebody else');
select throws_ok($$select pg_temp.pub('add_lead', pg_temp.layout('extra', 'source', 'Facebook'))$$, '22023', 'Pick a source of your institution.', 'not a name');
select throws_ok($$select pg_temp.pub('add_lead', pg_temp.layout('extra', 'department', 'x'))$$, '22023', null, 'nor a department, which a lead does not keep');
select throws_ok($$select pg_temp.pub('add_lead', pg_temp.layout('extra', 'source', 'x', '{"hidden": true}'))$$, '22023', null, 'It must be shown');
select throws_ok($$select pg_temp.pub('payment', pg_temp.layout('slip', 'amount', '100'))$$, '22023', null, 'An amount cannot decide');
reset role;

select throws_ok($$select private.check_record_custom('11111111-1111-4111-8111-111111111111', 'payment', '{}', '{"method": "Bank"}')$$, '22023',
    'Please fill in Slip number.', 'Paid by bank, the slip is needed');
select lives_ok($$select private.check_record_custom('11111111-1111-4111-8111-111111111111', 'payment', '{}', '{"method": "Cash"}')$$, 'in cash it is not');
select lives_ok($$select private.check_record_custom('11111111-1111-4111-8111-111111111111', 'payment', '{"slip": "7"}', '{"method": "Bank"}')$$, 'filled in it goes through');
select throws_ok($$select private.check_record_custom('11111111-1111-4111-8111-111111111111', 'admission', null,
    '{"course": "c0a00000-0000-4000-8000-000000000001"}')$$, '22023', 'Please fill in Lab group.', 'The class asks for the lab group');
select lives_ok($$select private.check_record_custom('11111111-1111-4111-8111-111111111111', 'admission', null, '{"course": null}')$$, 'no class does not');
select is(private.form_custom_values('11111111-1111-4111-8111-111111111111', 'public_apply', '{"extra": "yes"}',
    '{"branch": "b0000000-0000-4000-8000-000000000001"}'), '{"extra": "yes"}'::jsonb, 'Online the answer is kept for that branch');
select is(private.form_custom_values('11111111-1111-4111-8111-111111111111', 'public_apply', '{"extra": "yes"}', '{"branch": null}'), null, 'and dropped for no branch');
select is(public.public_form_info('test-one', 'public_apply') -> 'custom_fields' -> 0 -> 'show_if' ->> 'key', 'branch', 'The page is told the condition');

select * from finish();
rollback;
