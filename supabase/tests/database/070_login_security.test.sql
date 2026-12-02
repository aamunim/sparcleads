-- Login security (spec §1.26): policy with grace, recovery codes, sessions, revoke, admin actions.
begin;
create extension if not exists pgtap with schema extensions;
select plan(22);

insert into auth.users (id, email) values
    ('0a000000-0000-4000-8000-00000000000b', 'omar@test.invalid'),
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'karim@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key, joined_at) values
    ('11111111-1111-4111-8111-111111111111', '0a000000-0000-4000-8000-00000000000b', 'owner', now() - interval '30 days'),
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin', now() - interval '30 days'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor', now() - interval '30 days');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-0000000000c2', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');

select ok('security.reset_2fa' = any ((select permissions from public.roles where key = 'admin'
    and institution_id = '11111111-1111-4111-8111-111111111111')::text[]), 'Admins get the staff security rights');

-- Default policy: two-step sign-in is optional
select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
select ok(public.mfa_satisfied(), 'optional two-step sign-in asks nothing');
select is(public.report_app_session('phone-a', 'Pixel 7', 'android', '0.1.0') ->> 'revoked', 'false', 'the app reports its session');

-- Policy: required for owners and admins, with 7 days of grace counted from the policy change
reset role;
insert into public.app_settings (institution_id, key, value, updated_at) values
    ('11111111-1111-4111-8111-111111111111', 'security_policy',
     '{"two_step": {"mode": "required_some_roles", "roles": ["owner", "admin"], "grace_days": 7, "reask_days": 30}}', now());
set local role authenticated;
select ok(public.mfa_satisfied(), 'during the grace period the member still works');
reset role;
update public.app_settings set updated_at = now() - interval '8 days' where key = 'security_policy';
set local role authenticated;
select ok(not public.mfa_satisfied(), 'after the grace period an Admin needs the second factor');
select is((select count(*)::int from public.memberships), 0, 'and sees nothing without it');
select throws_ok($$select public.make_recovery_codes()$$, '42501', null, 'recovery codes need the authenticator first');

-- With the authenticator (aal2)
select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal2"}', true);
select ok(public.mfa_satisfied(), 'the authenticator satisfies the policy');
create temp table codes as select unnest(public.make_recovery_codes()) as code;
select is((select count(*)::int from codes), 10, '10 recovery codes are made');
select ok((select bool_and(code ~ '^[a-z2-9]{5}-[a-z2-9]{5}$') from codes), 'codes look like xxxxx-xxxxx');

-- Back at aal1: a recovery code is one second factor for this session
select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
select is((public.use_recovery_code('aaaaa-aaaaa')) ->> 'ok', 'false', 'a wrong code is refused');
select is((public.use_recovery_code((select upper(code) from codes limit 1))) ->> 'codes_left', '9',
    'a code works once, any letter case');
select ok(public.mfa_satisfied(), 'the session now counts as two-step');
select is((select count(*)::int from public.memberships), 3, 'and sees the institution again');

-- Counsellors are not in the list: nothing asked
reset role;
select set_config('request.jwt.claims',
    '{"sub": "c0000000-0000-4000-8000-00000000000c", "session_id": "5e550000-0000-4000-8000-00000000000c", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
select ok(public.mfa_satisfied(), 'roles outside the list are not asked');
select lives_ok($$select public.report_app_session('phone-c', 'Redmi', 'android', '0.1.0')$$, 'Karim''s first phone');
select set_config('request.jwt.claims',
    '{"sub": "c0000000-0000-4000-8000-00000000000c", "session_id": "5e550000-0000-4000-8000-0000000000c2", "role": "authenticated", "aal": "aal1"}', true);
select is(public.report_app_session('phone-c2', 'Galaxy', 'android', '0.1.0') ->> 'new_device', 'true', 'a second phone is a new device');
reset role;
select ok(exists (select 1 from public.notifications where kind = 'security'
    and user_id = 'c0000000-0000-4000-8000-00000000000c'), 'a new phone sends a security notice');

-- Asha (Admin, two-step done) signs Karim out of this institution's sessions
select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal2"}', true);
set local role authenticated;
select is(public.sign_out_member('c0000000-0000-4000-8000-00000000000c'), 2, 'an Admin signs a member out');
select throws_ok($$select public.sign_out_member('0a000000-0000-4000-8000-00000000000b')$$, '42501', null,
    'only an Owner does this to an Owner');
select is((public.staff_security() ->> 'total')::int, 3, 'the staff security tab lists every member');

-- Karim's revoked session sees nothing
reset role;
select set_config('request.jwt.claims',
    '{"sub": "c0000000-0000-4000-8000-00000000000c", "session_id": "5e550000-0000-4000-8000-00000000000c", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
select is((select count(*)::int from public.memberships), 0, 'a revoked session sees nothing');

select * from finish();
rollback;
