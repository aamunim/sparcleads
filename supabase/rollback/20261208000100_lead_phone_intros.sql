-- Rollback for 20261208000100_lead_phone_intros.sql.

drop function if exists public.leads_by_numbers(text[]);

create or replace function private.lead_writable_columns()
returns text[]
language sql
immutable
set search_path = ''
as $$
    select array['name', 'phone', 'alt_phone', 'extra_phones', 'whatsapp_number', 'whatsapp_username', 'email', 'area',
        'workplace', 'guardian_name', 'guardian_phone', 'guardian_relation', 'preferred_language', 'lead_type_id', 'source_id',
        'campaign_id', 'referred_by', 'rating', 'custom', 'notes', 'stage_id', 'pipeline_course_id', 'assigned_to',
        'assignment_method', 'branch_id']
$$;

alter table public.leads
    drop column if exists phone_intro,
    drop column if exists alt_phone_intro,
    drop column if exists guardian_phone_intro;
