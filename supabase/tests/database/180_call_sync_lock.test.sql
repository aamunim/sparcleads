-- Phone call-log sync, held calls, the lead directory, double-call and call lock (spec §2.38.7–8, §2.39, §2.40).
begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('e0000000-0000-4000-8000-00000000000e', 'emon@test.invalid');
insert into public.profiles (id, full_name) values ('c0000000-0000-4000-8000-00000000000c', 'Kamal Hossain')
on conflict (id) do update set full_name = excluded.full_name;
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'e0000000-0000-4000-8000-00000000000e', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000e', 'e0000000-0000-4000-8000-00000000000e', '11111111-1111-4111-8111-111111111111');
insert into public.institution_modules (institution_id, module_key, enabled)
values ('11111111-1111-4111-8111-111111111111', 'call_sync', true)
on conflict (institution_id, module_key) do update set enabled = true;
insert into public.app_settings (institution_id, key, value)
values ('11111111-1111-4111-8111-111111111111', 'assignment', '{"enabled": true, "visibility": "everyone"}');

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.k(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.k(text) to authenticated;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', u, 'session_id', s, 'role', 'authenticated', 'aal', 'aal1')::text, true)
    from (values ('asha', 'a0000000-0000-4000-8000-00000000000a', '5e550000-0000-4000-8000-00000000000a'),
                 ('kamal', 'c0000000-0000-4000-8000-00000000000c', '5e550000-0000-4000-8000-00000000000c'),
                 ('emon', 'e0000000-0000-4000-8000-00000000000e', '5e550000-0000-4000-8000-00000000000e')) v(n, u, s)
    where n = p
$$;
grant execute on function pg_temp.as_user(text) to authenticated;
create function pg_temp.h(p text) returns text language sql as $$ select encode(extensions.digest(p, 'sha256'), 'hex') $$;
grant execute on function pg_temp.h(text) to authenticated;

select pg_temp.as_user('kamal');
set local role authenticated;
insert into k values ('lead', public.create_lead('{"name": "Rahim", "phone": "01711000001"}'));
select ok(public.can_sync_calls(), 'a counsellor may sync calls');

-- Sync
select is(public.sync_phone_calls('dev-1', jsonb_build_array(
    jsonb_build_object('id', '1', 'hash', pg_temp.h('01711000001'), 'direction', 'outgoing', 'duration_sec', 95, 'called_at', now() - interval '1 hour', 'sim', 'SIM 1'),
    jsonb_build_object('id', '2', 'hash', pg_temp.h('01711000001'), 'direction', 'outgoing', 'duration_sec', 2, 'called_at', now() - interval '50 minutes'),
    jsonb_build_object('id', '3', 'hash', pg_temp.h('01999000009'), 'direction', 'incoming', 'duration_sec', 30, 'called_at', now() - interval '40 minutes'),
    jsonb_build_object('id', '4', 'hash', 'not-a-hash', 'direction', 'outgoing', 'called_at', now())
)), '{"added": 2, "held": 1, "ignored": 1, "matched": 0}'::jsonb, 'lead calls are saved, others held, bad rows ignored');
select is((select outcome from public.call_logs where device_call_id = '1'), 'connected', 'a long outgoing call is connected');
select is((select outcome from public.call_logs where device_call_id = '2'), 'no_answer', 'a 2-second one is not answered');
select is((public.sync_phone_calls('dev-1', jsonb_build_array(jsonb_build_object('id', '1', 'hash', pg_temp.h('01711000001'),
    'direction', 'outgoing', 'duration_sec', 95, 'called_at', now() - interval '1 hour')))) ->> 'ignored', '1', 'the same call is saved once');
insert into k values ('hand', public.log_call(pg_temp.k('lead'), 'connected', 'Talked'));
select is((public.sync_phone_calls('dev-1', jsonb_build_array(jsonb_build_object('id', '5', 'hash', pg_temp.h('01711000001'),
    'direction', 'outgoing', 'duration_sec', 60, 'called_at', now() - interval '2 minutes')))) ->> 'matched', '1',
    'a hand-written call is matched to the phone''s record');
select is((select device_call_id || '|' || duration_sec from public.call_logs where id = pg_temp.k('hand')), '5|60', 'and takes its details');

-- Held calls are claimed when the number becomes a lead
insert into k values ('lead2', public.create_lead('{"name": "Karim", "phone": "01999000009"}'));
select is((select count(*)::int from public.call_logs where lead_id = pg_temp.k('lead2')), 1, 'a held call joins the new lead');
select is((select (details ->> 'earlier')::boolean from public.lead_activity where lead_id = pg_temp.k('lead2') and action = 'call_logged'), true,
    'as an earlier call');
select is((select call_attempts from public.leads where id = pg_temp.k('lead2')), 0, 'that counts no attempts');

-- Directory
select ok(jsonb_array_length(public.my_lead_directory()) >= 2, 'the phone gets the lead directory');
select is((select e ->> 'name' from jsonb_array_elements(public.my_lead_directory()) e where e ->> 'hash' = pg_temp.h('01711000001')), 'Rahim',
    'keyed by the number''s hash');
select lives_ok($$select public.report_sync_status('dev-1', '{"enabled": true, "permission": "granted", "waiting": 0}')$$, 'the phone reports its health');

-- Double-call
select pg_temp.as_user('emon');
select is((public.recent_contact(pg_temp.k('lead'))) ->> 'user_name', 'Kamal Hossain', 'Emon is warned that Kamal just talked');
select is((public.recent_contact(pg_temp.k('lead'))) ->> 'kind', 'call', 'about a call');
select lives_ok($$select public.log_double_call(pg_temp.k('lead'), 'Kamal', 12, 'call')$$, '"Call anyway" is logged');
select pg_temp.as_user('kamal');
select is(public.recent_contact(pg_temp.k('lead')), null, 'own calls do not warn by default');

-- Call lock
select is((public.start_call_lock(pg_temp.k('lead'))) ->> 'ok', 'true', 'Kamal takes the lock');
select pg_temp.as_user('emon');
select is((public.start_call_lock(pg_temp.k('lead'))) ->> 'ok', 'false', 'Emon is stopped');
select is((public.start_call_lock(pg_temp.k('lead'), 'phone', true)) ->> 'can_override', 'false', 'and cannot call anyway');
select is(jsonb_array_length(public.active_call_locks(array[pg_temp.k('lead')])), 1, 'cards show the lock');
select pg_temp.as_user('asha');
select is((public.start_call_lock(pg_temp.k('lead'), 'phone', true)) ->> 'ok', 'true', 'an admin may call anyway');
select ok(exists (select 1 from public.lead_activity where action = 'call_lock_override'), 'which is on the timeline');
select pg_temp.as_user('kamal');
select lives_ok($$select public.end_call_lock()$$, 'locks end');

select * from finish();
rollback;
