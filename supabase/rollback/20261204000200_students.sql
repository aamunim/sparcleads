-- Rollback for 20261204000200_students.sql
drop function if exists public.students_summary(uuid), public.students_list(jsonb), public.can_see_students();
delete from public.app_settings where key = 'students';
delete from public.setting_definitions where key = 'students';
