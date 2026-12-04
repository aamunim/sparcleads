-- Rollback for 20261204001600_credits.sql
do $$ begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('credit-tick');
        perform cron.unschedule('credit-level-tick');
    end if;
end $$;
drop function if exists public.leaderboard_hide(uuid, boolean), public.credit_adjust(uuid, integer, text), public.credit_status(),
    public.credit_breakdown(uuid, date, date), public.leaderboard(date, date);
drop function if exists private.credit_level_tick(), private.credit_tick(), private.credit_badges(uuid, uuid), private.credit_start(uuid),
    private.credit_level(uuid, integer), private.credit_streaks(uuid), private.credit_board(uuid, date, date), private.credit_days(uuid, date, date),
    private.credit_points(uuid, date, date, uuid), private.credit_events(uuid, date, date, uuid), private.credit_milestones(uuid),
    private.credit_rules(uuid), private.credits_on(uuid), private.credit_cfg(uuid);
drop table if exists public.credit_cache, public.credit_winners, public.credit_adjustments;
delete from public.app_settings where key = 'credits';
delete from public.setting_definitions where key = 'credits';
