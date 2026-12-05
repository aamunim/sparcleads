-- The AI foundation (§7.1 6.1, 7-A): keys, provider readiness, the worker's claim, the ledger and the budget.
begin;
create extension if not exists pgtap with schema extensions;
select plan(18);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create temp table t (name text primary key, v jsonb);
grant all on t to authenticated, service_role;

set local role authenticated;
select pg_temp.as_user('c');
select throws_ok($$ select public.ai_get() $$, '42501', null, 'A counsellor cannot open Settings → AI');
select pg_temp.as_user('a');
select is(public.ai_get() #>> '{claude,state}', 'module_off', 'Until the AI module is on, Claude is not ready');
select throws_ok($$ select public.ai_key_set('claude', 'not-a-key-1234567890') $$, '22023', null, 'A key that does not look like a Claude key is refused');
insert into t values ('c', public.ai_key_set('claude', 'sk-ant-api03-ABCDEFGHIJKLMNOPQRSTUVWXYZabcd'));
select is((select v ->> 'key_hint' from t where name = 'c'), 'sk-ant-…abcd', 'Only a hint of the key is shown');
select is((select v ->> 'test_state' from t where name = 'c'), 'pending', 'Saving a key asks for a test');
select ok(public.ai_get()::text not like '%ABCDEFGHIJ%', 'The key itself never comes back to the app');

reset role;
insert into public.institution_modules (institution_id, module_key, enabled) values ('11111111-1111-4111-8111-111111111111', 'ai', true);
set local role service_role;
insert into t values ('claim', public.ai_worker_tests_claim(10));
select is((select v -> 0 ->> 'key' from t where name = 'claim'), 'sk-ant-api03-ABCDEFGHIJKLMNOPQRSTUVWXYZabcd', 'The worker gets the key to test');
select is((select jsonb_array_length(public.ai_worker_tests_claim(10))), 0, '... and a claimed test is not handed out twice');
select public.ai_worker_test_done('11111111-1111-4111-8111-111111111111', 'claude', true);
reset role;
select ok(private.ai_provider_ready('11111111-1111-4111-8111-111111111111', 'claude'), 'After a good test Claude is ready');
select is(private.ai_feature_plan('11111111-1111-4111-8111-111111111111', 'gemini_then_claude') -> 'providers', '["claude"]'::jsonb,
    'Gemini without a key is left out of the plan');

-- Gemini: the test lists the models; the best one is used when none was chosen
with s as (insert into public.ai_provider_status (institution_id, provider, test_state)
    values ('11111111-1111-4111-8111-111111111111', 'gemini', 'working') returning id)
insert into private.ai_keys select id, 'AIzaSyABCDEFGHIJKLMNOPQRSTUVWXYZ01' from s;
insert into public.app_settings (institution_id, key, value) values ('11111111-1111-4111-8111-111111111111', 'ai',
    '{"providers": {"claude": {"on": true}, "gemini": {"on": true, "model": "gemini-1.5-flash"}}, "monthly_budget": 1}');
select public.ai_worker_test_done('11111111-1111-4111-8111-111111111111', 'gemini', true, null, null, '["gemini-3.0-flash", "gemini-2.5-flash"]');
select is(private.ai_gemini_model('11111111-1111-4111-8111-111111111111'), 'gemini-3.0-flash', 'A chosen model the key cannot use is replaced by the best one');
select is(private.ai_feature_plan('11111111-1111-4111-8111-111111111111', 'gemini_then_claude') -> 'providers', '["gemini", "claude"]'::jsonb,
    'Gemini first, Claude when Gemini fails');
select ok((private.ai_feature_plan('11111111-1111-4111-8111-111111111111', 'gemini_then_claude') ->> 'free')::boolean, '... which counts as free');

-- the ledger and the budget ($1 this month)
select public.ai_worker_usage('11111111-1111-4111-8111-111111111111', 'chance', 'claude', 'claude-sonnet-5-5', 400000, 20000, 0, 0);
select public.ai_worker_usage('11111111-1111-4111-8111-111111111111', 'chance', 'claude', 'claude-sonnet-5-5', 100000, 10000, 0, 0);
select is(private.ai_month_spent('11111111-1111-4111-8111-111111111111'), 1.3::numeric, 'Spending is added up per call ($1.30)');
select ok(not private.ai_budget_ok('11111111-1111-4111-8111-111111111111'), '... which is over the $1 budget');

-- problems
select public.ai_worker_problem('11111111-1111-4111-8111-111111111111', 'gemini', 'quota', 'Quota used', 15);
select is(private.ai_provider_state('11111111-1111-4111-8111-111111111111', 'gemini'), 'resting', 'A Gemini quota hit rests it');
select public.ai_worker_problem('11111111-1111-4111-8111-111111111111', 'claude', 'key_refused', 'invalid x-api-key');
select ok(not private.ai_provider_ready('11111111-1111-4111-8111-111111111111', 'claude'), 'A refused key stops Claude');
set local role authenticated;
select pg_temp.as_user('a');
select public.ai_key_remove('claude');
select is(public.ai_get() #>> '{claude,state}', 'no_key', 'Removing the key clears it');

select * from finish();
rollback;
