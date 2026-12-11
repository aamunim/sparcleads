-- Rollback of 20261213000100_institution_settings.sql: drops the new functions; no data changed.
drop function if exists public.branch_set_active(uuid, boolean);
drop function if exists public.branch_save(uuid, text, text);
drop function if exists public.branches_list();
drop function if exists public.institution_profile_save(jsonb);
drop function if exists public.institution_profile();
