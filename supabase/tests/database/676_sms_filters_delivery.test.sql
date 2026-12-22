-- SMS Center filters and delivery reports (D312).
begin;
create extension if not exists pgtap with schema extensions;
select plan(17);
insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'dipa@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000d', 'd0000000-0000-4000-8000-00000000000d', '11111111-1111-4111-8111-111111111111');
update public.profiles set full_name = 'Kamal', whatsapp_number = '01300000999' where id = 'c0000000-0000-4000-8000-00000000000c';
update public.profiles set full_name = 'Asha' where id = 'a0000000-0000-4000-8000-00000000000a';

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

reset role;
insert into public.institution_modules (institution_id, module_key, enabled, plan_allowed)
values ('11111111-1111-4111-8111-111111111111', 'sms', true, true)
on conflict (institution_id, module_key) do update set enabled = true, plan_allowed = true;
set local role authenticated;

reset role;
-- the sample range (0130000…) is never messaged; here it stands for real numbers
create or replace function public.is_fake_mobile(p_mobile text) returns boolean language sql immutable set search_path = '' as $$ select false $$;
-- a stand-in for pg_net
reset role;
create schema webstub;
create table webstub.requests (id bigserial primary key, url text);
create table webstub.answers (id bigint primary key, status_code integer, content text, error_msg text, timed_out boolean);
create or replace function private.web_ready() returns boolean language sql stable set search_path = '' as $$ select true $$;
create or replace function private.web_request(p_method text, p_url text, p_timeout_ms integer) returns bigint
language sql security definer set search_path = '' as $$ insert into webstub.requests (url) values (p_url) returning id $$;
create or replace function private.web_answer(p_id bigint)
returns table (status_code integer, content text, error_msg text, timed_out boolean)
language sql security definer set search_path = '' as $$ select status_code, content, error_msg, timed_out from webstub.answers where id = p_id $$;
insert into public.courses (id, institution_id, name) values
    ('c1000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'B.Ed');
set local role authenticated;

select pg_temp.as_user('a');
insert into k values ('p1', public.sms_provider_save(null, '{"name": "Bulk SMS", "send_url": "https://sms.example/send?key={api_key}&from={sender_id}&to={number}&text={message}",
    "api_key": "secret-key-1234", "is_active": true}'));
insert into k values ('s1', public.sms_sender_save(null, jsonb_build_object('provider_id', pg_temp.s('p1'), 'sender_id', 'SPARC',
    'kind', 'masking', 'is_default', true)));

-- a counsellor's leads: two share a number, one has only an alt phone, one has no mobile
select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Rahim Uddin", "phone": "01300000081"}', array['c1000000-0000-4000-8000-000000000001'::uuid]));
insert into k values ('l2', public.create_lead('{"name": "Karim Mia", "phone": "01300000082"}', array['c1000000-0000-4000-8000-000000000001'::uuid]));
insert into k values ('l3', public.create_lead('{"name": "Rina Akter", "whatsapp_username": "rina_a", "alt_phone": "01300000083"}', array['c1000000-0000-4000-8000-000000000001'::uuid]));
insert into k values ('l4', public.create_lead('{"name": "Sumi Das", "whatsapp_username": "sumi_d"}', array['c1000000-0000-4000-8000-000000000001'::uuid]));
insert into k values ('l5', public.create_lead('{"name": "Rahim Sr", "phone": "01300000085"}', array['c1000000-0000-4000-8000-000000000001'::uuid]));
reset role;
set local session_replication_role = replica;
update public.leads set phone = '01300000081', created_at = now() - interval '1 day' where id = pg_temp.s('l5');
-- one lead is Not Now
update public.leads set stage_id = (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111'
    and kind = 'lost' order by sort_order limit 1), lost_at = now(), closed_at = now() where id = pg_temp.s('l2');
set local session_replication_role = origin;
set local role authenticated;

select pg_temp.as_user('a');
select public.set_setting('sms', '{"enabled": true, "send": {"all": false, "roles": ["admin", "counsellor"], "user_ids": []}, "per_minute": 60}', 0);
select pg_temp.as_user('c');

-- the filters of the Leads list
create function pg_temp.get(p jsonb) returns int language sql as $$ select (public.lead_sms_preview('{"group": "active"}'::jsonb || p) ->> 'will_get')::int $$;
grant execute on function pg_temp.get(jsonb) to authenticated;
select is(pg_temp.get('{}'), 2, 'everybody without a filter');
select is(pg_temp.get('{"filter": {}}'), 2, 'an empty filter is no filter');
select is(pg_temp.get('{"filter": {"contact_by": "wa_username"}}'), 1, 'a filter of the Leads list');
select is(pg_temp.get('{"filter": {"contact_by": "wa_username"}, "q": "Rahim"}'), 0, 'together with the search');
select is(pg_temp.get('{"filter": {"admitted": "year"}}'), 0, 'nobody admitted this year');
select is((public.lead_sms_preview('{"group": "not_now", "filter": {"added": "today"}}') ->> 'will_get')::int, 1, 'closed leads too, in their group');
select is(pg_temp.get('{"filter": {"ai_levels": ["cold"]}}'), 2, 'an AI level means nothing to someone who may not see it');
select is(public.leads_list('{"ids_only": true, "contact_by": "wa_only"}') -> 'ids' @> to_jsonb(array[pg_temp.s('l4')]), true, 'the list gives only ids when asked');

-- a send, the answer with the company's number, then the report
create temp table sent as select public.lead_sms_send(jsonb_build_object('group', 'active', 'message', 'Hi {first_name}',
    'sender', pg_temp.s('s1'))) as v;
grant all on sent to authenticated;
reset role;
update public.sms_messages set not_before = null;
select private.sms_tick();
insert into webstub.answers select r.id, 200, '{"status": "ok", "data": {"message_id": "M-' || r.id || '"}}', null, false from webstub.requests r;
select private.sms_tick();
select is((select count(*)::int from public.sms_messages where provider_ref like 'M-%'), 2, 'the company''s number is kept');
insert into public.inbound_channels (institution_id, channel, token) values
    ('11111111-1111-4111-8111-111111111111', 'sms', 'token-one-token-one-token-one-00'), ('22222222-2222-4222-8222-222222222222', 'sms', 'token-two-token-two-token-two-00');
create function pg_temp.report(tok text, st text, ph text) returns boolean language sql as $$
    select public.sms_delivery_report('token-' || tok || '-token-' || tok || '-token-' || tok || '-00',
        (select provider_ref from public.sms_messages where phone = '01300000081'), st, ph) $$;
select is(pg_temp.report('two', 'DELIVRD', null), false, 'another institution''s link changes nothing');
select is(pg_temp.report('one', 'sent', null), false, 'still on its way');
select is(pg_temp.report('one', 'DELIVRD', '8801300000083'), false, 'the phone must match when given');
select is(pg_temp.report('one', 'DELIVRD', '8801300000081'), true, 'delivered');
select is(pg_temp.report('one', 'EXPIRED', null), false, 'a delivered SMS stays delivered');
select throws_ok($$ select public.sms_delivery_report('no-such-token-no-such-token', 'x', 'DELIVRD') $$, '42501', null, 'an unknown link');

set local role authenticated;
select pg_temp.as_user('c');
select is((public.sms_batches_list() -> 0 ->> 'delivered')::int, 1, 'the history counts it');
select is(jsonb_array_length(public.sms_batch_detail((select (v ->> 'batch_id')::uuid from sent), 'delivered') -> 'rows'), 1, 'and can show only those');

select * from finish();
rollback;
