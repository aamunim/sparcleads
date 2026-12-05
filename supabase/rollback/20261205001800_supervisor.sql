-- Rollback of 20261205001800_supervisor.sql: the supervisor's findings, runs, functions, cron and setting go.
do $$
begin
    perform cron.unschedule('supervisor-tick');
exception when others then
    null;
end
$$;

drop function if exists public.supervisor_setting();
drop function if exists public.supervisor_findings_list(text, uuid, text, boolean);
drop function if exists public.supervisor_mark(uuid[], text, integer);
drop function if exists public.supervisor_check_now();
drop function if exists public.supervisor_tasks(uuid, integer);
drop function if exists public.supervisor_home();
drop function if exists public.supervisor_team();
drop function if exists public.supervisor_rule_stats(integer);
drop function if exists private.supervisor_tick();
drop function if exists private.supervisor_send_day_end(uuid);
drop function if exists private.supervisor_send_briefs(uuid);
drop function if exists private.sup_answer_hour(uuid, text);
drop function if exists private.sup_finding_json(public.supervisor_findings);
drop function if exists private.sup_require();
drop function if exists private.supervisor_run(uuid, boolean);
drop function if exists private.sup_candidates(uuid, boolean);
drop function if exists private.sup_open_lead(public.leads);

drop table if exists public.supervisor_runs;
drop table if exists public.supervisor_findings;

drop function if exists public.sup_can_see(uuid);
drop function if exists public.sup_is_manager();
drop function if exists public.sup_is_admin();
drop function if exists private.sup_on(uuid);
drop function if exists private.supervisor_setting(uuid);
drop function if exists private.sup_bool(jsonb, boolean);
drop function if exists private.sup_clamp(jsonb, numeric, numeric, numeric);
drop function if exists private.sup_rule_defs();

delete from public.app_settings where key = 'supervisor';
delete from public.setting_definitions where key = 'supervisor';
