-- Platform console (spec §8.4): two-step sign-in, roles, create and invite, suspend and enable.
begin;
create extension if not exists pgtap with schema extensions;
select plan(17);

insert into auth.users (id, email, email_confirmed_at) values
    ('9f000000-0000-4000-8000-0000000000f1', 'pat@platform.invalid', now()),
    ('9f000000-0000-4000-8000-0000000000f2', 'sam@platform.invalid', now()),
    ('0e000000-0000-4000-8000-0000000000e1', 'owner@school.invalid', now()),
    ('0e000000-0000-4000-8000-0000000000e2', 'nobody@school.invalid', now());
insert into public.platform_admins (user_id, role) values
    ('9f000000-0000-4000-8000-0000000000f1', 'owner'),
    ('9f000000-0000-4000-8000-0000000000f2', 'support');
create table pg_temp.made (r jsonb);
grant all on pg_temp.made to authenticated;

-- Pat (platform owner) without the second factor.
select set_config('request.jwt.claims',
    '{"sub": "9f000000-0000-4000-8000-0000000000f1", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
select is((public.platform_whoami()) ->> 'is_staff', 'true', 'whoami knows platform staff before two-step sign-in');
select ok(not public.is_platform_admin(), 'platform access needs two-step sign-in (aal2)');
select throws_ok($$select * from public.platform_list_institutions()$$, '42501', null,
    'the institution list is refused at aal1');

-- With the second factor.
select set_config('request.jwt.claims',
    '{"sub": "9f000000-0000-4000-8000-0000000000f1", "role": "authenticated", "aal": "aal2"}', true);
insert into pg_temp.made select public.platform_create_institution('Green School', 'green-school', 'Owner@School.invalid', 'Rina');
select is((select status from public.institutions where slug = 'green-school'), 'trial', 'a new institution starts in trial');
select is((public.platform_institution_detail((select id from public.institutions where slug = 'green-school')))
    -> 'pending_invites' -> 0 ->> 'role_key', 'owner', 'an owner invite is created with the institution');
select throws_ok($$select public.platform_create_institution('Copy', 'green-school', 'x@y.invalid')$$, '23505', null,
    'a taken short name is refused');
select throws_ok($$select public.platform_create_institution('Bad', 'Bad Slug', 'x@y.invalid')$$, '22023', null,
    'the short name must be lowercase letters, digits and dashes');
select is((select count(*)::int from public.platform_list_institutions('green')), 1, 'the list finds the institution');
select is((select count(*)::int from public.platform_audit where action = 'institution.create'), 1, 'creating is audited');

-- The owner accepts and becomes the account owner.
reset role;
select set_config('request.jwt.claims',
    '{"sub": "0e000000-0000-4000-8000-0000000000e1", "role": "authenticated"}', true);
set local role authenticated;
select is((public.accept_invitation((select substr(r ->> 'path', 7) from pg_temp.made))) ->> 'role_key', 'owner',
    'the invited owner joins as Owner');
reset role;
select is((select account_owner_id from public.institutions where slug = 'green-school'),
    '0e000000-0000-4000-8000-0000000000e1'::uuid, 'the first Owner becomes the account owner');

-- Sam (support) may read but not change.
select set_config('request.jwt.claims',
    '{"sub": "9f000000-0000-4000-8000-0000000000f2", "role": "authenticated", "aal": "aal2"}', true);
set local role authenticated;
select is((public.platform_institution_detail((select id from public.institutions where slug = 'green-school')))
    -> 'members_by_role' ->> 'owner', '1', 'support staff can read the institution detail');
select throws_ok($$select public.platform_set_suspended((select id from public.institutions where slug = 'green-school'), true, 'Abuse')$$,
    '42501', null, 'support staff cannot suspend');

-- Pat suspends and enables.
reset role;
select set_config('request.jwt.claims',
    '{"sub": "9f000000-0000-4000-8000-0000000000f1", "role": "authenticated", "aal": "aal2"}', true);
set local role authenticated;
select throws_ok($$select public.platform_set_suspended((select id from public.institutions where slug = 'green-school'), true, ' ')$$,
    '22023', null, 'a reason is required');
select is(public.platform_set_suspended((select id from public.institutions where slug = 'green-school'), true, 'Owner asked'),
    'suspended', 'an institution can be suspended');
select is(public.platform_set_suspended((select id from public.institutions where slug = 'green-school'), false, 'Resolved'),
    'trial', 'enabling returns to the status before the suspension');

-- Someone who is not platform staff.
reset role;
select set_config('request.jwt.claims',
    '{"sub": "0e000000-0000-4000-8000-0000000000e2", "role": "authenticated", "aal": "aal2"}', true);
set local role authenticated;
select throws_ok($$select public.platform_create_institution('X', 'x-school', 'x@y.invalid')$$, '42501', null,
    'only platform staff can create institutions');

select * from finish();
rollback;
