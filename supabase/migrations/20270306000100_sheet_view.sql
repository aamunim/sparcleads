-- D336: a saved view of the Leads list decides which leads a Google Sheet gets (§2.31, §8.5; continues D306 and D326).

-- The filters of a leads view that the current person may use; null when it is gone or not theirs.
create function private.view_filters(p_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select v.filters - array['q', 'ids', 'ids_only', 'limit', 'offset', 'sort', 'group', 'recent', 'closed']
    from public.saved_filters v
    where v.id = p_id and v.institution_id = public.current_institution_id() and v.list_key = 'leads'
      and (v.owner_id = auth.uid() or (v.is_shared and (private.can_share_views() or v.role_keys is null
                                                        or public.current_role_key() = any (v.role_keys))))
$$;
revoke execute on function private.view_filters(uuid) from public, anon, authenticated;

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

create or replace function public.sheets_get()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.has_permission('settings.manage') then
        raise exception 'You don''t have permission to see this setting.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'email', (select email from private.sheets_account),
        'can_export', public.has_permission('leads.export'),
        'columns', to_jsonb(private.sheet_columns()),
        'links', (select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 'direction', k.direction, 'sheet_id', k.sheet_id, 'title', k.title,
                'tabs', k.tabs, 'tab', k.tab, 'headers', k.headers, 'fields', k.fields, 'course_id', k.course_id, 'source_id', k.source_id,
                'skip_old', k.skip_old, 'filters', k.filters, 'columns', k.columns, 'every', k.every, 'on', k.is_on,
                'working', k.todo is not null and k.next_at <= now() + interval '10 minutes', 'error', k.error, 'last_run_at', k.last_run_at,
                'last_count', k.last_count, 'waiting', k.waiting,
                'run_as', (select nullif(btrim(full_name), '') from public.profiles where id = k.run_as),
                'leads_7d', (select count(*) from public.lead_activity a where a.institution_id = inst and a.action = 'api'
                    and a.details ->> 'link' = k.id::text and a.created_at > now() - interval '7 days')) order by k.created_at), '[]')
            from private.sheet_links k where k.tenant_id = inst),
        -- the views this person may use, and the name of one another person chose
        'views', (select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'name', v.name) order by v.is_shared desc, v.sort_order, v.name), '[]')
            from public.saved_filters v where v.institution_id = inst and v.list_key = 'leads'
              and (private.view_filters(v.id) is not null
                   or v.id in (select (k.filters ->> 'view_id')::uuid from private.sheet_links k where k.tenant_id = inst))),
        'courses', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name), '[]')
            from public.courses where institution_id = inst and is_active),
        'sources', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name) order by sort_order), '[]')
            from public.lead_sources where institution_id = inst and is_active),
        'stages', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name) order by sort_order), '[]')
            from public.pipeline_stages where institution_id = inst and is_active));
end
$$;

create or replace function public.sheet_save(p_id uuid, p jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sheet_admin((select direction from private.sheet_links where id = p_id));
    k private.sheet_links;
    v_fields text[];
    v_columns text[];
    v_on boolean := coalesce((p ->> 'on')::boolean, false);
    v_tab text := p ->> 'tab';
    v_view uuid;
begin
    select * into k from private.sheet_links where id = p_id and tenant_id = inst for update;
    if k.id is null then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    if k.title is null then
        raise exception 'The sheet has not been opened yet.' using errcode = '22023';
    end if;
    if k.direction = 'in' then
        if v_tab is not null and v_tab is distinct from k.tab then
            if not v_tab = any (k.tabs) then
                raise exception 'Not found.' using errcode = 'P0002';
            end if;
            -- another tab has other columns: read them first
            update private.sheet_links set tab = v_tab, headers = '{}', fields = '{}', is_on = false, skip_old = true, todo = 'open',
                next_at = now(), tries = 0, error = null where id = k.id;
            delete from private.sheet_rows where link_id = k.id;
            perform private.sheets_kick(true);
            return;
        end if;
        select array_agg(x order by n) into v_fields from jsonb_array_elements_text(coalesce(p -> 'fields', to_jsonb(k.fields))) with ordinality e(x, n);
        if cardinality(v_fields) is distinct from cardinality(k.headers) or exists (select 1 from unnest(v_fields) x where x not in
                ('name', 'phone', 'alt_phone', 'email', 'area', 'guardian_name', 'guardian_phone', 'course', 'note', 'skip')) then
            raise exception 'Unknown field.' using errcode = '22023';
        end if;
        if v_on and not 'phone' = any (v_fields) then
            raise exception 'Choose the column with the phone number.' using errcode = '22023';
        end if;
        if (p ->> 'course_id') is not null and not exists (select 1 from public.courses where id = (p ->> 'course_id')::uuid and institution_id = inst)
            or (p ->> 'source_id') is not null and not exists (select 1 from public.lead_sources where id = (p ->> 'source_id')::uuid and institution_id = inst) then
            raise exception 'Not found.' using errcode = 'P0002';
        end if;
        update private.sheet_links set fields = v_fields, course_id = (p ->> 'course_id')::uuid, source_id = (p ->> 'source_id')::uuid,
            -- "also the rows that are there now" can be chosen until the first run
            skip_old = case when last_run_at is null then not coalesce((p ->> 'take_old')::boolean, false) else skip_old end,
            is_on = v_on, next_at = now(), tries = 0, error = null, run_as = auth.uid() where id = k.id;
    else
        select array_agg(c order by array_position(private.sheet_columns(), c)) into v_columns
        from (select distinct c from jsonb_array_elements_text(coalesce(p -> 'columns', '[]')) c where c = any (private.sheet_columns())) x;
        if v_columns is null then
            raise exception 'Choose at least one column.' using errcode = '22023';
        end if;
        if coalesce(p ->> 'every', 'day') not in ('hour', 'day') then
            raise exception 'Unknown value.' using errcode = '22023';
        end if;
        -- an older app does not know views: what it sends keeps the view, unless a stage or a source was picked
        v_view := case when p #> '{filters,view_id}' is not null then (p #>> '{filters,view_id}')::uuid
            when coalesce(p #>> '{filters,stage_id}', p #>> '{filters,source_id}') is null then (k.filters ->> 'view_id')::uuid end;
        if v_view is not null and private.view_filters(v_view) is null then
            raise exception 'The list view is gone, or no longer shared with you. Choose another.' using errcode = 'P0002';
        end if;
        update private.sheet_links set columns = v_columns, every = coalesce(p ->> 'every', 'day'),
            filters = case when v_view is not null then jsonb_build_object('view_id', v_view) else
                jsonb_strip_nulls(jsonb_build_object('stage_id', (p #>> '{filters,stage_id}')::uuid, 'source_id', (p #>> '{filters,source_id}')::uuid)) end,
            -- from now on it shows what the person who saved it may see
            is_on = v_on, run_as = auth.uid(), next_at = now(), tries = 0, error = null where id = k.id;
    end if;
    perform private.audit(inst, 'sheet.changed', 'sheet', k.id::text, null, p);
    if v_on then
        perform private.sheets_kick(true);
    end if;
end
$$;
