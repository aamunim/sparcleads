-- Rollback for 20261205000900_compare_trend.sql
drop function if exists public.compare_trend(jsonb, text);
