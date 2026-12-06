-- A short intro line for each of a lead's numbers (D224): who the person on that number is,
-- e.g. "Principal of Badda College". Plain text, at most 200 characters, written with the lead.

alter table public.leads
    add column if not exists phone_intro text,
    add column if not exists alt_phone_intro text,
    add column if not exists guardian_phone_intro text;

alter table public.leads
    add constraint leads_phone_intro_len check (char_length(phone_intro) <= 200),
    add constraint leads_alt_phone_intro_len check (char_length(alt_phone_intro) <= 200),
    add constraint leads_guardian_phone_intro_len check (char_length(guardian_phone_intro) <= 200);

create or replace function private.lead_writable_columns()
returns text[]
language sql
immutable
set search_path = ''
as $$
    select array['name', 'phone', 'alt_phone', 'extra_phones', 'whatsapp_number', 'whatsapp_username', 'email', 'area',
        'workplace', 'guardian_name', 'guardian_phone', 'guardian_relation', 'preferred_language', 'lead_type_id', 'source_id',
        'campaign_id', 'referred_by', 'rating', 'custom', 'notes', 'stage_id', 'pipeline_course_id', 'assigned_to',
        'assignment_method', 'branch_id', 'phone_intro', 'alt_phone_intro', 'guardian_phone_intro']
$$;

-- Which of these numbers already belong to a lead I can see (the "Import numbers" screen, D224):
-- at most 1000 numbers; answers [{phone, lead_id, name}] for the matches only.
create or replace function public.leads_by_numbers(p_phones text[])
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Not signed in to an institution.' using errcode = '42501';
    end if;
    if coalesce(array_length(p_phones, 1), 0) > 1000 then
        raise exception 'At most 1000 numbers at a time.' using errcode = '22023';
    end if;
    return coalesce((
        with n as (
            select distinct p.phone, private.sha256_hex(p.phone) as h
            from (select public.normalize_bd_phone(x) as phone from unnest(coalesce(p_phones, '{}')) x) p
            where p.phone is not null
        )
        select jsonb_agg(jsonb_build_object('phone', m.phone, 'lead_id', m.id, 'name', m.name) order by m.phone)
        from (
            select distinct on (n.phone) n.phone, l.id, l.name
            from n join public.leads l on l.institution_id = inst
                and (l.phone_hash = n.h or l.alt_phone_hash = n.h or n.h = any (l.extra_phone_hashes))
            where public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
            order by n.phone, l.updated_at desc
        ) m
    ), '[]'::jsonb);
end
$$;

revoke execute on function public.leads_by_numbers(text[]) from public, anon;
grant execute on function public.leads_by_numbers(text[]) to authenticated;
