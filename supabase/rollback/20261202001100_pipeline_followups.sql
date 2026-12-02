-- Rollback for 20261202001100_pipeline_followups.sql
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('follow-up-reminders');
    end if;
end
$$;
drop trigger if exists leads_2_guard_pipeline on public.leads;
drop trigger if exists leads_8_stage_history on public.leads;
drop function if exists public.lead_pipeline(uuid), public.set_pipeline_course(uuid, uuid), public.reopen_lead(uuid, uuid, text),
    public.bulk_mark_lost(uuid[], uuid, text), public.mark_lost(uuid, uuid, text, timestamptz),
    public.bulk_move_lead_stage(uuid[], uuid, text, timestamptz), public.move_lead_stage(uuid, uuid, text, timestamptz),
    public.due_follow_ups(text, integer, integer), public.cancel_follow_up(uuid), public.schedule_follow_up(uuid, timestamptz, text),
    public.can_use_board();
drop table if exists public.lead_stage_history, public.follow_ups;
drop function if exists private.ten_am_in(uuid, integer), private.pipeline_lead(uuid), private.stage_of_kind(uuid, text),
    private.leads_guard_pipeline(), private.leads_stage_history(), private.follow_up_tick(),
    private.schedule_follow_up(uuid, uuid, timestamptz, text, text, uuid), private.follow_ups_after();
update public.leads set next_follow_up_at = null where next_follow_up_at is not null;
delete from public.app_settings where key in ('board', 'follow_up_reminders');
delete from public.setting_definitions where key in ('board', 'follow_up_reminders');
