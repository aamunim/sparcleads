-- Undo 20270402000100_read_only_calls.
alter function public.consent_get(text, text) stable;
alter function public.handover_detail(uuid) stable;
alter function public.lead_payment_links(uuid) stable;
alter function public.template_context(uuid) stable;

create or replace function private.template_row(t public.message_templates)
returns jsonb
language sql
stable
set search_path = ''
as $$
    select jsonb_build_object('id', t.id, 'name', t.name, 'body', t.body, 'lang', t.lang, 'channels', to_jsonb(t.channels),
        'category', t.category, 'course_ids', to_jsonb(t.course_ids), 'is_shared', t.is_shared, 'mine', t.owner_id = auth.uid(),
        'sort_order', t.sort_order, 'is_active', t.is_active, 'use_count', t.use_count, 'version', t.version, 'subject', t.subject)
$$;
