-- Rollback of D356: the change log goes back to one line for each lead (activity_feed never left).
drop function if exists public.activity_groups(date, date, uuid, text[], text, timestamptz, bigint);
