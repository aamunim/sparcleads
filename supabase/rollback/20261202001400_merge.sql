-- Rollback for 20261202001400_merge.sql
drop function if exists public.unmerge_lead(uuid), public.merge_leads(uuid, uuid[], jsonb), public.merge_preview(uuid, uuid[]),
    public.lead_duplicates_of(uuid), public.lead_duplicates_ignore(uuid[]), public.lead_duplicate_groups(integer);
drop function if exists private.merge_check(uuid, uuid[]), private.merge_fields(), private.refresh_next_call(uuid),
    private.lead_hashes(public.leads);
drop table if exists public.lead_merges, public.lead_duplicate_ignores;
-- "Add a number" goes back to its 2-A2 form
create or replace function public.add_lead_phone(p_lead_id uuid, p_phone text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    ph text := public.bd_mobile(p_phone);
begin
    if ph is null then
        raise exception 'Enter a valid Bangladesh mobile number (01XXXXXXXXX).' using errcode = '22023';
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = inst for update;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'This lead no longer exists.' using errcode = 'P0002';
    end if;
    if not public.can_write() then
        raise exception 'You can''t change this now.' using errcode = '42501';
    end if;
    if ph = l.phone or ph = l.alt_phone or ph = any (l.extra_phones) then
        return;
    end if;
    perform set_config('app.lead_system_write', 'on', true);
    update public.leads set extra_phones = extra_phones || ph where id = p_lead_id;
    perform set_config('app.lead_system_write', 'off', true);
end
$$;
