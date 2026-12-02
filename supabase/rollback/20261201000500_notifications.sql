-- Rollback for 20261201000500_notifications.sql
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('push-dispatch');
        perform cron.unschedule('push-requeue');
    end if;
exception when others then
    null;
end
$$;
drop function if exists public.set_my_muted_notifications(text[]), public.send_test_push(),
    public.forget_my_device(text), public.push_check_in(text, text, boolean, text, text, integer, text, text),
    public.push_ack(uuid), public.mark_notifications_read(uuid[]), public.my_unread_counts(),
    public.my_notifications(timestamptz, integer), public.push_report(jsonb), public.push_claim_batch(integer);
drop function if exists private.push_requeue_stuck(), private.push_dispatch(),
    private.notify(uuid, uuid, text, text, text, jsonb, text, boolean), private.quiet_until(uuid, timestamptz),
    private.setting(uuid, text);
drop table if exists public.push_devices, public.push_tokens, public.notification_prefs, public.notifications,
    public.notification_kinds;
delete from public.app_settings where key in ('notifications', 'quiet_hours');
delete from public.setting_definitions where key in ('notifications', 'quiet_hours');
