-- Members screen RPCs (spec §1.29.3).
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

insert into auth.users (id, email) values
    ('0a000000-0000-4000-8000-00000000000b', 'omar@test.invalid'),
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', '0a000000-0000-4000-8000-00000000000b', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');

select set_config('request.jwt.claims',
    '{"sub": "c0000000-0000-4000-8000-00000000000c", "session_id": "5e550000-0000-4000-8000-00000000000c", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
select throws_ok($$select public.members_list()$$, '42501', null, 'a counsellor does not see the members screen');

select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
select is(jsonb_array_length((public.members_list()) -> 'members'), 3, 'an admin sees the members');
select is((select (e ->> 'can_offer')::boolean from jsonb_array_elements((public.members_list()) -> 'roles') e where e ->> 'key' = 'owner'),
    false, 'and cannot offer the Owner role');
select lives_ok($$select public.member_update('c0000000-0000-4000-8000-00000000000c', 'team_leader')$$, 'an admin changes a role');
select is((select role_key from public.memberships where user_id = 'c0000000-0000-4000-8000-00000000000c'), 'team_leader', 'the role changed');
select throws_ok($$select public.member_update('0a000000-0000-4000-8000-00000000000b', 'admin')$$, '42501', null, 'an Owner is changed only by an Owner');
select throws_ok($$select public.member_update('a0000000-0000-4000-8000-00000000000a', null, false)$$, '42501', null, 'not yourself');
select lives_ok($$select public.member_update('c0000000-0000-4000-8000-00000000000c', null, false)$$, 'a member is switched off');
select is((select status from public.memberships where user_id = 'c0000000-0000-4000-8000-00000000000c'), 'deactivated', 'and is off');

select * from finish();
rollback;
