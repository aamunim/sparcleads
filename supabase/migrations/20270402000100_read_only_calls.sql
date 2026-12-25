-- Two faults found while the documentation's pictures were taken (D391).

-- 1. These four lock or add a row on their way (the lead's row, its contact), so they are not STABLE.
-- The API runs a STABLE function in a read-only transaction, and there they failed with 25006.
alter function public.consent_get(text, text) volatile;
alter function public.handover_detail(uuid) volatile;
alter function public.lead_payment_links(uuid) volatile;
alter function public.template_context(uuid) volatile;

-- 2. A template of the whole institution has no owner: "mine" is false then, not null.
create or replace function private.template_row(t public.message_templates)
returns jsonb
language sql
stable
set search_path = ''
as $$
    select jsonb_build_object('id', t.id, 'name', t.name, 'body', t.body, 'lang', t.lang, 'channels', to_jsonb(t.channels),
        'category', t.category, 'course_ids', to_jsonb(t.course_ids), 'is_shared', t.is_shared,
        'mine', coalesce(t.owner_id = auth.uid(), false),
        'sort_order', t.sort_order, 'is_active', t.is_active, 'use_count', t.use_count, 'version', t.version, 'subject', t.subject)
$$;
