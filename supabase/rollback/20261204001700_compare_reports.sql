-- Rollback for 20261204001700_compare_reports.sql
drop function if exists public.saved_report_delete(uuid), public.saved_report_save(uuid, text, jsonb, boolean), public.saved_reports_list(),
    public.compare_drilldown(uuid, text, date, date, integer), public.compare_report(jsonb), public.compare_money(),
    public.compare_can(uuid), public.can_compare();
drop function if exists private.compare_sel(uuid, jsonb), private.working_days(uuid, date, date), private.compare_pick(jsonb, text[]),
    private.compare_numbers(uuid, uuid, timestamptz, timestamptz, text), private.compare_metrics();
drop table if exists public.saved_reports;
drop trigger if exists roles_compare_default on public.roles;
drop function if exists private.roles_compare_default();
update public.roles set permissions = array(select p from unnest(permissions) p
    where p not in ('reports.compare', 'reports.compare_all_people', 'reports.financial', 'reports.share'));
delete from public.permissions where key in ('reports.compare', 'reports.compare_all_people', 'reports.financial', 'reports.share');
