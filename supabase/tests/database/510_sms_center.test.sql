-- SMS Center: sending to leads through the consent gate, and the history (§5.2 8.3–8.5, 8.7).
begin;
create extension if not exists pgtap with schema extensions;
select plan(20);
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

-- nobody may send until SMS is on and the caller is allowed
select throws_ok($$select public.lead_sms_preview('{"group": "active"}')$$, '42501',
    'SMS is off, or you are not allowed to send SMS. An admin sets it in Settings → SMS.', 'off: no SMS Center');
select pg_temp.as_user('a');
select public.set_setting('sms', '{"enabled": true, "send": {"all": false, "roles": ["admin", "counsellor"], "user_ids": []}, "per_minute": 60}', 0);
select pg_temp.as_user('c');

create temp table pv as select public.lead_sms_preview(jsonb_build_object('group', 'active', 'message', 'Hi {first_name}, {course} admission is open.')) as v;
select is((v ->> 'will_get')::int, 2, 'two numbers: the shared one counts once, alt phone used') from pv;
select is((v ->> 'same_number')::int, 1, 'a shared number') from pv;
select is((v ->> 'alt_used')::int, 1, 'one on the alt phone') from pv;
select is((v ->> 'no_number')::int, 1, 'one with no mobile') from pv;
select is(v -> 'first' ->> 'body', 'Hi Rahim, B.Ed admission is open.', 'the newest lead fills the preview') from pv;

create temp table pv2 as select public.lead_sms_preview(jsonb_build_object('group', 'not_now', 'ids', jsonb_build_array(pg_temp.s('l1'), pg_temp.s('l2')))) as v;
select is((v ->> 'will_get')::int, 1, 'Not Now: only the lost lead') from pv2;
select is((v ->> 'other_group')::int, 1, 'the active one is in another group') from pv2;

select is(jsonb_array_length(public.lead_sms_bad_numbers('{"group": "active"}')), 1, 'the no-mobile lead is listed');

-- one number asked for no SMS
reset role;
insert into public.contact_consent (contact_point_id, channel, institution_id, status)
values (private.contact_point('11111111-1111-4111-8111-111111111111', 'phone', '01300000083', true), 'sms',
    '11111111-1111-4111-8111-111111111111', 'opted_out');
set local role authenticated;
select is((public.lead_sms_preview('{"group": "active"}') ->> 'stopped')::int, 1, 'an opted-out number is counted apart');

create temp table sent as select public.lead_sms_send(jsonb_build_object('group', 'active', 'message', 'Hi {first_name}',
    'sender', pg_temp.s('s1'), 'name', 'Open day')) as v;
select is((v ->> 'queued')::int, 1, 'one SMS queued') from sent;
reset role;
select is((select body from public.sms_messages where batch_id = (select (v ->> 'batch_id')::uuid from sent)),
    'Hi Rahim', 'filled per lead') ;
select is((select count(*)::int from public.message_ledger where source = 'sms_batch' and class = 'promotional'), 1,
    'the ledger holds a promotional place');

-- the queue sends it; the answer marks it sent and adds a timeline item
update public.sms_messages set not_before = null;
select is(private.sms_tick(), 1, 'the tick sends it');
insert into webstub.answers values ((select max(id) from webstub.requests), 200, 'ok', null, false);
select private.sms_tick();
select is((select status from public.message_ledger where source = 'sms_batch'), 'sent', 'the ledger follows');
select ok(exists (select 1 from public.lead_activity where lead_id = pg_temp.s('l1') and action = 'sms_sent'), 'on the timeline');
set local role authenticated;

select is((public.sms_batches_list() -> 0 ->> 'sent')::int, 1, 'history counts it');
select is(public.sms_batch_lead_ids((select (v ->> 'batch_id')::uuid from sent), true), array[pg_temp.s('l1')], 'who got it');

-- another counsellor cannot see this batch
select pg_temp.as_user('d');
select throws_ok(format($$select public.sms_batch_detail('%s')$$, (select v ->> 'batch_id' from sent)), 'P0002', 'Not found.', 'not their batch');

-- a scheduled send can be stopped
select pg_temp.as_user('c');
create temp table sch as select public.lead_sms_send(jsonb_build_object('group', 'not_now', 'message', 'Come back',
    'sender', pg_temp.s('s1'), 'at', now() + interval '2 days')) as v;
select is(public.sms_batch_cancel((select (v ->> 'batch_id')::uuid from sch)), 1, 'stopped before it went');

select * from finish();
rollback;
