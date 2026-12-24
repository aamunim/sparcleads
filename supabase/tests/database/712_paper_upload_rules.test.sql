-- Paper upload rules (§2.48, D378).
begin;
create extension if not exists pgtap with schema extensions;
select plan(19);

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

create or replace function private.files_on(p_institution uuid) returns boolean language sql stable security definer set search_path = '' as 'select true';
insert into private.drives (tenant_id, account, email, token) values ('11111111-1111-4111-8111-111111111111', 'x', 'x@test.invalid', 'x');
create function pg_temp.save(p jsonb) returns uuid language sql as $$
    select public.admission_paper_save('9a9e0000-0000-4000-8000-000000000001', '{"name": "SSC marksheet"}'::jsonb || p) $$;
create function pg_temp.rule() returns text language sql as $$ select pg_temp.list() -> 'papers' -> 0 ->> 'rule' $$;
create function pg_temp.pdf(n int, p_size int) returns jsonb language sql as $$
    select public.lead_file_add(pg_temp.f(n), '1ead0000-0000-4000-8000-000000000001', 'a.pdf', 'application/pdf', p_size, 'pdf', '9a9e0000-0000-4000-8000-000000000001') $$;
grant execute on function pg_temp.save(jsonb), pg_temp.rule(), pg_temp.pdf(int, int) to authenticated;

set local role authenticated;
select pg_temp.as_user('c');
select is(pg_temp.rule(), null, 'Without a rule there is none to follow');
select throws_ok($$ select pg_temp.save('{"upload_accept": "image"}') $$, '42501', null, 'A counsellor cannot set one');
select pg_temp.as_user('a');
select throws_ok($$ select pg_temp.save('{"upload_accept": "film"}') $$, '22023', null, 'A picture, a PDF or both');
select throws_ok($$ select pg_temp.save('{"upload_accept": "any", "img_width": 300}') $$, '22023', null, 'Width and height go together');
select throws_ok($$ select pg_temp.save('{"upload_accept": "any", "img_width": 300, "img_height": 9000}') $$, '22023', null, '... within what a phone can make');
select throws_ok($$ select pg_temp.save('{"upload_accept": "any", "img_max_kb": 1}') $$, '22023', null, 'A picture needs some KB');
select throws_ok($$ select pg_temp.save('{"upload_accept": "any", "pdf_max_kb": 99999}') $$, '22023', null, 'A PDF has a highest limit');
select lives_ok($$ select pg_temp.save('{"upload_accept": "image", "img_width": 300, "img_height": 350, "img_max_kb": 100}') $$, 'An admin sets a rule');
select pg_temp.as_user('c');
select is(pg_temp.rule()::jsonb, '{"accept": "image", "width": 300, "height": 350, "img_kb": 100}'::jsonb, 'The app gets it with the paper');
select throws_ok($$ select pg_temp.pdf(1, 1000) $$, '22023', 'SSC marksheet: only a picture can be uploaded.', 'A PDF is refused where a picture is wanted');
select lives_ok($$ select pg_temp.add(2, 1, '9a9e0000-0000-4000-8000-000000000001') $$, 'A picture is taken');
select pg_temp.as_user('a');
select lives_ok($$ select pg_temp.save('{"name_bn": "নম্বরপত্র"}') $$, 'An app from before the rules saves the paper');
select is(pg_temp.rule()::jsonb ->> 'accept', 'image', '... and the rule stays');
select lives_ok($$ select pg_temp.save('{"upload_accept": "pdf", "img_width": null, "img_height": null, "img_max_kb": null, "pdf_max_kb": 500}') $$, 'Another rule');
select is(pg_temp.rule()::jsonb, '{"accept": "pdf", "pdf_kb": 500}'::jsonb, '... takes the place of the first');
select pg_temp.as_user('c');
select throws_ok($$ select pg_temp.add(3, 1, '9a9e0000-0000-4000-8000-000000000001') $$, '22023', 'SSC marksheet: only a PDF can be uploaded.', 'A picture is refused where a PDF is wanted');
select throws_ok($$ select pg_temp.pdf(4, 600000) $$, '22023', 'SSC marksheet: a PDF can be at most 500 KB.', 'A PDF that is too big too');
select lives_ok($$ select pg_temp.pdf(5, 500 * 1024) $$, 'One at the limit is taken');
select lives_ok($$ select pg_temp.add(6) $$, 'A file for no paper has no rule');
reset role;
select * from finish();
rollback;
