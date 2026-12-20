-- Phone contacts access (D264): everyone by default, then some roles or some people; admins always.
begin;
create extension if not exists pgtap with schema extensions;
select plan(6);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');

create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p, 'session_id', '5e550000-0000-4000-8000-0000000000' || right(p, 2),
        'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
create function pg_temp.set_who(p jsonb) returns void language sql as $$
    insert into public.app_settings (institution_id, key, value) values ('11111111-1111-4111-8111-111111111111', 'contacts_import', p)
    on conflict (institution_id, key) do update set value = excluded.value $$;
grant execute on function pg_temp.as_user(text) to authenticated;

-- 1. everyone by default
select pg_temp.as_user('c0000000-0000-4000-8000-00000000000c');
set local role authenticated;
select ok(public.can_import_contacts(), 'a counsellor may use contacts by default');

-- 2. some roles, the counsellor's role not among them
reset role;
select pg_temp.set_who('{"who": {"mode": "roles", "roles": ["team_leader"], "user_ids": []}}');
set local role authenticated;
select ok(not public.can_import_contacts(), 'not when only team leaders may');

-- 3. the admin always
select pg_temp.as_user('a0000000-0000-4000-8000-00000000000a');
select ok(public.can_import_contacts(), 'the admin always may');

-- 4. some people, the counsellor picked
reset role;
select pg_temp.set_who('{"who": {"mode": "users", "roles": [], "user_ids": ["c0000000-0000-4000-8000-00000000000c"]}}');
select pg_temp.as_user('c0000000-0000-4000-8000-00000000000c');
set local role authenticated;
select ok(public.can_import_contacts(), 'a picked person may');

-- 5. the admin saves the setting through set_setting; a wrong mode is refused
select pg_temp.as_user('a0000000-0000-4000-8000-00000000000a');
select is((public.set_setting('contacts_import', '{"who": {"mode": "all", "roles": [], "user_ids": []}}', 1)) ->> 'version', '2',
    'the admin saves the setting');
select throws_ok($$ select public.set_setting('contacts_import', '{"who": {"mode": "some"}}', 2) $$, null, null, 'a wrong mode is refused');

select * from finish();
rollback;
