-- Undoes 20270321000100_drive_connect.sql. Files that are already in somebody's Drive stay there.
do $$
begin
    if to_regnamespace('cron') is not null then
        perform cron.unschedule('drive');
    end if;
end
$$;
drop function if exists public.drive_done(uuid, text, text, text, text, text), public.drive_claim(), public.drive_do(text),
    public.drive_connect_code(text), public.drive_connect_back(text, jsonb), public.drive_connect_open(text),
    public.drive_connect_start(), public.drive_get(), private.drive_broken(uuid), private.drive_admin(), private.drive_kick(boolean);
drop table if exists private.drives, private.drive_connect;
delete from public.notifications where kind = 'drive_disconnected';
delete from public.notification_kinds where key = 'drive_disconnected';
delete from public.app_settings where key = 'files';
delete from public.setting_definitions where key = 'files';
