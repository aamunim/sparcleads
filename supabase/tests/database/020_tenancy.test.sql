-- Tenancy helpers, switching, permissions, guards and settings (spec §1.8, §1.24, §1.26.3,
-- §1.27.5, §1.29, §1.6 additions). Generated isolation tests live in ../tenant_isolation.
begin;
create extension if not exists pgtap with schema extensions;
select plan(36);

-- People: Asha is Admin in One and Counsellor in Two. Omar owns One. Tania owns Two.
insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('0a000000-0000-4000-8000-00000000000b', 'omar@test.invalid'),
    ('7a000000-0000-4000-8000-00000000000c', 'tania@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', '0a000000-0000-4000-8000-00000000000b', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('22222222-2222-4222-8222-222222222222', '7a000000-0000-4000-8000-00000000000c', 'owner'),
    ('22222222-2222-4222-8222-222222222222', 'a0000000-0000-4000-8000-00000000000a', 'counsellor');
update public.institutions set account_owner_id = '0a000000-0000-4000-8000-00000000000b'
    where id = '11111111-1111-4111-8111-111111111111';
update public.institutions set account_owner_id = '7a000000-0000-4000-8000-00000000000c'
    where id = '22222222-2222-4222-8222-222222222222';
insert into public.branches (institution_id, name) values
    ('11111111-1111-4111-8111-111111111111', 'Main campus'),
    ('22222222-2222-4222-8222-222222222222', 'Main campus');

-- Defaults
select is((select count(*)::int from public.roles where institution_id = '11111111-1111-4111-8111-111111111111'), 7,
    'a new institution gets the 7 default roles');
select throws_ok($$delete from public.roles where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'counsellor'$$,
    '42501', null, 'a built-in role cannot be deleted');
select is((select phone from public.profiles where id = 'a0000000-0000-4000-8000-00000000000a'), null::text,
    'a profile is created for every new auth user');
update public.profiles set phone = '+880 1711-000000' where id = 'a0000000-0000-4000-8000-00000000000a';
select is((select phone from public.profiles where id = 'a0000000-0000-4000-8000-00000000000a'), '01711000000',
    'profile phones are stored normalised');

-- Asha signs in (session A) and has not chosen an institution yet.
select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;

select is(public.current_institution_id(), null::uuid, 'no institution before switching');
select is((select count(*)::int from public.branches), 0, 'nothing is visible before switching');
select is((select count(*)::int from public.my_institutions()), 2, 'my_institutions lists both memberships');
select throws_ok($$select public.switch_institution('99999999-9999-4999-8999-999999999999')$$,
    '42501', null, 'cannot switch into an institution without a membership');

-- In Two, Asha is a Counsellor.
select lives_ok($$select public.switch_institution('22222222-2222-4222-8222-222222222222')$$, 'switch to Two');
select is(public.current_role_key(), 'counsellor', 'rights follow the institution switched to (Two: Counsellor)');
select ok(not public.has_permission('users.manage'), 'a Counsellor cannot manage users');
select ok(public.has_permission('leads.view_own'), 'a Counsellor sees own leads');
select is((select array_agg(distinct institution_id)::text from public.branches), '{22222222-2222-4222-8222-222222222222}',
    'only Two''s rows are visible while in Two');
select is((select last_institution_id from public.profiles where id = 'a0000000-0000-4000-8000-00000000000a'),
    '22222222-2222-4222-8222-222222222222'::uuid, 'the last institution is remembered');
select throws_ok($$select public.set_setting('allow_join_requests', 'true', 0)$$, '42501', null,
    'a Counsellor cannot change settings');

-- In One, Asha is an Admin.
select lives_ok($$select public.switch_institution('11111111-1111-4111-8111-111111111111')$$, 'switch to One');
select is(public.current_role_key(), 'admin', 'rights follow the institution switched to (One: Admin)');
select ok(public.has_permission('users.manage'), 'an Admin manages users');
select ok(not public.has_permission('institution.transfer_owner'), 'owner-only keys are not given by a role');
select ok(not public.has_permission('platform.institutions'), 'platform-only keys are never given by a role');
select is((select count(*)::int from public.memberships), 2, 'only One''s members are visible while in One');

-- Settings
select is((public.set_setting('allow_join_requests', 'true', 0)) ->> 'version', '1', 'set_setting saves version 1');
select is((public.get_settings() -> 'allow_join_requests' ->> 'value'), 'true', 'get_settings returns the saved value');
select is((public.get_settings() -> 'default_language' ->> 'value'), 'bn', 'get_settings fills in defaults');
select throws_ok($$select public.set_setting('allow_join_requests', 'false', 0)$$, '40001', null,
    'a stale version is refused (two admins)');
select throws_ok($$select public.set_setting('invite_default_expiry_days', '5', 0)$$, '22023', null,
    'a value that fails the schema is refused');
select is((select count(*)::int from public.config_versions where config_kind = 'settings:allow_join_requests'), 1,
    'a settings change writes a config version');
select ok(exists (select 1 from public.audit_log where action = 'settings.update'), 'a settings change is audited');

-- Membership guard
select throws_ok($$update public.memberships set role_key = 'owner' where user_id = 'a0000000-0000-4000-8000-00000000000a'$$,
    '42501', null, 'nobody changes their own role');
select throws_ok($$update public.memberships set role_key = 'viewer' where user_id = '0a000000-0000-4000-8000-00000000000b'$$,
    '42501', null, 'only an Owner changes an Owner');

-- Read-only institution: reads work, writes are refused (§1.27.5).
reset role;
update public.institutions set status = 'read_only' where id = '11111111-1111-4111-8111-111111111111';
set local role authenticated;
select ok(not public.institution_writable(), 'a read-only institution is not writable');
select is((select count(*)::int from public.branches), 1, 'a read-only institution can still be read');
select throws_ok($$insert into public.branches (institution_id, name) values ('11111111-1111-4111-8111-111111111111', 'New')$$,
    '42501', null, 'a read-only institution refuses writes');

-- Two-step sign-in required for Counsellors in Two (§1.26.3).
reset role;
insert into public.app_settings (institution_id, key, value)
    values ('22222222-2222-4222-8222-222222222222', 'security_2fa_required_roles', '["counsellor"]');
set local role authenticated;
select lives_ok($$select public.switch_institution('22222222-2222-4222-8222-222222222222')$$, 'switch to Two again');
select is((select count(*)::int from public.branches), 0, 'without the second factor nothing is visible');
select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal2"}', true);
select is((select count(*)::int from public.branches), 1, 'with the second factor (aal2) the rows are visible');

select * from finish();
rollback;
