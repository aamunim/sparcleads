-- Rollback of 20261217000100_automation_rules.sql: stops the rule jobs, removes the event triggers, the
-- functions and the rule tables. Rule SMS batches stay in the SMS history (their rule link is dropped).
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('rules-tick');
        perform cron.unschedule('rules-scan');
        perform cron.unschedule('rules-cleanup');
    end if;
exception when others then
    null;
end
$$;
drop trigger if exists leads_rules_insert on public.leads;
drop trigger if exists leads_rules_update on public.leads;
drop trigger if exists call_logs_rules on public.call_logs;
drop trigger if exists lead_visits_rules on public.lead_visits;
drop trigger if exists fee_payments_rules on public.fee_payments;
drop trigger if exists referrals_rules on public.referrals;
drop function if exists public.rules_list();
drop function if exists public.rule_options();
drop function if exists public.rule_get(uuid);
drop function if exists public.rule_save(uuid, jsonb, integer);
drop function if exists public.rule_set_status(uuid, boolean);
drop function if exists public.rule_delete(uuid);
drop function if exists public.rule_test(jsonb, uuid);
drop function if exists public.rule_runs(uuid, text);
drop function if exists private.rule_tick();
drop function if exists private.rule_run(public.rule_queue);
drop function if exists private.rule_auto_pause(public.rules, text);
drop function if exists private.rule_do(public.rules, uuid, jsonb, boolean);
drop function if exists private.rule_json(public.rules);
drop function if exists private.rule_scan();
drop function if exists private.rule_cleanup();
drop function if exists private.rule_emit(uuid, uuid, text, jsonb, text);
drop function if exists private.rules_on_lead();
drop function if exists private.rules_on_call();
drop function if exists private.rules_on_visit();
drop function if exists private.rules_on_payment();
drop function if exists private.rules_on_referral();
alter table public.sms_batches drop column if exists rule_id;
drop table if exists public.rule_runs;
drop table if exists public.rule_queue;
drop table if exists public.rule_versions;
drop table if exists public.rules;
