-- Configuration packs, config versions and the practice sandbox (§8.2 items 1–3, 8-B): save, preview, apply with and
-- without overwrite, course names across institutions, history with diff, rollback, and promote from practice.
begin;
create extension if not exists pgtap with schema extensions;
select plan(29);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'bina@test.invalid'),
    ('f0000000-0000-4000-8000-00000000000f', 'platform@test.invalid');
insert into public.profiles (id, full_name) values
    ('a0000000-0000-4000-8000-00000000000a', 'Asha Khan'), ('b0000000-0000-4000-8000-00000000000b', 'Bina Das')
on conflict (id) do update set full_name = excluded.full_name;
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('22222222-2222-4222-8222-222222222222', 'b0000000-0000-4000-8000-00000000000b', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '22222222-2222-4222-8222-222222222222');
insert into public.platform_admins (user_id, role) values ('f0000000-0000-4000-8000-00000000000f', 'owner');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal2')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create temp table t (name text primary key, v jsonb);
grant all on t to authenticated;

-- Test One's own configuration: a course used by a shared template, a renamed stage, a setting and a term.
insert into public.courses (id, institution_id, name) values
    ('c0000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'BBA'),
    ('c0000000-0000-4000-8000-000000000002', '22222222-2222-4222-8222-222222222222', 'BBA');
insert into public.message_templates (institution_id, name, body, lang, channels, category, course_ids, is_shared)
values ('11111111-1111-4111-8111-111111111111', 'Welcome BBA', 'Hello {name}', 'bn', '{sms}', 'welcome',
        '{c0000000-0000-4000-8000-000000000001}', true);
update public.pipeline_stages set name = 'Called once' where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'contacted';
insert into public.app_settings (institution_id, key, value) values ('11111111-1111-4111-8111-111111111111', 'export_keep_days', '14');

set local role authenticated;
select pg_temp.as_user('a');
select throws_ok($$select public.platform_pack_save('11111111-1111-4111-8111-111111111111', 'x')$$, '42501', null,
    'Packs are for platform staff only');

select pg_temp.as_user('f');
insert into t values ('pack', public.platform_pack_save('11111111-1111-4111-8111-111111111111', 'College A', 'first'));
select is((select (v ->> 'version')::int from t where name = 'pack'), 1, 'A saved pack starts at version 1');
select is((public.platform_pack_save('11111111-1111-4111-8111-111111111111', 'College A') ->> 'version')::int, 2,
    'Saving the same name again is the next version');
select is((public.platform_packs_list() #>> '{packs,0,source}'), 'Test One', 'The list names where a pack came from');
reset role;
select is((select e #>> '{course_ids,0}' from public.platform_packs p, jsonb_array_elements(p.json #> '{parts,templates}') e
           where p.version = 1 and e ->> 'name' = 'Welcome BBA'), 'BBA',
    'Courses are written by name');
select ok((select not (json::text like '%a0000000-0000-4000-8000-00000000000a%') from public.platform_packs where version = 1),
    'No people in a pack');
set local role authenticated;
select pg_temp.as_user('f');

insert into t values ('preview', public.platform_pack_preview((select (v ->> 'id')::uuid from t where name = 'pack'),
    '22222222-2222-4222-8222-222222222222'));
select ok((select (v::jsonb -> 'templates' -> 'added') ? 'Welcome BBA · bn' from t where name = 'preview'), 'The preview shows rows to add');
select is((select v #>> '{stages,changed,0,key}' from t where name = 'preview'), 'contacted', 'and rows that differ');
select is((select v #>> '{stages,changed,0,fields,0}' from t where name = 'preview'), 'name', 'with the fields');
select throws_ok($$select public.platform_pack_apply((select (v ->> 'id')::uuid from t where name = 'pack'),
    '22222222-2222-4222-8222-222222222222', false, '')$$, '22023', null, 'Applying needs a reason');
insert into t values ('apply', public.platform_pack_apply((select (v ->> 'id')::uuid from t where name = 'pack'),
    '22222222-2222-4222-8222-222222222222', false, 'New college setup'));
select ok((select (v ->> 'added')::int >= 1 and (v ->> 'changed')::int = 0 from t where name = 'apply'), 'Without overwrite only new rows come');
reset role;
select is((select course_ids[1]::text from public.message_templates where institution_id = '22222222-2222-4222-8222-222222222222'
           and name = 'Welcome BBA'), 'c0000000-0000-4000-8000-000000000002', 'Course names become the target''s course ids');
select isnt((select name from public.pipeline_stages where institution_id = '22222222-2222-4222-8222-222222222222' and key = 'contacted'),
    'Called once', 'A stage that differs is kept');
select is((select count(*)::int from public.platform_audit where action = 'pack.apply'), 1, 'Applying is in the platform audit');
set local role authenticated;
select pg_temp.as_user('f');
insert into t values ('apply2', public.platform_pack_apply((select (v ->> 'id')::uuid from t where name = 'pack'),
    '22222222-2222-4222-8222-222222222222', true, 'Same as College A'));
select ok((select (v ->> 'changed')::int = 1 from t where name = 'apply2'), 'With overwrite rows that differ change');
reset role;
select is((select name from public.pipeline_stages where institution_id = '22222222-2222-4222-8222-222222222222' and key = 'contacted'),
    'Called once', 'The stage now matches the pack');
select is((select value::text from public.app_settings where institution_id = '22222222-2222-4222-8222-222222222222'
           and key = 'export_keep_days'), '14', 'and the setting');
set local role authenticated;

-- The institution's side
select pg_temp.as_user('b');
select is((public.config_history('pack_apply') -> 0 ->> 'label'), 'Pack College A v1', 'History shows the applied pack');
select is((public.config_history('pack_apply') -> 0 ->> 'by_platform')::boolean, true, 'marked as done by the platform');
insert into t values ('ver', public.config_history('pack_apply') -> 0);
select ok(jsonb_array_length(public.config_version_get((select (v ->> 'id')::uuid from t where name = 'ver')) -> 'diff') > 0,
    'A version shows what changed');
select lives_ok($$select public.config_rollback((select (v ->> 'id')::uuid from t where name = 'ver'))$$, 'Rolling back the overwrite');
reset role;
select isnt((select name from public.pipeline_stages where institution_id = '22222222-2222-4222-8222-222222222222' and key = 'contacted'),
    'Called once', 'puts the stage back');
set local role authenticated;
select pg_temp.as_user('b');
select is((public.config_history('pack_apply') -> 0 ->> 'label'), 'Rolled back version 2', 'The rollback is a new version');
select lives_ok($$select public.set_setting('ask_language_on_add_lead', 'true', 0)$$, 'Changing a setting');
select lives_ok($$select public.config_rollback((public.config_history('settings') -> 0 ->> 'id')::uuid)$$, 'and rolling it back');
reset role;
select is((select value::text from public.app_settings where institution_id = '22222222-2222-4222-8222-222222222222'
           and key = 'ask_language_on_add_lead'), 'false', 'puts the earlier value back');

-- Practice as the sandbox
insert into public.institutions (id, slug, name, status, is_practice, practice_of) values
    ('33333333-3333-4333-8333-333333333333', 'test-one-practice', 'Test One (practice)', 'active', true, '11111111-1111-4111-8111-111111111111');
update public.pipeline_stages set name = 'Visited campus' where institution_id = '33333333-3333-4333-8333-333333333333' and key = 'campus_visit';
set local role authenticated;
select pg_temp.as_user('a');
select is((public.sandbox_promote_preview() #>> '{stages,changed,0,key}'), 'campus_visit', 'Promote shows the practice change');
select is((public.sandbox_promote(array['stages']) ->> 'changed')::int, 1, 'Promoting changes the live stage');
reset role;
select is((select name from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'campus_visit'),
    'Visited campus', 'Live has the practice name now');

select * from finish();
rollback;
