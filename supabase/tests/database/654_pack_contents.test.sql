-- Presets bring lead fields, templates and draft rules (D286): preview counts, add-only, a field or template the
-- institution already has is kept, starters arrive as drafts, applying again changes nothing.
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
insert into public.institution_levels (institution_id, key, name, institution_type, sort) values
    ('11111111-1111-4111-8111-111111111111', 'university', 'University', 'university', 1),
    ('11111111-1111-4111-8111-111111111111', 'college', 'College', 'college', 2);
-- the institution already has its own SSC GPA field and a template named like a pack one
insert into public.custom_field_defs (institution_id, entity, key, type, label_en, label_bn) values
    ('11111111-1111-4111-8111-111111111111', 'lead', 'ssc_gpa', 'text', 'Old GPA', 'পুরনো জিপিএ');
insert into public.message_templates (institution_id, name, body, category, is_shared, owner_id) values
    ('11111111-1111-4111-8111-111111111111', 'বৃত্তি ও ছাড়', 'Our own text', 'fee', true, null);
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-4000-8000-00000000000a',
    'session_id', '5e550000-0000-4000-8000-00000000000a', 'role', 'authenticated', 'aal', 'aal1')::text, true);
set local role authenticated;

select is((select count(*)::int from public.config_packs where version = '0.2.0'), 6, 'all six packs have 0.2.0');

select is((public.apply_pack('university', 'university', true)) ->> 'fields_added', '3',
    'the preview counts the fields it would add, not the one the institution has');
select is((public.apply_pack('university', 'university', true)) ->> 'templates_added', '1', 'and the templates');
select is((select string_agg(r ->> 'key', ',') from jsonb_array_elements(public.apply_pack('university', 'university', true) -> 'rules') r),
    'welcome_sms,speed_escalate,papers_reminder', 'a starter that needs a missing stage is left out of the preview');

select is((public.apply_pack('university', 'university', false)) ->> 'fields_added', '3', 'applying adds the fields');
select is((select string_agg(key, ',' order by sort) from public.custom_field_defs where entity = 'lead'),
    'ssc_gpa,hsc_gpa,hsc_group,wants_scholarship', 'after the institution''s own field');
select is((select label_en from public.custom_field_defs where key = 'ssc_gpa'), 'Old GPA', 'an existing field is kept as it is');
select ok((select show_on_card from public.custom_field_defs where key = 'hsc_gpa'), 'a pack field can show on the card');
select is((select jsonb_array_length(config -> 'options') from public.custom_field_defs where key = 'hsc_group'), 3,
    'a dropdown keeps its choices');
select is((select body from public.message_templates where name = 'বৃত্তি ও ছাড়'), 'Our own text', 'an existing template is kept');
select ok(exists (select 1 from public.message_templates where name = 'আবেদনের ফর্ম ফি' and is_shared and category = 'fee'),
    'a new shared template is added');
-- rules are read through RPCs only, so look as the test owner
reset role;
select is((select string_agg(starter_key, ',' order by starter_key) from public.rules),
    'form_fee_stage,papers_reminder,speed_escalate,welcome_sms', 'the starters arrive, the Applied one once its stage exists');
select is((select count(*)::int from public.rules where status <> 'draft'), 0, 'every rule is a draft');
select is((select count(*)::int from public.rule_versions), 4, 'each rule has its first version');
set local role authenticated;

select is((public.apply_pack('university', 'university', false)) ->> 'already_applied', 'true', 'applying again changes nothing');
select is((public.apply_pack('college', 'college', false)) ->> 'fields_added', '3',
    'a second level adds only the fields not there yet');

select * from finish();
rollback;
