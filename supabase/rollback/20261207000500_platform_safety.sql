-- Rollback for 20261207000500_platform_safety.sql.

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('platform-stats');
    end if;
exception when others then
    null;
end
$$;

drop function if exists public.platform_revenue(integer);
drop function if exists private.platform_stats_tick();
drop function if exists private.platform_stats_day(date);
drop table if exists public.platform_daily_stats;

drop function if exists public.platform_break_glass_status();
drop function if exists public.platform_break_glass(uuid, text, text);
drop function if exists public.platform_break_glass_set(boolean, text);
alter table public.support_grants drop column if exists break_glass;

drop function if exists public.platform_delete_requests();
drop function if exists public.platform_delete_decide(uuid, boolean, text);
drop function if exists public.platform_delete_request(uuid, text, text);
drop function if exists private.delete_request_json(public.platform_delete_requests);
drop table if exists public.platform_delete_requests;

delete from public.platform_config where key = 'break_glass_enabled';
delete from public.permissions where key = 'platform.break_glass';
