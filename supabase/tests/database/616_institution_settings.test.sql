-- Settings → Institution (D228): the profile and branches.
begin;
create extension if not exists pgtap with schema extensions;
select plan(15);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'bina@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true)
$$;

set local role authenticated;

-- a counsellor reads but cannot change
select pg_temp.as_user('b');
select is(public.institution_profile() ->> 'name', 'Test One', 'a member reads the profile');
select is(public.institution_profile() ->> 'can_edit', 'false', 'a counsellor may not edit it');
select throws_ok($$select public.institution_profile_save('{"name": "X College", "phone": "01300000123"}')$$, '42501', null,
    'a counsellor cannot save the profile');
select throws_ok($$select public.branch_save(null, 'Mirpur')$$, '42501', null, 'a counsellor cannot add a branch');

-- the admin
select pg_temp.as_user('a');
select throws_ok($$select public.institution_profile_save('{"name": "Greenfield College", "phone": "123"}')$$, '22023', null,
    'a wrong phone is refused');
select is(public.institution_profile_save('{"name": "Greenfield College", "name_bn": "গ্রিনফিল্ড কলেজ", "phone": "01300000123",
    "website": "greenfield.example", "short_name": "GC", "district": "Dhaka"}') ->> 'website', 'https://greenfield.example',
    'the website gets https://');
select is(public.institution_profile() ->> 'receipt_name', 'Greenfield College', 'the receipt name defaults to the name');
select is(public.institution_profile() ->> 'short_name', 'GC', 'the short name is saved in branding');
select is(public.app_brand('11111111-1111-4111-8111-111111111111') ->> 'short_name', 'GC', 'and the sign-in page shows it');

select lives_ok($$select public.branch_save(null, 'Dhanmondi', 'dhn')$$, 'a branch is added');
select throws_ok($$select public.branch_save(null, 'dhanmondi')$$, '23505', null, 'the same name twice is refused');
select is(public.branches_list() -> 0 ->> 'code', 'DHN', 'the code is in capitals');
select throws_ok(format('select public.branch_set_active(%L, false)', public.branches_list() -> 0 ->> 'id'), '22023', null,
    'the last open branch cannot be closed');
select public.branch_save(null, 'Mirpur', 'MRP');
select lives_ok(format('select public.branch_set_active(%L, false)',
    (select b ->> 'id' from jsonb_array_elements(public.branches_list()) b where b ->> 'name' = 'Mirpur')), 'a branch is closed');
select is((select b ->> 'active' from jsonb_array_elements(public.branches_list()) b where b ->> 'name' = 'Mirpur'), 'false',
    'and listed as closed');

select * from finish();
rollback;
