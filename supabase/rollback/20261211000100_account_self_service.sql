-- Rollback for 20261211000100_account_self_service.sql. Deleted accounts stay deleted (their profile rows
-- keep the "Deleted user" name); only the column that marks them goes.

drop function if exists public.delete_my_account(text, text);
drop function if exists public.check_my_password(text);
drop function if exists private.password_ok(uuid, text);
drop function if exists public.mfa_turned_off();
drop function if exists public.password_changed(boolean);
drop function if exists public.my_profile();
drop function if exists public.update_my_profile(text, text, text);
alter table public.profiles drop column if exists deleted_at;
