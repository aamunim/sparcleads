-- An institution's own Google Drive (§2.45, D371): connecting, checking, breaking, disconnecting. No call leaves the database.
begin;
create extension if not exists pgtap with schema extensions;
select plan(28);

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
create function pg_temp.google(p_token text) returns jsonb language sql as $$
    select jsonb_build_object('account', '42', 'email', 'office@test.invalid', 'token', p_token) $$;
grant execute on function pg_temp.google(text) to service_role;

set local role authenticated;
select pg_temp.as_user('c');
select throws_ok($$select public.drive_get()$$, '42501', null, 'A counsellor does not see the connection');
select throws_ok($$select public.drive_connect_start()$$, '42501', null, 'nor connect a Drive');
select throws_ok($$select public.drive_claim()$$, '42501', null, 'and nobody signed in can take the work');
select pg_temp.as_user('a');
select is(public.drive_get(), '{"state": "none"}'::jsonb, 'Nothing is connected');
select throws_ok($$select public.drive_do('test')$$, 'P0002', null, 'so there is nothing to test');
insert into t values ('state', public.drive_connect_start());

set local role service_role;
select is(public.drive_connect_open('nonsense'), false, 'An unknown link goes nowhere');
select is(public.drive_connect_open(pg_temp.v('state')), true, 'The right one opens');
select is(public.drive_connect_open(pg_temp.v('state')), false, 'once');
insert into t values ('code', public.drive_connect_back(pg_temp.v('state'), pg_temp.google('long-token')));
select ok(pg_temp.v('code') ~ '^[0-9]{6}$', 'The browser shows six digits');
select throws_ok($$select public.drive_connect_back(pg_temp.v('state'), pg_temp.google('x'))$$, 'P0002', null, 'It comes back once');

set local role authenticated;
select pg_temp.as_user('d');
select throws_ok($$select public.drive_connect_code(pg_temp.v('code'))$$, '22023', null, 'The code is of no use to another institution');
select pg_temp.as_user('a');
select is(public.drive_connect_code('abc'), false, 'A wrong code connects nothing');
select is(public.drive_connect_code(pg_temp.v('code')), true, 'The right one does');
select ok(public.drive_get() @> '{"state": "working", "email": "office@test.invalid", "by": "Asha"}' and public.drive_get()::text not like '%long-token%',
    'The screen shows the account, never the token');

set local role service_role;
select is(public.drive_claim(), '[{"id": "11111111-1111-4111-8111-111111111111", "do": "check", "token": "long-token", "folder": null,
    "folder_name": "Test One · Admission Tracker", "revoke": true}]'::jsonb, 'The worker checks it and makes the folder');
select is(public.drive_claim(), '[]'::jsonb, 'one at a time');
select public.drive_done('11111111-1111-4111-8111-111111111111', 'check', 'folder1');
set local role authenticated;
select ok(public.drive_get() @> '{"state": "ready", "folder": "https://drive.google.com/drive/folders/folder1"}', 'Then it is ready');
select public.drive_do('test');
set local role service_role;
select is(public.drive_claim() -> 0 ->> 'folder', 'folder1', 'A test looks at the same folder');
select public.drive_done('11111111-1111-4111-8111-111111111111', 'check', null, null, 'Google: invalid_grant', 'auth');
select public.drive_done('11111111-1111-4111-8111-111111111111', 'check', null, null, 'Google: invalid_grant', 'auth');
reset role;
select is((select state from private.drives), 'broken', 'A permission that was taken back is noticed');
select is((select count(*)::int || min(user_id::text) from public.notifications where kind = 'drive_disconnected'),
    '1a0000000-0000-4000-8000-00000000000a', 'and the admin is told once');
insert into private.drives (tenant_id, account, email, token) values ('22222222-2222-4222-8222-222222222222', '42', 'office@test.invalid', 'other');

set local role authenticated;
select pg_temp.as_user('a');
select public.drive_do('remove');
select throws_ok($$select public.drive_do('test')$$, '55000', null, 'While it is being disconnected nothing else happens');
set local role service_role;
select ok(public.drive_claim() @> '[{"do": "remove", "token": "long-token", "revoke": false}]',
    'Google keeps the permission while another institution uses the same account');
select public.drive_done('11111111-1111-4111-8111-111111111111', 'remove');
set local role authenticated;
select is(public.drive_get(), '{"state": "none"}'::jsonb, 'Then it is gone');
select pg_temp.as_user('d');
select is(public.drive_get() ->> 'state', 'working', 'and the other institution keeps its own');
reset role;
select ok(exists (select 1 from public.audit_log where action = 'drive.disconnected'), 'The change log knows');

update private.drives set account = '7', folder_id = 'old', state = 'ready';
insert into private.drive_connect (tenant_id, state_hash, started_by, google, code_hash, opened) values
    ('22222222-2222-4222-8222-222222222222', 'h', 'd0000000-0000-4000-8000-00000000000d', pg_temp.google('new'), private.sha256_hex('h123456'), true);
set local role authenticated;
select is(public.drive_connect_code('123456'), true, 'Another account can take over');
reset role;
select is((select folder_id from private.drives), null, 'with a new folder of its own');
set local role authenticated;
select lives_ok($$select public.set_setting('files', '{"on": true, "who": {"mode": "roles", "roles": ["team_leader"], "user_ids": []}}', null)$$,
    'Who sees the files of others can be set');
select * from finish();
rollback;
