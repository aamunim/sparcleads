-- Rollback of 20261206000500_console_screens.sql: the dashboard, announcements, the audit list and the admins screens go.
-- The platform audit itself and platform_admins stay.
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('announcements-push');
    end if;
exception when others then
    null;
end
$$;
drop function if exists public.platform_dashboard(integer);
drop function if exists public.my_announcements(text);
drop function if exists public.announcement_dismiss(uuid);
drop function if exists public.platform_announcement_audience(jsonb);
drop function if exists public.platform_announcements();
drop function if exists public.platform_announcement_save(uuid, jsonb);
drop function if exists public.platform_announcement_end(uuid);
drop function if exists public.platform_audit_list(uuid, text, uuid, date, date, bigint, integer);
drop function if exists public.platform_admins_list();
drop function if exists public.platform_admin_set(text, text, text);
drop function if exists public.platform_admin_remove(uuid);
drop function if exists private.announcements_tick();
drop function if exists private.announcement_json(public.announcements);
drop function if exists private.announcement_for(jsonb, uuid, text);
drop function if exists private.version_below(text, text);
drop table if exists public.announcement_reads;
drop table if exists public.announcements;
delete from public.notifications where kind = 'announcement';
delete from public.notification_kinds where key = 'announcement';
