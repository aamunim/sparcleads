-- Rollback of 20261205001500_ai_core.sql. Deletes the stored AI keys and the usage ledger.
do $$
begin
    perform cron.unschedule('ai-tick');
exception when others then
    null;
end
$$;

drop function if exists public.ai_get();
drop function if exists public.ai_key_set(text, text);
drop function if exists public.ai_key_remove(text);
drop function if exists public.ai_key_test(text);
drop function if exists public.ai_worker_tests_claim(integer);
drop function if exists public.ai_worker_test_done(uuid, text, boolean, text, text, jsonb);
drop function if exists public.ai_worker_problem(uuid, text, text, text, integer);
drop function if exists public.ai_worker_usage(uuid, text, text, text, bigint, bigint, bigint, bigint);
drop function if exists public.ai_mask(text);
drop function if exists private.ai_tick();
drop function if exists private.ai_kick(boolean);
drop function if exists private.ai_has_work();
drop function if exists private.ai_provider_json(uuid, text);
drop function if exists private.ai_feature_plan(uuid, text);
drop function if exists private.ai_provider_state(uuid, text);
drop function if exists private.ai_provider_ready(uuid, text);
drop function if exists private.ai_gemini_model(uuid);
drop function if exists private.ai_budget_ok(uuid);
drop function if exists private.ai_month_spent(uuid);
drop function if exists private.ai_model_cost(text, text, bigint, bigint, bigint, bigint);
drop function if exists private.ai_admin();
drop function if exists private.ai_cfg(uuid);
drop table if exists private.ai_keys;
drop table if exists public.ai_usage_daily;
drop table if exists public.ai_provider_status;
delete from public.app_settings where key = 'ai';
delete from public.setting_definitions where key = 'ai';
