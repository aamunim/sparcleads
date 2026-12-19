-- The rest of the security policy (D247, §1.26): password rules on the server, reuse of earlier
-- passwords, expiry, and two-step codes by email or SMS.
begin;
create extension if not exists pgtap with schema extensions;
select plan(18);

insert into auth.users (id, email, encrypted_password) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid', extensions.crypt('First#Pass-91', extensions.gen_salt('bf', 4)));
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');

create function pg_temp.as_asha() returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-4000-8000-00000000000a',
        'session_id', '5e550000-0000-4000-8000-00000000000a', 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_asha() to authenticated;

-- 1–4. default rules: 8 letters and no easy passwords
set local role authenticated;
select pg_temp.as_asha();
select is(public.password_check('Ab#12') ->> 'problem', 'short', 'too short');
select is(public.password_check('Password123') ->> 'problem', 'common', 'a well-known password is blocked');
select is(public.password_check('xxasha2025') ->> 'problem', 'common', 'my own email name is blocked');
select is((public.password_check('Green-River-77') ->> 'ok')::boolean, true, 'a good password passes');

-- 5–9. the institution asks for 10 letters, no reuse of the last 3 and a new password every 90 days
reset role;
insert into public.app_settings (institution_id, key, value) values ('11111111-1111-4111-8111-111111111111', 'security_policy',
    '{"passwords": {"min_length": 10, "block_common": true, "no_reuse_last": 3, "expiry_days": 90}}')
on conflict (institution_id, key) do update set value = excluded.value;
update auth.users set encrypted_password = extensions.crypt('Second#Pass-82', extensions.gen_salt('bf', 4))
where id = 'a0000000-0000-4000-8000-00000000000a';
select is((select count(*)::int from public.password_history where user_id = 'a0000000-0000-4000-8000-00000000000a'), 1,
    'the earlier password is kept as a hash');
select ok((select password_changed_at > now() - interval '1 minute' from public.profiles where id = 'a0000000-0000-4000-8000-00000000000a'),
    'and the change date is set');
set local role authenticated;
select is(public.password_check('Green-Riv') ->> 'problem', 'short', 'the longest length of my institutions applies');
select is(public.password_check('First#Pass-91') ->> 'problem', 'reused', 'an earlier password cannot come back');
select is(public.password_check('Second#Pass-82') ->> 'problem', 'reused', 'nor the one in use');

-- 10–12. expiry
select is((public.boot_info() -> 'profile' ->> 'password_expired')::boolean, false, 'a fresh password has not run out');
reset role;
update public.profiles set password_changed_at = now() - interval '91 days' where id = 'a0000000-0000-4000-8000-00000000000a';
set local role authenticated;
select is((public.boot_info() -> 'profile' ->> 'password_expired')::boolean, true, 'after 90 days it has');
select is((public.boot_info() -> 'profile' ->> 'must_change_password')::boolean, true, 'so the app asks for a new one');

-- 13–14. code methods follow the policy and what is set up
select is(public.mfa_send_code('sms') ->> 'error', 'off', 'SMS codes are off by default');
select is(public.mfa_send_code('email') ->> 'error', 'not_ready', 'email codes need an email account set up');

-- 15–17. checking a code
reset role;
insert into public.mfa_codes (user_id, session_id, method, code_hash, sent_to, expires_at)
values ('a0000000-0000-4000-8000-00000000000a', '5e550000-0000-4000-8000-00000000000a', 'email',
    private.sha256_hex('5e550000-0000-4000-8000-00000000000a:246810'), 'as•••@test.invalid', now() + interval '10 minutes');
set local role authenticated;
select is(public.mfa_verify_code('111111') ->> 'error', 'wrong', 'a wrong code fails');
select is((public.mfa_verify_code('২৪৬৮১০') ->> 'ok')::boolean, true, 'the right code works, Bangla digits too');
select is(public.mfa_verify_code('246810') ->> 'error', 'expired', 'and only once');

-- 18. nobody reads the hashes
select throws_ok($$select * from public.password_history$$, '42501', null, 'password history is not readable');

select * from finish();
