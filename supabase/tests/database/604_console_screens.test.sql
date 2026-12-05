-- Platform console screens (§8.4, 8-E): dashboard without personal data, announcements and their targeting,
-- the audit list and platform admins with the last-owner guard.
begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'bina@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('f0000000-0000-4000-8000-00000000000f', 'platform@test.invalid'),
    ('e0000000-0000-4000-8000-00000000000e', 'support@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'trial'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('22222222-2222-4222-8222-222222222222', 'b0000000-0000-4000-8000-00000000000b', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '22222222-2222-4222-8222-222222222222'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
insert into public.platform_admins (user_id, role) values
    ('f0000000-0000-4000-8000-00000000000f', 'owner'), ('e0000000-0000-4000-8000-00000000000e', 'support');
insert into public.leads (institution_id, name, phone, stage_id) values
    ('11111111-1111-4111-8111-111111111111', 'Rahim Uddin', '01300000401',
     (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'new'));
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal2')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create temp table t (name text primary key, v text);
grant all on t to authenticated;

set local role authenticated;
-- Dashboard
select pg_temp.as_user('a');
select throws_ok($$select public.platform_dashboard(30)$$, '42501', null, 'Institutions can''t open the dashboard');
select pg_temp.as_user('e');
insert into t values ('dash', public.platform_dashboard(30)::text);
select is((select (v::jsonb #>> '{institutions,by_status,trial}')::int from t where name = 'dash'), 1, 'Institutions by status');
select ok((select (v::jsonb #>> '{usage,leads}')::int >= 1 from t where name = 'dash'), 'Leads created are counted');
select ok((select v not like '%Rahim%' and v not like '%01300000401%' from t where name = 'dash'), 'No applicant details');
select ok((select jsonb_array_length(v::jsonb -> 'daily') >= 30 from t where name = 'dash'), 'A daily series for the chart');

-- Announcements
select throws_ok($$select public.platform_announcements()$$, '42501', null, 'Support can''t send announcements');
select pg_temp.as_user('f');
select throws_ok($$select public.platform_announcement_save(null, '{"title_en": "x", "title_bn": "x", "button_url": "javascript:alert(1)"}')$$,
    '22023', null, 'Buttons go to https or an app route');
insert into t values ('trial', public.platform_announcement_save(null,
    '{"title_en": "Trial tips", "title_bn": "ট্রায়াল টিপস", "body_en": "Set up your stages.", "body_bn": "ধাপগুলো ঠিক করুন।",
      "audience": {"statuses": ["trial"], "roles": ["owner"]}}')::text);
insert into t values ('crit', public.platform_announcement_save(null,
    '{"title_en": "Update now", "title_bn": "এখনই আপডেট করুন", "severity": "critical", "audience": {"below_version": "1.6.0"}}')::text);
select is(public.platform_announcement_audience('{"statuses": ["trial"], "roles": ["owner"]}') ->> 'people', '1',
    'The audience size counts people');
select pg_temp.as_user('a');
select is((select count(*)::int from jsonb_array_elements(public.my_announcements('1.5.9'))), 2, 'A trial owner on 1.5.9 sees both');
select is((select count(*)::int from jsonb_array_elements(public.my_announcements('1.10.0'))), 1, 'Version 1.10 is not below 1.6');
select pg_temp.as_user('c');
select is((select count(*)::int from jsonb_array_elements(public.my_announcements('1.5.9'))), 1, 'A counsellor sees only the update');
select pg_temp.as_user('b');
select is(public.my_announcements(null), '[]'::jsonb, 'An active institution sees neither');
select pg_temp.as_user('a');
select lives_ok($$select public.announcement_dismiss((select v::uuid from t where name = 'trial'))$$, 'Dismissing');
select is((select count(*)::int from jsonb_array_elements(public.my_announcements('1.5.9'))), 1, 'hides it');
select throws_ok($$select public.announcement_dismiss((select v::uuid from t where name = 'crit'))$$, '22023', null,
    'A critical one can''t be dismissed');
select pg_temp.as_user('f');
select is((select (e ->> 'dismissed')::int from jsonb_array_elements(public.platform_announcements()) e where e ->> 'title_en' = 'Trial tips'),
    1, 'The list counts dismissals');
select lives_ok($$select public.platform_announcement_end((select v::uuid from t where name = 'crit'))$$, 'Ending one');
select pg_temp.as_user('a');
select is(public.my_announcements('1.5.9'), '[]'::jsonb, 'It disappears at its end');

-- Audit and admins
select pg_temp.as_user('f');
select ok(jsonb_array_length(public.platform_audit_list(null, 'announcement.', null, null, null, null, 50)) >= 3,
    'The audit list filters by action');
select pg_temp.as_user('e');
select throws_ok($$select public.platform_audit_list()$$, '42501', null, 'Support can''t read the audit list');
select pg_temp.as_user('f');
select throws_ok($$select public.platform_admin_set('platform@test.invalid', 'support')$$, '22023', null, 'Not your own role');
select lives_ok($$select public.platform_admin_set('bina@test.invalid', 'billing', 'Bina Das')$$, 'Adding an admin by email');
select is((select count(*)::int from jsonb_array_elements(public.platform_admins_list())), 3, 'The admins list');
select throws_ok($$select public.platform_admin_set('nobody@test.invalid', 'support')$$, 'P0002', null, 'Only people who signed up');

select * from finish();
rollback;
