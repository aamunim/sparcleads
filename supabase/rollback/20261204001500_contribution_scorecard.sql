-- Rollback for 20261204001500_contribution_scorecard.sql
do $$ begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('weekly-scorecard');
    end if;
end $$;
drop function if exists public.scorecard(date), private.scorecard_tick(), private.scorecard_for(uuid, uuid, date),
    private.scorecard_people(uuid, uuid), private.score_week(uuid, uuid, date), private.week_start(date);
drop function if exists public.contrib_set_manual(uuid, jsonb), public.contrib_person(uuid, date, date), public.contrib_student(uuid),
    public.contrib_students(date, date, uuid, text, uuid), public.contrib_summary(date, date, uuid), private.contrib_check(date, date),
    private.contrib_rows(uuid, date, date, uuid), private.contrib_shares(uuid), private.contrib_work(uuid), public.can_see_contribution();
drop table if exists public.admission_shares;
