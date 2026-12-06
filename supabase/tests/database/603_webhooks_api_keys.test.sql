-- Webhooks and API keys (§8.3, 8-D): signed deliveries, retries and the log, auto-off, and keys that create leads.
begin;
create extension if not exists pgtap with schema extensions;
select plan(33);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.profiles (id, full_name) values ('a0000000-0000-4000-8000-00000000000a', 'Asha Khan')
on conflict (id) do update set full_name = excluded.full_name;
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
insert into public.courses (id, institution_id, name) values ('c1000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'BBA');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal2')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create temp table t (name text primary key, v text);
grant all on t to authenticated, service_role;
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

set local role authenticated;
select pg_temp.as_user('c');
select throws_ok($$select public.integrations_get()$$, '42501', null, 'Counsellors don''t see integrations');
select pg_temp.as_user('a');
select throws_ok($$select public.webhook_save(null, 'CRM', 'http://crm.example.org/in', array['lead.created'])$$, '22023', null,
    'Only https');
select throws_ok($$select public.webhook_save(null, 'CRM', 'https://localhost/in', array['lead.created'])$$, '22023', null,
    'No local addresses');
select throws_ok($$select public.webhook_save(null, 'CRM', 'https://10.0.0.5/in', array['lead.created'])$$, '22023', null,
    'No IP addresses');
insert into t select 'hook', public.webhook_save(null, 'CRM', 'https://crm.example.org/in',
    array['lead.created', 'stage.changed', 'payment.received', 'nonsense']) ->> 'id';
select ok((select public.webhook_save((select v::uuid from t where name = 'hook'), 'CRM', 'https://crm.example.org/in',
    array['lead.created', 'stage.changed', 'payment.received']) ->> 'secret' is null), 'The secret is only shown when made');
select is((public.integrations_get() #> '{webhooks,0,events}'), '["lead.created", "payment.received", "stage.changed"]'::jsonb,
    'Unknown events are dropped');
reset role;
select ok((select secret like 'whsec_%' from private.webhook_secrets), 'A signing secret is kept privately');

-- events
insert into public.leads (id, institution_id, name, phone, stage_id) values
    ('d0000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Rahim Uddin', '01300000201',
     (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'new'));
select is((select event from public.webhook_deliveries), 'lead.created', 'A new lead is queued');
select is((select payload #>> '{data,lead,phone}' from public.webhook_deliveries), '01300000201', 'with the lead');
update public.leads set stage_id = (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111'
    and key = 'contacted') where id = 'd0000000-0000-4000-8000-000000000001';
select is((select payload #>> '{data,from}' || '>' || (payload #>> '{data,to}') from public.webhook_deliveries where event = 'stage.changed'),
    'new>contacted', 'A stage change says from and to');
update public.leads set assigned_to = 'c0000000-0000-4000-8000-00000000000c' where id = 'd0000000-0000-4000-8000-000000000001';
select is((select count(*)::int from public.webhook_deliveries where event = 'lead.assigned'), 0, 'Events nobody listens to are not queued');
insert into public.fee_payments (institution_id, lead_id, receipt_no, amount, method) values
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-000000000001', 'R-1', 5000, 'cash');
select is((select payload #>> '{data,payment,amount}' from public.webhook_deliveries where event = 'payment.received'), '5000.00',
    'A payment is queued');

-- sending
select is(private.webhooks_tick(), 3, 'The tick sends what is due');
select ok((select r.headers ->> 'X-AT-Signature' = 't=' || split_part(split_part(r.headers ->> 'X-AT-Signature', ',', 1), '=', 2) || ',v1='
        || encode(extensions.hmac(split_part(split_part(r.headers ->> 'X-AT-Signature', ',', 1), '=', 2) || '.' || r.body::text,
           (select secret from private.webhook_secrets), 'sha256'), 'hex')
    from webstub.requests r order by id limit 1), 'The body is signed with the secret');
select ok((select (body ->> 'id') is not null and headers ->> 'X-AT-Event' = 'lead.created' from webstub.requests order by id limit 1),
    'with the delivery id and event');
insert into webstub.answers values (1, 200, 'ok', null, false), (2, 500, 'boom', null, false);
update public.webhook_deliveries set sent_at = now() - interval '3 minutes' where request_id = 3;
select is(private.webhooks_tick(), 0, 'Nothing new to send');
select is((select status from public.webhook_deliveries where request_id = 1), 'ok', 'A 200 is delivered');
select is((select status || ' ' || response_code from public.webhook_deliveries where request_id = 2), 'failed 500', 'A 500 is retried');
select ok((select next_at between now() + interval '50 seconds' and now() + interval '70 seconds' from public.webhook_deliveries
           where request_id = 2), 'after a minute');
select is((select response_text from public.webhook_deliveries where request_id = 3), 'No answer', 'No answer is a failure too');
update public.webhook_deliveries set attempts = 6, status = 'sent', sent_at = now() where request_id = 2;
insert into webstub.answers values (100, 0, null, null, true);
update public.webhook_deliveries set request_id = 100 where request_id = 2;
select private.webhooks_tick();
select is((select status from public.webhook_deliveries where request_id = 100), 'dead', 'After six tries it stops');
update public.webhooks set fail_streak = 4;
update public.webhook_deliveries set attempts = 6, status = 'sent', request_id = 100, sent_at = now() where response_text = 'No answer';
select private.webhooks_tick();
select is((select active from public.webhooks), false, 'Five dead in a row turn the webhook off');
select is((select count(*)::int from public.notifications where kind = 'webhook_failing'), 1, 'and the owner is told');

set local role authenticated;
select pg_temp.as_user('a');
select isnt(public.webhook_test((select v::uuid from t where name = 'hook')), null, 'A test ping works while it is off');
select ok(jsonb_array_length(public.webhook_deliveries_list((select v::uuid from t where name = 'hook'))) = 4, 'The log lists deliveries');
select isnt(public.webhook_rotate((select v::uuid from t where name = 'hook')) ->> 'secret', null, 'The secret can be rotated');

-- API keys
insert into t select 'key', public.api_key_create('Website', 'website') ->> 'key';
reset role;
select ok((select hash = private.sha256_hex((select v from t where name = 'key')) from private.api_key_hashes), 'Only the hash is kept');
set local role service_role;
select throws_ok($$select public.api_lead_create('atk_wrong', '{"name": "X", "phone": "01300000202"}')$$, '28000', null, 'A wrong key');
select is((public.api_lead_create((select v from t where name = 'key'),
    '{"name": "Karim Mia", "phone": "+8801300000202", "course": "bba"}') ->> 'duplicate')::boolean, false, 'A key creates a lead');
select is((public.api_lead_create((select v from t where name = 'key'), '{"name": "Karim", "phone": "01300000202"}') ->> 'duplicate')::boolean,
    true, 'The same phone is a duplicate');
select throws_ok($$select public.api_lead_create((select v from t where name = 'key'), '{"name": "X", "phone": "12"}')$$, '22023', null,
    'A bad phone is refused');
reset role;
select is((select c.name from public.leads l join public.courses c on c.id = l.pipeline_course_id where l.phone = '01300000202'), 'BBA',
    'The course is found by name');
update private.api_key_hits set n = 60;
set local role service_role;
select throws_ok($$select public.api_lead_create((select v from t where name = 'key'), '{"name": "Y", "phone": "01300000203"}')$$, '54000',
    null, 'Sixty a minute at most');

select * from finish();
rollback;
