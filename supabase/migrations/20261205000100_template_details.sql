-- 5-A: templates fill the admission details that Stage 3 added (batch, fee list and fee numbers of the admission,
-- papers missing, student ID, section), and the template report (§5.1 7.3, 7.6). D178–D179.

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
    batch record;
    neg public.lead_negotiations;
    fee_course uuid;
    fee_items jsonb;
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
    -- the admitted course first, else the course in the pipeline, else the first one asked about
    fee_course := coalesce(l.admitted_course_id, l.pipeline_course_id, l.course_ids[1]);
    select c.name, c.name_bn into course from public.courses c
    where c.id = fee_course and c.institution_id = inst;
    select b.name, b.start_date into batch from public.batches b where b.id = l.admitted_batch_id and b.institution_id = inst;
    -- the fee list: a locked negotiation's lines, else the course's own fee lines (admission-time money only)
    select * into neg from public.lead_negotiations n
    where n.lead_id = l.id and n.course_id = fee_course and n.status = 'locked';
    if neg.id is not null and jsonb_typeof(neg.list_items) = 'array' then
        fee_items := (select coalesce(jsonb_agg(jsonb_build_object('name', e ->> 'name', 'amount', (e ->> 'amount')::numeric)), '[]')
                      from jsonb_array_elements(neg.list_items) e);
    else
        fee_items := (select coalesce(jsonb_agg(jsonb_build_object('name', f.name, 'amount', f.amount) order by f.sort_order, f.name), '[]')
                      from public.course_fees f where f.course_id = fee_course and f.institution_id = inst and f.is_active);
    end if;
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
            'time_zone', (select i.time_zone from public.institutions i where i.id = inst),
            'batch', batch.name,
            'batch_start', batch.start_date,
            'fee_items', fee_items,
            'full_fee', l.fee_full,
            'discount', l.fee_discount,
            'final_fee', l.fee_final,
            'paid', case when l.fee_paid > 0 then l.fee_paid end,
            'fee_due', case when l.admitted_at is not null and l.cancelled_at is null then l.fee_due end,
            'papers_missing', (select coalesce(jsonb_agg(coalesce(nullif(p.name_bn, ''), p.name) order by p.sort_order, p.name), '[]')
                from public.admission_papers p
                where p.institution_id = inst and p.is_active and p.is_required
                  and (cardinality(p.course_ids) = 0 or p.course_ids && private.paper_courses(l.id, null))
                  and not exists (select 1 from public.lead_papers lp where lp.lead_id = l.id and lp.paper_id = p.id)),
            'papers_missing_en', (select coalesce(jsonb_agg(p.name order by p.sort_order, p.name), '[]')
                from public.admission_papers p
                where p.institution_id = inst and p.is_active and p.is_required
                  and (cardinality(p.course_ids) = 0 or p.course_ids && private.paper_courses(l.id, null))
                  and not exists (select 1 from public.lead_papers lp where lp.lead_id = l.id and lp.paper_id = p.id)),
            'student_id', case when l.cancelled_at is null then l.student_ref end,
            'section', (select s.name from public.batch_sections s where s.id = l.admitted_section_id)),
        'consent', jsonb_build_object('whatsapp', gate_wa, 'sms', gate_sms));
end
$$;

-- The template report (§5.1 7.6): sends with a template, and in the 7 days after each send whether the lead
-- answered (a connected call or a message from them), moved stage or was admitted. Same people as the WhatsApp report.
create or replace function public.template_report(p_from date, p_to date, p_user uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text;
    people uuid[];
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    perform private.check_period(p_from, p_to);
    tz := private.inst_tz(inst);
    people := private.report_people(inst);
    if p_user is not null then
        if not p_user = any (people) then
            raise exception 'You can see only your own report.' using errcode = '42501';
        end if;
        people := array[p_user];
    end if;
    return (
        with s as (
            select c.id, c.lead_id, c.user_id, c.template_id, c.channel, c.called_at,
                coalesce(c.notes, '') like '%(edited)%' as edited
            from public.call_logs c
            where c.institution_id = inst and c.template_id is not null and c.deleted_at is null and c.user_id = any (people)
              and c.called_at >= (p_from::timestamp at time zone tz) and c.called_at < ((p_to + 1)::timestamp at time zone tz)
        ), o as (
            select s.*,
                exists (select 1 from public.call_logs r where r.lead_id = s.lead_id and r.deleted_at is null
                        and r.called_at > s.called_at and r.called_at < s.called_at + interval '7 days'
                        and (r.direction = 'incoming' or (r.outcome = 'connected' and r.media <> 'message'))) as replied,
                exists (select 1 from public.lead_stage_history h where h.lead_id = s.lead_id
                        and h.changed_at > s.called_at and h.changed_at < s.called_at + interval '7 days') as moved,
                exists (select 1 from public.leads l where l.id = s.lead_id and l.admitted_at > s.called_at
                        and l.admitted_at < s.called_at + interval '7 days' and l.cancelled_at is null) as admitted
            from s
        )
        select jsonb_build_object(
            'totals', jsonb_build_object(
                'sent', count(*),
                'whatsapp', count(*) filter (where channel = 'whatsapp'),
                'sms', count(*) filter (where channel = 'sms'),
                'leads', count(distinct lead_id),
                'edited', count(*) filter (where edited),
                'replied', count(distinct lead_id) filter (where replied),
                'moved', count(distinct lead_id) filter (where moved),
                'admitted', count(distinct lead_id) filter (where admitted)),
            'templates', coalesce((
                select jsonb_agg(jsonb_build_object('template_id', t.id, 'name', t.name, 'personal', not t.is_shared,
                        'sent', x.sent, 'leads', x.leads, 'edited', x.edited, 'replied', x.replied, 'moved', x.moved,
                        'admitted', x.admitted) order by x.sent desc, t.name)
                from (select template_id, count(*) as sent, count(distinct lead_id) as leads, count(*) filter (where edited) as edited,
                             count(distinct lead_id) filter (where replied) as replied, count(distinct lead_id) filter (where moved) as moved,
                             count(distinct lead_id) filter (where admitted) as admitted
                      from o group by template_id) x
                join public.message_templates t on t.id = x.template_id), '[]'),
            'people', coalesce((
                select jsonb_agg(jsonb_build_object('user_id', p.user_id, 'full_name', private.person_name(p.user_id), 'sent', p.sent,
                        'top', (select t.name from o o2 join public.message_templates t on t.id = o2.template_id
                                where o2.user_id = p.user_id group by t.name order by count(*) desc, t.name limit 1))
                        order by p.sent desc)
                from (select user_id, count(*) as sent from o group by user_id) p), '[]'),
            'unused', coalesce((
                select jsonb_agg(jsonb_build_object('template_id', t.id, 'name', t.name) order by t.name)
                from public.message_templates t
                where t.institution_id = inst and t.is_active and t.is_shared
                  and not exists (select 1 from o where o.template_id = t.id)), '[]'))
        from o
    );
end
$$;

revoke all on function public.template_report(date, date, uuid) from public, anon;
grant execute on function public.template_report(date, date, uuid) to authenticated;
