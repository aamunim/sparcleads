-- The Admission, Guardian and Payment forms (D257): listed in Settings → Forms, their rules checked on
-- publish, and their required fields checked when saving.
begin;
create extension if not exists pgtap with schema extensions;
select plan(15);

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

-- 1–3. the list and the editor
select is((select array_agg(x ->> 'form_key' order by n) from jsonb_array_elements(public.forms_overview()) with ordinality t(x, n)),
    array['add_lead', 'edit_lead', 'admission', 'guardian', 'payment', 'public_apply', 'public_refer', 'self_form'], 'eight forms listed');
select is(public.form_settings('guardian') -> 'builtin_fields',
    '["relation", "name", "phone", "whatsapp", "occupation", "nid"]'::jsonb, 'the guardian form''s fields');
select is(public.form_settings('payment') -> 'show_only', '["paid_at"]'::jsonb, 'the payment day is show-or-hide only');

-- 4–7. publish rules
select throws_ok($$ select public.publish_form('admission', null, '{"sections": [{"fields": [{"key": "course"},
    {"key": "admitted_at", "required": true}]}]}', 0) $$, '22023', 'admitted_at can be shown or hidden, not required.',
    'a day cannot be required');
select throws_ok($$ select public.publish_form('guardian', null, '{"sections": [{"fields": [{"key": "school"}]}]}', 0) $$,
    '22023', 'Unknown field: school', 'no own fields on the record forms yet');
select throws_ok($$ select public.publish_form('guardian', null, '{"sections": [{"fields": [{"key": "name", "hidden": true},
    {"key": "phone", "hidden": true}]}]}', 0) $$, '22023', 'A guardian needs a name or a phone number: keep one of them.',
    'name and phone cannot both be hidden');
select throws_ok($$ select public.publish_form('payment', null, '{"sections": [{"fields": [{"key": "amount"},
    {"key": "method", "hidden": true}]}]}', 0) $$, '22023', 'method is needed by the app and cannot be hidden or made optional.',
    'the method stays');

-- 8–10. guardian: the required occupation is checked
select is(public.publish_form('guardian', null, '{"sections": [{"fields": [{"key": "relation"}, {"key": "name"}, {"key": "phone"},
    {"key": "whatsapp", "hidden": true}, {"key": "occupation", "required": true}, {"key": "nid"}]}]}', 0), 1, 'guardian form published');
select throws_ok($$ select public.guardian_save(pg_temp.s('l1'), null, '{"name": "Karim", "occupation": " "}') $$, '22023',
    'Please fill in the occupation.', 'a required field left empty is refused');
select lives_ok($$ select public.guardian_save(pg_temp.s('l1'), null, '{"name": "Karim", "occupation": "Teacher"}') $$,
    'saved with the occupation');

-- 11–12. payment and admission notes
select lives_ok($$ select public.publish_form('payment', null, '{"sections": [{"fields": [{"key": "amount"}, {"key": "method"},
    {"key": "paid_at", "hidden": true}, {"key": "note", "required": true}]}]}', 0) $$, 'payment form published');
select throws_ok($$ select public.record_payment(pg_temp.s('l1'), '{"amount": 500, "method": "Cash"}') $$, '22023',
    'Please fill in the note.', 'a payment needs the required note');
select lives_ok($$ select public.publish_form('admission', null, '{"sections": [{"fields": [{"key": "course"},
    {"key": "admitted_at", "hidden": true}, {"key": "note", "required": true}]}]}', 0) $$, 'admission form published');
select throws_ok($$ select public.mark_admitted(pg_temp.s('l1'), gen_random_uuid(), null, null, null, null) $$, '22023',
    'Please fill in the note.', 'admitting needs the required note');
-- past the form check the old checks still run
select throws_ok($$ select public.mark_admitted(pg_temp.s('l1'), gen_random_uuid(), null, null, null, 'Paid in full') $$, '22023',
    'Please choose a course.', 'then the usual admission checks');

reset role;
select * from finish();
rollback;
