-- Own fields for students, guardians and payments (D258): the fields list per record, the forms take them,
-- saving checks and keeps the values.
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
select set_config('request.jwt.claims', '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
insert into k values ('l1', public.create_lead('{"name": "Ayaan", "phone": "01300000061"}', '{}'));

-- 1–3. fields per record type
insert into k values ('fg', public.save_field('guardian', 'income', 'integer', 'Monthly income', 'মাসিক আয়'));
insert into k values ('fs', public.save_field('student', 'birth_reg', 'text', 'Birth registration no.', 'জন্ম নিবন্ধন নম্বর'));
insert into k values ('fp', public.save_field('payment', 'paid_by_name', 'text', 'Paid by (name)', 'কে দিলেন'));
select is(jsonb_array_length(public.fields_list('guardian')), 1, 'the guardian tab has its field');
select is((public.fields_list('student') -> 0 ->> 'key'), 'birth_reg', 'the student tab has its field');
select is(jsonb_array_length(public.fields_list('lead')), 0, 'lead fields stay apart');

-- 4–6. forms take their record's fields, one section, no conditions
select is(public.publish_form('guardian', null, '{"sections": [{"fields": [{"key": "relation"}, {"key": "name"}, {"key": "phone"},
    {"key": "income", "required": true}]}]}', 0), 1, 'the guardian form takes the guardian field');
select throws_ok($$ select public.publish_form('payment', null, '{"sections": [{"fields": [{"key": "amount"}, {"key": "method"},
    {"key": "birth_reg"}]}]}', 0) $$, '22023', 'Unknown field: birth_reg', 'not another record''s field');
select throws_ok($$ select public.publish_form('admission', null, '{"sections": [{"fields": [{"key": "course"}]},
    {"title_en": "More", "fields": [{"key": "birth_reg"}]}]}', 0) $$, '22023', 'Sections are for the lead forms for now.',
    'one section on the record forms');

-- 7–10. guardian values
select throws_ok($$ select public.guardian_save(pg_temp.s('l1'), null, '{"name": "Karim"}') $$, '22023',
    'Please fill in Monthly income.', 'a required own field is checked');
select throws_ok($$ select public.guardian_save(pg_temp.s('l1'), null, '{"name": "Karim", "custom": {"income": "lots"}}') $$, '22023',
    'Monthly income has a value of the wrong kind.', 'the value is checked');
insert into k values ('g1', public.guardian_save(pg_temp.s('l1'), null, '{"name": "Karim", "custom": {"income": 30000}}'));
select is((public.lead_guardians(pg_temp.s('l1')) -> 'guardians' -> 0 -> 'custom' ->> 'income'), '30000', 'the card shows it');
select is((public.fields_list('guardian') -> 0 ->> 'used')::int, 1, 'the field counts the guardian holding a value');

-- 11–13. student values
select is(public.student_fields(pg_temp.s('l1')) -> 'values', '{}'::jsonb, 'no student values yet');
select lives_ok($$ select public.student_fields_save(pg_temp.s('l1'), '{"birth_reg": "20101234567890123"}') $$,
    'student values saved');
select is(public.student_fields(pg_temp.s('l1')) -> 'values', '{"birth_reg": "20101234567890123"}'::jsonb, 'the values are kept');

-- 14–15. a field with values cannot be deleted
select throws_ok($$ select public.delete_field(pg_temp.s('fs')) $$, '22023', 'This field has data. Archive it instead.',
    'student values count as data');
select lives_ok($$ select public.delete_field(pg_temp.s('fp')) $$, 'an unused payment field can be deleted');

-- 16. payment values (no payments yet)
select is(public.payment_fields(pg_temp.s('l1')), '{}'::jsonb, 'no payment values yet');

reset role;
select * from finish();
rollback;
