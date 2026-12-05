-- AI admission credit (§7.1 6.3, 7-C): admitted → queued, the worker's claim (people as codes) and answer,
-- the shares it writes (kept when set by hand), work out again, past admissions, who sees.
begin;
create extension if not exists pgtap with schema extensions;
select plan(18);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'dipu@test.invalid'),
    ('e0000000-0000-4000-8000-00000000000e', 'other@test.invalid');
insert into public.profiles (id, full_name) values
    ('a0000000-0000-4000-8000-00000000000a', 'Asha'), ('c0000000-0000-4000-8000-00000000000c', 'Kamal'),
    ('d0000000-0000-4000-8000-00000000000d', 'Dipu')
on conflict (id) do update set full_name = excluded.full_name;
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create temp table t (name text primary key, v jsonb);
grant all on t to authenticated, service_role;
create temp table k (name text primary key, id uuid);
grant all on k to authenticated, service_role;

insert into public.institution_modules (institution_id, module_key, enabled) values ('11111111-1111-4111-8111-111111111111', 'ai', true);
with s as (insert into public.ai_provider_status (institution_id, provider, test_state, last_ok_at)
    values ('11111111-1111-4111-8111-111111111111', 'claude', 'ok', now()) returning id)
insert into private.ai_keys select id, 'sk-ant-api03-ABCDEFGHIJKLMNOPQRSTUVWXYZabcd' from s;

-- Kamal works the lead; Dipu presses Admitted
set local role authenticated;
select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000097"}', '{}'));
select public.log_call((select id from k where name = 'l1'), 'connected', 'Father asked about fee, call 01300000199', 300);
reset role;
select is((select count(*)::int from public.admission_credits), 0, 'Nothing is queued before the admission');
select set_config('app.lead_system_write', 'on', true);
update public.leads set admitted_at = now(), admitted_by = 'd0000000-0000-4000-8000-00000000000d', student_ref = 'S-1'
where id = (select id from k where name = 'l1');
select set_config('app.lead_system_write', 'off', true);
select is((select queue_kind || ':' || (due_at > now() + interval '4 minutes')::text from public.admission_credits),
    'auto:true', 'Admitted queues the credit a few minutes later');

set local role service_role;
select is(jsonb_array_length(public.ai_credit_claim(3)), 0, 'Not claimed before it is due');
reset role;
update public.admission_credits set due_at = now();
set local role service_role;
insert into t values ('claim', public.ai_credit_claim(3));
select is((select jsonb_array_length(v) from t where name = 'claim'), 1, 'Claimed once due');
select ok((select (v -> 0 -> 'input')::text !~ '0130000|Rahim|Kamal|Dipu' from t where name = 'claim'),
    'The input has no phone numbers or names');
select is((select v -> 0 #>> '{input,brought_by}' from t where name = 'claim'), 'P1', 'People are codes (who brought the lead)');
select is((select (v -> 0 -> 'people' ->> (v -> 0 #>> '{input,pressed_admitted}')) from t where name = 'claim'),
    'd0000000-0000-4000-8000-00000000000d', '... and the codes map back to people (who pressed Admitted)');
select ok((select jsonb_array_length(v -> 0 #> '{input,events}') > 0 and jsonb_array_length(v -> 0 #> '{input,per_person}') > 0
           from t where name = 'claim'), 'The story and the per-person numbers are given');
select is((select status from public.admission_credits), 'working', 'Claimed → working');

-- bad answers
select throws_ok($$ select public.ai_credit_save((select id from k where name = 'l1'), 'claude',
    '[{"user_id": "c0000000-0000-4000-8000-00000000000c", "share": 60, "reason": "x"},
      {"user_id": "d0000000-0000-4000-8000-00000000000d", "share": 30, "reason": "y"}]', 'Calls', 'high', 'm') $$,
    '22023', null, 'Shares that do not add up to 100 are refused');
select throws_ok($$ select public.ai_credit_save((select id from k where name = 'l1'), 'claude',
    '[{"user_id": "e0000000-0000-4000-8000-00000000000e", "share": 100, "reason": "x"}]', 'Calls', 'high', 'm') $$,
    '22023', null, 'Shares go only to people of the institution');

select public.ai_credit_save((select id from k where name = 'l1'), 'claude',
    '[{"user_id": "c0000000-0000-4000-8000-00000000000c", "share": 70, "reason": "Talked the father through the fee"},
      {"user_id": "d0000000-0000-4000-8000-00000000000d", "share": 30, "reason": "Closed the admission"}]',
    'The long fee call', 'high', 'claude-sonnet-5-5');
reset role;
select is((select string_agg(method || ':' || round(share * 100)::text, ',' order by share desc) from public.admission_shares),
    'ai:70,ai:30', 'The answer becomes the admission shares (method ai)');
select is((select status || ':' || confidence from public.admission_credits), 'done:high', 'Done, with the confidence');

-- who sees: an admin yes, a counsellor only when the setting lets them
set local role authenticated;
select pg_temp.as_user('a');
insert into t values ('get', public.ai_credit_get((select id from k where name = 'l1')));
select is((select (v ->> 'decisive') || ':' || (v -> 'answers' -> 0 -> 'shares' -> 0 ->> 'name') from t where name = 'get'),
    'The long fee call:Kamal', 'The admin sees the decisive factor and the shares with names');
select pg_temp.as_user('c');
select throws_ok($$ select public.ai_credit_get((select id from k where name = 'l1')) $$, '42501', null,
    'A counsellor does not see it by default');
reset role;
insert into public.app_settings (institution_id, key, value) values ('11111111-1111-4111-8111-111111111111', 'ai_credit',
    '{"enabled": true, "view": {"all": false, "roles": ["counsellor"], "people": []}}');
set local role authenticated;
select pg_temp.as_user('c');
select ok(public.can_see_contribution(), '... but does once their role is allowed');

-- set by hand → a later AI answer keeps them; work out again drops them
select pg_temp.as_user('a');
select public.contrib_set_manual((select id from k where name = 'l1'),
    '[{"user_id": "c0000000-0000-4000-8000-00000000000c", "percent": 100, "reason": "All Kamal"}]');
reset role;
set local role service_role;
select public.ai_credit_save((select id from k where name = 'l1'), 'claude',
    '[{"user_id": "d0000000-0000-4000-8000-00000000000d", "share": 100, "reason": "x"}]', 'X', 'low', 'm');
reset role;
select is((select string_agg(method, ',') from public.admission_shares), 'manual', 'Shares set by hand are kept');
set local role authenticated;
select pg_temp.as_user('a');
select public.ai_credit_redo((select id from k where name = 'l1'));
reset role;
select is((select count(*)::int from public.admission_shares where method = 'manual') || ':' ||
          (select status || ':' || queue_kind from public.admission_credits), '0:pending:redo',
    'Work out again drops the hand-set shares and queues the AI now');

select * from finish();
rollback;
