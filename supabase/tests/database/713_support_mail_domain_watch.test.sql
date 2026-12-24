-- Emails to support staff about new chat messages, and the daily look at the senders' domains (D380).
begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('e0000000-0000-4000-8000-00000000000e', 'billing@test.invalid'),
    ('f0000000-0000-4000-8000-00000000000f', 'support@test.invalid');
insert into public.profiles (id, full_name, ui_language) values
    ('a0000000-0000-4000-8000-00000000000a', 'Asha Khan', 'en'), ('f0000000-0000-4000-8000-00000000000f', 'Support Person', 'en')
on conflict (id) do update set full_name = excluded.full_name, ui_language = excluded.ui_language;
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
delete from public.platform_admins;
insert into public.platform_admins (user_id, role) values
    ('e0000000-0000-4000-8000-00000000000e', 'billing'), ('f0000000-0000-4000-8000-00000000000f', 'support');
insert into private.platform_config (key, value) values ('web_host', 'app.test.invalid') on conflict (key) do update set value = excluded.value;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated',
        'aal', case when p in ('e', 'f') then 'aal2' else 'aal1' end)::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;

-- 1. support chat
set local role authenticated;
select pg_temp.as_user('a');
select public.chat_send(null, 'The list does not load, call 01300-001234', '[]', null, 'bug');
select public.chat_send(null, 'And one more thing');
select throws_ok($$select public.support_mail_get()$$, '42501', null, 'The switch is for support only');
select throws_ok($$select public.platform_mail_claim()$$, '42501', null, 'Nobody but the worker takes the emails');
reset role;
select is((select count(*)::int from private.platform_mail), 1, 'One email for the chat, to support but not to billing');
select is((select user_id::text from private.platform_mail), 'f0000000-0000-4000-8000-00000000000f', 'It goes to the support person');
select is((select subject from private.platform_mail), 'New support message: Asha Khan', 'The subject names the person');
select ok((select body like '%Test One · 🐞%' and body like '%https://app.test.invalid/console/support/a0000000%' from private.platform_mail),
    'The text has the place, the topic and the link');
select ok((select body not like '%001234%' and body like '%01•••%' from private.platform_mail), 'A phone number is left out');

set local role authenticated;
select pg_temp.as_user('f');
select public.chat_send('a0000000-0000-4000-8000-00000000000a', 'We are looking');
reset role;
select is((select count(*)::int from private.platform_mail), 1, 'Support''s own answer makes no email');
set local role authenticated;
select pg_temp.as_user('a');
select public.chat_send(null, 'Thank you');
reset role;
select is((select count(*)::int from private.platform_mail), 2, 'A message after support read the chat makes a new one');

set local role service_role;
create temp table j as select public.platform_mail_claim(10) as v;
reset role;
select is((select jsonb_array_length(v) from j), 2, 'The worker takes both');
select is((select v #>> '{0,to}' from j), 'support@test.invalid', 'with the address');
select public.platform_mail_done((select (v #>> '{0,id}')::bigint from j), null);
select public.platform_mail_done((select (v #>> '{1,id}')::bigint from j), '503 busy', true);
select is((select string_agg(status, ',' order by id) from private.platform_mail), 'sent,queued', 'Sent, and one to try again');
set local role authenticated;
select pg_temp.as_user('f');
select is(public.support_mail_get() #>> '{last,error}', '503 busy', 'The person sees what came of the last one');
select public.support_mail_set(false);
select is((public.support_mail_get() ->> 'on')::boolean, false, 'Switched off');
select public.chat_mark_read('a0000000-0000-4000-8000-00000000000a');
select pg_temp.as_user('a');
select public.chat_send(null, 'Hello again');
reset role;
select is((select count(*)::int from private.platform_mail), 2, 'and then no email is made');

-- 2. the senders' domains
insert into public.email_providers (id, institution_id, kind, from_name, from_address, is_active) values
    ('99999999-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'resend', 'Test One', 'office@school.test.invalid', true);
insert into private.email_provider_keys (provider_id, api_key) values ('99999999-0000-4000-8000-000000000001', 'k');
select is(jsonb_array_length(public.email_domain_due()), 1, 'A sender in use waits for its first look');
select is(public.email_domain_result('99999999-0000-4000-8000-000000000001', 'office@school.test.invalid',
    '[{"key": "spf", "state": "ok", "host": "h"}, {"key": "dkim", "state": "missing", "host": "d"}, {"key": "x", "state": "ok"}]'), 0,
    'The first look tells nobody');
select is((select jsonb_array_length(domain_checks) from public.email_providers), 2, 'What was found is kept, without unknown keys');
select is(jsonb_array_length(public.email_domain_due()), 0, 'It is not read again on the same day');
select is(public.email_domain_result('99999999-0000-4000-8000-000000000001', 'office@school.test.invalid',
    '[{"key": "spf", "state": "missing", "host": "h"}, {"key": "dkim", "state": "missing", "host": "d"}]'), 1,
    'When SPF is gone the admin hears, the counsellor does not');
select ok((select body like 'SPF was there%' from public.notifications where kind = 'webhook_failing' limit 1), 'and only SPF is named');
select is(public.email_domain_result('99999999-0000-4000-8000-000000000001', 'office@school.test.invalid',
    '[{"key": "spf", "state": "missing", "host": "h"}]'), 0, 'The next day it is not told again');
update public.email_providers set from_address = 'office@other.test.invalid';
select is((select domain_checks from public.email_providers), null, 'A new address starts afresh');
select is(public.email_domain_result('99999999-0000-4000-8000-000000000001', 'office@school.test.invalid', '[]'), 0,
    'A late answer about the old address is dropped');
select * from finish();
rollback;
