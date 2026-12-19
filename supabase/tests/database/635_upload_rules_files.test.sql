-- Upload rules and lead files (D251, §2.48 / §9.6).
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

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
insert into public.admission_papers (id, institution_id, name) values
    ('9a000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Test photo'),
    ('9a000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'Test certificate');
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

-- 1–3. defaults, and who may change them
select is((public.upload_rules() -> 'defaults' ->> 'img_max_kb')::int, 500, 'pictures default to 500 KB');
select is((public.set_upload_defaults(1600, 400, 1024) ->> 'img_max_kb')::int, 400, 'an admin changes the defaults');
select pg_temp.as_user('c');
select throws_ok($$select public.set_upload_defaults(1600, 400, 1024)$$, '42501', null, 'a caller cannot');

-- 4–6. a paper's own rule and passport
select pg_temp.as_user('a');
select throws_ok($$select public.set_paper_upload_rule('9a000000-0000-4000-8000-000000000001', 'image', 300, null, 60, null)$$,
    '22023', null, 'width and height go together');
select throws_ok($$select public.set_paper_passport('9a000000-0000-4000-8000-000000000001', true, '#CFE6FA', 55)$$,
    '22023', null, 'passport needs an exact size');
select lives_ok($$select public.set_paper_upload_rule('9a000000-0000-4000-8000-000000000001', 'image', 300, 300, 60, null);
                  select public.set_paper_passport('9a000000-0000-4000-8000-000000000001', true, '#cfe6fa', 60)$$,
    'an exact size, then passport');

-- 7–9. adding files follows the rule
select is(public.lead_file_add('1ead0000-0000-4000-8000-000000000001', '9a000000-0000-4000-8000-000000000001', 'Photo.pdf',
    'application/pdf', 1000, null, null, '11111111-1111-4111-8111-111111111111/1ead0000-0000-4000-8000-000000000001/a.pdf') ->> 'error',
    'only_image', 'a picture-only paper refuses a PDF');
select is(public.lead_file_add('1ead0000-0000-4000-8000-000000000001', null, 'Big.pdf', 'application/pdf', 2000 * 1024,
    null, null, '11111111-1111-4111-8111-111111111111/1ead0000-0000-4000-8000-000000000001/b.pdf') ->> 'error',
    'pdf_too_big', 'a PDF over the default limit is refused for now');
select is((public.lead_file_add('1ead0000-0000-4000-8000-000000000001', '9a000000-0000-4000-8000-000000000001', 'Photo.jpg',
    'image/jpeg', 58000, 300, 300, '11111111-1111-4111-8111-111111111111/1ead0000-0000-4000-8000-000000000001/c.jpg', 1800000)
    ->> 'over')::boolean, false, 'a picture within the rule is kept');

-- 10–12. the file shows on the lead, with a timeline line
select is(jsonb_array_length(public.lead_files_list('1ead0000-0000-4000-8000-000000000001') -> 'files'), 1, 'the lead has one file');
select is((select count(*)::int from public.lead_activity where lead_id = '1ead0000-0000-4000-8000-000000000001' and action = 'file_added'),
    1, 'and a timeline line');
select throws_ok($$select public.lead_file_add('1ead0000-0000-4000-8000-000000000001', null, 'x.jpg', 'image/jpeg', 10, null, null,
    'someone-else/1ead0000-0000-4000-8000-000000000001/x.jpg')$$, '22023', null, 'files must sit in the lead''s folder');

-- 13–14. storage paths
select is(public.lead_file_path_ok('11111111-1111-4111-8111-111111111111/1ead0000-0000-4000-8000-000000000001/c.jpg', true), true,
    'the lead''s folder is writable');
select is(public.lead_file_path_ok('22222222-2222-4222-8222-222222222222/1ead0000-0000-4000-8000-000000000001/c.jpg', false), false,
    'another institution''s folder is not');

-- 15. auto-tick
select public.set_upload_defaults(1600, 400, 1024, true);
select public.lead_file_add('1ead0000-0000-4000-8000-000000000001', '9a000000-0000-4000-8000-000000000002', 'SSC.jpg',
    'image/jpeg', 90000, 1200, 900, '11111111-1111-4111-8111-111111111111/1ead0000-0000-4000-8000-000000000001/d.jpg');
select is((select status from public.lead_papers where lead_id = '1ead0000-0000-4000-8000-000000000001'
           and paper_id = '9a000000-0000-4000-8000-000000000002'), 'received', 'auto-tick marks the paper received');

-- 16. delete
select public.lead_file_delete((select id from public.lead_files where name = 'SSC.jpg'));
select is(jsonb_array_length(public.lead_files_list('1ead0000-0000-4000-8000-000000000001') -> 'files'), 1, 'a deleted file leaves the list');

select * from finish();
