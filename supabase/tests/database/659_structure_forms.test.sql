-- The structure in the forms (D293): Branch and Department as built-in fields of the lead forms, Branch on the
-- public apply page, both words kept from own fields, and the departments on Mark admitted.
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
insert into public.branches (id, institution_id, name) values
    ('bbbbbbbb-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Mirpur');
insert into public.departments (id, institution_id, branch_id, name) values
    ('dddddddd-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'bbbbbbbb-0000-4000-8000-000000000001', 'Bangla version');
insert into public.courses (id, institution_id, name, department_id) values
    ('cccccccc-0000-4000-8000-000000000006', '11111111-1111-4111-8111-111111111111', 'Class Six', 'dddddddd-0000-4000-8000-000000000001');

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;

set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-4000-8000-00000000000a',
    'session_id', '5e550000-0000-4000-8000-00000000000a', 'role', 'authenticated', 'aal', 'aal1')::text, true);

select ok(public.form_settings('add_lead') -> 'builtin_fields' @> '["branch", "department"]', 'the lead form has branch and department');
select ok(public.form_settings('public_apply') -> 'builtin_fields' @> '["branch"]', 'the apply page has branch');
select ok(not public.form_settings('public_refer') -> 'builtin_fields' @> '["branch"]', 'the refer page does not');
select is(public.publish_form('add_lead', null, '{"sections": [{"fields": [{"key": "name", "required": true},
    {"key": "phone", "required": true}, {"key": "branch", "required": true}, {"key": "department", "hidden": true}]}]}', 0), 1,
    'a lead form can require the branch and hide the department');
select throws_ok($$select public.save_field('lead', 'branch', 'text', 'Branch', 'শাখা')$$, '22023',
    'This key is already used by a built-in field.', 'an own field cannot take the word');

insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000301"}', array['cccccccc-0000-4000-8000-000000000006'::uuid]));
select is(public.admission_form((select id from k where name = 'l1')) -> 'departments', 'null'::jsonb,
    'departments off: Mark admitted asks for none');
select public.set_setting('structure', '{"use_departments": true, "show_batches": true, "staff_many_branches": true}', 0);
select is((select d ->> 'name' from jsonb_array_elements(public.admission_form((select id from k where name = 'l1')) -> 'departments') d),
    'Bangla version', 'departments on: the sheet gets them');
select is((select d ->> 'branch_id' from jsonb_array_elements(public.admission_form((select id from k where name = 'l1')) -> 'departments') d),
    'bbbbbbbb-0000-4000-8000-000000000001', 'each with its branch');
select is((select c ->> 'department_id' from jsonb_array_elements(public.admission_form((select id from k where name = 'l1')) -> 'courses') c),
    'dddddddd-0000-4000-8000-000000000001', 'and each class its department');

select * from finish();
rollback;
