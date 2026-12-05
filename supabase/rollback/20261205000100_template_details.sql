-- Rollback for 20261205000100_template_details.sql: template_context goes back to its 20261202002400 body.
drop function if exists public.template_report(date, date, uuid);
create or replace function public.template_context(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    cfg jsonb;
    ins jsonb;
    me public.profiles;
    inst_name text;
    pt uuid;
    gate_wa jsonb := '{"allow": true}';
    gate_sms jsonb := '{"allow": true}';
    course record;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    select * into l from public.leads x where x.id = p_lead_id and x.institution_id = inst and x.deleted_at is null
        and x.merged_into is null
        and public.lead_visible(inst, x.assigned_to, x.created_by, x.course_ids, x.deleted_at, x.merged_into, x.banked_at);
    if l.id is null then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    cfg := private.setting(inst, 'message_templates');
    ins := coalesce(cfg -> 'institute', '{}');
    select * into me from public.profiles where id = auth.uid();
    select coalesce(nullif(btrim(i.name), ''), '') into inst_name from public.institutions i where i.id = inst;
    select c.name, c.name_bn into course from public.courses c
    where c.id = coalesce(l.pipeline_course_id, l.course_ids[1]) and c.institution_id = inst;
    if l.phone is not null then
        pt := private.contact_point(inst, 'phone', l.phone, false);
        if pt is not null then
            gate_wa := private.can_message(inst, pt, 'whatsapp', 'transactional', now());
            gate_sms := private.can_message(inst, pt, 'sms', 'transactional', now());
        end if;
    end if;
    return jsonb_build_object(
        'lead', jsonb_build_object('id', l.id, 'name', l.name, 'phone', l.phone, 'whatsapp_number', l.whatsapp_number,
            'whatsapp_username', l.whatsapp_username),
        'values', jsonb_build_object(
            'name', l.name,
            'first_name', split_part(btrim(l.name), ' ', 1),
            'course', course.name,
            'course_bn', coalesce(course.name_bn, course.name),
            'visit_at', (select v.planned_at from public.lead_visits v where v.lead_id = l.id and v.status = 'planned'
                         order by v.planned_at limit 1),
            'next_call_at', l.next_follow_up_at,
            'my_name', coalesce(nullif(btrim(me.full_name), ''), ''),
            'my_phone', coalesce(me.whatsapp_number, ''),
            'institute', coalesce(nullif(btrim(ins ->> 'name'), ''), inst_name),
            'address', coalesce(ins ->> 'address', ''),
            'map_link', coalesce(ins ->> 'map_link', ''),
            'office_phone', coalesce(ins ->> 'phone', ''),
            'time_zone', (select i.time_zone from public.institutions i where i.id = inst)),
        'consent', jsonb_build_object('whatsapp', gate_wa, 'sms', gate_sms));
end
$$;
