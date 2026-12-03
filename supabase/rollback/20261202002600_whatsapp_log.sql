-- Rollback for 20261202002600_whatsapp_log.sql
drop function if exists public.whatsapp_report(date, date, uuid), public.whatsapp_log(date, date, text, timestamptz),
    private.report_people(uuid);
