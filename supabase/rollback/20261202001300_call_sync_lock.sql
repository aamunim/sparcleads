-- Rollback for 20261202001300_call_sync_lock.sql
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('held-calls-cleanup');
        perform cron.unschedule('call-lock-clean');
    end if;
end
$$;
drop trigger if exists leads_claim_held_calls on public.leads;
drop function if exists public.active_call_locks(uuid[]), public.end_call_lock(uuid), public.start_call_lock(uuid, text, boolean),
    public.log_double_call(uuid, text, integer, text), public.recent_contact(uuid), public.report_sync_status(text, jsonb),
    public.my_lead_directory(uuid[]), public.sync_phone_calls(text, jsonb), public.can_sync_calls();
drop table if exists public.call_locks, public.call_sync_devices, public.held_calls;
drop function if exists private.call_lock_clean(), private.call_lock_can_override(uuid), private.held_calls_cleanup(),
    private.claim_held_calls(), private.phone_outcome(text, integer, integer), private.can_user_sync_calls(uuid, uuid);
delete from public.app_settings where key in ('double_call', 'call_lock');
delete from public.setting_definitions where key in ('double_call', 'call_lock');
