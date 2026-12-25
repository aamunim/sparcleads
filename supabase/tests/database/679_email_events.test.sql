-- What became of an email: delivered, bounced or marked as spam; and one-click unsubscribe (D315).
begin;
create extension if not exists pgtap with schema extensions;
select plan(31);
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
insert into k values ('p1', public.email_provider_save(null, '{"kind": "resend", "from_name": "Test One", "from_address": "admission@example.org",
    "api_key": "test-key-1234", "is_active": true}'));
select public.set_setting('email', '{"enabled": true, "per_minute": 60, "daily_cap": 500, "free_text": true, "signature": ""}', 0);
insert into k values ('l1', public.create_lead('{"name": "Rahim Uddin", "phone": "01300000081", "email": "rahim@example.com"}', array['c1000000-0000-4000-8000-000000000001'::uuid]));
create temp table hook as select public.email_admin_get() -> 'providers' -> 0 ->> 'hook_token' as token;
grant all on hook to authenticated;
select ok((select token ~ '^[A-Za-z0-9]{32}$' from hook), 'each account has a secret address');
select is(public.email_admin_get() -> 'providers' -> 0 -> 'hook_signed', 'false'::jsonb, 'no signing key yet');
select public.email_hook_key_save(pg_temp.s('p1'), 'whsec_abc');
select ok(position('whsec' in public.email_admin_get()::text) = 0 and public.email_admin_get() -> 'providers' -> 0 -> 'hook_signed' = 'true',
    'saved, and never shown again');
select pg_temp.as_user('c');
select throws_ok(format($$ select public.email_hook_key_save(%L, 'x') $$, pg_temp.s('p1')), '42501', null, 'admins only');
select pg_temp.as_user('a');
select public.email_send(jsonb_build_object('lead_id', pg_temp.s('l1'), 'subject', 'News', 'body', 'Hello'));
reset role;
-- four more, past the limit of promotional messages per person
insert into public.email_messages (institution_id, lead_id, provider_id, category, to_email, subject, body, created_by)
select institution_id, lead_id, provider_id, 'fee', to_email, subject, body, created_by from public.email_messages, generate_series(1, 4);
select private.email_tick();
select ok((select body -> 'headers' ->> 'List-Unsubscribe' from webstub.requests order by id limit 1) ~ '^<https://app.example.org/u/[A-Za-z0-9]{12}>$', 'one-click address');
insert into webstub.answers select id, 200, json_build_object('id', 'r' || id)::text from webstub.requests;
select private.email_tick();
select is((select count(*)::int from public.email_messages where status = 'sent'), 5, 'five sent');
create temp table m as select id, provider_message_id as ref, row_number() over (order by id) as n from public.email_messages;
create function pg_temp.ev(p_n integer, p_kind text, p_id text, p_email text default 'rahim@example.com') returns integer language sql as $$
    select public.email_events_in((select token from hook), jsonb_build_array(jsonb_build_object('id', p_id, 'ref', (select ref from m where n = p_n),
        'email', p_email, 'kind', p_kind, 'note', 'note ' || p_kind))) $$;

-- who may report
select is(public.email_hook((select token from hook)) ->> 'signing_key', 'whsec_abc', 'the function gets the key');
select is(public.email_hook('nope'), null, 'not for another address');
select throws_ok($$ select public.email_events_in('nope', '[]') $$, '42501', 'Unknown link.', 'an unknown address');
select is(pg_temp.ev(1, 'hard', 'e0', 'other@example.com'), 0, 'only for the address the email went to');

-- delivered, late, and three soft bounces
select pg_temp.ev(1, 'delayed', 'e1');
select is(pg_temp.ev(1, 'delivered', 'e2') + pg_temp.ev(1, 'delivered', 'e2'), 1, 'the same event counts once');
select is((select delivery from public.email_messages where id = (select id from m where n = 1)), 'delivered', 'delivered in the end');
select pg_temp.ev(2, 'soft', 'e3'), pg_temp.ev(3, 'soft', 'e4');
select is((select count(*)::int from public.email_suppressions), 0, 'two soft bounces do not stop an address');
select pg_temp.ev(4, 'soft', 'e5');
select ok((select reason = 'soft_bounce' and until > now() + interval '29 days' from public.email_suppressions), 'three in a week stop it for 30 days');
select is((select count(*)::int from public.notifications where kind = 'email' and user_id = 'a0000000-0000-4000-8000-00000000000a'), 3, 'the sender is told');
select is((select count(*)::int from public.lead_activity where action = 'email_bounced'), 3, 'and it is on the timeline');

-- hard bounce, complaint
select pg_temp.ev(5, 'hard', 'e6');
select ok((select reason = 'hard_bounce' and until is null from public.email_suppressions), 'a hard bounce stops it for good');
select pg_temp.ev(1, 'complaint', 'e7'), pg_temp.ev(1, 'delivered', 'e8');
select is((select delivery from public.email_messages where id = (select id from m where n = 1)), 'complained', 'a late "delivered" does not hide a complaint');
select is((select private.consent_status(private.contact_point('11111111-1111-4111-8111-111111111111', 'email', 'rahim@example.com', false), 'email')),
    'opted_out', 'no more promotional emails');
set local role authenticated;
select pg_temp.as_user('a');
select ok((public.lead_emails(pg_temp.s('l1')) ->> 'suppressed')::boolean and public.lead_emails(pg_temp.s('l1')) -> 'items' -> 0 ->> 'delivery' = 'bounced',
    'the lead page knows');
reset role;

-- the page
delete from public.contact_consent;
select ok(public.optout_page_submit((select optout_token from public.contact_points where kind = 'email' and value_norm = 'rahim@example.com'), false, null, 'Mail'),
    'one click');
select is((select count(*)::int from public.lead_activity where action = 'email_unsubscribed' and lead_id = pg_temp.s('l1')), 1, 'on the timeline');

-- opens and clicks (D331): off by default, and only for an email to many leads
reset role;
insert into public.email_batches (id, institution_id, group_key, subject, body, category, total) values
    ('7b000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'active', 'S', 'B', 'news', 2);
insert into public.email_messages (institution_id, lead_id, provider_id, category, to_email, subject, body, batch_id, status, provider_message_id)
select '11111111-1111-4111-8111-111111111111', pg_temp.s('l1'), pg_temp.s('p1'), 'news', 'open' || i || '@example.com', 'S', 'B', '7b000000-0000-4000-8000-000000000001', 'sent', 'o' || i
from generate_series(1, 2) i;
create function pg_temp.op(p_ref text, p_kind text, p_id text) returns integer language sql as $$
    select public.email_events_in((select token from hook), jsonb_build_array(jsonb_build_object('id', p_id, 'ref', p_ref, 'email',
        case when p_ref like 'o%' then replace(p_ref, 'o', 'open') || '@example.com' else 'rahim@example.com' end, 'kind', p_kind))) $$;
create function pg_temp.track(p_kind text) returns jsonb language plpgsql as $$
declare r jsonb;
begin
    -- another kind of account would get another address
    set local session_replication_role = replica;
    update public.email_providers set kind = p_kind where id = pg_temp.s('p1');
    r := private.email_request((select id from public.email_messages where provider_message_id = 'o1')) -> 'body';
    update public.email_providers set kind = 'resend' where id = pg_temp.s('p1');
    set local session_replication_role = origin;
    return r;
end $$;
select is(pg_temp.op('o1', 'opened', 'op1'), 0, 'nothing is counted while tracking is off');
select is(pg_temp.track('postmark') -> 'TrackOpens', 'false'::jsonb, 'and the service is told not to track');
update public.app_settings set value = value || '{"open_tracking": true}' where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'email';
select is(jsonb_build_array(pg_temp.track('postmark') -> 'TrackOpens', pg_temp.track('postmark') -> 'TrackLinks'), '[true, "HtmlOnly"]'::jsonb, 'Postmark is asked per email');
select is(pg_temp.track('sendgrid') -> 'tracking_settings' -> 'open_tracking' -> 'enable', 'true'::jsonb, 'and SendGrid');
select is(array[pg_temp.op('o1', 'opened', 'op2'), pg_temp.op('o1', 'opened', 'op3'), pg_temp.op('o2', 'clicked', 'op4')], array[1, 0, 1], 'the first of each counts');
select is((select ref from m where n = 1) is not null and pg_temp.op((select ref from m where n = 1), 'opened', 'op5') = 0, true, 'not for an email to one lead');
select is((select private.email_batch_json(b) - 'at' - 'body' @> '{"opened": 2, "clicked": 1, "delivered": 2}' from public.email_batches b where b.id = '7b000000-0000-4000-8000-000000000001'),
    true, 'a click means it was opened and arrived');
set local role authenticated;
select pg_temp.as_user('a');
select is((select jsonb_agg(r ->> 'email') from jsonb_array_elements(public.email_batch_detail('7b000000-0000-4000-8000-000000000001', 'clicked') -> 'rows') r),
    '["open2@example.com"]'::jsonb, 'who clicked');
select ok((select bool_or(r ->> 'opened_at' is not null) from jsonb_array_elements(public.lead_emails(pg_temp.s('l1')) -> 'items') r), 'and on the lead');

select * from finish();
rollback;
