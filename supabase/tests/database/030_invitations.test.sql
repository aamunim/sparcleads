-- Invitations and joining (spec §1.29.3–1.29.4 and additions), boot_info (§1.7 §1.1 additions).
begin;
create extension if not exists pgtap with schema extensions;
select plan(26);

-- Omar owns One; Asha is its Admin. Rafi and Nila have accounts but no institution.
insert into auth.users (id, email, email_confirmed_at, phone, phone_confirmed_at) values
    ('0a000000-0000-4000-8000-00000000000b', 'omar@test.invalid', now(), null, null),
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid', now(), null, null),
    ('2a000000-0000-4000-8000-00000000000d', 'rafi@test.invalid', now(), '8801300000001', now()),
    ('9a000000-0000-4000-8000-00000000000e', 'nila@test.invalid', null, null, null);
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', '0a000000-0000-4000-8000-00000000000b', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin');
update public.institutions set account_owner_id = '0a000000-0000-4000-8000-00000000000b'
    where id = '11111111-1111-4111-8111-111111111111';
update public.profiles set full_name = 'Asha' where id = 'a0000000-0000-4000-8000-00000000000a';
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
create table pg_temp.invites (name text primary key, r jsonb);
grant all on pg_temp.invites to authenticated, anon;

-- Asha, Admin of One, invites people.
select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated"}', true);
set local role authenticated;

insert into pg_temp.invites values ('link', public.create_invitation('link', null, 'counsellor', p_max_uses => 3));
select ok((select r ->> 'code' from pg_temp.invites where name = 'link') ~ '^[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}$',
    'the code has 8 unambiguous characters shown as XXXX-XXXX');
select ok(length((select r ->> 'token' from pg_temp.invites where name = 'link')) >= 43, 'the token has 32 random bytes');
insert into pg_temp.invites values ('phone', public.create_invitation('phone', '+880 1300-000001', 'counsellor', 'Rafi'));
insert into pg_temp.invites values ('email', public.create_invitation('email', 'Nila@Test.invalid', 'viewer'));
insert into pg_temp.invites values ('revoke', public.create_invitation('link', null, 'viewer'));

select throws_ok($$select public.create_invitation('link', null, 'owner')$$, '42501', null,
    'an Admin cannot offer the Owner role');
select throws_ok($$select public.create_invitation('phone', '0121100', 'viewer')$$, '22023', null,
    'a phone invite needs a Bangladesh mobile number');
select throws_ok($$select public.create_invitation('phone', '01300000001', 'viewer')$$, '23505', null,
    'a second pending invite for the same number is refused');
select throws_ok($$select public.create_invitation('email', 'asha@test.invalid', 'viewer')$$, '23505', null,
    'inviting someone who is already a member is refused');
select is((select count(*)::int from public.invitations), 4, 'the admin sees the institution''s invites');
select is((select target from public.invitations where method = 'phone'), '01300000001', 'phone targets are stored normalised');
select throws_ok($$select token_hash from public.invitations$$, '42501', null, 'token hashes are not readable');
select is((public.mark_invitation_sent((select (r ->> 'id')::uuid from pg_temp.invites where name = 'phone'))) ->> 'sent',
    'true', 'an invite can be marked as sent');
select is((public.mark_invitation_sent((select (r ->> 'id')::uuid from pg_temp.invites where name = 'phone'))) ->> 'sent',
    'false', 'sending again within 60 seconds waits');
select lives_ok($$select public.revoke_invitation((select (r ->> 'id')::uuid from pg_temp.invites where name = 'revoke'))$$,
    'an invite can be revoked');

-- Before sign-in: the /join page preview.
reset role;
select set_config('request.jwt.claims', '{"role": "anon"}', true);
set local role anon;
select is((public.invitation_preview((select r ->> 'token' from pg_temp.invites where name = 'link'))) ->> 'state', 'valid',
    'anyone with the link sees the preview');
select is((public.invitation_preview((select r ->> 'token' from pg_temp.invites where name = 'link'))) ->> 'role_name_en',
    'Counsellor', 'the preview names the role');
select is((public.invitation_preview('not-a-token')) ->> 'state', 'not_found', 'an unknown token is not found');

-- Rafi (phone confirmed) joins.
reset role;
select set_config('request.jwt.claims',
    '{"sub": "2a000000-0000-4000-8000-00000000000d", "role": "authenticated"}', true);
set local role authenticated;
select is((public.accept_invitation((select r ->> 'token' from pg_temp.invites where name = 'phone'))) ->> 'joined', 'true',
    'a phone invite is accepted by the account with that confirmed number');
select is((public.boot_info() -> 'memberships' -> 0 ->> 'role_key'), 'counsellor', 'boot_info lists the new membership');
select is((public.accept_invitation(p_code => lower(replace((select r ->> 'code' from pg_temp.invites where name = 'link'), '-', '')))) ->> 'already_member',
    'true', 'a member who opens another invite is told they are already in');

-- Nila: email not confirmed yet.
reset role;
select set_config('request.jwt.claims',
    '{"sub": "9a000000-0000-4000-8000-00000000000e", "role": "authenticated"}', true);
set local role authenticated;
select throws_ok($$select public.accept_invitation((select r ->> 'token' from pg_temp.invites where name = 'revoke'))$$,
    '22023', null, 'a revoked invite never creates a membership');
select throws_ok($$select public.accept_invitation((select r ->> 'token' from pg_temp.invites where name = 'email'))$$,
    '42501', null, 'an email invite needs the confirmed email');
select throws_ok($$select public.accept_invitation((select r ->> 'token' from pg_temp.invites where name = 'phone'))$$,
    '22023', null, 'a used phone invite cannot be used again');
select is((public.accept_invitation(p_code => (select r ->> 'code' from pg_temp.invites where name = 'link'))) ->> 'role_key',
    'counsellor', 'a link invite is accepted by typing its code');

-- Ten wrong codes in an hour, then a wait.
create function pg_temp.wrong_codes() returns integer language plpgsql as $f$
declare n integer := 0;
begin
    for i in 1..10 loop
        if public.accept_invitation(p_code => 'WRNG-' || lpad(i::text, 4, 'Z')) ->> 'error' = 'not_found' then
            n := n + 1;
        end if;
    end loop;
    return n;
end $f$;
select is(pg_temp.wrong_codes(), 10, 'wrong codes are refused');
select throws_ok($$select public.accept_invitation(p_code => 'ZZZZ-ZZZZ')$$, '54000', null,
    'after 10 wrong codes in an hour the next try waits');

-- Expiry sweep.
reset role;
update public.invitations set expires_at = now() - interval '1 minute' where method = 'email';
select is(private.invites_expire(), 1, 'the hourly sweep expires old invites');
select is(private.invites_expire(), 0, 'an idle sweep changes nothing');

select * from finish();
rollback;
