-- Rollback of 20261224000100_applicant_feedback.sql: stops the feedback job, removes the trigger, the
-- calls, the requests table, the notice kind and the setting. Feedback SMS batches become "rule"
-- batches so the SMS history keeps them under the older audience list.
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('feedback-tick');
    end if;
exception when others then
    null;
end
$$;
drop trigger if exists lead_visits_feedback on public.lead_visits;
drop function if exists public.applicant_feedback_save(jsonb, integer);
drop function if exists public.applicant_feedback_settings();
drop function if exists public.public_feedback_submit(text, integer, text, boolean);
drop function if exists public.public_feedback_info(text);
drop function if exists private.feedback_by_token(text);
drop function if exists private.feedback_tick();
drop function if exists private.feedback_skip(uuid, text);
drop function if exists private.feedback_on_visit();
drop function if exists private.feedback_due(uuid, text, timestamptz);
drop table if exists public.applicant_feedback_requests;
alter table public.sms_batches drop constraint sms_batches_audience_check;
update public.sms_batches set audience = 'rule' where audience = 'feedback';
alter table public.sms_batches add constraint sms_batches_audience_check check (audience in ('leads', 'test', 'otp', 'rule'));
delete from public.notifications where kind = 'applicant_feedback';
delete from public.notification_kinds where key = 'applicant_feedback';
delete from public.app_settings where key = 'applicant_feedback';
delete from public.setting_definitions where key = 'applicant_feedback';
