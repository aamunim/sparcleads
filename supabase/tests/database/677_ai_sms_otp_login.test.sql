-- AI drafts for the SMS Center and sign-in by an SMS code (D313).
begin;
create extension if not exists pgtap with schema extensions;
select plan(30);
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

-- AI drafts
select is(public.sms_ai_can(), false, 'no AI, no button');
select throws_ok($$ select public.sms_ai_ask('{"goal": "Open day"}') $$, '22023', null, 'and no asking');
reset role;
insert into public.institution_modules (institution_id, module_key, enabled, plan_allowed) values
    ('11111111-1111-4111-8111-111111111111', 'ai', true, true)
on conflict (institution_id, module_key) do update set enabled = true, plan_allowed = true;
create or replace function private.ai_provider_ready(p_institution_id uuid, p_provider text) returns boolean
language sql stable set search_path = '' as $$ select p_provider = 'claude' $$;
set local role authenticated;
select pg_temp.as_user('c');
select is(public.sms_ai_can(), true, 'with an AI: yes');
select throws_ok($$ select public.sms_ai_ask('{"goal": " "}') $$, '22023', 'Write what the SMS is for.', 'a goal is needed');
create temp table j as select public.sms_ai_ask('{"goal": "Call Rahim 01711000000 about 30 November", "parts": 2, "tone": "rude", "audience": "12"}') as id;
grant all on j to authenticated;
select is(public.sms_ai_result((select id from j)) ->> 'status', 'pending', 'waiting');
select pg_temp.as_user('d');
select throws_ok(format('select public.sms_ai_result(%L)', (select id from j)), 'P0002', null, 'only my own');
reset role;
select is((select ask ->> 'goal' from public.sms_ai_jobs), 'Call Rahim [phone] about 30 November', 'numbers are masked');
select is((select ask ->> 'tone' from public.sms_ai_jobs), 'friendly', 'an unknown tone is friendly');
create temp table cl as select public.sms_ai_claim(3) as v;
select is((select v -> 0 -> 'ask' ->> 'institution' from cl), 'Test One', 'the worker gets the institution');
select is((select v -> 0 -> 'providers' from cl), '["claude"]'::jsonb, 'and which AI');
select public.sms_ai_save((select id from j), '["  Hi {first_name} ", "", "Two", "Three", "Four"]');
set local role authenticated;
select pg_temp.as_user('c');
select is(public.sms_ai_result((select id from j)) -> 'drafts', '["Hi {first_name}", "Two", "Three"]'::jsonb, 'three drafts at most');
select throws_ok($$ select public.sms_ai_claim(1) $$, '42501', null, 'the app cannot claim');
select throws_ok($$ select public.otp_login_check('01300000999', '123456', '') $$, '42501', null, 'nor check a code');

-- sign in with an SMS code
reset role;
select set_config('request.jwt.claims', '', true);
update auth.users set email_confirmed_at = now();
update public.profiles set phone = '01300000991' where id = 'c0000000-0000-4000-8000-00000000000c';
update public.profiles set phone = '01300000992' where id = 'a0000000-0000-4000-8000-00000000000a';
create function pg_temp.code() returns text language sql as $$
    select substring(url from 'text=(\d{6})') from webstub.requests order by id desc limit 1 $$;
select is(public.otp_login_ready(), false, 'off until an admin turns it on');
select is(public.otp_login_start('01300000991', '1.1.1.1') ->> 'ok', 'true', 'the answer never tells');
select is((select count(*)::int from webstub.requests), 0, 'but nothing was sent');
insert into public.app_settings (institution_id, key, value) values
    ('11111111-1111-4111-8111-111111111111', 'security_policy', '{"sms_sign_in": true, "two_step": {"mode": "optional"}}')
on conflict (institution_id, key) do update set value = excluded.value;
update public.login_otps set sent_at = sent_at - interval '1 minute';
select is(public.otp_login_ready(), true, 'now it is offered');
select is(public.otp_login_start('+8801300000991', '1.1.1.1') ->> 'ok', 'true', 'a code is on its way');
select is((select count(*)::int from webstub.requests), 1, 'one SMS');
select is(public.otp_login_start('01300000991', '1.1.1.1') ->> 'error', 'wait', 'not again within 30 seconds');
select ok(not exists (select 1 from public.sms_messages where body like '%' || pg_temp.code() || '%')
    and not exists (select 1 from public.sms_batches where message like '%' || pg_temp.code() || '%'), 'the history hides the code');
select is(public.otp_login_check('01300000991', '12', '') ->> 'error', 'wrong', 'a wrong code');
select is(public.otp_login_check('01300000991', pg_temp.code(), '') ->> 'email', 'kamal@test.invalid', 'the right one');
select is(public.otp_login_check('01300000991', pg_temp.code(), '') ->> 'error', 'expired', 'works once');

-- five wrong tries stop a code
update public.login_otps set sent_at = sent_at - interval '1 hour';
select public.otp_login_start('01300000991', '1.1.1.1');
select public.otp_login_check('01300000991', 'x', '') from generate_series(1, 5);
select is(public.otp_login_check('01300000991', pg_temp.code(), '') ->> 'error', 'too_many', 'five tries');

-- who may not
create function pg_temp.who(p text) returns int language sql as $$ select count(*)::int from private.otp_login_person(p) $$;
select is(pg_temp.who('01300000992'), 1, 'an admin may');
update public.institution_modules set enabled = false where module_key = 'sms';
select is(pg_temp.who('01300000992'), 0, 'not without SMS');
update public.institution_modules set enabled = true where module_key = 'sms';
insert into public.memberships (institution_id, user_id, role_key) values
    ('22222222-2222-4222-8222-222222222222', 'a0000000-0000-4000-8000-00000000000a', 'owner');
select is(pg_temp.who('01300000992'), 0, 'not a person in two institutions');
insert into auth.mfa_factors (id, user_id, factor_type, status, created_at, updated_at)
values (gen_random_uuid(), 'c0000000-0000-4000-8000-00000000000c', 'totp', 'verified', now(), now());
select is(pg_temp.who('01300000991'), 0, 'not with two-step sign-in');
delete from auth.mfa_factors;
update public.app_settings set value = jsonb_set(value, '{two_step}', '{"mode": "required_everyone"}') where key = 'security_policy';
select is(pg_temp.who('01300000991'), 0, 'nor where two-step is a must');

select * from finish();
rollback;
