-- D332: "What should we SMS today?": groups with sizes for the AI, ids only for the person who asked.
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
create or replace function public.is_fake_mobile(p_mobile text) returns boolean language sql immutable set search_path = '' as $$ select false $$;
create or replace function private.sms_ai_providers(p_institution_id uuid) returns jsonb language sql stable set search_path = '' as $$ select '["claude"]'::jsonb $$;
insert into public.app_settings (institution_id, key, value) values ('11111111-1111-4111-8111-111111111111', 'sms',
    '{"enabled": true, "send": {"all": true, "roles": [], "user_ids": []}, "per_minute": 60}')
on conflict (institution_id, key) do update set value = excluded.value;
insert into public.courses (id, institution_id, name) values
    ('c1000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'B.Ed');
insert into public.pipeline_stages (institution_id, name, kind)
select '11111111-1111-4111-8111-111111111111', 'No', 'lost' where not exists (select 1 from public.pipeline_stages
    where institution_id = '11111111-1111-4111-8111-111111111111' and kind = 'lost');
set local role authenticated;
select pg_temp.as_user('a');
insert into k values ('p1', public.sms_provider_save(null, '{"name": "Bulk SMS", "send_url": "https://sms.example/send?key={api_key}&to={number}&text={message}",
    "api_key": "secret-key-1234", "is_active": true}'));
select pg_temp.as_user('c');
insert into k select 'l' || i, public.create_lead(jsonb_build_object('name', 'Lead ' || i, 'phone', '0130000008' || i),
    array['c1000000-0000-4000-8000-000000000001'::uuid]) from generate_series(1, 7) i;
insert into k values ('nophone', public.create_lead('{"name": "Sumi", "whatsapp_username": "sumi_d"}', array['c1000000-0000-4000-8000-000000000001'::uuid]));
reset role;
set local session_replication_role = replica;
update public.leads set last_contacted_at = now(), next_follow_up_at = null, rating = null where institution_id = '11111111-1111-4111-8111-111111111111';
update public.leads set next_follow_up_at = now() where id = pg_temp.s('l1');
update public.leads set next_follow_up_at = now() - interval '2 days', rating = 'hot' where id = pg_temp.s('l2');
update public.leads set last_contacted_at = null where id in (pg_temp.s('l3'), pg_temp.s('nophone'));
update public.leads set last_contacted_at = now() - interval '20 days', created_at = now() - interval '40 days' where id = pg_temp.s('l4');
update public.leads set admitted_at = now() - interval '1 day', closed_at = now() where id = pg_temp.s('l5');
update public.leads set lost_at = now() - interval '2 months', closed_at = now() - interval '2 months',
    stage_id = (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and kind = 'lost' limit 1) where id = pg_temp.s('l6');
insert into public.lead_visits (institution_id, lead_id, status, planned_at) values
    ('11111111-1111-4111-8111-111111111111', pg_temp.s('l7'), 'planned', now() + interval '1 minute');
set local session_replication_role = origin;
set local role authenticated;
select pg_temp.as_user('c');
create function pg_temp.g(p_key text, p_skip boolean default true) returns uuid[] language sql as $$ select public.sms_ai_group_ids(p_key, p_skip) $$;
select is(pg_temp.g('call_today'), array[pg_temp.s('l1')], 'next call today');
select is(pg_temp.g('call_late'), array[pg_temp.s('l2')], 'next call late');
select is(pg_temp.g('hot'), array[pg_temp.s('l2')], 'one lead can be in two groups');
select is(pg_temp.g('new_not_called'), array[pg_temp.s('l3')], 'new and not called; without a mobile number not counted');
select is(pg_temp.g('quiet_14'), array[pg_temp.s('l4')], 'quiet');
select is(pg_temp.g('new_students'), array[pg_temp.s('l5')], 'just admitted');
select is(pg_temp.g('not_now_1_6m'), array[pg_temp.s('l6')], 'said no two months ago');
select is(pg_temp.g('visit_soon'), array[pg_temp.s('l7')], 'visit planned');
create temp table j as select public.sms_ai_plan_ask('{"question": "more_admissions", "skip": true}') as id;
grant all on j to authenticated;
reset role;
select is((select count(*)::int from public.sms_ai_jobs, jsonb_array_elements(ask -> 'groups') g where g ->> 'group' = 'admitted'), 0, 'for more admissions: not the admitted');
select ok((select ask::text !~ '013000|Lead [0-9]' and position(pg_temp.s('l1')::text in ask::text) = 0
    and ask -> 'groups' -> 0 -> 'courses' = '["B.Ed"]' from public.sms_ai_jobs), 'the AI gets no name, number or id');
select is((select v -> 0 -> 'ask' ->> 'mode' from public.sms_ai_claim(3) v), 'plan', 'the worker sees that it is a plan');
select public.sms_ai_plan_save((select id from j), '[{"key": "hot", "why": "Close", "message": " Hi {first_name} "}, {"key": "hot", "message": "Again"},
    {"key": "nobody", "message": "x"}, {"key": "new_students", "message": "not asked"}, {"key": "quiet_14", "message": "Still there?"}]');
set local role authenticated;
select pg_temp.as_user('c');
select is((select jsonb_agg(s - 'why') from jsonb_array_elements(public.sms_ai_result((select id from j)) -> 'suggestions') s),
    '[{"key": "hot", "message": "Hi {first_name}", "group": "active", "count": 1}, {"key": "quiet_14", "message": "Still there?", "group": "active", "count": 1}]'::jsonb,
    'the suggestions, in the AI''s order');
select ok((select count(*) = 5 and bool_and(o ->> 'key' not in ('hot', 'quiet_14')) from jsonb_array_elements(public.sms_ai_result((select id from j)) -> 'others') o), 'and the groups left over');
-- got an SMS yesterday
reset role;
insert into public.sms_batches (id, institution_id, audience, group_key, message, sender_text, sender_kind) values
    ('0b000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'leads', 'active', 'x', 'S', 'masking');
insert into public.sms_messages (institution_id, batch_id, lead_id, phone, body, status, created_at) values
    ('11111111-1111-4111-8111-111111111111', '0b000000-0000-4000-8000-000000000001', pg_temp.s('l1'), '01300000081', 'x', 'sent', now() - interval '1 day');
set local role authenticated;
select pg_temp.as_user('c');
select throws_ok($$ select pg_temp.g('call_today') $$, 'P0002', 'Nobody is left in this group now.', 'left out after an SMS');
select is(pg_temp.g('call_today', false), array[pg_temp.s('l1')], 'unless the person wants them too');
select throws_ok($$ select public.sms_ai_plan_save(null, '[]') $$, '42501', null, 'the app cannot answer for the AI');
-- another counsellor sees only the leads they may see
select pg_temp.as_user('d');
select throws_ok($$ select pg_temp.g('quiet_14') $$, 'P0002', null, 'not another counsellor''s leads');

reset role;
select * from finish();
rollback;
