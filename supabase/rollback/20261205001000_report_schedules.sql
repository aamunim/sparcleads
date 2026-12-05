-- Rollback for 20261205001000_report_schedules.sql
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('report-schedules');
    end if;
exception when others then
    null;
end
$$;
drop function if exists private.report_schedule_tick(), private.report_notice_body(jsonb, boolean),
    private.report_run_as(uuid, uuid, jsonb), private.report_period(text, date),
    public.report_schedule_delete(uuid), public.report_schedule_save(uuid, jsonb), public.report_schedules_list(uuid);
drop table if exists public.report_schedules;
delete from public.notifications where kind = 'report';
delete from public.notification_kinds where key = 'report';
