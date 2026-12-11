-- Rollback of 20261214000100_fields_blocks.sql: drops the new functions; no data changed.
drop function if exists public.blocks_list();
drop function if exists public.fields_reorder(text, uuid[]);
drop function if exists public.fields_list(text);
