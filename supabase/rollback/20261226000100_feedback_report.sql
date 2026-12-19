-- Rollback of 20261226000100_feedback_report.sql: removes the report call.
drop function if exists public.feedback_report(date, date, uuid);
