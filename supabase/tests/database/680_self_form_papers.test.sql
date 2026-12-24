-- The applicant fills in the form and sends papers; staff check them (§6.4.4, D316).
begin;
create extension if not exists pgtap with schema extensions;
select plan(40);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'bina@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'dipu@test.invalid');
insert into public.profiles (id, full_name) values
    ('a0000000-0000-4000-8000-00000000000a', 'Asha'), ('b0000000-0000-4000-8000-00000000000b', 'Bina'),
    ('c0000000-0000-4000-8000-00000000000c', 'Kamal'), ('d0000000-0000-4000-8000-00000000000d', 'Dipu')
on conflict (id) do update set full_name = excluded.full_name;
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
-- Bina leads a team of Kamal; Dipu is on no team
insert into public.memberships (institution_id, user_id, role_key, team_lead_id) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner', null),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'team_leader', null),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor', 'b0000000-0000-4000-8000-00000000000b'),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor', null);
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000d', 'd0000000-0000-4000-8000-00000000000d', '11111111-1111-4111-8111-111111111111');

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create function pg_temp.today() returns date language sql as $$ select (now() at time zone 'Asia/Dhaka')::date $$;
grant execute on function pg_temp.today() to authenticated;
set local role authenticated;



reset role;
insert into public.institution_modules (institution_id, module_key, enabled) values
    ('11111111-1111-4111-8111-111111111111', 'self_service', true);
delete from public.admission_papers where institution_id = '11111111-1111-4111-8111-111111111111';
insert into public.admission_papers (id, institution_id, name) values
    ('9a000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'SSC certificate'),
    ('9a000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'Photo');
set local role authenticated;

select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Afsana Akter", "phone": "01300000401", "guardian_phone": "01300000402"}'));
create temp table t (name text primary key, v text);
grant all on t to authenticated, anon;
insert into t values ('tok', public.self_link_issue(pg_temp.s('l1')) ->> 'token');

reset role;
update public.leads set assigned_to = 'c0000000-0000-4000-8000-00000000000c', email = 'old@example.com' where id = pg_temp.s('l1');
insert into public.custom_field_defs (institution_id, entity, key, type, label_en, label_bn, config) values
    ('11111111-1111-4111-8111-111111111111', 'lead', 'gpa', 'decimal', 'GPA', 'জিপিএ', '{}');
insert into public.form_layouts (institution_id, form_key, version, status, layout) values
    ('11111111-1111-4111-8111-111111111111', 'self_form', 1, 'published',
     '{"sections": [{"fields": [{"key": "name"}, {"key": "area", "required": true}, {"key": "workplace", "hidden": true}, {"key": "gpa", "required": true}]}]}');
insert into t select 'sess', 'session-secret-for-the-test';
insert into public.self_service_sessions (institution_id, link_id, session_hash, expires_at)
select k.institution_id, k.id, private.sha256_hex('session-secret-for-the-test'), now() + interval '1 day'
from public.self_service_links k where k.lead_id = pg_temp.s('l1');
create function pg_temp.tok() returns text language sql as $$ select v from t where name = 'tok' $$;
create function pg_temp.sess() returns text language sql as $$ select v from t where name = 'sess' $$;
create function pg_temp.info() returns jsonb language sql as $$ select public.self_info(pg_temp.tok(), pg_temp.sess()) $$;
create function pg_temp.save(p jsonb, s boolean) returns jsonb language sql as $$ select public.self_form_save(pg_temp.tok(), pg_temp.sess(), p, s) $$;
create function pg_temp.paper(n integer) returns text language sql as $$ select pg_temp.info() -> 'papers' -> n ->> 'key' $$;
grant execute on function pg_temp.tok(), pg_temp.sess(), pg_temp.info(), pg_temp.save(jsonb, boolean), pg_temp.paper(integer) to anon, authenticated, service_role;
grant all on t to service_role;
create function pg_temp.files() returns setof public.lead_paper_files language sql security definer as $$ select * from public.lead_paper_files $$;
grant execute on function pg_temp.files() to authenticated;
select set_config('request.jwt.claims', '', true);
set local role anon;

select is(public.self_info(pg_temp.tok()) ->> 'form', 'todo', 'The page says the form is still to do');
select is(public.self_form(pg_temp.tok(), 'wrong') ->> 'error', 'code', 'The form opens only in an unlocked browser');
select is(public.self_form_save(pg_temp.tok(), null, '{}', true) ->> 'error', 'code', '... and saves only there');
select is(public.self_form(pg_temp.tok(), pg_temp.sess()) -> 'values' ->> 'name', 'Afsana Akter', 'It starts with what the office has');
select ok(not (public.self_form(pg_temp.tok(), pg_temp.sess()) -> 'fields' @> '[{"key": "workplace"}]'), 'A hidden field is left out');
select is(public.self_form(pg_temp.tok(), pg_temp.sess()) -> 'custom_fields' -> 0 ->> 'key', 'gpa', 'The institution''s own field is on it');
select is(pg_temp.save('{"area": "Mirpur"}', false) ->> 'ok', 'true', 'A draft is kept');
select is(public.self_form(pg_temp.tok(), pg_temp.sess()) -> 'values' ->> 'area', 'Mirpur', '... and comes back');
select is(pg_temp.info() ->> 'form', 'draft', '... and the page says so');
select is(pg_temp.save('{"name": "", "area": "Mirpur"}', true) ->> 'error', 'name', 'The name is needed');
select is(pg_temp.save('{"name": "Afsana Akter", "custom": {"gpa": 4.5}}', true) ->> 'error', 'required', 'A required field is needed');
select is(pg_temp.save('{"name": "Afsana Akter", "area": "Mirpur"}', true) ->> 'error', 'required', '... the institution''s own ones too');
select is(pg_temp.save('{"name": "Afsana Akter", "area": "Mirpur", "guardian_phone": "123", "custom": {"gpa": 4.5}}', true) ->> 'error', 'phone', 'A wrong number is refused');
select is(pg_temp.save('{"name": "Afsana Akter", "area": "Mirpur", "email": "", "workplace": "x", "phone": "01300000999", "guardian_name": "Karim", "custom": {"gpa": 4.5, "zzz": 1}}', true) ->> 'submitted',
    'true', 'The form is sent');
select is(pg_temp.save('{"name": "Other"}', true) ->> 'error', 'locked', 'Then it is locked');
reset role;
select is((select concat_ws('|', area, guardian_name, custom ->> 'gpa', email, phone, coalesce(workplace, '-')) from public.leads where id = pg_temp.s('l1')),
    'Mirpur|Karim|4.5|old@example.com|01300000401|-', 'The answers are on the lead; an empty one, a hidden one and the phone change nothing');
select is((select count(*)::int from public.notifications where user_id = 'c0000000-0000-4000-8000-00000000000c' and kind = 'self_service'), 1,
    'The lead''s person is told');

-- papers
insert into t values ('p0', pg_temp.paper(0)), ('p1', pg_temp.paper(1));
set local role anon;
select throws_ok($$ select public.self_upload_begin(pg_temp.tok(), pg_temp.sess(), 'x', 'a', 'image/jpeg', 10) $$, '42501', null,
    'The page cannot skip the upload function');
reset role;
set local role service_role;
create function pg_temp.up(p text, m text, n integer) returns jsonb language sql as
    $$ select public.self_upload_begin(pg_temp.tok(), pg_temp.sess(), (select v from t where name = p), 'ssc <1>.jpg', m, n) $$;
select is(pg_temp.up('p0', 'application/zip', 10) ->> 'error', 'type', 'Only pictures and PDF');
select is(pg_temp.up('p0', 'image/jpeg', 9000000) ->> 'error', 'size', '... up to 4 MB');
select is(pg_temp.up('nope', 'image/jpeg', 10) ->> 'error', 'paper', '... for a paper on the list');
reset role;
update public.admission_papers set upload_accept = 'image', img_max_kb = 100;
set local role service_role;
select is(pg_temp.up('p0', 'application/pdf', 10) ->> 'error', 'only_image', 'A paper''s own rule: only a picture');
reset role;
update public.admission_papers set upload_accept = 'pdf', pdf_max_kb = 100;
select is(public.self_info(pg_temp.tok(), pg_temp.sess()) -> 'papers' -> 0 -> 'rule', '{"accept": "pdf", "img_kb": 100, "pdf_kb": 100}'::jsonb, '... the page knows it');
set local role service_role;
select is(pg_temp.up('p0', 'image/jpeg', 10) ->> 'error', 'only_pdf', '... only a PDF');
select is(pg_temp.up('p0', 'application/pdf', 200000) ->> 'error', 'pdf_big', '... and not too big');
reset role;
update public.admission_papers set upload_accept = 'any', img_max_kb = null, pdf_max_kb = null;
set local role service_role;
insert into t select 'f1', pg_temp.up('p0', 'image/jpeg', 10) ->> 'id';
select public.self_upload_done((select v::uuid from t where name = 'f1'), true);
insert into t select 'f2', pg_temp.up('p0', 'application/pdf', 10) ->> 'id';
select is(cardinality(public.self_upload_done((select v::uuid from t where name = 'f2'), false)), 1, 'A failed upload leaves a file to clean up');
insert into t select 'f3', pg_temp.up('p1', 'application/pdf', 10) ->> 'id';
select public.self_upload_done((select v::uuid from t where name = 'f3'), true);
reset role;
select set_config('request.jwt.claims', '', true);
set local role anon;
select is((select string_agg(x ->> 'state', ',') from jsonb_array_elements(pg_temp.info() -> 'papers') x), 'waiting,waiting', 'Both wait for a check');
select is((pg_temp.info() ->> 'papers_missing')::int, 0, '... and are not asked for again');
select ok(not (public.self_info(pg_temp.tok())::text ~ 'ssc'), 'Without a code the files are not shown');

reset role;
set local role authenticated;
select pg_temp.as_user('d');
select throws_ok($$ select public.paper_file_review((select v::uuid from t where name = 'f1'), true) $$, null, null, 'Dipu cannot check this lead''s papers');
select pg_temp.as_user('c');
select is((public.lead_papers(pg_temp.s('l1')) ->> 'files_waiting')::int, 2, 'Kamal sees two papers to check');
select ok(public.paper_file_ok((select storage_path from pg_temp.files() where id = (select v::uuid from t where name = 'f1'))), '... and can open them');
select throws_ok($$ select public.paper_file_review((select v::uuid from t where name = 'f1'), false, ' ') $$, '22023', null, 'Sending back needs a reason');
select lives_ok($$ select public.paper_file_review((select v::uuid from t where name = 'f1'), false, 'Not readable') $$, 'With one it goes back');
select lives_ok($$ select public.paper_file_review((select v::uuid from t where name = 'f3'), true) $$, 'The other is accepted');
select is((public.lead_papers(pg_temp.s('l1')) ->> 'received')::int, 1, '... and ticked');
select throws_ok($$ select public.paper_file_review((select v::uuid from t where name = 'f3'), true) $$, '22023', null, 'A file is checked once');
select lives_ok($$ select public.self_form_reopen(pg_temp.s('l1')) $$, 'Kamal lets the form be changed again');
reset role;
select set_config('request.jwt.claims', '', true);
set local role anon;
select is(pg_temp.info() -> 'papers' -> 0 ->> 'reason', 'Not readable', 'The applicant sees why it came back');
select is(pg_temp.save('{"area": "Uttara"}', false) ->> 'ok', 'true', '... and can type in the form again');

select * from finish();
rollback;
