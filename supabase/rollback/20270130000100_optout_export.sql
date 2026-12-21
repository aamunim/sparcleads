-- Rollback of 20270130000100_optout_export.sql: the export function did not exist before.

drop function if exists public.optouts_export(text);
