-- Lead files list gives the upload folder (D252).
begin;
create extension if not exists pgtap with schema extensions;
select plan(3);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'admin@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'caller@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
insert into public.leads (id, institution_id, name, phone, stage_id) values
    ('1ead0000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Rahim', '01300000001',
     (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'new'));

create function pg_temp.as_user(p_letter text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object(
        'sub', p_letter || '0000000-0000-4000-8000-00000000000' || p_letter,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p_letter, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;

set local role authenticated;
select pg_temp.as_user('a');

select is(public.lead_files_list('1ead0000-0000-4000-8000-000000000001') ->> 'folder',
    '11111111-1111-4111-8111-111111111111/1ead0000-0000-4000-8000-000000000001', 'the list gives the upload folder');
select ok(public.lead_file_path_ok(
    (public.lead_files_list('1ead0000-0000-4000-8000-000000000001') ->> 'folder') || '/x.jpg', true),
    'an admin may write into that folder');
select is((public.lead_files_list('1ead0000-0000-4000-8000-000000000001') ->> 'can_edit')::boolean, true, 'and may edit the files');

select * from finish();
rollback;
