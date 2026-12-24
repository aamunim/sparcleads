-- Own fields of the kinds file, photo and formula (D383).
begin;
create extension if not exists pgtap with schema extensions;
select plan(23);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'dipu@test.invalid');
insert into public.profiles (id, full_name) values
    ('a0000000-0000-4000-8000-00000000000a', 'Asha'), ('c0000000-0000-4000-8000-00000000000c', 'Kamal'),
    ('d0000000-0000-4000-8000-00000000000d', 'Dipu')
on conflict (id) do update set full_name = excluded.full_name;
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('22222222-2222-4222-8222-222222222222', 'd0000000-0000-4000-8000-00000000000d', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000d', 'd0000000-0000-4000-8000-00000000000d', '22222222-2222-4222-8222-222222222222');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create temp table t (name text primary key, v text);
grant all on t to authenticated, service_role;
create function pg_temp.v(p text) returns text language sql as $$ select v from t where name = p $$;
grant execute on function pg_temp.v(text) to authenticated, service_role;

insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor');
create function pg_temp.f(n int) returns uuid language sql as $$ select ('f0000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
grant execute on function pg_temp.f(int) to authenticated, service_role;
insert into public.leads (id, institution_id, name, phone, stage_id, assigned_to, created_by)
select x.id::uuid, i.id, x.name, x.phone, (select id from public.pipeline_stages where institution_id = i.id and key = 'new'), x.who::uuid, x.who::uuid
from (values
    ('1ead0000-0000-4000-8000-000000000001', 'one', 'Rima', '01300001111', 'c0000000-0000-4000-8000-00000000000c'),
    ('1ead0000-0000-4000-8000-000000000002', 'one', 'Selim', '01300002222', 'a0000000-0000-4000-8000-00000000000a'),
    ('1ead0000-0000-4000-8000-000000000003', 'one', 'Rima again', '01300003333', 'c0000000-0000-4000-8000-00000000000c')) x (id, inst, name, phone, who)
join public.institutions i on i.slug = 'test-' || x.inst;
insert into public.admission_papers (id, institution_id, name) values
    ('9a9e0000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'SSC marksheet');
-- Storage is not looked at here: a file named "gone" has not arrived, the others have
create or replace function private.media_uploaded(p_path text) returns boolean language sql stable security definer set search_path = '' as $$
    select p_path not like '%000000000099.%' $$;
create function pg_temp.add(n int, p_lead int default 1, p_paper uuid default null, p_mime text default 'image/jpeg') returns jsonb language sql as $$
    select public.lead_file_add(pg_temp.f(n), ('1ead0000-0000-4000-8000-00000000000' || p_lead)::uuid, 'file ' || n || '.jpg', p_mime, 1000, 'jpg', p_paper) $$;
grant execute on function pg_temp.add(int, int, uuid, text) to authenticated;
create function pg_temp.list(p_lead int default 1) returns jsonb language sql as $$
    select public.lead_files_list(('1ead0000-0000-4000-8000-00000000000' || p_lead)::uuid) $$;
grant execute on function pg_temp.list(int) to authenticated;
grant all on schema private to service_role;

insert into private.drives (tenant_id, account, email, token, state, folder_id) values
    ('11111111-1111-4111-8111-111111111111', '42', 'office@test.invalid', 'long-token', 'ready', 'root1');

set local role authenticated;
select pg_temp.as_user('a');
insert into t select 'photo', public.save_field('lead', 'face', 'photo', 'Face photo', 'মুখের ছবি', '{"required": true}')::text;
insert into t select 'file', public.save_field('student', 'birth_paper', 'file', 'Birth certificate', 'জন্ম সনদ', '{}')::text;
insert into t select 'text', public.save_field('lead', 'nick', 'text', 'Nickname', 'ডাকনাম', '{}')::text;
select ok(not (d.config ? 'required'), 'A file field is never needed') from public.custom_field_defs d where d.id = pg_temp.v('photo')::uuid;
select throws_ok($$select public.save_field('payment', 'slip', 'photo', 'Slip', 'স্লিপ', '{}')$$, '22023',
    'This kind of field is for leads and students.', 'Not for payments');
select throws_ok($$select public.save_field('guardian', 'age', 'formula', 'Age', 'বয়স', '{"expression": "1", "result_type": "number", "deps": []}')$$, '22023',
    'This kind of field is for leads and students.', 'nor for guardians');
select ok(public.save_field('student', 'days', 'formula', 'Days', 'দিন',
    '{"expression": "days_between(created_at, today())", "result_type": "number", "deps": ["created_at"]}') is not null, 'A formula for a student');

select pg_temp.as_user('c');
select is((select jsonb_agg(p ->> 'field') from jsonb_array_elements(pg_temp.list() -> 'papers') p where p ? 'field'), '["face"]'::jsonb,
    'The lead''s file field is offered next to the papers, the student''s only once admitted');
select ok(pg_temp.list() -> 'papers' @> '[{"name": "Face photo", "name_bn": "মুখের ছবি", "has_file": false, "rule": {"accept": "image"}}]', 'with its name and what it takes');
select throws_ok($$select pg_temp.add(1, 1, pg_temp.v('photo')::uuid, 'application/pdf')$$, '22023', 'Face photo: only a picture can be uploaded.', 'A photo field takes pictures');
select throws_ok($$select pg_temp.add(1, 1, pg_temp.v('text')::uuid)$$, 'P0002', 'Paper not found.', 'A text field takes no file');
select is(pg_temp.add(1, 1, pg_temp.v('photo')::uuid) ->> 'paper_ticked', 'false', 'A picture for the field');
select ok(pg_temp.list() -> 'files' @> '[{"paper": "Face photo", "paper_bn": "মুখের ছবি", "field": "face", "field_of": "lead"}]', 'is listed under its name');
select ok(pg_temp.list() -> 'papers' @> '[{"field": "face", "has_file": true}]', 'and the field has a file');
select is((select count(*)::int from public.lead_papers), 0, 'No paper is ticked');
reset role;
select is((select details ->> 'paper' from public.lead_activity where action = 'file_added'), 'Face photo', 'The history names the field');

select throws_ok($$select private.check_custom_values('11111111-1111-4111-8111-111111111111', 'lead', '{"face": "x"}')$$, '22023',
    'Face photo: add it on the Files card of the lead.', 'It cannot be typed');
update public.custom_field_defs set config = '{"required": true}' where id = pg_temp.v('photo')::uuid;
select is(private.form_custom_missing('11111111-1111-4111-8111-111111111111', 'add_lead', '{}'), null, 'and never stops a save');

set local role authenticated;
select pg_temp.as_user('a');
select is((select f -> 'used' from jsonb_array_elements(public.fields_list('lead')) f where f ->> 'key' = 'face'), '1'::jsonb, 'One lead uses the field');
select throws_ok($$select public.delete_field(pg_temp.v('photo')::uuid)$$, '22023', 'This field has data. Archive it instead.', 'so it can only be archived');
select lives_ok($$select public.archive_field(pg_temp.v('photo')::uuid, true)$$, 'Archived');
select is((select count(*)::int from jsonb_array_elements(pg_temp.list() -> 'papers') p where p ? 'field'), 0, 'it is no longer offered');
select ok(pg_temp.list() -> 'files' @> '[{"paper": "Face photo"}]', 'but its file stays');
select public.lead_file_delete(pg_temp.f(1));
select lives_ok($$select public.delete_field(pg_temp.v('photo')::uuid)$$, 'Without files it can be deleted');

-- a formula on the lead's card
select public.save_field('lead', 'gpa', 'decimal', 'GPA', 'জিপিএ', '{}');
select public.save_field('lead', 'merit', 'formula', 'Merit', 'মেধা', '{"expression": "gpa * 10", "result_type": "number", "deps": ["gpa"]}');
select public.save_field('lead', 'rank', 'formula', 'Rank', 'ক্রম', '{"expression": "merit + score", "result_type": "number", "deps": ["merit", "score"]}',
    '{"show_on_card": true}');
reset role;
insert into public.app_settings (institution_id, key, value) values ('11111111-1111-4111-8111-111111111111', 'lead_card_design',
    '{"facts": ["field:rank"], "badges": [], "actions": ["call"]}')
on conflict (institution_id, key) do update set value = excluded.value;
update public.leads set custom = '{"gpa": 4.5, "nick": "Rimi"}' where id = '1ead0000-0000-4000-8000-000000000001';
set local role authenticated;
select is(public.lead_card_facts(array['1ead0000-0000-4000-8000-000000000001']::uuid[]) -> 0 -> 'custom', '{"gpa": 4.5}'::jsonb,
    'What a formula on the card reads comes along, also through another formula');
reset role;
update public.custom_field_defs set is_sensitive = true where key = 'gpa';
set local role authenticated;
select is(public.lead_card_facts(array['1ead0000-0000-4000-8000-000000000001']::uuid[]) -> 0 -> 'custom', null, 'but nothing sensitive');

select * from finish();
rollback;
