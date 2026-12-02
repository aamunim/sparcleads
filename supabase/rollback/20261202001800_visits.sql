-- Rollback for 20261202001800_visits.sql
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('visit-reminders');
    end if;
end
$$;
drop function if exists public.plan_visit(uuid, timestamptz, text), public.finish_visit(uuid, text, text, timestamptz),
    public.cancel_visit(uuid), public.lead_visits_of(uuid), public.today_visits(),
    private.visit_reminders_tick(), private.visits_on(uuid), private.visit_lead(uuid);
drop table if exists public.lead_visits;
drop function if exists private.lead_visits_after();
alter table public.leads drop column if exists visit_status, drop column if exists visit_at;
delete from public.app_settings where key = 'campus_visit';
delete from public.setting_definitions where key = 'campus_visit';
