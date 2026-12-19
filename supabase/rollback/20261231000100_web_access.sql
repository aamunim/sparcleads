-- Rollback for 20261231000100_web_access.sql.
drop function if exists public.web_access_info();
drop function if exists public.web_allowed();
delete from public.app_settings where key = 'web';
delete from public.setting_definitions where key = 'web';
