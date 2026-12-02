-- Rollback for 20261202001200_calls.sql
drop function if exists public.lead_calls(uuid), public.restore_deleted(bigint), public.delete_call_note(uuid, text),
    public.delete_call_log(uuid, text), public.add_call_note(uuid, text),
    public.save_phone_call(uuid, text, text, integer, timestamptz, text, text, text, text),
    public.log_call(uuid, text, text, integer, timestamptz, text, text, text, text, text, text);
drop table if exists public.call_logs;
drop function if exists private.can_delete_entry(uuid, timestamptz), private.call_lead(uuid), private.refresh_last_contacted(uuid),
    private.after_call_logged(), private.call_logs_guard();
update public.notification_kinds set module_key = 'missed_calls' where key = 'missed_call';
delete from public.app_settings where key = 'call_sync';
delete from public.setting_definitions where key = 'call_sync';
