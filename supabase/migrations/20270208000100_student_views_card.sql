-- Saved views and card design for the Students list (D309, §2.31).
-- Views stay in saved_filters, with the list they are for; a call without a list is about leads, as older apps send.

alter table public.saved_filters
    add column if not exists list_key text not null default 'leads' check (list_key in ('leads', 'students'));
alter table public.saved_filters drop constraint if exists saved_filters_sort_check;
alter table public.saved_filters add constraint saved_filters_sort_check check (sort is null
    or (list_key = 'leads' and sort in ('next_call', 'newest', 'oldest', 'name', 'not_contacted_longest',
        'recently_contacted', 'score', 'ai_chance', 'ai_call_first', 'ai_rising', 'ai_falling', 'ai_lowest'))
    or (list_key = 'students' and sort in ('newest', 'oldest', 'name', 'student_ref', 'next_call', 'papers', 'fee_due')));

drop function public.saved_filter_save(uuid, text, jsonb, boolean, text[], text, text);
create function public.saved_filter_save(p_id uuid, p_name text, p_filters jsonb, p_shared boolean default false,
    p_roles text[] default null, p_sort text default null, p_group text default null,
    p_list text default 'leads')
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    f public.saved_filters;
    v_id uuid;
    roles text[] := case when p_shared and cardinality(p_roles) > 0 then p_roles end;
begin
    if not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    if p_shared and not private.can_share_views() then
        raise exception 'You can''t share a view with others.' using errcode = '42501';
    end if;
    if roles is not null and exists (select 1 from unnest(roles) k
            where not exists (select 1 from public.roles r where r.institution_id = inst and r.key = k)) then
        raise exception 'Unknown role.' using errcode = '22023';
    end if;
    if p_id is not null then
        select * into f from public.saved_filters where id = p_id and institution_id = inst;
        if f.id is null or (f.owner_id <> auth.uid() and not (f.is_shared and private.can_share_views())) then
            raise exception 'This view no longer exists.' using errcode = 'P0002';
        end if;
    end if;
    if f.id is not null and f.list_key <> p_list then
        raise exception 'This view belongs to another list.' using errcode = '22023';
    end if;
    -- 50 of your own, and 50 shared ones for the institution
    if p_shared and (f.id is null or not f.is_shared)
       and (select count(*) from public.saved_filters where institution_id = inst and is_shared) >= 50 then
        raise exception 'At most 50 shared views.' using errcode = '54000';
    end if;
    if not p_shared and (f.id is null or f.is_shared)
       and (select count(*) from public.saved_filters
            where institution_id = inst and owner_id = coalesce(f.owner_id, auth.uid()) and not is_shared) >= 50 then
        raise exception 'At most 50 views of your own.' using errcode = '54000';
    end if;
    p_filters := p_filters - array['sort'];
    if p_id is null then
        insert into public.saved_filters (institution_id, owner_id, name, filters, is_shared, role_keys, sort, group_by, list_key)
        values (inst, auth.uid(), btrim(p_name), p_filters, p_shared, roles, p_sort, p_group, p_list) returning id into v_id;
        return v_id;
    end if;
    update public.saved_filters set name = btrim(p_name), filters = p_filters, is_shared = p_shared, role_keys = roles,
        sort = p_sort, group_by = p_group where id = p_id;
    return p_id;
end
$$;
revoke execute on function public.saved_filter_save(uuid, text, jsonb, boolean, text[], text, text, text) from public, anon;
grant execute on function public.saved_filter_save(uuid, text, jsonb, boolean, text[], text, text, text) to authenticated;

drop function public.list_views();
create function public.list_views(p_list text default 'leads')
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    manage boolean;
    mine text := public.current_role_key();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    manage := private.can_share_views();
    return jsonb_build_object(
        'can_share', manage,
        'views', coalesce((
            select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'filters', f.filters, 'sort', f.sort, 'group_by', f.group_by,
                    'is_shared', f.is_shared, 'role_keys', f.role_keys, 'owner_id', f.owner_id,
                    'chip', f.role_keys is null or mine = any (f.role_keys),
                    'can_edit', f.owner_id = auth.uid() or (f.is_shared and manage))
                order by f.is_shared desc, f.sort_order, f.name)
            from public.saved_filters f
            where f.institution_id = inst and f.list_key = p_list
              and (f.owner_id = auth.uid() or (f.is_shared and (manage or f.role_keys is null or mine = any (f.role_keys))))
        ), '[]'::jsonb),
        'roles', case when manage then coalesce((
            select jsonb_agg(jsonb_build_object('key', r.key, 'name_en', r.name_en, 'name_bn', r.name_bn) order by r.rank desc)
            from public.roles r where r.institution_id = inst), '[]'::jsonb) else '[]'::jsonb end);
end
$$;
revoke execute on function public.list_views(text) from public, anon;
grant execute on function public.list_views(text) to authenticated;

-- Settings → Lead filters names the shared views of the leads list only
create or replace function public.lead_filter_settings()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    cur public.app_settings;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    select * into cur from public.app_settings where institution_id = inst and key = 'lead_filters';
    return jsonb_build_object(
        'value', private.lead_filters_norm(coalesce(cur.value,
            (select default_value from public.setting_definitions where key = 'lead_filters'))),
        'version', coalesce(cur.version, 0),
        'can_edit', public.has_permission('settings.manage'),
        'shared', coalesce((
            select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'owner', p.full_name,
                'created_at', f.created_at) order by f.sort_order, f.name)
            from public.saved_filters f
            left join public.profiles p on p.id = f.owner_id
            where f.institution_id = inst and f.is_shared and f.list_key = 'leads'), '[]'::jsonb));
end
$$;

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('student_card_design',
     '{"type": "object", "additionalProperties": false, "required": ["facts", "marks", "actions"], "properties": {
        "facts": {"type": "array", "maxItems": 4, "uniqueItems": true, "items": {"type": "string",
            "enum": ["course", "batch", "section", "admitted", "phone", "assigned_to", "guardian", "next_call"]}},
        "marks": {"type": "array", "maxItems": 4, "uniqueItems": true, "items": {"type": "string",
            "enum": ["steps", "fee_due", "papers", "student_ref"]}},
        "actions": {"type": "array", "maxItems": 2, "uniqueItems": true, "items": {"type": "string",
            "enum": ["call", "whatsapp"]}}}}',
     '{"facts": ["course", "batch", "section", "admitted"], "marks": ["steps", "fee_due", "papers", "student_ref"], "actions": []}',
     'Student card design: up to 4 facts under the name, which marks show, and up to 2 buttons.',
     'settings.manage');

-- the card can also show the guardian and open WhatsApp
create or replace function public.students_list(p jsonb default '{}')
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    q text := public.search_clean(p ->> 'q');
    digits text;
    chip text := coalesce(p ->> 'chip', 'all');
    srt text := coalesce(p ->> 'sort', 'newest');
    v_course uuid := nullif(p ->> 'course_id', '')::uuid;
    v_batch uuid := nullif(p ->> 'batch_id', '')::uuid;
    v_year uuid := nullif(p ->> 'year_id', '')::uuid;
    lim integer := least(greatest(coalesce((p ->> 'limit')::int, 30), 1), 100);
    off integer := greatest(coalesce((p ->> 'offset')::int, 0), 0);
    month_start timestamptz := date_trunc('month', now() at time zone tz) at time zone tz;
    rows jsonb;
    total integer;
begin
    if not public.can_see_students() then
        raise exception 'You can''t see the Students tab.' using errcode = '42501';
    end if;
    digits := case when q is null then '' else regexp_replace(regexp_replace(q, '[^0-9]', '', 'g'), '^(00)?880', '0') end;
    with s as (
        select l.*
        from public.leads l
        where l.institution_id = inst and l.admitted_at is not null and l.deleted_at is null and l.merged_into is null
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
          and (v_course is null or l.admitted_course_id = v_course)
          and (v_batch is null or l.admitted_batch_id = v_batch)
          and (v_year is null or l.academic_year_id = v_year)
          and (chip <> 'mine' or l.assigned_to = auth.uid())
          and (chip <> 'new_month' or l.admitted_at >= month_start)
          and (chip <> 'papers_missing' or private.papers_missing(l.id) > 0)
          and (chip <> 'fee_due' or coalesce(l.fee_due, 0) > 0)
          and (chip <> 'fee_paid' or l.fee_due = 0)
          and (chip <> 'steps_ready' or l.wf_next_ready)
          and (chip <> 'not_confirmed' or l.wf_next is not null)
          and (chip <> 'confirmed' or l.wf_confirmed_at is not null)
          and (chip <> 'no_section' or (l.admitted_section_id is null
               and exists (select 1 from public.batch_sections x where x.batch_id = l.admitted_batch_id and x.is_active)))
          and (q is null or l.name ilike '%' || q || '%' or l.student_ref ilike '%' || q || '%'
               or l.guardian_name ilike '%' || q || '%'
               or (length(digits) >= 3 and (l.phone like '%' || digits || '%' or l.alt_phone like '%' || digits || '%'
                   or l.guardian_phone like '%' || digits || '%')))
    ), n as (
        select s.*, count(*) over () as total_n,
            row_number() over (order by
                case when srt = 'oldest' then s.admitted_at end asc,
                case when srt = 'name' then lower(s.name) end asc,
                case when srt = 'student_ref' then lower(s.student_ref) end asc nulls last,
                case when srt = 'next_call' then s.next_follow_up_at end asc nulls last,
                case when srt = 'papers' then private.papers_missing(s.id) end desc,
                case when srt = 'fee_due' then s.fee_due end desc nulls last,
                s.admitted_at desc, s.id) as rn
        from s
    )
    select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'name', n.name, 'phone', n.phone,
                'student_ref', n.student_ref, 'admitted_at', n.admitted_at,
                'course', c.name, 'course_bn', c.name_bn, 'batch', b.name, 'section', sec.name,
                'assigned_to', n.assigned_to, 'assigned_name', pr.full_name, 'rating', n.rating,
                'next_follow_up_at', n.next_follow_up_at,
                'guardian', coalesce(n.guardian_name, n.guardian_phone),
                'whatsapp_number', n.whatsapp_number, 'whatsapp_username', n.whatsapp_username, 'papers_missing', private.papers_missing(n.id),
                'fee_due', n.fee_due, 'fee_paid', n.fee_paid, 'fee_status', n.fee_status,
                'wf_next', n.wf_next, 'wf_next_ready', n.wf_next_ready, 'confirmed_at', n.wf_confirmed_at,
                'starred', exists (select 1 from public.lead_stars st where st.lead_id = n.id and st.user_id = auth.uid()))
            order by n.rn), '[]'),
        max(n.total_n)::int
    into rows, total
    from n
    left join public.courses c on c.id = n.admitted_course_id
    left join public.batches b on b.id = n.admitted_batch_id
    left join public.batch_sections sec on sec.id = n.admitted_section_id
    left join public.profiles pr on pr.id = n.assigned_to
    where n.rn > off and n.rn <= off + lim;
    -- The step names, so the app can label "Mark … on all ready" (workflow_bulk).
    return jsonb_build_object('rows', rows, 'total', coalesce(total, 0), 'offset', off, 'limit', lim,
        'steps', coalesce((select jsonb_agg(jsonb_build_object('key', x ->> 'key', 'label', x ->> 'label', 'label_bn', x ->> 'label_bn',
                    'icon', x ->> 'icon'))
                from jsonb_array_elements(private.wf_steps(inst)) x), '[]'));
end
$$;
