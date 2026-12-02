-- Rollback for 20261202002700_office_calendar.sql
drop function if exists public.holiday_delete(uuid), public.holiday_save(uuid, jsonb), public.office_calendar(date, date),
    private.is_working_day(uuid, date);
drop table if exists public.holidays;
delete from public.app_settings where key = 'office_calendar';
delete from public.setting_definitions where key = 'office_calendar';
