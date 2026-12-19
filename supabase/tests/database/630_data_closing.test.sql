-- Data & closing screen call (D244, §1.27): status and dates, who sees it, the two-step flag, the
-- exports list with files only when ready.
begin;
create extension if not exists pgtap with schema extensions;
select plan(13);

insert into auth.users (id, email) values
    ('0a000000-0000-4000-8000-00000000000b', 'omar@test.invalid'),
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status, paid_until) values
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active', now() + interval '10 days');
update public.institutions set account_owner_id = '0a000000-0000-4000-8000-00000000000b'
where id = '22222222-2222-4222-8222-222222222222';
insert into public.memberships (institution_id, user_id, role_key) values
    ('22222222-2222-4222-8222-222222222222', '0a000000-0000-4000-8000-00000000000b', 'owner'),
    ('22222222-2222-4222-8222-222222222222', 'a0000000-0000-4000-8000-00000000000a', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000b', '0a000000-0000-4000-8000-00000000000b', '22222222-2222-4222-8222-222222222222'),
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '22222222-2222-4222-8222-222222222222');
update public.profiles set full_name = 'Omar' where id = '0a000000-0000-4000-8000-00000000000b';
insert into public.export_jobs (institution_id, requested_by, status, progress, parts, row_counts, ready_at, expires_at, created_at) values
    ('22222222-2222-4222-8222-222222222222', '0a000000-0000-4000-8000-00000000000b', 'ready', 100,
     '[{"path": "22222222-2222-4222-8222-222222222222/x/leads.csv", "table": "leads", "rows": 3, "bytes": 120, "sha256": "ab"}]',
     '{"leads": 3, "memberships": 2}', now() - interval '2 hours', now() + interval '5 days', now() - interval '3 hours'),
    ('22222222-2222-4222-8222-222222222222', '0a000000-0000-4000-8000-00000000000b', 'failed', 40,
     '[{"path": "22222222-2222-4222-8222-222222222222/y/leads.csv", "table": "leads", "rows": 3, "bytes": 120, "sha256": "ab"}]',
     '{}', null, null, now() - interval '5 hours');

create function pg_temp.as_user(p text, aal text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', case p when 'o' then '0a000000-0000-4000-8000-00000000000b'
        else 'a0000000-0000-4000-8000-00000000000a' end,
        'session_id', '5e550000-0000-4000-8000-00000000000' || case p when 'o' then 'b' else 'a' end,
        'role', 'authenticated', 'aal', aal)::text, true) $$;
grant execute on function pg_temp.as_user(text, text) to authenticated;
set local role authenticated;

-- 1. an admin who is not the account owner cannot open it
select pg_temp.as_user('a', 'aal1');
select throws_ok($$select public.institution_lifecycle()$$, '42501', null, 'only the account owner opens Data & closing');

-- 2–10. the account owner
select pg_temp.as_user('o', 'aal1');
create temp table v1 as select public.institution_lifecycle() as v;
select is((select v ->> 'status' from v1), 'active', 'the status');
select ok((select (v ->> 'can_export')::boolean and (v ->> 'can_close')::boolean and (v ->> 'can_close_now')::boolean from v1),
    'the owner may export and close');
select is((select (v ->> 'confirmed')::boolean from v1), false, 'an aal1 sign-in is not confirmed');
select is((select (v ->> 'exports_today')::int from v1), 2, 'exports in the last day');
select is((select (v ->> 'keep_days')::int from v1), 7, 'files are kept 7 days');
select is((select jsonb_array_length(v -> 'jobs') from v1), 2, 'the exports, newest first');
select is((select v #>> '{jobs,0,files,0,table}' from v1), 'leads', 'a ready export lists its files');
select is((select (v #>> '{jobs,0,rows}')::int from v1), 5, 'and its rows');
select is((select jsonb_array_length(v #> '{jobs,1,files}') from v1), 0, 'a failed export lists no files');

-- 11. an aal2 sign-in is confirmed
select pg_temp.as_user('o', 'aal2');
select is((public.institution_lifecycle() ->> 'confirmed')::boolean, true, 'an aal2 sign-in is confirmed');

-- 12. closing shows its dates
select lives_ok($$select public.request_closing('Test Two')$$, 'closing is requested');
select is((select (v ->> 'closing_at') is not null and (v ->> 'deletion_after') is not null and not (v ->> 'can_close_now')::boolean
           from (select public.institution_lifecycle() as v) t), true, 'closing shows the closing and deletion dates');

select * from finish();
rollback;
