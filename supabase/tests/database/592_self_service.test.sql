-- The applicant self-service link (§6.4, 6-C).
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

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
select ok((select v from t where name = 'tok') ~ '^[A-Za-z0-9_-]{43}$', 'Kamal (the lead''s person) gets a link token once');
select is((public.self_link_status(pg_temp.s('l1')) ->> 'active')::boolean, true, '... and the lead page shows it active');
select pg_temp.as_user('d');
select throws_ok($$ select public.self_link_issue(pg_temp.s('l1')) $$, '42501', null, 'Someone who cannot edit the lead cannot send one');

reset role;
select is((select count(*)::int from public.self_service_links where token_hash = (select v from t where name = 'tok')), 0,
    'Only the hash of the token is stored');
set local role anon;
select is(public.self_info('not-a-token') ->> 'active', 'false', 'An unknown token shows nothing');
select is(public.self_info((select v from t where name = 'tok')) ->> 'first_name', 'Afsana', 'The page greets by first name');
select is((public.self_info((select v from t where name = 'tok')) ->> 'papers_missing')::int, 2, '... and counts the missing papers');
select is(public.self_info((select v from t where name = 'tok')) -> 'papers', null, '... but lists them only after a code');
select is(jsonb_array_length(public.self_info((select v from t where name = 'tok')) -> 'targets'), 2, 'A code can go to the applicant or the guardian');
select is(public.self_info((select v from t where name = 'tok')) -> 'targets' -> 0 ->> 'masked', '013•••••401', '... shown masked');
select is(public.self_request_otp((select v from t where name = 'tok'), 't1') ->> 'error', 'call_office',
    'Without an SMS company the page says to call the office');

-- a code sent earlier (as the SMS would carry it)
reset role;
insert into public.self_service_otps (institution_id, link_id, code_hash, sent_to, expires_at)
select k.institution_id, k.id, private.sha256_hex(k.id::text || ':123456'), '013•••••401', now() + interval '5 minutes'
from public.self_service_links k where k.lead_id = pg_temp.s('l1') and k.revoked_at is null;
set local role anon;
select is(public.self_verify_otp((select v from t where name = 'tok'), '000000') ->> 'error', 'wrong', 'A wrong code is refused');
insert into t values ('sess', public.self_verify_otp((select v from t where name = 'tok'), '১২৩৪৫৬', 'Mozilla') ->> 'session');
select ok((select v from t where name = 'sess') is not null, 'The right code (Bangla digits too) unlocks this browser');
select is(jsonb_array_length(public.self_info((select v from t where name = 'tok'), (select v from t where name = 'sess')) -> 'papers'), 2,
    'An unlocked browser sees the papers');

reset role;
set local role authenticated;
select pg_temp.as_user('c');
select public.self_link_revoke(pg_temp.s('l1'));
reset role;
set local role anon;
select is(public.self_info((select v from t where name = 'tok')) ->> 'active', 'false', 'A revoked link shows nothing');

reset role;
set local role authenticated;
select pg_temp.as_user('c');
insert into t values ('tok2', public.self_link_issue(pg_temp.s('l1')) ->> 'token');
select pg_temp.as_user('a');
select public.delete_leads(array[pg_temp.s('l1')]);
reset role;
select is((select count(*)::int from public.self_service_links where lead_id = pg_temp.s('l1') and revoked_at is null), 0,
    'Deleting the lead ends its link');

select * from finish();
rollback;
