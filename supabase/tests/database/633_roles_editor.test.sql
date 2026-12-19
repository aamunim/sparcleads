-- Settings → Roles (D249, §2.4): list, save and delete roles, with the rank and rights rules.
begin;
create extension if not exists pgtap with schema extensions;
select plan(17);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'owner@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'admin@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'caller@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'admin'),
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

set local role authenticated;

-- 1–3. the owner sees every role and may change all but the Owner role
select pg_temp.as_user('a');
select is((public.roles_overview() ->> 'can_edit')::boolean, true, 'the owner may edit roles');
select is((select (r ->> 'can_edit')::boolean from jsonb_array_elements(public.roles_overview() -> 'roles') r
           where r ->> 'key' = 'owner'), false, 'but not the Owner role itself');
select is((select (r ->> 'people')::int from jsonb_array_elements(public.roles_overview() -> 'roles') r
           where r ->> 'key' = 'counsellor'), 1, 'people are counted per role');

-- 4–7. a new role: key from the name, unknown keys dropped, names unique
select is(public.save_role(null, 'Front desk', 'ফ্রন্ট ডেস্ক', 'Takes walk-ins', 'caller',
    array['leads.view_own', 'no.such_key', '*']) ->> 'key', 'front_desk', 'a new role gets a key from its name');
select is((select permissions from public.roles where key = 'front_desk'), array['leads.view_own'],
    'only real keys are kept, never *');
select is((select rank from public.roles where key = 'front_desk'), 15, 'rank follows "works like"');
select is(public.save_role(null, 'FRONT DESK', null, null, 'caller', '{}') ->> 'error', 'name_taken',
    'names are unique, any case');

-- 8–9. built-in roles keep how they work; the Owner role never changes
select is(public.save_role('counsellor', 'Counsellor', 'কাউন্সেলর', null, 'admin',
    array['leads.view_own', 'leads.edit_own', 'leads.export']) ->> 'key', 'counsellor', 'a built-in role can be changed');
select is((select acts_as || ':' || rank from public.roles where key = 'counsellor'), 'caller:40',
    'but keeps how it works and its rank');
select is(public.save_role('owner', 'Boss', null, null, 'admin', '{}') ->> 'error', 'owner_fixed', 'the Owner role is fixed');

-- 10–12. an admin cannot make or change admin roles, nor give a right they lack
select pg_temp.as_user('b');
select is(public.save_role(null, 'Deputy', null, null, 'admin', '{}') ->> 'error', 'admin_owner_only',
    'only the owner makes admin roles');
select is(public.save_role('admin', 'Admin', null, null, 'admin', '{}') ->> 'error', 'admin_owner_only',
    'or changes them');
select is(public.save_role('front_desk', 'Front desk', null, null, 'caller', array['leads.view_own', 'billing.view']) -> 'keys',
    '["billing.view"]'::jsonb, 'a right the editor lacks cannot be given');

-- 13. a caller cannot edit
select pg_temp.as_user('c');
select throws_ok($$select public.save_role(null, 'Night shift', null, null, 'caller', '{}')$$, '42501', null,
    'people without config.roles cannot save roles');

-- 14–17. deleting
select pg_temp.as_user('b');
select is(public.delete_role('counsellor') ->> 'error', 'system_role', 'built-in roles cannot be deleted');
reset role;
update public.memberships set role_key = 'front_desk' where user_id = 'c0000000-0000-4000-8000-00000000000c';
set local role authenticated;
select pg_temp.as_user('b');
select is(public.delete_role('front_desk') ->> 'people', '1', 'a role people have cannot be deleted');
reset role;
update public.memberships set role_key = 'counsellor' where user_id = 'c0000000-0000-4000-8000-00000000000c';
set local role authenticated;
select pg_temp.as_user('b');
select is((public.delete_role('front_desk') ->> 'ok')::boolean, true, 'an unused role can be deleted');
reset role;
select is((select count(*)::int from public.config_versions where config_kind = 'role' and object_key = 'front_desk'), 2,
    'saves and the delete are kept as config versions');

select * from finish();
