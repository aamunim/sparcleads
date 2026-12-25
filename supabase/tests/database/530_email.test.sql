-- Email through the institution's own email account: the account, sends to one lead, the queue and suppressions (§5.6).
begin;
create extension if not exists pgtap with schema extensions;
select plan(22);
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

-- a counsellor may not open email settings
select pg_temp.as_user('c');
select throws_ok($$select public.email_admin_get()$$, '42501', 'Only admins can change email settings.', 'admins only');

select pg_temp.as_user('a');
select throws_ok($$select public.email_provider_save(null, '{"kind": "resend", "from_name": "Test One", "from_address": "not-an-address"}')$$,
    '22023', 'Type a valid From address.', 'the From address is checked');
insert into k values ('p1', public.email_provider_save(null, '{"kind": "resend", "from_name": "Test One", "from_address": "Admission@Example.org",
    "reply_to": "office@example.org", "api_key": "test-key-1234", "is_active": true}'));
select is(public.email_admin_get() -> 'providers' -> 0 ->> 'key_hint', '••••1234', 'only a hint of the key');
select ok(position('test-key' in public.email_admin_get()::text) = 0, 'the key never leaves the server');
select is(public.email_admin_get() -> 'providers' -> 0 ->> 'from_address', 'admission@example.org', 'the address is kept in lower case');

-- off until switched on
select ok(not public.email_can_send(), 'off by default');
select public.set_setting('email', '{"enabled": true, "per_minute": 60, "daily_cap": 500, "free_text": true, "signature": "Office\nTest One"}', 0);
select ok(public.email_can_send(), 'on once enabled with an account and key');

-- an admin sets a shared template's subject; a counsellor may not
select public.template_set_subject('e1000000-0000-4000-8000-000000000001', '  Your admission fee  ');
select is((select t ->> 'subject' from jsonb_array_elements(public.templates_list() -> 'templates') t where t ->> 'name' = 'Fee info'),
    'Your admission fee', 'the subject is listed with the template');
select pg_temp.as_user('c');
select throws_ok($$select public.template_set_subject('e1000000-0000-4000-8000-000000000001', 'X')$$, '42501',
    'You can change only your own templates.', 'shared templates are for admins');
select pg_temp.as_user('a');

-- the test email goes out at once to the admin's own address
select is((select public.email_status(public.email_send_test()) ->> 'status'), 'sending', 'the test email is on its way');
reset role;
select is((select body ->> 'to' from webstub.requests order by id desc limit 1), '["asha@test.invalid"]', 'to the admin''s own address');
select is((select headers ->> 'Authorization' from webstub.requests order by id desc limit 1), 'Bearer test-key-1234', 'the key goes to the service');
set local role authenticated;

-- a counsellor's lead
select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Rahim Uddin", "phone": "01300000081", "email": "Rahim@Example.com"}',
    array['c1000000-0000-4000-8000-000000000001'::uuid]));
insert into k values ('l2', public.create_lead('{"name": "Karim Mia", "phone": "01300000082"}', array['c1000000-0000-4000-8000-000000000001'::uuid]));

select throws_ok(format($$select public.email_send('{"lead_id": "%s", "subject": "Hi", "body": "Hello"}')$$, pg_temp.s('l2')),
    '22023', 'Add a recipient.', 'a lead without an email needs an address');
select throws_ok(format($$select public.email_send('{"lead_id": "%s", "template_id": "e1000000-0000-4000-8000-000000000002", "subject": "Hi", "body": "Hi"}')$$,
    pg_temp.s('l1')), '22023', 'Choose an email template.', 'an SMS template is not an email template');

create temp table e1 as select public.email_send(jsonb_build_object('lead_id', pg_temp.s('l1'), 'template_id', 'e1000000-0000-4000-8000-000000000001',
    'subject', 'Your admission fee', 'body', 'The fee is <b>due</b>.', 'cc_me', true)) as v;
grant select on e1 to authenticated;
select is((select v ->> 'status' from e1), 'queued', 'queued for the next minute');

-- the minute's run sends it
reset role;
select is(private.email_tick(), 1, 'one email sent this minute');
select is((select body ->> 'html' from webstub.requests order by id desc limit 1) like '%The fee is &lt;b&gt;due&lt;/b&gt;.%Office<br>Test One%', true,
    'the body is escaped and signed');
select is((select body -> 'cc' ->> 0 from webstub.requests order by id desc limit 1), 'kamal@test.invalid', 'a copy to the sender');
select ok((select body -> 'headers' is null from webstub.requests order by id desc limit 1), 'a fee email has no unsubscribe header');
insert into webstub.answers values ((select max(id) from webstub.requests), 200, '{"id": "re_msg_1"}', null, false);
set local role authenticated;
select pg_temp.as_user('c');
select is((select public.email_status((v ->> 'id')::bigint) ->> 'status' from e1), 'sent', 'the service took it');
select is((select public.lead_emails(pg_temp.s('l1')) -> 'items' -> 0 ->> 'subject'), 'Your admission fee', 'listed on the lead page');

-- a promotional email carries the unsubscribe link; a bounced address is stopped
reset role;
insert into public.email_suppressions (institution_id, email, reason) values ('11111111-1111-4111-8111-111111111111', 'karim@example.com', 'hard_bounce');
set local role authenticated;
select pg_temp.as_user('c');
select throws_ok(format($$select public.email_send('{"lead_id": "%s", "to": "karim@example.com", "subject": "Hi", "body": "Hello"}')$$, pg_temp.s('l2')),
    '22023', 'Emails to karim@example.com bounced or were marked as spam, so they are stopped.', 'a stopped address');

select * from finish();
rollback;
