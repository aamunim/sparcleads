-- Saved views: own, for some roles, for everyone (D306).
begin;
create extension if not exists pgtap with schema extensions;
select plan(11);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'owner@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true)
$$;

select ok((select 'config.views' = any (permissions) from public.roles
    where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'admin'), 'a new institution''s admin manages views');

select pg_temp.as_user('a');
set local role authenticated;
select lives_ok($$select public.saved_filter_save(null, 'My late ones', '{"next_call": "overdue"}', false, null, 'name')$$,
    'anyone keeps their own view');
select throws_ok($$select public.saved_filter_save(null, 'All', '{}', true)$$, '42501', null, 'sharing needs the permission');

select pg_temp.as_user('b');
select throws_ok($$select public.saved_filter_save(null, 'X', '{}', true, '{nobody}')$$, '22023', null, 'the role must exist');
select lives_ok($$select public.saved_filter_save(null, 'For accounts', '{}', true, '{accounts}')$$, 'a view for one role');
select lives_ok($$select public.saved_filter_save(null, 'For everyone', '{}', true)$$, 'a view for everyone');
select is((select count(*)::int from jsonb_array_elements(public.list_views() -> 'views') v where (v ->> 'chip')::boolean), 1,
    'a manager gets no chip for another role''s view');
select is(jsonb_array_length(public.list_views() -> 'views'), 2, 'but can edit it; never someone''s own view');

select pg_temp.as_user('a');
select is((select string_agg(v ->> 'name', ', ') from jsonb_array_elements(public.list_views() -> 'views') v),
    'For everyone, My late ones', 'another role does not see it');
select is((select count(*)::int from public.saved_filters), 2, 'nor by reading the table');
select is((select v ->> 'sort' from jsonb_array_elements(public.list_views() -> 'views') v where v ->> 'name' = 'My late ones'),
    'name', 'the sort is kept');

select * from finish();
rollback;
