-- Rollback for 20261202002300_trash_changes.sql
drop function if exists public.deleted_leads(text, integer), public.restore_leads(uuid[]),
    public.activity_feed(date, date, uuid, text[], text, timestamptz, bigint), public.activity_counts(date, date, uuid, text),
    public.change_log_people(), private.change_kind(text), private.change_log_can(uuid);
drop index if exists public.lead_activity_feed_idx;
delete from public.app_settings where key = 'change_log';
delete from public.setting_definitions where key = 'change_log';
