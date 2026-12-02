-- Rollback for 20261202002000_import_export.sql
drop function if exists public.import_leads(uuid, text, jsonb, jsonb, integer), public.import_history(), public.undo_import(uuid),
    public.export_count(jsonb), public.export_leads(jsonb, integer, integer), public.log_export(integer, jsonb, text[], text),
    private.import_find(uuid, text, text, text), private.export_ids(jsonb);
drop table if exists public.export_logs, public.import_batches;
drop index if exists public.leads_import_batch_idx;
