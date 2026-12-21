-- Institution structure in use, part 2 (D290): Mark admitted knows the lead's branch and each class's branch,
-- admitting to a class of one branch moves the student there, and the public apply page asks for a branch.
begin;
create extension if not exists pgtap with schema extensions;
select plan(11);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
insert into public.branches (id, institution_id, name, code) values
    ('bbbbbbbb-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Mirpur', 'MIR'),
    ('bbbbbbbb-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'Uttara', 'UTT');
insert into public.courses (id, institution_id, name, branch_id) values
    ('cccccccc-0000-4000-8000-000000000006', '11111111-1111-4111-8111-111111111111', 'Class Six', 'bbbbbbbb-0000-4000-8000-000000000001'),
    ('cccccccc-0000-4000-8000-000000000007', '11111111-1111-4111-8111-111111111111', 'Class Seven', null),
    ('cccccccc-0000-4000-8000-000000000008', '11111111-1111-4111-8111-111111111111', 'Class Eight', 'bbbbbbbb-0000-4000-8000-000000000002');

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;

set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-4000-8000-00000000000a',
    'session_id', '5e550000-0000-4000-8000-00000000000a', 'role', 'authenticated', 'aal', 'aal1')::text, true);
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000201",
    "branch_id": "bbbbbbbb-0000-4000-8000-000000000001"}', array['cccccccc-0000-4000-8000-000000000007'::uuid]));
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01300000202",
    "branch_id": "bbbbbbbb-0000-4000-8000-000000000001"}', array['cccccccc-0000-4000-8000-000000000007'::uuid]));

select is(public.admission_form(pg_temp.s('l1')) ->> 'branch_id', 'bbbbbbbb-0000-4000-8000-000000000001',
    'the sheet gets the lead''s branch');
select is((select string_agg(b ->> 'name', ',') from jsonb_array_elements(public.admission_form(pg_temp.s('l1')) -> 'branches') b),
    'Mirpur,Uttara', 'and the branch list');
select is((select c ->> 'branch_id' from jsonb_array_elements(public.admission_form(pg_temp.s('l1')) -> 'courses') c
           where c ->> 'name' = 'Class Eight'), 'bbbbbbbb-0000-4000-8000-000000000002', 'each class carries its branch');
select is(public.admission_form(pg_temp.s('l1')) ->> 'show_batches', 'true', 'batches show by default');
select public.set_setting('structure', '{"use_departments": false, "show_batches": false, "staff_many_branches": true}', 0);
select is(public.admission_form(pg_temp.s('l1')) ->> 'show_batches', 'false', 'and hide when the structure hides them');

select public.mark_admitted(pg_temp.s('l1'), 'cccccccc-0000-4000-8000-000000000008');
select is((select branch_id from public.leads where id = pg_temp.s('l1')), 'bbbbbbbb-0000-4000-8000-000000000002'::uuid,
    'admitting to a class of another branch moves the student there');
select public.mark_admitted(pg_temp.s('l2'), 'cccccccc-0000-4000-8000-000000000007');
select is((select branch_id from public.leads where id = pg_temp.s('l2')), 'bbbbbbbb-0000-4000-8000-000000000001'::uuid,
    'a class for every branch keeps the lead''s branch');

select is((select c ->> 'branch_id' from jsonb_array_elements(public.public_form_info('test-one', 'public_apply') -> 'courses') c
           where c ->> 'name' = 'Class Six'), 'bbbbbbbb-0000-4000-8000-000000000001', 'the public page gets each class''s branch');

reset role;
insert into public.public_form_entries (id, institution_id, form_key, fields, phone_norm, score, reasons, status) values
    ('e0000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'public_apply',
     '{"name": "Tasnim", "phone": "01300000203", "course_id": "cccccccc-0000-4000-8000-000000000007",
       "branch_id": "bbbbbbbb-0000-4000-8000-000000000002"}', '01300000203', 0, '{}', 'accepted'),
    ('e0000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'public_apply',
     '{"name": "Mitu", "phone": "01300000204", "course_id": "cccccccc-0000-4000-8000-000000000006",
       "branch_id": "bbbbbbbb-0000-4000-8000-000000000002"}', '01300000204', 0, '{}', 'accepted');
select private.form_entry_accepted('e0000000-0000-4000-8000-000000000001');
select private.form_entry_accepted('e0000000-0000-4000-8000-000000000002');
select is((select branch_id from public.leads where phone = '01300000203'), 'bbbbbbbb-0000-4000-8000-000000000002'::uuid,
    'a web lead for a class of every branch takes the branch picked on the page');
select is((select branch_id from public.leads where phone = '01300000204'), 'bbbbbbbb-0000-4000-8000-000000000001'::uuid,
    'a class of one branch decides the web lead''s branch');

update public.branches set is_active = false where id = 'bbbbbbbb-0000-4000-8000-000000000002';
select ok(not (public.public_form_info('test-one', 'public_apply') ? 'branches'), 'one branch: the page asks for none');

select * from finish();
rollback;
