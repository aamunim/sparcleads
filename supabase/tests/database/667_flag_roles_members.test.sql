-- A flag turned on for one role or one member (D302): only adds, the kill switch and an "off" override win.
begin;
create extension if not exists pgtap with schema extensions;
select plan(11);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'babu@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'staff@test.invalid');
update public.profiles set phone = '01300000141' where id = 'b0000000-0000-4000-8000-00000000000b';
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'owner');
insert into public.platform_admins (user_id, role, full_name) values
    ('c0000000-0000-4000-8000-00000000000c', 'owner', 'Staff');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111');
create function pg_temp.as_user(p uuid) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated', 'aal', 'aal2',
        'session_id', '5e550000-0000-4000-8000-00000000000' || left(p::text, 1))::text, true)
$$;
create function pg_temp.speed() returns boolean language sql as $$
    select (public.my_feature_flags() ->> 'speed_check')::boolean
$$;

select pg_temp.as_user('c0000000-0000-4000-8000-00000000000c');
set local role authenticated;
select throws_ok($$select public.platform_flag_person_add('speed_check', '11111111-1111-4111-8111-111111111111',
    'counsellor', 'babu@test.invalid', 'try')$$, '22023', null, 'a role or a member, not both');
select throws_ok($$select public.platform_flag_person_add('speed_check', '11111111-1111-4111-8111-111111111111',
    'pilot', null, 'try')$$, '22023', null, 'the role must exist there');
select lives_ok($$select public.platform_flag_person_add('speed_check', '11111111-1111-4111-8111-111111111111',
    'counsellor', null, 'slow phones')$$, 'a role');

select pg_temp.as_user('a0000000-0000-4000-8000-00000000000a');
select is(pg_temp.speed(), true, 'on for that role');
select throws_ok($$select public.platform_flag_person_add('speed_check', '11111111-1111-4111-8111-111111111111',
    'owner', null, 'try')$$, '42501', null, 'not for institution staff');
select pg_temp.as_user('b0000000-0000-4000-8000-00000000000b');
select is(pg_temp.speed(), false, 'off for other roles');

select pg_temp.as_user('c0000000-0000-4000-8000-00000000000c');
select lives_ok($$select public.platform_flag_person_add('speed_check', '11111111-1111-4111-8111-111111111111',
    null, '01300000141', 'reported slowness')$$, 'a member by phone');
select pg_temp.as_user('b0000000-0000-4000-8000-00000000000b');
select is(pg_temp.speed(), true, 'on for that member');

select pg_temp.as_user('c0000000-0000-4000-8000-00000000000c');
select is((select jsonb_array_length(f -> 'people') from jsonb_array_elements(public.platform_flags()) f
           where f ->> 'key' = 'speed_check'), 2, 'the console lists both');
select public.platform_flag_target('speed_check', '11111111-1111-4111-8111-111111111111', false, 'stop');
select pg_temp.as_user('a0000000-0000-4000-8000-00000000000a');
select is(pg_temp.speed(), false, 'an institution "off" wins');
reset role;
delete from public.feature_flag_targets where flag_key = 'speed_check';
update public.feature_flags set killed = true where key = 'speed_check';
set local role authenticated;
select is(pg_temp.speed(), false, 'so does the kill switch');

select * from finish();
rollback;
