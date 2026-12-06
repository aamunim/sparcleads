-- Rollback of 20261206000300_plans_flags_support.sql: plans, limits, flags and support grants go. Modules made not
-- allowed by a plan stay as they are (set plan_allowed back by hand if needed).
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('plan-limits');
    end if;
exception when others then
    null;
end
$$;
drop trigger if exists memberships_plan_guard on public.memberships;
drop trigger if exists leads_plan_guard on public.leads;
drop trigger if exists branches_plan_guard on public.branches;
drop function if exists public.plan_status();
drop function if exists public.platform_plans();
drop function if exists public.platform_plan_save(text, text, text, boolean, numeric, numeric, jsonb, text[]);
drop function if exists public.platform_set_plan(uuid, text, text, text, timestamptz);
drop function if exists public.platform_institution_usage(uuid);
drop function if exists public.my_feature_flags();
drop function if exists public.platform_flags();
drop function if exists public.platform_flag_save(text, text, text, integer, boolean, text);
drop function if exists public.platform_flag_target(text, uuid, boolean, text);
drop function if exists public.platform_support_request(uuid, text, text, text, integer, uuid);
drop function if exists public.support_grants_list();
drop function if exists public.support_grant_answer(uuid, boolean);
drop function if exists public.support_grant_end(uuid);
drop function if exists public.support_banner();
drop function if exists public.platform_support_config(uuid);
drop function if exists public.platform_support_fix(uuid, text, jsonb, text);
drop function if exists private.support_grant_require(uuid, text);
drop function if exists private.support_grant_json(public.support_grants);
drop function if exists private.support_grant_state(public.support_grants);
drop function if exists private.flags_for(uuid);
drop function if exists private.flag_on(uuid, public.feature_flags);
drop function if exists private.plan_limits_tick();
drop function if exists private.plan_guard_trigger();
drop function if exists private.plan_check(uuid, text, integer);
drop function if exists private.plan_meters_of(uuid);
drop function if exists private.plan_limit(uuid, text);
drop function if exists private.plan_usage(uuid, text);
drop function if exists private.plan_meters();
drop table if exists public.support_grants;
drop table if exists public.feature_flag_targets;
drop table if exists public.feature_flags;
drop table if exists public.plan_limit_notices;
drop table if exists public.subscriptions;
drop table if exists public.plan_versions;
drop table if exists public.plans;
delete from public.notifications where kind in ('plan_limit', 'support_access');
delete from public.notification_kinds where key in ('plan_limit', 'support_access');
