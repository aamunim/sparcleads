-- Rollback for 20270113000100_contacts_access.sql.
drop function if exists public.can_import_contacts();
delete from public.app_settings where key = 'contacts_import';
delete from public.setting_definitions where key = 'contacts_import';
