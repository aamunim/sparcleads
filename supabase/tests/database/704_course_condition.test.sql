-- An own field can show for chosen courses only, in the lead forms (D361).
begin;
create extension if not exists pgtap with schema extensions;
select plan(5);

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
create function pg_temp.layout(p_course text, p_extra text default '{}') returns jsonb language sql as $$
    select jsonb_build_object('sections', jsonb_build_array(jsonb_build_object('fields', jsonb_build_array(
        '{"key": "name", "required": true}'::jsonb, '{"key": "phone", "required": true}'::jsonb,
        '{"key": "course", "required": false}'::jsonb || p_extra::jsonb,
        jsonb_build_object('key', 'maths', 'required', true, 'show_if', jsonb_build_object('key', 'course', 'values', jsonb_build_array(p_course)))))))
$$;
set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-4000-8000-00000000000a',
    'session_id', '5e550000-0000-4000-8000-00000000000a', 'role', 'authenticated', 'aal', 'aal1')::text, true);
select public.save_field('lead', 'maths', 'text', 'Higher maths mark', 'উচ্চতর গণিতের নম্বর');

select is(public.publish_form('add_lead', null, pg_temp.layout('c0a00000-0000-4000-8000-000000000001'), 0), 1, 'a course can decide');
select throws_ok($$ select public.publish_form('add_lead', null, pg_temp.layout('c0a00000-0000-4000-8000-000000000002'), 1) $$,
    '22023', 'Pick a course of your institution.', 'not a course of somebody else');
select throws_ok($$ select public.publish_form('add_lead', null, pg_temp.layout('Science'), 1) $$,
    '22023', 'Pick a course of your institution.', 'not a name');
select throws_ok($$ select public.publish_form('add_lead', null, pg_temp.layout('c0a00000-0000-4000-8000-000000000001', '{"hidden": true}'), 1) $$,
    '22023', null, 'the course must be shown');
select throws_ok($$ select public.publish_form('public_apply', null, pg_temp.layout('c0a00000-0000-4000-8000-000000000001'), 0) $$,
    '22023', null, 'the public form does not know it');
select * from finish();
rollback;
