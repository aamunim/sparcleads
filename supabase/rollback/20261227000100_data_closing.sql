-- Rollback of 20261227000100_data_closing.sql: removes the screen call.
drop function if exists public.institution_lifecycle();
