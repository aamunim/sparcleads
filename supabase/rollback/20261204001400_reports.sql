-- Rollback of 20261204001400_reports.sql
drop function if exists public.dashboard_trend(date, date, uuid);
drop function if exists public.call_heatmap(date, date, uuid);
drop function if exists public.lead_report(date, date, uuid, uuid);
drop function if exists public.home_summary();
drop function if exists public.reports_cfg();
drop function if exists public.reports_team_view();
drop function if exists public.can_see_reports();
delete from public.app_settings where key = 'reports';
delete from public.setting_definitions where key = 'reports';
