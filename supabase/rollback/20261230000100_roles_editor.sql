-- Rollback for 20261230000100_roles_editor.sql. Roles saved meanwhile stay.
drop function if exists public.roles_overview();
drop function if exists public.save_role(text, text, text, text, text, text[]);
drop function if exists public.delete_role(text);
drop function if exists private.role_key_for(uuid, text);
