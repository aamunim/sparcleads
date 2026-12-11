-- Settings → Forms & fields (D229): field list and order, block list.
begin;
create extension if not exists pgtap with schema extensions;
select plan(10);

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

set local role authenticated;

-- a counsellor sees the fields but not the counts, and cannot reorder or see the block list
select pg_temp.as_user('a');
select public.save_field('lead', 'ssc_gpa', 'decimal', 'SSC GPA', 'এসএসসি জিপিএ');
select public.save_field('lead', 'blood_group', 'dropdown', 'Blood group', 'রক্তের গ্রুপ',
    '{"options": [{"key": "a_pos", "label_en": "A+", "label_bn": "A+"}], "required": true}');
select is(jsonb_array_length(public.fields_list('lead')), 2, 'an admin lists both fields');
select is(public.fields_list('lead') -> 0 ->> 'used', '0', 'an admin sees how many records hold a value');
select is(public.fields_list('lead') -> 1 -> 'config' ->> 'required', 'true', 'the required flag is kept in the config');
select public.fields_reorder('lead', array[(select id from public.custom_field_defs where key = 'blood_group'),
    (select id from public.custom_field_defs where key = 'ssc_gpa')]);
select is(public.fields_list('lead') -> 0 ->> 'key', 'blood_group', 'the new order is kept');

select public.block_add('phone', '01300000911', null, 'spam form');
select public.block_add('word', 'Lottery');
select is(jsonb_array_length(public.blocks_list() -> 'contacts'), 1, 'the blocked number is listed');
select is(public.blocks_list() -> 'words' -> 0 ->> 'word', 'lottery', 'the blocked word is listed in lower case');

select pg_temp.as_user('b');
select is(public.fields_list('lead') -> 0 ->> 'used', null, 'a counsellor does not see the counts');
select is(jsonb_array_length(public.fields_list('lead')), 2, 'a counsellor lists the fields');
select throws_ok($$select public.fields_reorder('lead', array[]::uuid[])$$, '42501', null, 'a counsellor cannot reorder');
select throws_ok($$select public.blocks_list()$$, '42501', null, 'a counsellor cannot see the block list');

select * from finish();
rollback;
