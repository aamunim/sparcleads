-- Rollback of 20261216000100_rules_sla.sql: stops the no-contact job and drops the new public functions.
-- The scoring helper, the working-hours speed check and the extra setting keys stay: with
-- "working_hours_only" off (the default) speed to lead works as before, and the no_contact setting is unused.
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('no-contact');
    end if;
exception when others then
    null;
end
$$;
drop function if exists public.score_settings();
drop function if exists public.score_preview(jsonb);
drop function if exists public.no_contact_counts();
