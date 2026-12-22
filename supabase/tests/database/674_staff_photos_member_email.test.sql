-- Colleagues' photos, and an admin changing a member's sign-in email (D310).
begin;
create extension if not exists pgtap with schema extensions;
select plan(18);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'caller@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'owner@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'admin@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'both@test.invalid'),
    ('e0000000-0000-4000-8000-00000000000e', 'stranger@test.invalid');
insert into auth.identities (provider_id, user_id, identity_data, provider, created_at, updated_at) values
    ('a0000000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a',
     '{"sub": "a0000000-0000-4000-8000-00000000000a", "email": "caller@test.invalid"}', 'email', now(), now());
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor'),
    ('22222222-2222-4222-8222-222222222222', 'd0000000-0000-4000-8000-00000000000d', 'counsellor'),
    ('22222222-2222-4222-8222-222222222222', 'e0000000-0000-4000-8000-00000000000e', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true)
$$;
update public.profiles set avatar_url = id::text || '/photo.jpg'
where id in ('b0000000-0000-4000-8000-00000000000b', 'e0000000-0000-4000-8000-00000000000e');

select pg_temp.as_user('a');
set local role authenticated;
select is((select jsonb_agg(k) from jsonb_object_keys(public.staff_photos()) k), '["b0000000-0000-4000-8000-00000000000b"]'::jsonb,
    'the photos of my colleagues, not of other institutions');
select ok(public.can_see_staff_photo('b0000000-0000-4000-8000-00000000000b'), 'a colleague''s photo opens');
select ok(not public.can_see_staff_photo('e0000000-0000-4000-8000-00000000000e'), 'a stranger''s does not');
select throws_ok($$select public.admin_set_user_email('c0000000-0000-4000-8000-00000000000c', 'x@test.invalid')$$, '42501', null,
    'a counsellor cannot change an email');

select pg_temp.as_user('c');
select throws_ok($$select public.admin_set_user_email('b0000000-0000-4000-8000-00000000000b', 'x@test.invalid')$$, '42501', null,
    'nor an admin an owner''s');
select throws_ok($$select public.admin_set_user_email('c0000000-0000-4000-8000-00000000000c', 'x@test.invalid')$$, '22023', null,
    'your own goes through My profile');
select throws_ok($$select public.admin_set_user_email('d0000000-0000-4000-8000-00000000000d', 'x@test.invalid')$$, '42501', null,
    'an account of two institutions stays with its person');
select throws_ok($$select public.admin_set_user_email('e0000000-0000-4000-8000-00000000000e', 'x@test.invalid')$$, 'P0002', null,
    'someone else''s member is not found');

select pg_temp.as_user('b');
select throws_ok($$select public.admin_set_user_email('a0000000-0000-4000-8000-00000000000a', 'not an email')$$, '22023', null, 'a real email');
select throws_ok($$select public.admin_set_user_email('a0000000-0000-4000-8000-00000000000a', 'Admin@Test.invalid')$$, '23505', null,
    'not one that is taken');
select lives_ok($$select public.admin_set_user_email('a0000000-0000-4000-8000-00000000000a', ' New@Test.invalid ')$$, 'the owner changes it');
reset role;
select is((select email::text from auth.users where id = 'a0000000-0000-4000-8000-00000000000a'), 'new@test.invalid', 'the sign-in follows');
select is((select identity_data ->> 'email' from auth.identities where user_id = 'a0000000-0000-4000-8000-00000000000a'), 'new@test.invalid',
    'and the identity');
select is((select email from public.profiles where id = 'a0000000-0000-4000-8000-00000000000a'), 'new@test.invalid', 'and the profile');
select is((select count(*)::int from public.audit_log where action = 'member.email_changed'), 1, 'it is in the change log');
select is((select count(*)::int from public.notifications where user_id = 'a0000000-0000-4000-8000-00000000000a' and kind = 'security'), 1,
    'the person is told');
select is((select count(*)::int from public.user_events where user_id = 'a0000000-0000-4000-8000-00000000000a' and action = 'email_changed'
           and actor_id = 'b0000000-0000-4000-8000-00000000000b'), 1, 'with who did it');

select set_config('request.jwt.claims', '', true);
update public.memberships set status = 'deactivated' where user_id = 'c0000000-0000-4000-8000-00000000000c';
select pg_temp.as_user('a');
set local role authenticated;
select ok(not public.can_see_staff_photo('c0000000-0000-4000-8000-00000000000c'), 'someone who left is no longer shown');

select * from finish();
rollback;
