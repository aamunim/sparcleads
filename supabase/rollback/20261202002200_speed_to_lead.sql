-- Rollback for 20261202002200_speed_to_lead.sql
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('speed-to-lead');
    end if;
end
$$;
drop function if exists private.speed_to_lead_tick(), private.speed_waiting(uuid, interval, text);
drop table if exists public.lead_speed_alerts;
delete from public.app_settings where key = 'speed_to_lead';
delete from public.setting_definitions where key = 'speed_to_lead';
