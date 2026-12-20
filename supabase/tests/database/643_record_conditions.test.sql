-- Sections and conditions on the record forms (D259): a guardian form with a section and conditions on its
-- own fields; a field its condition hides is not required.
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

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

-- the guardian's own fields: a choice and a yes / no that drive two others
select public.save_field('guardian', 'job_kind', 'dropdown', 'Job kind', 'চাকরির ধরন',
    '{"options": [{"key": "govt", "label_en": "Government", "label_bn": "সরকারি"}, {"key": "pvt", "label_en": "Private", "label_bn": "বেসরকারি"}]}');
select public.save_field('guardian', 'office', 'text', 'Office', 'অফিস');
select public.save_field('guardian', 'abroad', 'yes_no', 'Lives abroad', 'বিদেশে থাকেন');
select public.save_field('guardian', 'country', 'text', 'Country', 'দেশ');
select public.save_field('lead', 'class', 'dropdown', 'Class', 'শ্রেণি',
    '{"options": [{"key": "c9", "label_en": "Nine", "label_bn": "নবম"}]}');

-- 1. a section and conditions on the guardian form
select is(public.publish_form('guardian', null, '{"sections": [
    {"fields": [{"key": "relation"}, {"key": "name"}, {"key": "phone"}, {"key": "job_kind"},
        {"key": "office", "required": true, "show_if": {"key": "job_kind", "values": ["govt"]}}]},
    {"title_en": "Abroad", "title_bn": "বিদেশ", "collapsed": true, "fields": [
        {"key": "abroad"}, {"key": "country", "show_if": {"key": "abroad", "values": ["true"]}}]}]}', 0), 1,
    'the guardian form takes a section and conditions');

-- 2–4. what a condition or a section may not do
select throws_ok($$ select public.publish_form('guardian', null, '{"sections": [{"fields": [{"key": "relation"}, {"key": "name"},
    {"key": "phone"}, {"key": "office", "show_if": {"key": "class", "values": ["c9"]}}]}]}', 1) $$, '22023',
    'The field a condition uses must be on the form and shown: class', 'the driving field must be on the form');
select throws_ok($$ select public.publish_form('guardian', null, '{"sections": [{"fields": [{"key": "relation"}, {"key": "name"},
    {"key": "phone"}, {"key": "office", "show_if": {"key": "relation", "values": ["Father"]}}]}]}', 1) $$, '22023',
    'A condition can use a choice or yes/no field: relation', 'built-in fields do not drive conditions yet');
select throws_ok($$ select public.publish_form('guardian', null, '{"sections": [{"fields": [{"key": "relation"}, {"key": "name"}]},
    {"title_en": "More", "fields": [{"key": "phone"}, {"key": "office"}]}]}', 1) $$, '22023',
    'Built-in fields stay in the first section.', 'built-in fields stay in the first section');

-- 5–7. a required field counts only while its condition holds
select lives_ok($$ select public.guardian_save(pg_temp.s('l1'), null, '{"name": "Karim", "custom": {"job_kind": "pvt"}}') $$,
    'a hidden required field is not needed');
select throws_ok($$ select public.guardian_save(pg_temp.s('l1'), null, '{"name": "Rahim", "custom": {"job_kind": "govt"}}') $$,
    '22023', 'Please fill in Office.', 'a shown required field is needed');
select lives_ok($$ select public.guardian_save(pg_temp.s('l1'), null,
    '{"name": "Rahim", "custom": {"job_kind": "govt", "office": "Board office", "abroad": false}}') $$, 'filled, it saves');

-- 8–9. the payment form takes a section; its conditions use payment fields
select public.save_field('payment', 'paid_by', 'dropdown', 'Paid by', 'কে দিলেন',
    '{"options": [{"key": "self", "label_en": "Self", "label_bn": "নিজে"}, {"key": "other", "label_en": "Someone else", "label_bn": "অন্য কেউ"}]}');
select public.save_field('payment', 'payer', 'text', 'Payer name', 'যিনি দিলেন');
select is(public.publish_form('payment', null, '{"sections": [{"fields": [{"key": "amount"}, {"key": "method"}]},
    {"title_en": "Payer", "fields": [{"key": "paid_by"}, {"key": "payer", "show_if": {"key": "paid_by", "values": ["other"]}}]}]}', 0),
    1, 'the payment form takes a section and a condition');
select throws_ok($$ select public.publish_form('payment', null, '{"sections": [{"fields": [{"key": "amount"}, {"key": "method"},
    {"key": "payer", "show_if": {"key": "paid_by", "values": ["nobody"]}}, {"key": "paid_by"}]}]}', 1) $$, '22023',
    'Unknown choice nobody of paid_by', 'the values are the field''s choices');

select * from finish();
rollback;
