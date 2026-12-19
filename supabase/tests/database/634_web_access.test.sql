-- Web access (D250, §9.5): off unless the platform turns it on; then admins and the people the
-- `web` setting picks.
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'owner@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'lead@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'caller@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'team_leader'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');

create function pg_temp.as_user(p_letter text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object(
        'sub', p_letter || '0000000-0000-4000-8000-00000000000' || p_letter,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p_letter, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;

-- 1–2. off until the platform turns it on
set local role authenticated;
select pg_temp.as_user('a');
select is(public.web_allowed(), false, 'not even the owner while the add-on is off');
select is((public.web_access_info() ->> 'web_enabled')::boolean, false, 'the app sees it is off');

-- 3–5. on: admins and, by default, team leaders
reset role;
update public.institutions set web_enabled = true where id = '11111111-1111-4111-8111-111111111111';
set local role authenticated;
select pg_temp.as_user('a');
select is(public.web_allowed(), true, 'the owner may use the website');
select pg_temp.as_user('b');
select is(public.web_allowed(), true, 'team leaders may by default');
select pg_temp.as_user('c');
select is((public.web_access_info() ->> 'allowed')::boolean, false, 'callers may not');

-- 6–7. some people
reset role;
insert into public.app_settings (institution_id, key, value) values ('11111111-1111-4111-8111-111111111111', 'web',
    '{"enabled": true, "who": {"mode": "users", "roles": [], "user_ids": ["c0000000-0000-4000-8000-00000000000c"]}}')
on conflict (institution_id, key) do update set value = excluded.value;
set local role authenticated;
select pg_temp.as_user('c');
select is(public.web_allowed(), true, 'a picked person may');
select pg_temp.as_user('b');
select is(public.web_allowed(), false, 'and team leaders no longer');

-- 8–9. switched off: only admins
reset role;
update public.app_settings set value = '{"enabled": false, "who": {"mode": "everyone"}}'
where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'web';
set local role authenticated;
select pg_temp.as_user('c');
select is(public.web_allowed(), false, 'off: callers may not');
select pg_temp.as_user('a');
select is(public.web_allowed(), true, 'admins always may');

select * from finish();
