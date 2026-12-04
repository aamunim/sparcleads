-- Rollback for 20261204001300_team_activity.sql
drop function if exists public.user_activity_detail(uuid, date, date), public.leads_added(date, date),
    public.team_lost(date, date, integer), public.team_activity(date, date), public.report_app_time(jsonb),
    public.can_see_activity(uuid);
drop function if exists private.idle_now(uuid, uuid), private.person_numbers(uuid, uuid, timestamptz, timestamptz),
    private.check_period(date, date), private.inst_tz(uuid), private.sees_team(), private.activity_cfg(uuid);
drop table if exists public.app_sessions;
delete from public.app_settings where key = 'activity';
delete from public.setting_definitions where key = 'activity';
