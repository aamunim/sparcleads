-- Custom fields, form layouts and formula fields (spec §1.10–§1.12).
begin;
create extension if not exists pgtap with schema extensions;
select plan(22);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('22222222-2222-4222-8222-222222222222', 'c0000000-0000-4000-8000-00000000000c', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');

select set_config('request.jwt.claims',
    '{"sub": "c0000000-0000-4000-8000-00000000000c", "session_id": "5e550000-0000-4000-8000-00000000000c", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
select throws_ok($$select public.save_field('lead', 'ssc_gpa', 'decimal', 'SSC GPA', 'এসএসসি জিপিএ')$$, '42501', null,
    'a counsellor cannot add fields');

select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
select ok(public.save_field('lead', 'ssc_gpa', 'decimal', 'SSC GPA', 'এসএসসি জিপিএ') is not null, 'an admin adds a field');
select ok(public.save_field('lead', 'hsc_gpa', 'decimal', 'HSC GPA', 'এইচএসসি জিপিএ') is not null, 'and another');
select throws_ok($$select public.save_field('lead', 'ssc_gpa', 'text', 'x', 'x')$$, '23505', null, 'keys are unique per record type');
select throws_ok($$select public.save_field('lead', 'Bad Key', 'text', 'x', 'x')$$, '22023', null, 'keys follow the pattern');
select throws_ok($$select public.save_field('lead', 'phone', 'text', 'x', 'x')$$, '22023', null, 'built-in keys are reserved');
select throws_ok($$select public.save_field('lead', 'medium', 'dropdown', 'Medium', 'মাধ্যম', '{"options": []}')$$, '22023', null,
    'a dropdown needs choices');
select throws_ok($$select public.save_field('lead', 'medium', 'dropdown', 'Medium', 'মাধ্যম',
    '{"options": [{"key": "bn", "label_en": "Bangla", "label_bn": "বাংলা"}, {"key": "bn", "label_en": "B", "label_bn": "ব"}]}')$$,
    '22023', null, 'choice keys are unique');
select ok(public.save_field('lead', 'medium', 'dropdown', 'Medium', 'মাধ্যম',
    '{"options": [{"key": "bn", "label_en": "Bangla", "label_bn": "বাংলা"}, {"key": "en", "label_en": "English", "label_bn": "ইংরেজি"}]}')
    is not null, 'a dropdown with choices saves');
select throws_ok($$select public.save_field('lead', 'ssc_gpa', 'integer', 'SSC GPA', 'এসএসসি জিপিএ', '{}', '{}',
    (select id from public.custom_field_defs where key = 'ssc_gpa'))$$, '22023', null, 'the type never changes');

-- Formulas
select ok(public.save_field('lead', 'gpa_total', 'formula', 'GPA total', 'মোট জিপিএ',
    '{"expression": "ssc_gpa + hsc_gpa", "result_type": "number", "deps": ["ssc_gpa", "hsc_gpa"]}') is not null,
    'a formula over two fields');
select throws_ok($$select public.save_field('lead', 'f_bad', 'formula', 'x', 'x',
    '{"expression": "nope + 1", "result_type": "number", "deps": ["nope"]}')$$, '22023', 'Unknown field: nope', 'unknown fields are named');
select ok(public.save_field('lead', 'f1', 'formula', 'F1', 'F1', '{"expression": "gpa_total", "result_type": "number", "deps": ["gpa_total"]}') is not null
    and public.save_field('lead', 'f2', 'formula', 'F2', 'F2', '{"expression": "f1", "result_type": "number", "deps": ["f1"]}') is not null,
    'formulas build on formulas');
select throws_ok($$select public.save_field('lead', 'gpa_total', 'formula', 'GPA total', 'মোট জিপিএ',
    '{"expression": "f2", "result_type": "number", "deps": ["f2"]}', '{}', (select id from public.custom_field_defs where key = 'gpa_total'))$$,
    '22023', 'This formula reads itself: gpa_total → f2 → f1 → gpa_total.', 'a loop is refused and named');
select ok(public.save_field('lead', 'f3', 'formula', 'F3', 'F3', '{"expression": "f2", "result_type": "number", "deps": ["f2"]}') is not null
    and public.save_field('lead', 'f4', 'formula', 'F4', 'F4', '{"expression": "f3", "result_type": "number", "deps": ["f3"]}') is not null,
    'five levels are fine');
select throws_ok($$select public.save_field('lead', 'f5', 'formula', 'F5', 'F5', '{"expression": "f4", "result_type": "number", "deps": ["f4"]}')$$,
    '22023', null, 'a sixth level is refused');
select throws_ok($$select public.archive_field((select id from public.custom_field_defs where key = 'ssc_gpa'), true)$$, '22023', null,
    'a field a formula reads cannot be archived');

-- Values (entity triggers call this as the table owner)
reset role;
select throws_ok($$select private.check_custom_values('11111111-1111-4111-8111-111111111111', 'lead', '{"medium": "fr"}')$$, '22023', null,
    'a choice that does not exist is refused');
set local role authenticated;

-- Forms
select throws_ok($$select public.publish_form('add_lead', null, '{"sections": [{"fields": [{"key": "name"}]}]}', 0)$$, '22023', null,
    'system fields must stay on the form');
select is(public.publish_form('add_lead', null,
    '{"sections": [{"title_en": "Basics", "fields": [{"key": "name"}, {"key": "phone"}, {"key": "ssc_gpa"}]}]}', 0), 1,
    'a form is published');
select throws_ok($$select public.publish_form('add_lead', null, '{"sections": [{"fields": [{"key": "name"}, {"key": "phone"}]}]}', 0)$$,
    '40001', null, 'a stale version is refused');
select is((public.get_form('add_lead')) #>> '{layout,version}', '1', 'the app reads the published form');

select * from finish();
rollback;
