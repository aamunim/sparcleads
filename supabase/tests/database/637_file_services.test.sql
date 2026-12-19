-- File services and PDF shrinking (D253).
begin;
create extension if not exists pgtap with schema extensions;
select plan(15);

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

-- 1–4. keys: checked, hidden, admins only
select throws_ok($$select public.file_service_key_set('ilovepdf', 'not-a-key')$$, '22023', null, 'a wrong iLovePDF key is refused');
select is(public.file_service_key_set('removebg', 'AbCdEfGh12345678WxYz9876') ->> 'key_hint', '••••9876', 'only the last four show');
select is(public.file_services() -> 'services' -> 1 ->> 'test_state', 'pending', 'a saved key waits for its test');
select pg_temp.as_user('c');
select throws_ok($$select public.file_services()$$, '42501', null, 'a caller cannot see the services');

-- 5–8. a big PDF: refused without iLovePDF, kept for shrinking with it
select is(public.lead_file_add('1ead0000-0000-4000-8000-000000000001', null, 'Big.pdf', 'application/pdf', 3000 * 1024,
    null, null, '11111111-1111-4111-8111-111111111111/1ead0000-0000-4000-8000-000000000001/big.pdf') ->> 'error',
    'pdf_too_big', 'without iLovePDF a big PDF is refused');
select pg_temp.as_user('a');
select lives_ok($$select public.file_service_key_set('ilovepdf', 'project_public_0123456789abcdef0123456789abcdef')$$,
    'an admin saves the iLovePDF key');
select is((public.lead_file_add('1ead0000-0000-4000-8000-000000000001', null, 'Big.pdf', 'application/pdf', 3000 * 1024,
    null, null, '11111111-1111-4111-8111-111111111111/1ead0000-0000-4000-8000-000000000001/big.pdf') ->> 'compressing')::boolean,
    true, 'with it the PDF is kept and waits to be shrunk');
select is((public.upload_rules() ->> 'pdf_compress')::boolean, true, 'the app is told PDFs can be shrunk');

-- 9–13. the worker
reset role;
create temp table claim as select public.file_worker_claim(5) as j;
select is((select jsonb_array_length(j -> 'tests') from claim), 2, 'the worker takes both key tests');
select is((select (j -> 'pdfs' -> 0 ->> 'limit_kb')::int from claim), 2048, 'and the PDF with its limit');
set local role service_role;
select lives_ok($$select public.file_worker_test_done('11111111-1111-4111-8111-111111111111', 'removebg', true, null, null, 50)$$,
    'a test result is saved');
select lives_ok($$select public.file_worker_pdf_done((select id from public.lead_files where name = 'Big.pdf'), true,
    '11111111-1111-4111-8111-111111111111/1ead0000-0000-4000-8000-000000000001/small.pdf', 900 * 1024, null, 240)$$,
    'the smaller copy is saved');
select results_eq($$select size_bytes, original_bytes, process_state from public.lead_files where name = 'Big.pdf'$$,
    $$values (900 * 1024, 3000 * 1024, null::text)$$, 'the file now points at the smaller copy');

-- 14–15. a refused key stops shrinking
select lives_ok($$select public.file_worker_problem('11111111-1111-4111-8111-111111111111', 'ilovepdf', 'key_refused', 'bad key')$$,
    'a refused key is noted');
reset role;
set local role authenticated;
select pg_temp.as_user('a');
select is((public.upload_rules() ->> 'pdf_compress')::boolean, false, 'and PDFs are no longer shrunk');

select * from finish();
rollback;
