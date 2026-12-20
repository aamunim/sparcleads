-- SMS Center counts the STOP link (D268): with the link on, the preview and the send count the SMS as billed.
begin;
create extension if not exists pgtap with schema extensions;
select plan(7);
insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-4000-8000-00000000000a',
    'session_id', '5e550000-0000-4000-8000-00000000000a', 'role', 'authenticated', 'aal', 'aal1')::text, true);
create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create temp table r (name text primary key, v jsonb);
grant all on r to authenticated;

insert into public.institution_modules (institution_id, module_key, enabled, plan_allowed)
values ('11111111-1111-4111-8111-111111111111', 'sms', true, true)
on conflict (institution_id, module_key) do update set enabled = true, plan_allowed = true;
-- the sample range (0130000…) is never messaged; here it stands for real numbers
create or replace function public.is_fake_mobile(p_mobile text) returns boolean language sql immutable set search_path = '' as $$ select false $$;
-- a stand-in for pg_net
create schema webstub;
create table webstub.requests (id bigserial primary key, url text);
create or replace function private.web_ready() returns boolean language sql stable set search_path = '' as $$ select true $$;
create or replace function private.web_request(p_method text, p_url text, p_timeout_ms integer) returns bigint
language sql security definer set search_path = '' as $$ insert into webstub.requests (url) values (p_url) returning id $$;
insert into private.platform_config (key, value) values ('web_host', 'example.test')
    on conflict (key) do update set value = excluded.value;

set local role authenticated;
insert into k values ('p1', public.sms_provider_save(null, '{"name": "Bulk SMS", "send_url": "https://sms.example/send?key={api_key}&from={sender_id}&to={number}&text={message}",
    "api_key": "secret-key-1234", "is_active": true}'));
insert into k select 's1', public.sms_sender_save(null, jsonb_build_object('provider_id', (select id from k where name = 'p1'),
    'sender_id', 'SPARC', 'kind', 'masking', 'is_default', true));
select public.set_setting('sms', '{"enabled": true, "send": {"all": false, "roles": ["admin"], "user_ids": []}, "per_minute": 60}', 0);
insert into k values ('l1', public.create_lead('{"name": "Rahim Uddin", "phone": "01300006510"}'));

-- 140 letters: one SMS on its own, two with the STOP link
insert into r select 'off', public.lead_sms_preview(jsonb_build_object('group', 'active', 'message', repeat('A', 140)));
select is((select (v ->> 'parts')::int from r where name = 'off'), 1, 'link off: 140 letters are one SMS');
select is((select (v ->> 'stop_len')::int from r where name = 'off'), 0, 'and no link length');

reset role;
insert into public.app_settings (institution_id, key, value)
values ('11111111-1111-4111-8111-111111111111', 'messaging_policy',
    private.setting('11111111-1111-4111-8111-111111111111', 'messaging_policy') || '{"optout_link_in_promo": true}')
on conflict (institution_id, key) do update set value = excluded.value;
set local role authenticated;

insert into r select 'on', public.lead_sms_preview(jsonb_build_object('group', 'active', 'message', repeat('A', 140)));
select is((select (v ->> 'stop_len')::int from r where name = 'on'),
    length(' Stop: https://example.test/i/test-one/stop/') + 12, 'link on: the preview knows the link length');
select is((select (v ->> 'parts')::int from r where name = 'on'), 2, 'and counts two SMS');

insert into r select 'sent', public.lead_sms_send(jsonb_build_object('group', 'active', 'message', repeat('A', 140),
    'sender', (select id from k where name = 's1')));
select is((select (v ->> 'parts')::int from r where name = 'sent'), 2, 'the send result counts the link too');
reset role;
select is((select sum(parts)::int from public.sms_messages where lead_id = (select id from k where name = 'l1')), 2,
    'as queued');
select ok((select body from public.sms_messages where lead_id = (select id from k where name = 'l1')) like '%Stop: https://example.test/i/test-one/stop/%',
    'the queued SMS ends with the link');

select * from finish();
rollback;
