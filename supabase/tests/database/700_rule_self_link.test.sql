-- An automation rule sends the applicant's own page by SMS (D355): once, to the lead's number, as a service message;
-- never over a link the family already has, and never when self-service is off.
begin;
create extension if not exists pgtap with schema extensions;
select plan(11);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true)
$$;
create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
create function pg_temp.def() returns jsonb language sql as $$
    select '{"name": "Send the page", "status": "active", "trigger": {"type": "call_saved"}, "actions": [{"type": "self_link"}]}'::jsonb $$;
create function pg_temp.dry(p text) returns jsonb language sql as $$
    select public.rule_test(pg_temp.def(), pg_temp.s(p)) -> 'steps' -> 0 $$;
insert into public.institution_modules (institution_id, module_key, enabled, plan_allowed)
values ('11111111-1111-4111-8111-111111111111', 'sms', true, true)
on conflict (institution_id, module_key) do update set enabled = true, plan_allowed = true;

-- the sample numbers never get a message; here they stand for real ones
create or replace function public.is_fake_mobile(p_mobile text) returns boolean language sql immutable as $$ select false $$;

set local role authenticated;
select pg_temp.as_user('c');
insert into k values ('new', public.create_lead('{"name": "Rahim", "phone": "01300000701"}'));
insert into k values ('has', public.create_lead('{"name": "Karim", "phone": "01300000702"}'));
select throws_ok($$select public.rule_save(null, pg_temp.def())$$, '42501', null, 'a counsellor cannot make rules');
select pg_temp.as_user('a');
insert into k values ('p1', public.sms_provider_save(null, '{"name": "Bulk SMS", "send_url": "https://sms.example/send?key={api_key}&from={sender_id}&to={number}&text={message}",
    "api_key": "secret-key-1234", "is_active": true}'));
select public.sms_sender_save(null, jsonb_build_object('provider_id', pg_temp.s('p1'), 'sender_id', 'SPARC',
    'kind', 'masking', 'is_default', true));
select public.set_setting('sms', '{"enabled": true, "send": {"all": false, "roles": ["admin"], "user_ids": []}, "per_minute": 60}', 0);
select is(public.rule_options() -> 'can' ->> 'self_link', 'false', 'not offered while self-service is off');
select is(pg_temp.dry('new') ->> 'code', 'self_off', 'and the test says why');
reset role;
insert into public.institution_modules (institution_id, module_key, enabled, plan_allowed)
values ('11111111-1111-4111-8111-111111111111', 'self_service', true, true)
on conflict (institution_id, module_key) do update set enabled = true, plan_allowed = true;
insert into private.platform_config (key, value) values ('web_host', 'app.example.org') on conflict (key) do update set value = excluded.value;
set local role authenticated;
select is(public.rule_options() -> 'can' ->> 'self_link', 'true', 'offered when it can work');
select is(pg_temp.dry('new') ->> 'status', 'would', 'a test says it would go');
reset role;
select is((select count(*)::int from public.self_service_links), 0, 'and makes no link');
set local role authenticated;
select public.self_link_issue(pg_temp.s('has'));
insert into k select 'r', (public.rule_save(null, pg_temp.def()) ->> 'id')::uuid;
select pg_temp.as_user('c');
select public.log_call(pg_temp.s('new'), 'no_answer');
select public.log_call(pg_temp.s('has'), 'no_answer');
reset role;
select set_config('request.jwt.claims', '', true);
select private.rule_tick();
select is((select array_agg(phone) from public.sms_messages), array['01300000701'], 'one SMS, to the lead without a link');
select is((select private.sha256_hex(substring(body from 'https://app\.example\.org/a/([A-Za-z0-9_-]{43})$')) from public.sms_messages),
    (select token_hash from public.self_service_links where lead_id = pg_temp.s('new') and revoked_at is null), 'the link in it opens this lead''s page');
select is((select steps -> 0 ->> 'code' from public.rule_runs where lead_id = pg_temp.s('has')), 'has_link', 'the other lead keeps its link');
select is((select count(*)::int from public.self_service_links where lead_id = pg_temp.s('has') and revoked_at is null), 1, 'which still works');
select pg_temp.as_user('a');
set local role authenticated;
select is(pg_temp.dry('new') ->> 'code', 'has_link', 'a second time it does not send again');
select * from finish();
rollback;
