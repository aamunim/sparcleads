-- Rollback of 20270110000100_export_own_fields.sql: the lead export without own fields.

drop function public.export_own_columns();
drop function public.export_leads(jsonb, integer, integer, boolean);
drop function private.field_text(public.custom_field_defs, jsonb);
drop function private.export_own_defs(uuid);

create or replace function public.export_leads(p_filters jsonb default '{}', p_offset integer default 0, p_limit integer default 1000)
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
            l.score, l.notes) order by o.n)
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


revoke execute on function public.export_leads(jsonb, integer, integer) from public, anon;
grant execute on function public.export_leads(jsonb, integer, integer) to authenticated;
