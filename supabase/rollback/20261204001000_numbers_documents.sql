-- Rollback for 20261204001000_numbers_documents.sql
drop trigger if exists fee_payments_void_doc on public.fee_payments;
drop function if exists public.verify_document(text), public.document_void(uuid), public.lead_documents(uuid),
    public.document_issue(text, uuid, uuid, text), public.document_template_save(text, text, jsonb),
    public.document_templates_list(), public.number_pattern_save(text, jsonb), public.number_preview(text, jsonb, uuid),
    public.number_patterns_list();
drop function if exists private.fee_payments_void_doc(), private.document_problem(jsonb), private.document_default(text, text),
    private.document_vars(), private.number_default(text), private.number_next(public.number_patterns, timestamptz, uuid, boolean, integer),
    private.number_reserved(public.number_patterns, bigint), private.number_used(uuid, text, text),
    private.number_scope(public.number_patterns, integer, uuid), private.number_format(text, integer, text, bigint),
    private.pattern_problem(text), private.luhn_digit(text);
drop table if exists public.issued_documents, public.document_templates, public.number_counters, public.number_patterns;
-- private.next_receipt returns to its 20261204000300_fees.sql version: re-run that function from that file after this rollback.
