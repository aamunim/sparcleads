-- D260: own fields in the lead CSV export. `export_leads` can add a column for each own field of the lead,
-- the student and the main guardian (`p_own`, off for older app versions); `export_own_columns` names them.
-- Values are written as text: choices by their English label, yes / no as Yes / No, many choices joined.
-- File, photo, signature, formula and reference fields are left out.

-- ---------------------------------------------------------------------------
-- The own fields an export carries, in column order
-- ---------------------------------------------------------------------------

create or replace function private.export_own_defs(p_institution_id uuid)
returns table (n bigint, entity text, key text, def public.custom_field_defs)
language sql
stable
security definer
set search_path = ''
as $$
    select row_number() over (order by case d.entity when 'lead' then 0 when 'student' then 1 else 2 end, d.sort, d.created_at, d.key),
           d.entity, d.key, d
    from public.custom_field_defs d
    where d.institution_id = p_institution_id and d.entity in ('lead', 'student', 'guardian') and d.archived_at is null
      and d.type not in ('file', 'photo', 'signature', 'formula', 'reference')
$$;

-- An own value as one text cell.
create or replace function private.field_text(p_def public.custom_field_defs, p_value jsonb)
returns text
language sql
stable
set search_path = ''
as $$
    select case
        when p_value is null or p_value = 'null'::jsonb then null
        when p_def.type = 'yes_no' then case p_value #>> '{}' when 'true' then 'Yes' when 'false' then 'No' end
        when jsonb_typeof(p_value) = 'array' then nullif((
            select string_agg(coalesce((select o ->> 'label_en' from jsonb_array_elements(coalesce(p_def.config -> 'options', '[]')) o
                                        where o ->> 'key' = x.v limit 1), x.v), ', ' order by x.n)
            from jsonb_array_elements_text(p_value) with ordinality as x(v, n)), '')
        when p_def.type = 'dropdown' then coalesce((select o ->> 'label_en' from jsonb_array_elements(coalesce(p_def.config -> 'options', '[]')) o
                                                    where o ->> 'key' = p_value #>> '{}' limit 1), p_value #>> '{}')
        when jsonb_typeof(p_value) = 'object' then p_value::text
        else nullif(p_value #>> '{}', '')
    end
$$;

-- The extra column headers, in English so the file imports back: "Label", "Student: Label", "Guardian: Label".
create or replace function public.export_own_columns()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_permission('leads.export') then
        raise exception 'Your role cannot export leads.' using errcode = '42501';
    end if;
    return coalesce((
        select jsonb_agg(jsonb_build_object('entity', d.entity, 'key', d.key,
            'header', case d.entity when 'student' then 'Student: ' when 'guardian' then 'Guardian: ' else '' end || (d.def).label_en,
            'header_bn', case d.entity when 'student' then 'শিক্ষার্থী: ' when 'guardian' then 'অভিভাবক: ' else '' end || (d.def).label_bn)
            order by d.n)
        from private.export_own_defs(public.current_institution_id()) d), '[]');
end
$$;

-- ---------------------------------------------------------------------------
-- The lead export, with the own fields when asked (replaces 20261202002000)
-- ---------------------------------------------------------------------------

drop function public.export_leads(jsonb, integer, integer);

create function public.export_leads(p_filters jsonb default '{}', p_offset integer default 0, p_limit integer default 1000,
    p_own boolean default false)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    fmt text := 'DD Mon YYYY, HH12:MI AM';
begin
    return coalesce((
        select jsonb_agg(jsonb_build_array(
            l.name, l.phone, l.whatsapp_number, l.whatsapp_username, l.alt_phone, l.email, l.area,
            l.guardian_name, l.guardian_phone, l.guardian_relation,
            (select string_agg(c.name, ', ' order by lc.added_at) from public.lead_courses lc join public.courses c on c.id = lc.course_id
             where lc.lead_id = l.id),
            st.name, l.rating, src.name, cmp.name, l.referred_by, lt.name,
            (select string_agg(t.name, ', ' order by t.name) from public.lead_tags x join public.tags t on t.id = x.tag_id where x.lead_id = l.id),
            (select nullif(btrim(full_name), '') from public.profiles where id = l.assigned_to),
            to_char(l.created_at at time zone tz, fmt),
            (select nullif(btrim(full_name), '') from public.profiles where id = l.created_by),
            to_char(l.next_follow_up_at at time zone tz, fmt),
            to_char(l.last_contacted_at at time zone tz, fmt),
            case l.visit_status when 'planned' then 'Planned · ' || to_char(l.visit_at at time zone tz, fmt)
                                when 'visited' then 'Visited' when 'missed' then 'Didn''t come' end,
            l.score, l.notes)
            -- the own fields (D260): lead, student, then the main guardian's, as export_own_columns lists them
            || case when p_own then coalesce((
                select jsonb_agg(to_jsonb(private.field_text(d.def, case d.entity
                        when 'lead' then l.custom -> d.key
                        when 'student' then l.student_custom -> d.key
                        else g.custom -> d.key end)) order by d.n)
                from private.export_own_defs(inst) d
                left join lateral (select x.custom from public.lead_guardians x where x.lead_id = l.id
                                   order by x.is_primary desc, x.sort_order, x.created_at limit 1) g on d.entity = 'guardian'),
                '[]') else '[]' end
            order by o.n)
        from (select e.id, e.n from private.export_ids(p_filters) with ordinality as e(id, n)
              order by e.n
              offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 1000), 1), 1000)) o
        join public.leads l on l.id = o.id
        join public.pipeline_stages st on st.id = l.stage_id
        left join public.lead_sources src on src.id = l.source_id
        left join public.campaigns cmp on cmp.id = l.campaign_id
        left join public.lead_types lt on lt.id = l.lead_type_id), '[]');
end
$$;


revoke all on function private.export_own_defs(uuid), private.field_text(public.custom_field_defs, jsonb)
    from public, anon, authenticated;
revoke execute on function public.export_leads(jsonb, integer, integer, boolean), public.export_own_columns() from public, anon;
grant execute on function public.export_leads(jsonb, integer, integer, boolean), public.export_own_columns() to authenticated;
