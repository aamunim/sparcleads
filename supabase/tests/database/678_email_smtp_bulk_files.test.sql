-- SMTP accounts, files with an email, and an email to many leads (D314).
begin;
create extension if not exists pgtap with schema extensions;
select plan(27);
insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
-- sending hours all day and every day, so the test does not depend on when it runs
insert into public.app_settings (institution_id, key, value)
select '11111111-1111-4111-8111-111111111111', 'messaging_policy',
    jsonb_set(jsonb_set(d.default_value, '{transactional_window}', coalesce(d.default_value -> 'transactional_window', '{}') || '{"start": "00:00", "end": "23:59"}'),
              '{promo_window}', coalesce(d.default_value -> 'promo_window', '{}') || '{"start": "00:00", "end": "23:59", "days": ["sat", "sun", "mon", "tue", "wed", "thu", "fri"]}')
from public.setting_definitions d where d.key = 'messaging_policy';

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;

reset role;
insert into public.institution_modules (institution_id, module_key, enabled, plan_allowed)
values ('11111111-1111-4111-8111-111111111111', 'email', true, true)
on conflict (institution_id, module_key) do update set enabled = true, plan_allowed = true;
insert into private.platform_config (key, value) values ('web_host', 'app.example.org')
on conflict (key) do update set value = excluded.value;
-- a stand-in for pg_net
create schema webstub;
create table webstub.requests (id bigserial primary key, url text, headers jsonb, body jsonb);
create table webstub.answers (id bigint primary key, status_code integer, content text, error_msg text, timed_out boolean);
create or replace function private.web_ready() returns boolean language sql stable set search_path = '' as $$ select true $$;
create or replace function private.web_post_json(p_url text, p_headers jsonb, p_body jsonb, p_timeout_ms integer) returns bigint
language sql security definer set search_path = '' as $$ insert into webstub.requests (url, headers, body) values (p_url, p_headers, p_body) returning id $$;
create or replace function private.web_answer(p_id bigint)
returns table (status_code integer, content text, error_msg text, timed_out boolean)
language sql security definer set search_path = '' as $$ select status_code, content, error_msg, timed_out from webstub.answers where id = p_id $$;
insert into public.courses (id, institution_id, name) values
    ('c1000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'B.Ed');
insert into public.message_templates (id, institution_id, name, body, channels, category, is_shared, owner_id, subject) values
    ('e1000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Fee info', 'The fee is due.', '{email}', 'fee', true,
     'a0000000-0000-4000-8000-00000000000a', 'Your admission fee'),
    ('e1000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'SMS only', 'Hi', '{sms}', 'other', true,
     'a0000000-0000-4000-8000-00000000000a', null);
set local role authenticated;

select pg_temp.as_user('a');
create function pg_temp.smtp(p text) returns uuid language sql as $$ select public.email_provider_save(null,
    '{"kind": "smtp", "from_name": "Test One", "from_address": "office@example.org", "smtp_host": "smtp.example.org", "smtp_user": "office@example.org",
      "api_key": "app password", "is_active": true}'::jsonb || p::jsonb) $$;
grant execute on function pg_temp.smtp(text) to authenticated;
select throws_ok($$ select pg_temp.smtp('{"smtp_host": "127.0.0.1"}') $$, '22023', null, 'an address is not a server name');
select throws_ok($$ select pg_temp.smtp('{"smtp_host": "mail.internal"}') $$, '22023', null, 'nor an internal name');
select throws_ok($$ select pg_temp.smtp('{"smtp_port": 587}') $$, '22023', 'Use port 465 (SSL). This server cannot use ports 25 and 587.', 'only SSL ports');
insert into k values ('p1', pg_temp.smtp('{}'));
select is(public.email_admin_get() -> 'providers' -> 0 ->> 'smtp_host', 'smtp.example.org', 'the server is shown');
select is(public.email_admin_get() -> 'providers' -> 0 ->> 'key_hint', '••••', 'nothing of the password is');
select throws_ok(format($$ select public.email_provider_save(%L, '{"kind": "smtp", "from_name": "T", "from_address": "office@example.org",
    "smtp_host": "evil.example.com", "smtp_user": "office@example.org", "is_active": true}') $$, pg_temp.s('p1')), '22023', null,
    'a saved password does not go to another server');
select public.set_setting('email', '{"enabled": true, "per_minute": 60, "daily_cap": 2, "free_text": true, "signature": ""}', 0);

-- leads
insert into k values ('l1', public.create_lead('{"name": "Rahim Uddin", "phone": "01300000081", "email": "rahim@example.com"}', array['c1000000-0000-4000-8000-000000000001'::uuid]));
insert into k values ('l2', public.create_lead('{"name": "Karim Mia", "phone": "01300000082", "email": "karim@example.com"}', array['c1000000-0000-4000-8000-000000000001'::uuid]));
insert into k values ('l3', public.create_lead('{"name": "Rina Akter", "phone": "01300000083", "email": "Rahim@example.com"}', array['c1000000-0000-4000-8000-000000000001'::uuid]));
insert into k values ('l4', public.create_lead('{"name": "Sumi Das", "phone": "01300000084"}', array['c1000000-0000-4000-8000-000000000001'::uuid]));
insert into k values ('l5', public.create_lead('{"name": "Lima Roy", "phone": "01300000085", "email": "lima@example.com"}', array['c1000000-0000-4000-8000-000000000001'::uuid]));
insert into k values ('l6', public.create_lead('{"name": "Tania Roy", "phone": "01300000086", "email": "tania@example.com"}', array['c1000000-0000-4000-8000-000000000001'::uuid]));
reset role;
insert into public.email_suppressions (institution_id, email, reason) values ('11111111-1111-4111-8111-111111111111', 'lima@example.com', 'hard_bounce');
set local role authenticated;
select pg_temp.as_user('a');

-- files
insert into k values ('f1', public.email_file_add(E'fee\n"list".pdf', 'application/pdf', 5000,
    '11111111-1111-4111-8111-111111111111/f2000000-0000-4000-8000-000000000001'));
select throws_ok($$ select public.email_file_add('a.pdf', 'application/pdf', 10, '22222222-2222-4222-8222-222222222222/f2000000-0000-4000-8000-000000000001') $$,
    '42501', null, 'not in another institution''s folder');
select throws_ok($$ select public.email_file_add('a.pdf', 'application/pdf', 11000000, '11111111-1111-4111-8111-111111111111/f2000000-0000-4000-8000-000000000002') $$,
    '22023', 'A file can be up to 10 MB.', 'not too big');
create temp table one as select public.email_send(jsonb_build_object('lead_id', pg_temp.s('l1'), 'subject', 'Offer', 'body', 'See the file.',
    'files', jsonb_build_array(pg_temp.s('f1')))) as v;
grant all on one to authenticated;
select throws_ok(format($$ select public.email_send('{"lead_id": "%s", "subject": "Offer", "body": "x", "files": ["f1000000-0000-4000-8000-000000000001"]}') $$, pg_temp.s('l2')),
    'P0002', null, 'an unknown file does not go');

-- the worker's part
reset role;
select is((select jsonb_agg(f ->> 'name' order by f ->> 'name') from public.email_messages, jsonb_array_elements(attachments) f), '["fee list .pdf"]'::jsonb, 'the file goes along');
select private.email_tick();
select is((select count(*)::int from webstub.requests), 0, 'not through pg_net');
create temp table job as select public.email_worker_claim(10) as v;
select is((select v -> 0 -> 'request' ->> 'password' from job), 'app password', 'the worker gets the account');
select is((select jsonb_array_length(v -> 0 -> 'files') from job), 1, 'and the file');
select is(jsonb_array_length(public.email_worker_claim(10)), 0, 'once');
select public.email_worker_done((select (v ->> 'id')::bigint from one), 503, '421 busy', 'busy');
select is((select status from public.email_messages), 'queued', 'a busy server: later again');
update public.email_messages set not_before = null;
select private.email_tick();
select public.email_worker_claim(10);
select public.email_worker_done((select (v ->> 'id')::bigint from one), 200, 'ok');
select is((select status from public.email_messages), 'sent', 'sent');
set local role authenticated;

-- many leads
select pg_temp.as_user('c');
select throws_ok($$ select public.lead_email_preview('{}') $$, '42501', null, 'a counsellor may not email many');
select pg_temp.as_user('a');
create temp table pv as select public.lead_email_preview('{"group": "active", "subject": "Hi {first_name}", "body": "B", "category": "fee"}') as v;
select is((select (v ->> 'will_get')::int from pv), 3, 'one per address, no stopped ones');
select is((select v ->> 'no_email' || '/' || (v ->> 'same_email') || '/' || (v ->> 'stopped') from pv), '1/1/1', 'and why not the others');
select is((select v -> 'first' ->> 'subject' from pv), 'Hi Karim', 'filled for the first one');
select is((select (v ->> 'left_today')::int from pv), 1, 'one went today, the limit is 2');
create temp table b as select public.lead_email_bulk_send(jsonb_build_object('group', 'active', 'subject', 'Hi {first_name}', 'body', 'News', 'category', 'fee',
    'files', jsonb_build_array(pg_temp.s('f1')))) as v;
grant all on b to authenticated;
select is((select (v ->> 'queued')::int from b), 3, 'three queued');
reset role;
select is((select count(*)::int from public.email_messages where batch_id is not null and not_before > now()), 2, 'over the limit waits for another day');
select is((select distinct category from public.email_messages where batch_id is not null), 'other', 'a fee email to not-admitted people is promotional');
set local role authenticated;
select is(public.email_batches_list() -> 0 -> 'files', '["fee list .pdf"]'::jsonb, 'the history');
select is(public.email_batch_cancel((select (v ->> 'batch_id')::uuid from b)), 3, 'stopped');
select is((public.email_batch_detail((select (v ->> 'batch_id')::uuid from b), 'cancelled') -> 'rows' -> 0 ->> 'status'), 'cancelled', 'and shown so');

select * from finish();
rollback;
