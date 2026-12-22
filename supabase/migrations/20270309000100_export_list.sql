-- Leads can be exported as the website's Leads page shows them: the same filters, the same rights (D347).
create or replace function private.export_ids(p_filters jsonb)
returns setof uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    f jsonb := coalesce(p_filters, '{}');
    v_view jsonb;
    v_ids uuid[];
begin
    if not public.has_permission('leads.export') then
        raise exception 'Your role cannot export leads.' using errcode = '42501';
    end if;
    if (f ->> 'from' is not null and f ->> 'from' !~ '^\d{4}-\d{2}-\d{2}$') or (f ->> 'to' is not null and f ->> 'to' !~ '^\d{4}-\d{2}-\d{2}$') then
        raise exception 'Dates must look like 2026-01-31.' using errcode = '22023';
    end if;
    -- the leads a saved view shows in the Leads list (D336). This runs with the server's rights, so the view must be one the
    -- person may use, an AI level counts only for people who may see it, and whose leads they are is checked below as always
    if f ->> 'view_id' is not null then
        v_view := private.view_filters((f ->> 'view_id')::uuid);
        if v_view is null then
            raise exception 'The list view is gone, or no longer shared with you. Choose another.' using errcode = 'P0002';
        end if;
    -- or what the Leads page of the website shows right now (D347), with the same three rules
    elsif jsonb_typeof(f -> 'list') = 'object' then
        v_view := (f -> 'list') - 'ids' - 'ids_only' - 'limit' - 'offset' - 'group' - 'recent' - 'sort';
    end if;
    if v_view is not null then
        if not public.ai_chance_can_view() then
            v_view := v_view - 'ai_levels';
        end if;
        v_ids := array(select (x #>> '{}')::uuid from jsonb_array_elements(
            public.leads_list(v_view || '{"ids_only": true, "limit": 20001}') -> 'ids') x);
    end if;
    return query
    select l.id from public.leads l
    where l.institution_id = inst and l.deleted_at is null and l.merged_into is null
      and (v_ids is null or l.id = any (v_ids))
      and (f ->> 'stage_id' is null or l.stage_id = (f ->> 'stage_id')::uuid)
      and (f ->> 'source_id' is null or l.source_id = (f ->> 'source_id')::uuid)
      and (f ->> 'assigned_to' is null or l.assigned_to = (f ->> 'assigned_to')::uuid)
      and (f ->> 'from' is null or l.created_at >= ((f ->> 'from')::date::timestamp at time zone tz))
      and (f ->> 'to' is null or l.created_at < (((f ->> 'to')::date + 1)::timestamp at time zone tz))
      and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
    order by l.created_at desc, l.id;
end
$$;
