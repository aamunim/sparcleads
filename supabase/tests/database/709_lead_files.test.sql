-- Files of a lead in the institution's Drive (§2.45, D372). No call leaves the database.
begin;
create extension if not exists pgtap with schema extensions;
select plan(40);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'dipu@test.invalid');
insert into public.profiles (id, full_name) values
    ('a0000000-0000-4000-8000-00000000000a', 'Asha'), ('c0000000-0000-4000-8000-00000000000c', 'Kamal'),
    ('d0000000-0000-4000-8000-00000000000d', 'Dipu')
on conflict (id) do update set full_name = excluded.full_name;
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('22222222-2222-4222-8222-222222222222', 'd0000000-0000-4000-8000-00000000000d', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000d', 'd0000000-0000-4000-8000-00000000000d', '22222222-2222-4222-8222-222222222222');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create temp table t (name text primary key, v text);
grant all on t to authenticated, service_role;
create function pg_temp.v(p text) returns text language sql as $$ select v from t where name = p $$;
grant execute on function pg_temp.v(text) to authenticated, service_role;

insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor');
create function pg_temp.f(n int) returns uuid language sql as $$ select ('f0000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
grant execute on function pg_temp.f(int) to authenticated, service_role;
insert into public.leads (id, institution_id, name, phone, stage_id, assigned_to, created_by)
select x.id::uuid, i.id, x.name, x.phone, (select id from public.pipeline_stages where institution_id = i.id and key = 'new'), x.who::uuid, x.who::uuid
from (values
    ('1ead0000-0000-4000-8000-000000000001', 'one', 'Rima', '01300001111', 'c0000000-0000-4000-8000-00000000000c'),
    ('1ead0000-0000-4000-8000-000000000002', 'one', 'Selim', '01300002222', 'a0000000-0000-4000-8000-00000000000a'),
    ('1ead0000-0000-4000-8000-000000000003', 'one', 'Rima again', '01300003333', 'c0000000-0000-4000-8000-00000000000c')) x (id, inst, name, phone, who)
join public.institutions i on i.slug = 'test-' || x.inst;
insert into public.admission_papers (id, institution_id, name) values
    ('9a9e0000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'SSC marksheet');
-- Storage is not looked at here: a file named "gone" has not arrived, the others have
create or replace function private.media_uploaded(p_path text) returns boolean language sql stable security definer set search_path = '' as $$
    select p_path not like '%000000000099.%' $$;
create function pg_temp.add(n int, p_lead int default 1, p_paper uuid default null, p_mime text default 'image/jpeg') returns jsonb language sql as $$
    select public.lead_file_add(pg_temp.f(n), ('1ead0000-0000-4000-8000-00000000000' || p_lead)::uuid, 'file ' || n || '.jpg', p_mime, 1000, 'jpg', p_paper) $$;
grant execute on function pg_temp.add(int, int, uuid, text) to authenticated;
create function pg_temp.list(p_lead int default 1) returns jsonb language sql as $$
    select public.lead_files_list(('1ead0000-0000-4000-8000-00000000000' || p_lead)::uuid) $$;
grant execute on function pg_temp.list(int) to authenticated;
grant all on schema private to service_role;

set local role authenticated;
select pg_temp.as_user('c');
select is(pg_temp.list(), '{"on": false}'::jsonb, 'Without a Drive there is no Files card');
select throws_ok($$select pg_temp.add(1)$$, '55000', null, 'and nothing can be added');
select is(public.lead_media_add_ok('11111111-1111-4111-8111-111111111111/1ead0000-0000-4000-8000-000000000001/files/' || pg_temp.f(1) || '.jpg'), false,
    'not even to Storage');
reset role;
insert into private.drives (tenant_id, account, email, token, state, folder_id) values
    ('11111111-1111-4111-8111-111111111111', '42', 'office@test.invalid', 'long-token', 'ready', 'root1');
set local role authenticated;
select is(public.lead_media_add_ok('11111111-1111-4111-8111-111111111111/1ead0000-0000-4000-8000-000000000001/files/' || pg_temp.f(1) || '.jpg'), true,
    'With a Drive a file may be sent for a lead the person sees');
select is(public.lead_media_add_ok('11111111-1111-4111-8111-111111111111/1ead0000-0000-4000-8000-000000000002/files/' || pg_temp.f(1) || '.jpg'), false,
    'not for one of somebody else');
select is(public.lead_media_add_ok('22222222-2222-4222-8222-222222222222/1ead0000-0000-4000-8000-000000000001/files/' || pg_temp.f(1) || '.jpg'), false,
    'nor into the folder of another institution');
select throws_ok($$select pg_temp.add(99)$$, 'P0002', 'The file has not arrived yet.', 'A file that is not there is not listed');
select throws_ok($$select pg_temp.add(1, p_mime => 'text/html')$$, '23514', null, 'Only pictures, PDFs and audio');
select is(pg_temp.add(1, p_paper => '9a9e0000-0000-4000-8000-000000000001') ->> 'paper_ticked', 'true', 'A paper''s file ticks the paper');
select is(pg_temp.add(1, p_paper => '9a9e0000-0000-4000-8000-000000000001') ->> 'paper_ticked', 'false', 'Sending it again changes nothing');
select is(pg_temp.add(2) ->> 'id', pg_temp.f(2)::text, 'A file without a paper');
reset role;
select is((select status || '|' || copy_type from public.lead_papers), 'received|photocopy', 'as received, a copy');
set local role authenticated;
select pg_temp.as_user('c');
select ok(pg_temp.list() @> '{"on": true, "drive": "ready", "can_add": true, "papers": [{"name": "SSC marksheet", "has_file": true}],
    "files": [{"state": "waiting", "paper": "SSC marksheet", "by": "Kamal", "can_delete": true}]}', 'The card shows it on its way');
select ok(pg_temp.list()::text not like '%long-token%' and pg_temp.list()::text not like '%root1%', 'without anything of the Drive itself');
select throws_ok($$select public.drive_file_where(pg_temp.f(1))$$, '42501', null, 'Where it is, is for the function only');

set local role service_role;
insert into t values ('claim', public.drive_claim()::text);
select ok(v::jsonb -> 0 @> '{"do": "files", "folder": "root1", "files": [{"paper": "SSC marksheet", "lead_name": "Rima – 1111", "lead_folder": null, "again": false}]}',
    'The worker gets the files, with a folder name that hides most of the number') from t where name = 'claim';
select is(jsonb_array_length(pg_temp.v('claim')::jsonb -> 0 -> 'files'), 2, 'both of them');
select is(public.drive_claim(), '[]'::jsonb, 'One worker at a time for one Drive');
select public.drive_file_done(pg_temp.f(1), 'g1', '{"lead": "fl", "papers": "fp"}');
select public.drive_file_done(pg_temp.f(2), null, null, 'Google Drive is full.', 'full');
select public.drive_done('11111111-1111-4111-8111-111111111111', 'files', null, null, 'Google Drive is full.', 'full');
select is(public.drive_file_where(pg_temp.f(1)), '{"path": null, "file": "g1", "tenant": "11111111-1111-4111-8111-111111111111", "token": "long-token"}'::jsonb,
    'A saved file is read from Drive');
reset role;
select ok(exists (select 1 from private.media_trash where storage_path like '%' || pg_temp.f(1) || '.jpg'), 'and its copy in Storage is removed');
select is((select tries from public.lead_files where id = pg_temp.f(2)), 0, 'A full Drive does not use up the tries of a file');
select is((select state from private.drives), 'full', 'and is noticed');
update public.lead_files set next_at = now();
set local role service_role;
select is(public.drive_claim() -> 0 -> 'files' -> 0 ->> 'lead_folder', 'fl', 'The folder of the lead is used again');
select public.drive_file_done(pg_temp.f(2), null, null, 'Google: File not found', 'gone');
select public.drive_done('11111111-1111-4111-8111-111111111111', 'files');
reset role;
select is((select state || (select count(*) from private.drive_folders) from private.drives), 'working0', 'A folder removed in Drive: look again and make new ones');
set local role service_role;
select is(public.drive_claim() -> 0 ->> 'do', 'check', 'first the main folder');
select public.drive_done('11111111-1111-4111-8111-111111111111', 'check', 'root2');
select is(public.drive_claim() -> 0 -> 'files' -> 0 ->> 'again', 'true', 'then the file, looking first whether it got there before');
select public.drive_file_done(pg_temp.f(2), 'g2', '{"lead": "fl2"}');
select public.drive_done('11111111-1111-4111-8111-111111111111', 'files');

set local role authenticated;
select pg_temp.as_user('a');
select is(jsonb_array_length(pg_temp.list() -> 'files'), 2, 'An admin sees everybody''s files');
select pg_temp.add(3);
select pg_temp.as_user('c');
select is(jsonb_array_length(pg_temp.list() -> 'files'), 2, 'others their own');
select throws_ok($$select public.lead_file_open(pg_temp.f(3))$$, 'P0002', null, 'and cannot open the rest');
select is(public.lead_file_open(pg_temp.f(1)) ->> 'mime', 'image/jpeg', 'Their own opens');
reset role;
update public.app_settings set value = '{"on": true, "who": {"mode": "roles", "roles": ["counsellor"], "user_ids": []}}'
where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'files';
insert into public.app_settings (institution_id, key, value)
select '11111111-1111-4111-8111-111111111111', 'files', '{"on": true, "who": {"mode": "roles", "roles": ["counsellor"], "user_ids": []}}'
where not exists (select 1 from public.app_settings where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'files');
set local role authenticated;
select pg_temp.as_user('c');
select is(jsonb_array_length(pg_temp.list() -> 'files'), 3, 'unless their role may see all');
select throws_ok($$select public.lead_file_delete(pg_temp.f(3))$$, '42501', null, 'Seeing is not removing');
select is(public.lead_files_zip('1ead0000-0000-4000-8000-000000000001') ->> 'name', 'Rima – 1111', 'All of them in one ZIP');
select lives_ok($$select public.lead_file_delete(pg_temp.f(1))$$, 'Their own can be removed');
set local role service_role;
select ok(public.drive_claim() -> 0 -> 'bin' = '["g1"]', 'and goes into the bin of Drive');
select public.drive_trashed('11111111-1111-4111-8111-111111111111', array['g1']);
select public.drive_done('11111111-1111-4111-8111-111111111111', 'files');
reset role;
select is((select count(*)::int from private.drive_trash), 0, 'once');

update public.leads set merged_into = '1ead0000-0000-4000-8000-000000000003' where id = '1ead0000-0000-4000-8000-000000000001';
select is((select count(*)::int from public.lead_files where lead_id = '1ead0000-0000-4000-8000-000000000003' and deleted_at is null), 2, 'Files follow a merge');
insert into public.lead_files (id, institution_id, lead_id, name, mime, size_bytes, drive_file_id, drive_account)
select gen_random_uuid(), '11111111-1111-4111-8111-111111111111', '1ead0000-0000-4000-8000-000000000003', 'x', 'application/pdf', 10, 'm' || n, '42'
from generate_series(1, 60) n;
set local role authenticated;
select pg_temp.as_user('a');
select throws_ok($$select public.lead_files_zip('1ead0000-0000-4000-8000-000000000003')$$, '22023',
    'Too many files (62) for one ZIP. The most is 60 files and 60 MB.', 'More than 60 are refused');
reset role;
update private.drives set account = '7';
set local role authenticated;
select ok(pg_temp.list(3) @> '{"files": [{"id": "f0000000-0000-4000-8000-000000000002", "state": "elsewhere"}]}', 'Files of an earlier Google account say so');
set local role service_role;
select is(public.drive_file_where(pg_temp.f(2)) ->> 'token', null, 'and the new account is not asked for them');
select * from finish();
rollback;
