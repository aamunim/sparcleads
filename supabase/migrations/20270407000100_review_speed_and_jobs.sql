-- D396: who may see a lead is worked out once per query, not once per lead.
-- lead_visible() asked for every lead who the person is, their role, session, two-step state, team, courses and
-- branches: about 2 ms each, so a list over a few thousand leads ran into the time limit.
create type private.lead_viewer as (
    inst uuid,
    uid uuid,
    sees_deleted boolean,
    settings boolean,
    everyone boolean,
    team uuid[],
    unassigned boolean,
    courses uuid[],   -- null: every course
    branches uuid[]   -- null: every branch
);

create or replace function private.lead_view(p_institution_id uuid) returns private.lead_viewer
language sql stable security definer set search_path = '' as $$
    select row(
        p_institution_id,
        auth.uid(),
        coalesce(public.has_permission('leads.delete'), false),
        coalesce(public.has_permission('settings.manage'), false),
        coalesce(public.has_permission('leads.view_all') or private.leads_shared(p_institution_id), false),
        case when public.has_permission('leads.view_team') then
            array(select m.user_id from public.memberships m
                  where m.institution_id = p_institution_id and m.team_lead_id = auth.uid())
        else array[]::uuid[] end,
        coalesce((private.assignment_policy(p_institution_id) ->> 'see_unassigned')::boolean, false),
        private.my_course_scope(p_institution_id),
        (select private.scope_branches(m.scope) from public.memberships m
         where m.institution_id = p_institution_id and m.user_id = auth.uid() and m.role_key <> 'owner')
    )::private.lead_viewer
$$;

-- the same rule as before, on facts that are already known; v always comes from private.lead_view()
create or replace function private.lead_sees(v private.lead_viewer, p_institution_id uuid, p_assigned_to uuid, p_created_by uuid,
    p_course_ids uuid[], p_deleted_at timestamptz, p_merged_into uuid, p_banked_at timestamptz, p_branch_id uuid) returns boolean
language plpgsql immutable set search_path = '' as $$
begin
    -- coalesce: an unassigned lead makes some tests null, and null must mean "no"
    return coalesce(p_institution_id = v.inst
       and (p_deleted_at is null or v.sees_deleted)
       and p_merged_into is null
       and (p_banked_at is null or v.settings)
       and (v.everyone
            or p_assigned_to = v.uid
            or p_assigned_to = any (v.team)
            or p_created_by = v.uid
            or (p_assigned_to is null and v.unassigned))
       and (v.courses is null
            or p_course_ids && v.courses
            or (cardinality(p_course_ids) = 0 and (v.settings or p_created_by = v.uid)))
       -- somebody who works in some branches: those, and leads with no branch (D385)
       and (p_branch_id is null or v.branches is null or p_branch_id = any (v.branches)), false);
end
$$;

create or replace function public.lead_visible(p_institution_id uuid, p_assigned_to uuid, p_created_by uuid, p_course_ids uuid[],
    p_deleted_at timestamptz, p_merged_into uuid, p_banked_at timestamptz, p_branch_id uuid) returns boolean
language sql stable security definer set search_path = '' as $$
    select private.lead_sees(private.lead_view(p_institution_id), p_institution_id, p_assigned_to, p_created_by, p_course_ids,
        p_deleted_at, p_merged_into, p_banked_at, p_branch_id)
$$;

-- the policies below run them as the signed-in person; the schema itself stays closed
revoke all on function private.lead_view(uuid) from public, anon;
revoke all on function private.lead_sees(private.lead_viewer, uuid, uuid, uuid, uuid[], timestamptz, uuid, timestamptz, uuid) from public, anon;
grant execute on function private.lead_view(uuid) to authenticated, service_role;
grant execute on function private.lead_sees(private.lead_viewer, uuid, uuid, uuid, uuid[], timestamptz, uuid, timestamptz, uuid) to authenticated, service_role;

-- the read policies ask once per query
alter policy leads_select on public.leads using (institution_id = (select public.current_institution_id())
    and (select public.is_active_member())
    and private.lead_sees((select private.lead_view((select public.current_institution_id()))),
        institution_id, assigned_to, created_by, course_ids, deleted_at, merged_into, banked_at, branch_id));
alter policy lead_negotiations_select on public.lead_negotiations using ((institution_id = ( SELECT public.current_institution_id() AS current_institution_id)) AND ( SELECT public.is_active_member() AS is_active_member) AND (EXISTS ( SELECT 1
   FROM public.leads l
  WHERE ((l.id = lead_negotiations.lead_id) AND private.lead_sees((select private.lead_view((select public.current_institution_id()))), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)))));
alter policy negotiation_events_select on public.negotiation_events using ((institution_id = ( SELECT public.current_institution_id() AS current_institution_id)) AND ( SELECT public.is_active_member() AS is_active_member) AND (EXISTS ( SELECT 1
   FROM public.leads l
  WHERE ((l.id = negotiation_events.lead_id) AND private.lead_sees((select private.lead_view((select public.current_institution_id()))), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)))));
alter policy fee_discounts_select on public.fee_discounts using ((institution_id = ( SELECT public.current_institution_id() AS current_institution_id)) AND ( SELECT public.is_active_member() AS is_active_member) AND (EXISTS ( SELECT 1
   FROM public.leads l
  WHERE ((l.id = fee_discounts.lead_id) AND private.lead_sees((select private.lead_view((select public.current_institution_id()))), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)))));
alter policy fee_payments_select on public.fee_payments using ((institution_id = ( SELECT public.current_institution_id() AS current_institution_id)) AND ( SELECT public.is_active_member() AS is_active_member) AND (EXISTS ( SELECT 1
   FROM public.leads l
  WHERE ((l.id = fee_payments.lead_id) AND private.lead_sees((select private.lead_view((select public.current_institution_id()))), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)))));
alter policy lead_external_ids_select on public.lead_external_ids using ((institution_id = ( SELECT public.current_institution_id() AS current_institution_id)) AND ( SELECT public.is_active_member() AS is_active_member) AND (EXISTS ( SELECT 1
   FROM public.leads l
  WHERE ((l.id = lead_external_ids.lead_id) AND private.lead_sees((select private.lead_view((select public.current_institution_id()))), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)))));
alter policy lead_workflow_steps_select on public.lead_workflow_steps using ((institution_id = ( SELECT public.current_institution_id() AS current_institution_id)) AND ( SELECT public.is_active_member() AS is_active_member) AND (EXISTS ( SELECT 1
   FROM public.leads l
  WHERE ((l.id = lead_workflow_steps.lead_id) AND private.lead_sees((select private.lead_view((select public.current_institution_id()))), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)))));
alter policy waitlist_entries_select on public.waitlist_entries using ((institution_id = ( SELECT public.current_institution_id() AS current_institution_id)) AND ( SELECT public.is_active_member() AS is_active_member) AND (EXISTS ( SELECT 1
   FROM public.leads l
  WHERE ((l.id = waitlist_entries.lead_id) AND private.lead_sees((select private.lead_view((select public.current_institution_id()))), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)))));
alter policy lead_guardians_select on public.lead_guardians using ((institution_id = ( SELECT public.current_institution_id() AS current_institution_id)) AND ( SELECT public.is_active_member() AS is_active_member) AND (EXISTS ( SELECT 1
   FROM public.leads l
  WHERE ((l.id = lead_guardians.lead_id) AND private.lead_sees((select private.lead_view((select public.current_institution_id()))), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)))));
alter policy lottery_entries_select on public.lottery_entries using ((institution_id = ( SELECT public.current_institution_id() AS current_institution_id)) AND ( SELECT public.is_active_member() AS is_active_member) AND (EXISTS ( SELECT 1
   FROM public.leads l
  WHERE ((l.id = lottery_entries.lead_id) AND private.lead_sees((select private.lead_view((select public.current_institution_id()))), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)))));
alter policy test_marks_select on public.test_marks using ((institution_id = ( SELECT public.current_institution_id() AS current_institution_id)) AND ( SELECT public.is_active_member() AS is_active_member) AND (EXISTS ( SELECT 1
   FROM public.leads l
  WHERE ((l.id = test_marks.lead_id) AND private.lead_sees((select private.lead_view((select public.current_institution_id()))), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)))));
alter policy external_applications_select on public.external_applications using ((institution_id = ( SELECT public.current_institution_id() AS current_institution_id)) AND ( SELECT public.is_active_member() AS is_active_member) AND (EXISTS ( SELECT 1
   FROM public.leads l
  WHERE ((l.id = external_applications.lead_id) AND private.lead_sees((select private.lead_view((select public.current_institution_id()))), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)))));
alter policy payment_links_select on public.payment_links using ((institution_id = ( SELECT public.current_institution_id() AS current_institution_id)) AND ( SELECT public.is_active_member() AS is_active_member) AND (EXISTS ( SELECT 1
   FROM public.leads l
  WHERE ((l.id = payment_links.lead_id) AND private.lead_sees((select private.lead_view((select public.current_institution_id()))), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)))));

-- lists, counts and reports
CREATE OR REPLACE FUNCTION public.activity_counts(p_from date, p_to date, p_user uuid DEFAULT NULL::uuid, p_q text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    q text := nullif(btrim(coalesce(p_q, '')), '');
begin
    if inst is null or not private.change_log_can(inst) then
        raise exception 'Only admins and Team Leads can see the change log. (Settings → Team activity)' using errcode = '42501';
    end if;
    return coalesce((select jsonb_object_agg(k, n) from (
        select private.change_kind(a.action) as k, count(*) as n
        from public.lead_activity a
        join public.leads l on l.id = a.lead_id
        where a.institution_id = inst
          and a.created_at >= (p_from::timestamp at time zone tz)
          and a.created_at < ((p_to + 1)::timestamp at time zone tz)
          and (p_user is null or a.user_id = p_user)
          and (q is null or l.name ilike '%' || q || '%' or a.details::text ilike '%' || q || '%')
          and l.merged_into is null and l.banked_at is null
          and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
        group by 1) c), '{}');
end
$function$;

CREATE OR REPLACE FUNCTION public.activity_feed(p_from date, p_to date, p_user uuid DEFAULT NULL::uuid, p_kinds text[] DEFAULT NULL::text[], p_q text DEFAULT NULL::text, p_before_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_before_id bigint DEFAULT NULL::bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    q text := nullif(btrim(coalesce(p_q, '')), '');
begin
    if inst is null or not private.change_log_can(inst) then
        raise exception 'Only admins and Team Leads can see the change log. (Settings → Team activity)' using errcode = '42501';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object(
            'id', a.id, 'at', a.created_at, 'user_id', a.user_id,
            'user', (select nullif(btrim(full_name), '') from public.profiles where id = a.user_id),
            'action', a.action, 'kind', private.change_kind(a.action), 'details', a.details,
            'lead_id', a.lead_id, 'lead', a.lead_name,
            'can_restore', a.action in ('call_deleted', 'call_note_deleted', 'note_deleted')
                           and public.has_permission('leads.edit_all') and not (a.details ? 'restored_at'))
            order by a.created_at desc, a.id desc)
        from (select a.*, l.name as lead_name
              from public.lead_activity a
              join public.leads l on l.id = a.lead_id
              where a.institution_id = inst
                and a.created_at >= (p_from::timestamp at time zone tz)
                and a.created_at < ((p_to + 1)::timestamp at time zone tz)
                and (p_user is null or a.user_id = p_user)
                and (p_kinds is null or private.change_kind(a.action) = any (p_kinds))
                and (q is null or l.name ilike '%' || q || '%' or a.details::text ilike '%' || q || '%')
                and (p_before_at is null or (a.created_at, a.id) < (p_before_at, coalesce(p_before_id, 9223372036854775807)))
                and l.merged_into is null and l.banked_at is null
                and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
              order by a.created_at desc, a.id desc
              limit 50) a), '[]');
end
$function$;

CREATE OR REPLACE FUNCTION public.activity_groups(p_from date, p_to date, p_user uuid DEFAULT NULL::uuid, p_kinds text[] DEFAULT NULL::text[], p_q text DEFAULT NULL::text, p_before_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_before_id bigint DEFAULT NULL::bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    q text := nullif(btrim(coalesce(p_q, '')), '');
    fix boolean;
begin
    if inst is null or not private.change_log_can(inst) then
        raise exception 'Only admins and Team Leads can see the change log. (Settings → Team activity)' using errcode = '42501';
    end if;
    fix := public.has_permission('leads.edit_all');
    return coalesce((
        with seen as (
            select a.id, a.created_at, a.user_id, a.action, a.details, a.lead_id, l.name,
                a.action in ('call_deleted', 'call_note_deleted', 'note_deleted', 'merged', 'merged_away', 'unmerged') as alone
            from public.lead_activity a
            join public.leads l on l.id = a.lead_id
            where a.institution_id = inst
              and a.created_at >= (p_from::timestamp at time zone tz)
              and a.created_at < ((p_to + 1)::timestamp at time zone tz)
              and (p_before_at is null or a.created_at <= p_before_at)
              and (p_user is null or a.user_id = p_user)
              and (p_kinds is null or private.change_kind(a.action) = any (p_kinds))
              and (q is null or l.name ilike '%' || q || '%' or a.details::text ilike '%' || q || '%')
              and l.merged_into is null and l.banked_at is null
              and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
        ), marked as (
            select s.*, case when s.alone or min(s.lead_id::text) over w = max(s.lead_id::text) over w then s.id else 0 end as part
            from seen s
            window w as (partition by s.created_at, s.user_id, s.action)
        ), lines as (
            select max(m.id) as id, m.created_at, m.user_id, m.action, m.part, count(distinct m.lead_id) as n,
                (array_agg(m.details order by m.id desc))[1] as details,
                (array_agg(m.lead_id order by m.id desc))[1] as lead_id,
                (array_agg(m.name order by m.id desc))[1] as lead
            from marked m
            group by m.created_at, m.user_id, m.action, m.part
            having p_before_at is null or (m.created_at, max(m.id)) < (p_before_at, coalesce(p_before_id, 9223372036854775807))
            order by m.created_at desc, max(m.id) desc
            limit 50
        )
        select jsonb_agg(jsonb_build_object(
            'id', g.id, 'at', g.created_at, 'user_id', g.user_id,
            'user', (select nullif(btrim(p.full_name), '') from public.profiles p where p.id = g.user_id),
            'action', g.action, 'kind', private.change_kind(g.action),
            'details', case when g.n = 1 then g.details end,
            'lead_id', g.lead_id, 'lead', g.lead, 'n', g.n,
            'leads', case when g.n > 1 then (
                select jsonb_agg(jsonb_build_object('id', x.lead_id, 'name', x.name) order by x.name, x.lead_id)
                from (select distinct m.lead_id, m.name from marked m
                      where m.created_at = g.created_at and m.user_id is not distinct from g.user_id
                        and m.action = g.action and m.part = 0
                      order by m.name, m.lead_id limit 50) x) end,
            'can_restore', g.n = 1 and g.action in ('call_deleted', 'call_note_deleted', 'note_deleted')
                           and fix and not (g.details ? 'restored_at'))
            order by g.created_at desc, g.id desc)
        from lines g), '[]');
end
$function$;

CREATE OR REPLACE FUNCTION public.applicant_feedback_settings()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    def public.setting_definitions;
    cur public.app_settings;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    select * into def from public.setting_definitions where key = 'applicant_feedback';
    select * into cur from public.app_settings where institution_id = inst and key = 'applicant_feedback';
    return jsonb_build_object(
        'value', def.default_value || coalesce(cur.value, '{}'::jsonb),
        'version', coalesce(cur.version, 0),
        'can_edit', public.has_permission('settings.manage'),
        'sms_ready', private.sms_ready(inst) is not null and coalesce((private.sms_cfg(inst) ->> 'enabled')::boolean, false),
        'email_ready', private.email_ready(inst) is not null and coalesce((private.email_cfg(inst) ->> 'enabled')::boolean, false),
        'link_ready', exists (select 1 from private.platform_config where key = 'web_host'),
        'summary', (
            select jsonb_build_object(
                'sent', count(*) filter (where r.status in ('sent', 'answered')),
                'answered', count(*) filter (where r.status = 'answered'),
                'average', round(avg(r.rating), 1),
                'counts', jsonb_build_array(
                    count(*) filter (where r.rating = 1), count(*) filter (where r.rating = 2), count(*) filter (where r.rating = 3),
                    count(*) filter (where r.rating = 4), count(*) filter (where r.rating = 5)))
            from public.applicant_feedback_requests r
            where r.institution_id = inst and r.created_at > now() - interval '30 days'),
        'latest', coalesce((
            select jsonb_agg(x order by x ->> 'at' desc)
            from (
                select jsonb_strip_nulls(jsonb_build_object('lead_id', l.id, 'lead', l.name, 'rating', r.rating,
                    'comment', r.comment, 'contact_ok', r.contact_ok, 'at', r.submitted_at)) as x
                from public.applicant_feedback_requests r
                join public.leads l on l.id = r.lead_id
                where r.institution_id = inst and r.status = 'answered'
                  and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
                order by r.submitted_at desc
                limit 5) t), '[]'::jsonb));
end
$function$;

CREATE OR REPLACE FUNCTION public.compare_drilldown(p_user uuid, p_metric text, p_from date, p_to date, p_offset integer DEFAULT 0, p_filters jsonb DEFAULT NULL::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    tz text := private.inst_tz(public.current_institution_id());
    t0 timestamptz;
    t1 timestamptz;
    lim integer := 100;
    res jsonb;
    flt jsonb := private.report_filters(public.current_institution_id(), p_filters);
begin
    if not public.compare_can(p_user) then
        raise exception 'You may not see this person''s work.' using errcode = '42501';
    end if;
    if p_metric = 'fees' and not public.compare_money() then
        raise exception 'You may not see money in reports.' using errcode = '42501';
    end if;
    perform private.check_period(p_from, p_to);
    t0 := p_from::timestamp at time zone tz;
    t1 := (p_to + 1)::timestamp at time zone tz;
    p_offset := greatest(coalesce(p_offset, 0), 0);

    with recs as (
        select c.lead_id, c.called_at as at, concat_ws(' · ', c.channel, c.outcome,
                case when c.duration_sec > 0 then c.duration_sec || 's' end) as detail, null::numeric as amount
        from public.call_logs c
        where p_metric in ('calls', 'connected', 'talk_sec', 'avg_call_sec', 'wa_calls', 'wa_messages', 'calls_per_admission')
          and c.institution_id = inst and c.user_id = p_user and c.deleted_at is null and c.called_at >= t0 and c.called_at < t1
          and case p_metric
                when 'wa_calls' then c.channel = 'whatsapp' and c.outcome <> 'message'
                when 'wa_messages' then c.outcome = 'message'
                when 'connected' then c.channel = 'phone' and c.outcome = 'connected'
                when 'talk_sec' then c.channel = 'phone' and c.outcome = 'connected'
                when 'avg_call_sec' then c.channel = 'phone' and c.outcome = 'connected'
                else c.channel = 'phone' and c.outcome <> 'message' end
        union all
        select x.lead_id, x.created_at, x.action, null
        from public.lead_activity x
        where p_metric in ('stage_moves', 'notes', 'visits_done', 'admitted')
          and x.institution_id = inst and x.user_id = p_user and x.created_at >= t0 and x.created_at < t1
          and case p_metric when 'stage_moves' then x.action = 'stage' when 'notes' then x.action in ('note', 'note_added')
                            when 'visits_done' then x.action = 'visit_done' else x.action = 'admitted' end
        union all
        select l.id, l.created_at, 'lead', null
        from public.leads l
        where p_metric in ('leads_added', 'response_min')
          and l.institution_id = inst and l.deleted_at is null and l.created_at >= t0 and l.created_at < t1
          and case when p_metric = 'leads_added' then l.created_by = p_user else l.assigned_to = p_user end
        union all
        select h.lead_id, h.changed_at, st.name, null
        from public.lead_stage_history h join public.pipeline_stages st on st.id = h.to_stage_id
        where p_metric = 'not_now' and h.institution_id = inst and h.changed_by = p_user and h.changed_at >= t0 and h.changed_at < t1
          and st.kind = 'lost'
        union all
        select f.lead_id, f.completed_at, coalesce(f.note, ''), null
        from public.follow_ups f
        where p_metric = 'followups_done' and f.institution_id = inst and f.completed_by = p_user and f.status = 'done'
          and f.completed_at >= t0 and f.completed_at < t1
        union all
        select f.lead_id, f.paid_at, f.kind || ' · ' || f.receipt_no, case when f.kind = 'refund' then -f.amount else f.amount end
        from public.fee_payments f
        where p_metric = 'fees' and f.institution_id = inst and f.received_by = p_user and f.voided_at is null
          and f.paid_at >= t0 and f.paid_at < t1
    ), seen as (
        select r.*, l.name from recs r join public.leads l on l.id = r.lead_id
        where private.lead_sees((select private.lead_view(inst)), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
          and private.lead_matches(l, flt)
    )
    select jsonb_build_object(
        'count', (select count(*) from seen),
        'items', coalesce((select jsonb_agg(jsonb_build_object('lead_id', s.lead_id, 'name', s.name, 'at', s.at, 'detail', s.detail,
                    'amount', s.amount) order by s.at desc)
                from (select * from seen order by at desc offset p_offset limit lim) s), '[]'),
        'more', (select count(*) from seen) > p_offset + lim)
    into res;
    return res;
end
$function$;

CREATE OR REPLACE FUNCTION public.deleted_leads(p_q text DEFAULT NULL::text, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    q text := nullif(btrim(coalesce(p_q, '')), '');
    qphone text := nullif(regexp_replace(coalesce(p_q, ''), '\D', '', 'g'), '');
begin
    if inst is null or not public.is_active_member() or not public.has_permission('leads.delete') then
        raise exception 'You do not have permission to delete or restore leads.' using errcode = '42501';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object(
            'id', l.id, 'name', l.name, 'phone', l.phone, 'deleted_at', l.deleted_at,
            'deleted_by', (select nullif(btrim(full_name), '') from public.profiles where id = l.deleted_by))
            order by l.deleted_at desc, l.id)
        from (select * from public.leads l
              where l.institution_id = inst and l.deleted_at is not null and l.banked_at is null and l.merged_into is null
                and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
                and (q is null or l.name ilike '%' || q || '%'
                     or (qphone is not null and length(qphone) >= 4 and l.phone like '%' || right(qphone, 10) || '%'))
              order by l.deleted_at desc, l.id
              offset greatest(coalesce(p_offset, 0), 0) limit 30) l), '[]');
end
$function$;

CREATE OR REPLACE FUNCTION public.discount_queue()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    v_limit numeric := private.discount_limit(inst, auth.uid());
begin
    if not public.can_use_fees() then
        raise exception 'Fee negotiation is turned off for you. Ask an admin.' using errcode = '42501';
    end if;
    return jsonb_build_object('limit', v_limit, 'rows', coalesce((
        select jsonb_agg(jsonb_build_object('id', d.id, 'lead_id', l.id, 'lead', l.name, 'fee_name', d.fee_name,
                'amount', d.amount, 'kind', d.kind, 'value', d.value, 'percent_after', d.percent_after,
                'course', c.name, 'course_bn', c.name_bn, 'full', (private.neg_numbers(d.negotiation_id) ->> 'full')::numeric,
                'reason', d.reason, 'note', d.note, 'by', p.full_name, 'at', d.requested_at, 'mine', d.requested_by = auth.uid(),
                'can_approve', v_limit >= d.percent_after and public.can_write(),
                'can_reject', v_limit > 0 and public.can_write())
            order by d.requested_at)
        from public.fee_discounts d
        join public.leads l on l.id = d.lead_id
        join public.courses c on c.id = d.course_id
        left join public.profiles p on p.id = d.requested_by
        where d.institution_id = inst and d.status = 'pending'
          and not exists (select 1 from public.approval_requests ar where ar.subject_kind = 'discount' and ar.subject_id = d.id and ar.status = 'pending') and l.deleted_at is null and l.merged_into is null
          and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)), '[]'));
end
$function$;

CREATE OR REPLACE FUNCTION public.discounts_to_answer()
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    select case when not public.can_use_fees() then 0 else (
        select count(*)::int from public.fee_discounts d join public.leads l on l.id = d.lead_id
        where d.institution_id = public.current_institution_id() and d.status = 'pending'
          and not exists (select 1 from public.approval_requests ar where ar.subject_kind = 'discount' and ar.subject_id = d.id and ar.status = 'pending')
          and d.requested_by is distinct from auth.uid()
          and private.discount_limit(d.institution_id, auth.uid()) >= d.percent_after
          and l.deleted_at is null and l.merged_into is null
          and private.lead_sees((select private.lead_view(public.current_institution_id())), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id))
    end
$function$;

CREATE OR REPLACE FUNCTION public.due_follow_ups(p_scope text DEFAULT 'mine'::text, p_offset integer DEFAULT 0, p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    end_of_today timestamptz := ((now() at time zone tz)::date + 1)::timestamp at time zone tz;
    assignment_on boolean := coalesce((private.setting(inst, 'assignment') ->> 'enabled')::boolean, true);
begin
    if not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    return (
        with due as (
            select f.*, l.name, l.phone, l.rating, l.stage_id, l.assigned_to
            from public.follow_ups f join public.leads l on l.id = f.lead_id
            where f.institution_id = inst and f.status = 'pending' and f.due_at < end_of_today
              and l.deleted_at is null and l.merged_into is null
              and (l.closed_at is null or f.purpose = 'revive')
              and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
              and (p_scope = 'all' or (assignment_on and (l.assigned_to = auth.uid() or (l.assigned_to is null and f.created_by = auth.uid())))
                   or (not assignment_on and f.created_by = auth.uid()))
        )
        select jsonb_build_object(
            'today', (select count(*) from due where due_at >= now()),
            'late', (select count(*) from due where due_at < now()),
            'rows', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'lead_id', d.lead_id, 'name', d.name, 'phone', d.phone,
                        'rating', d.rating, 'stage_id', d.stage_id, 'due_at', d.due_at, 'note', d.note, 'purpose', d.purpose,
                        'late', d.due_at < now()) order by d.n)
                     from (select due.*, row_number() over (order by (due.purpose = 'missed_call') desc nulls last,
                                                                     (due.purpose = 'revive') desc nulls last, due.due_at) as n
                           from due
                           order by n offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 50)) d), '[]')));
end
$function$;

CREATE OR REPLACE FUNCTION public.external_apps_list(p_portal text DEFAULT NULL::text, p_result text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return jsonb_build_object('can_import', public.has_permission('portal.manage') and public.can_write(),
        'rows', coalesce((select jsonb_agg(private.external_app_row(a) || jsonb_build_object('lead', l.name, 'phone', l.phone)
                order by a.deadline_on nulls last, a.updated_at desc)
            from public.external_applications a join public.leads l on l.id = a.lead_id
            where a.institution_id = inst and (p_portal is null or a.portal = p_portal) and (p_result is null or a.result = p_result)
              and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
            limit 500), '[]'));
end
$function$;

CREATE OR REPLACE FUNCTION public.feedback_report(p_from date, p_to date, p_user uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    tz text;
    people uuid[];
    everyone boolean;
    t0 timestamptz;
    t1 timestamptz;
    p0 timestamptz;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    perform private.check_period(p_from, p_to);
    tz := private.inst_tz(inst);
    people := private.report_people(inst);
    everyone := public.has_permission('settings.manage') or public.has_permission('leads.view_all')
        or public.has_permission('reports.view_all');
    if p_user is not null then
        if not p_user = any (people) then
            raise exception 'You can see only your own report.' using errcode = '42501';
        end if;
        people := array[p_user];
        everyone := false;
    end if;
    t0 := p_from::timestamp at time zone tz;
    t1 := (p_to + 1)::timestamp at time zone tz;
    p0 := t0 - (t1 - t0);
    return (
        with r as (
            -- requests of the scope; a request without a host counts only for those who see everyone
            select f.*, (f.submitted_at at time zone tz)::date as answer_day
            from public.applicant_feedback_requests f
            where f.institution_id = inst
              and (f.host_user_id = any (people) or (f.host_user_id is null and everyone))
              and f.created_at >= p0 - interval '30 days'
        ), sent as (
            select * from r where r.sent_at >= t0 and r.sent_at < t1
        ), ans as (
            select * from r where r.status = 'answered' and r.submitted_at >= t0 and r.submitted_at < t1
        )
        select jsonb_build_object(
            'from', p_from, 'to', p_to,
            'sent', (select count(*) from sent),
            'answered_of_sent', (select count(*) from sent where status = 'answered'),
            'expired', (select count(*) from sent where status = 'sent' and expires_at < now()),
            'answered', (select count(*) from ans),
            'average', (select round(avg(rating), 1) from ans),
            'before', (select round(avg(rating), 1) from r
                       where r.status = 'answered' and r.submitted_at >= p0 and r.submitted_at < t0),
            'low', (select count(*) from ans where rating <= 2),
            'contact_ok', (select count(*) from ans where contact_ok),
            'comments_n', (select count(*) from ans where btrim(coalesce(comment, '')) <> ''),
            'counts', (select jsonb_build_array(count(*) filter (where rating = 1), count(*) filter (where rating = 2),
                           count(*) filter (where rating = 3), count(*) filter (where rating = 4),
                           count(*) filter (where rating = 5)) from ans),
            'days', coalesce((select jsonb_agg(jsonb_build_object('day', d.day, 'answered', d.n, 'average', d.avg) order by d.day)
                from (select answer_day as day, count(*) as n, round(avg(rating), 1) as avg from ans group by answer_day) d), '[]'),
            'hosts', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('user_id', h.host_user_id,
                    'name', (select p.full_name from public.profiles p where p.id = h.host_user_id),
                    'sent', h.sent, 'answered', h.n, 'average', h.avg, 'low', h.low)) order by h.n desc, h.avg desc nulls last)
                from (select x.host_user_id,
                             count(*) filter (where x.s) as sent,
                             count(*) filter (where x.a) as n,
                             round(avg(x.rating) filter (where x.a), 1) as avg,
                             count(*) filter (where x.a and x.rating <= 2) as low
                      from (select host_user_id, rating, true as s, false as a from sent
                            union all select host_user_id, rating, false, true from ans) x
                      group by x.host_user_id) h), '[]'),
            'kinds', coalesce((select jsonb_agg(jsonb_build_object('kind', k.kind, 'answered', k.n, 'average', k.avg) order by k.n desc)
                from (select kind, count(*) as n, round(avg(rating), 1) as avg from ans group by kind) k), '[]'),
            'skipped', coalesce((select jsonb_agg(jsonb_build_object('reason', s.reason, 'n', s.n) order by s.n desc)
                from (select coalesce(skip_reason, 'other') as reason, count(*) as n from r
                      where r.status = 'skipped' and r.created_at >= t0 and r.created_at < t1 group by 1) s), '[]'),
            'answers', coalesce((select jsonb_agg(x order by x ->> 'at' desc)
                from (select jsonb_strip_nulls(jsonb_build_object('lead_id', l.id, 'lead', l.name, 'rating', a.rating,
                        'comment', nullif(btrim(coalesce(a.comment, '')), ''), 'contact_ok', a.contact_ok, 'at', a.submitted_at,
                        'kind', a.kind, 'host', (select p.full_name from public.profiles p where p.id = a.host_user_id))) as x
                      from ans a
                      join public.leads l on l.id = a.lead_id
                      where private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
                      order by (a.rating <= 2) desc, a.submitted_at desc
                      limit 200) t), '[]'))
    );
end
$function$;

CREATE OR REPLACE FUNCTION public.find_leads_by_contact(p_phone text DEFAULT NULL::text, p_whatsapp text DEFAULT NULL::text, p_username text DEFAULT NULL::text, p_exclude uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    ph text := public.bd_mobile(p_phone);
    wa text := public.normalize_wa_number(p_whatsapp);
    un text := nullif(lower(regexp_replace(btrim(coalesce(p_username, '')), '^@', '')), '');
begin
    if not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    if ph is null and wa is null and un is null then
        return '[]';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object(
            'id', l.id, 'name', l.name, 'phone', coalesce(l.phone, l.whatsapp_number, '@' || l.whatsapp_username),
            'stage', s.name, 'owner', p.full_name, 'matched', x.matched,
            'can_open', private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id))
            order by l.created_at)
        from (select l.id, case
                    when ph is not null and (l.phone = ph or l.alt_phone = ph or l.guardian_phone = ph or ph = any (l.extra_phones)
                                             or l.whatsapp_number = ph) then 'phone'
                    when wa is not null and (l.whatsapp_number = wa or l.phone = wa) then 'whatsapp'
                    when un is not null and l.whatsapp_username = un then 'username' end as matched
              from public.leads l
              where l.institution_id = inst and l.deleted_at is null and l.merged_into is null
                and (l.id is distinct from p_exclude)
                and ((ph is not null and (l.phone = ph or l.alt_phone = ph or l.guardian_phone = ph or ph = any (l.extra_phones)
                                          or l.whatsapp_number = ph))
                     or (wa is not null and (l.whatsapp_number = wa or l.phone = wa))
                     or (un is not null and l.whatsapp_username = un))
              order by l.created_at limit 5) x
        join public.leads l on l.id = x.id
        join public.pipeline_stages s on s.id = l.stage_id
        left join public.profiles p on p.id = l.assigned_to), '[]');
end
$function$;

CREATE OR REPLACE FUNCTION public.lead_card_facts(p_lead_ids uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    design jsonb;
    wanted text[];
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    design := private.setting(inst, 'lead_card_design');
    select coalesce(array_agg(d.key), '{}') into wanted
    from public.custom_field_defs d
    where d.institution_id = inst and d.entity = 'lead' and d.show_on_card and not d.is_sensitive and d.archived_at is null
      and 'field:' || d.key in (
          select jsonb_array_elements_text(design -> 'facts')
          union all
          select b ->> 'when' from jsonb_array_elements(design -> 'badges') b);
    -- what a formula on the card reads goes along: the app works the formula out
    with recursive reads (key) as (
        select unnest(wanted)
        union
        select x from reads r
        join public.custom_field_defs f on f.institution_id = inst and f.entity = 'lead' and f.key = r.key and f.type = 'formula'
        cross join lateral jsonb_array_elements_text(coalesce(f.config -> 'deps', '[]')) x
    )
    select coalesce(array_agg(r.key), '{}') into wanted
    from reads r join public.custom_field_defs f on f.institution_id = inst and f.entity = 'lead' and f.key = r.key and not f.is_sensitive;
    return coalesce((
        select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
            'lead_id', l.id,
            'assignee', p.full_name,
            'guardian', (select coalesce(g.name, g.phone) from public.lead_guardians g
                         where g.lead_id = l.id and g.institution_id = inst
                         order by g.is_primary desc, g.sort_order, g.created_at limit 1),
            'fee', case when l.fee_paid > 0 and l.fee_due is not null and l.fee_due <= 0 then 'paid' else l.fee_status end,
            'custom', (select jsonb_object_agg(c.key, c.value) from jsonb_each(l.custom) c where c.key = any (wanted)))))
        from public.leads l
        left join public.profiles p on p.id = l.assigned_to
        where l.institution_id = inst and l.id = any (p_lead_ids[1:300])
          and private.lead_sees((select private.lead_view(inst)), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
    ), '[]'::jsonb);
end
$function$;

CREATE OR REPLACE FUNCTION public.lead_duplicate_groups(p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.has_permission('leads.merge') then
        raise exception 'You are not allowed to merge leads. Ask an admin (Settings → Roles).' using errcode = '42501';
    end if;
    return (
        with v as (
            select l.* from public.leads l
            where l.institution_id = inst and l.deleted_at is null and l.merged_into is null and l.banked_at is null
              and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
        ), hv as (
            select v.id, h from v cross join lateral unnest(private.lead_hashes(v)) h
        ), g as (
            select h, array_agg(distinct id order by id) as ids from hv group by h having count(distinct id) > 1
        ), groups as (
            select distinct on (ids) ids, h from g
            where exists (select 1 from unnest(ids) a, unnest(ids) b
                          where a < b and not exists (select 1 from public.lead_duplicate_ignores i where i.lead_a = a and i.lead_b = b))
            order by ids, h
        ), paged as (
            select * from groups order by ids offset greatest(p_offset, 0) limit 50
        )
        select jsonb_build_object(
            'total', (select count(*) from groups),
            'groups', coalesce((select jsonb_agg(jsonb_build_object(
                'number', (select coalesce(l.phone, l.alt_phone) from public.leads l where l.id = p.ids[1]),
                'leads', (select jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name, 'phone', l.phone, 'alt_phone', l.alt_phone,
                              'stage', s.name, 'owner', pr.full_name, 'created_at', l.created_at) order by l.created_at)
                          from public.leads l join public.pipeline_stages s on s.id = l.stage_id
                          left join public.profiles pr on pr.id = l.assigned_to where l.id = any (p.ids))))
                from paged p), '[]')));
end
$function$;

CREATE OR REPLACE FUNCTION public.lead_duplicates_of(p_lead_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'name', o.name, 'phone', o.phone)), '[]')
    from public.leads l join public.leads o on o.institution_id = l.institution_id and o.id <> l.id
    where l.id = p_lead_id and l.institution_id = public.current_institution_id() and public.is_active_member()
      and o.deleted_at is null and o.merged_into is null and o.banked_at is null
      and private.lead_hashes(l) && private.lead_hashes(o)
      and not exists (select 1 from public.lead_duplicate_ignores i where i.lead_a = least(l.id, o.id) and i.lead_b = greatest(l.id, o.id))
      and private.lead_sees((select private.lead_view(public.current_institution_id())), o.institution_id, o.assigned_to, o.created_by, o.course_ids, o.deleted_at, o.merged_into, o.banked_at, o.branch_id)
$function$;

CREATE OR REPLACE FUNCTION public.lead_guardians(p_lead_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    cfg jsonb;
    phones text[];
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    cfg := '{"model": "self", "max_guardians": 4}'::jsonb || coalesce(private.setting(inst, 'applicant'), '{}');
    phones := array(select phone from public.lead_guardians where lead_id = l.id and phone is not null);
    return jsonb_build_object(
        'model', cfg ->> 'model',
        'max', (cfg ->> 'max_guardians')::int,
        'can_edit', public.can_write() and public.can_edit_lead(inst, l.assigned_to) and l.deleted_at is null,
        'guardians', coalesce((select jsonb_agg(private.guardian_row(g) order by g.is_primary desc, g.sort_order, g.created_at)
            from public.lead_guardians g where g.lead_id = l.id), '[]'),
        'siblings', case when cardinality(phones) = 0 then '[]'::jsonb else coalesce((
            select jsonb_agg(jsonb_build_object('id', o.id, 'name', o.name, 'admitted', o.admitted_at is not null,
                    'stage', st.name, 'stage_bn', st.name_bn, 'stage_kind', st.kind,
                    'course', (select name from public.courses where id = coalesce(o.admitted_course_id, o.course_ids[1])),
                    'student_ref', o.student_ref)
                order by o.admitted_at desc nulls last, o.created_at desc)
            from public.leads o
            left join public.pipeline_stages st on st.id = o.stage_id
            where o.institution_id = inst and o.id <> l.id and o.deleted_at is null and o.merged_into is null
              and (o.phone = any (phones)
                   or exists (select 1 from public.lead_guardians x where x.lead_id = o.id and x.phone = any (phones)))
              and private.lead_sees((select private.lead_view(inst)), inst, o.assigned_to, o.created_by, o.course_ids, o.deleted_at, o.merged_into, o.banked_at, o.branch_id)
            limit 20), '[]') end);
end
$function$;

CREATE OR REPLACE FUNCTION public.lead_media_add_ok(p_name text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    part text[] := string_to_array(p_name, '/');
    ok boolean;
begin
    if inst is null or not public.can_write() or cardinality(part) not in (3, 4) or part[1] <> inst::text or part[2] !~ '^[0-9a-f-]{36}$' then
        return false;
    end if;
    if cardinality(part) = 3 then
        ok := part[3] ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\.m4a$' and private.voice_on(inst);
    else
        ok := part[3] = 'files' and part[4] ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\.[a-z0-9]{1,5}$' and private.files_on(inst);
    end if;
    return ok and exists (
        select 1 from public.leads l where l.id = private.media_lead(part[2]::uuid) and l.deleted_at is null
          and (private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
               or (cardinality(part) = 3 and private.lead_given_away(l.id))));
exception when invalid_text_representation then
    return false;
end
$function$;

CREATE OR REPLACE FUNCTION public.lead_media_file_ok(p_name text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    select public.is_active_member() and exists (
        select 1 from public.lead_media m join public.leads l on l.id = m.lead_id
        where m.storage_path = p_name and m.institution_id = public.current_institution_id() and m.deleted_at is null
          and private.lead_sees((select private.lead_view(public.current_institution_id())), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id))
$function$;

CREATE OR REPLACE FUNCTION public.lead_pipeline(p_lead_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    select jsonb_build_object(
        'history', coalesce((select jsonb_agg(jsonb_build_object('from', h.from_stage_id, 'to', h.to_stage_id, 'at', h.changed_at,
                                'note', h.note, 'by', p.full_name) order by h.changed_at desc, h.id desc)
                             from (select * from public.lead_stage_history where lead_id = l.id order by changed_at desc, id desc limit 50) h
                             left join public.profiles p on p.id = h.changed_by), '[]'),
        'follow_up', (select jsonb_build_object('id', f.id, 'due_at', f.due_at, 'note', f.note, 'purpose', f.purpose)
                      from public.follow_ups f where f.lead_id = l.id and f.status = 'pending'),
        'lost', case when l.lost_at is not null then jsonb_build_object('at', l.lost_at, 'note', l.lost_note,
                    'reason', (select name from public.lost_reasons where id = l.lost_reason_id),
                    'by', (select full_name from public.profiles where id = l.lost_by)) end,
        'year', (select jsonb_build_object('id', y.id, 'name', y.name, 'status', y.status)
                 from public.academic_years y where y.id = l.academic_year_id),
        'admission', case when l.admitted_at is not null or l.cancelled_at is not null then jsonb_build_object(
                    'admitted_at', l.admitted_at,
                    'by', (select full_name from public.profiles where id = l.admitted_by),
                    'course', (select name from public.courses where id = l.admitted_course_id),
                    'course_id', l.admitted_course_id,
                    'batch', (select name from public.batches where id = l.admitted_batch_id),
                    'section', (select name from public.batch_sections where id = l.admitted_section_id),
                    'student_ref', l.student_ref,
                    'note', l.admission_note,
                    'cancelled_at', l.cancelled_at,
                    'cancel_reason', l.cancel_reason,
                    'cancel_note', l.cancel_note,
                    'cancelled_by', (select full_name from public.profiles where id = l.cancelled_by)) end,
        'can_admit', public.can_mark_admitted() and public.can_edit_lead(l.institution_id, l.assigned_to),
        'can_cancel', public.can_cancel_admission() and public.can_edit_lead(l.institution_id, l.assigned_to))
    from public.leads l
    where l.id = p_lead_id and l.institution_id = public.current_institution_id() and public.is_active_member()
      and private.lead_sees((select private.lead_view(public.current_institution_id())), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
$function$;

CREATE OR REPLACE FUNCTION public.lead_share_info(p_ids uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := private.share_check(p_ids);
begin
    return coalesce((select jsonb_agg(jsonb_build_object(
            'id', l.id, 'name', l.name,
            'phones', (select coalesce(jsonb_agg(distinct p), '[]') from unnest(array[l.phone, l.alt_phone] || l.extra_phones) p where p is not null),
            'whatsapp', nullif(l.whatsapp_number, l.phone),
            'whatsapp_username', l.whatsapp_username,
            'course', (select c.name from public.courses c where c.id = coalesce(l.pipeline_course_id, l.course_ids[1])),
            'stage', (select s.name from public.pipeline_stages s where s.id = l.stage_id),
            'stage_bn', (select coalesce(s.name_bn, s.name) from public.pipeline_stages s where s.id = l.stage_id),
            'source', (select s.name from public.lead_sources s where s.id = l.source_id),
            'area', l.area,
            'guardian', nullif(concat_ws(' · ', l.guardian_name, l.guardian_relation, l.guardian_phone), ''),
            'next_call_at', l.next_follow_up_at,
            'last_note', left(btrim(regexp_replace(l.notes, '\s+', ' ', 'g')), 200),
            'assigned_to', private.person_name(l.assigned_to))
            order by array_position(p_ids, l.id))
        from public.leads l
        where l.institution_id = inst and l.id = any (p_ids) and l.deleted_at is null and l.merged_into is null
          and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)), '[]');
end
$function$;

CREATE OR REPLACE FUNCTION public.leads_by_numbers(p_phones text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
            where private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
            order by n.phone, l.updated_at desc
        ) m
    ), '[]'::jsonb);
end
$function$;

CREATE OR REPLACE FUNCTION public.leads_said(p_words text)
 RETURNS SETOF uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    select distinct m.lead_id from public.lead_media m join public.leads l on l.id = m.lead_id
    where public.is_active_member() and m.institution_id = public.current_institution_id() and m.deleted_at is null
      and length(p_words) >= 2 and m.transcript ilike '%' || p_words || '%'
      and private.lead_sees((select private.lead_view(public.current_institution_id())), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
$function$;

CREATE OR REPLACE FUNCTION public.log_lead_share(p_ids uuid[], p_to_user uuid DEFAULT NULL::uuid, p_fields text[] DEFAULT '{}'::text[])
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := private.share_check(p_ids);
    n integer;
    total integer := cardinality(coalesce(p_ids, '{}'));
begin
    if not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    select inst, l.id, auth.uid(), 'shared_whatsapp', jsonb_build_object(
        'to_user', p_to_user, 'to_name', private.person_name(p_to_user), 'fields', to_jsonb(coalesce(p_fields, '{}')), 'count', total)
    from public.leads l
    where l.institution_id = inst and l.id = any (p_ids) and l.deleted_at is null and l.merged_into is null
      and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id);
    get diagnostics n = row_count;
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION public.lottery_get(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    lt public.lotteries;
begin
    select * into lt from public.lotteries where id = p_id and institution_id = inst;
    if lt.id is null or not public.is_active_member() then
        raise exception 'Lottery not found.' using errcode = 'P0002';
    end if;
    return private.lottery_row(lt) || jsonb_build_object(
        'can_manage', public.has_permission('lottery.manage') and public.can_write(),
        'entries', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'lead_id', e.lead_id, 'lead', l.name,
                'phone', l.phone, 'serial', e.serial, 'quota', e.quota, 'result', e.result, 'won_quota', e.won_quota,
                'draw_position', e.draw_position, 'wait_no', e.wait_no, 'confirm_by', e.confirm_by)
                order by e.draw_position nulls last, e.wait_no nulls last, e.serial)
            from public.lottery_entries e join public.leads l on l.id = e.lead_id
            where e.lottery_id = lt.id
              and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)), '[]'),
        'draws', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'seed', d.seed, 'algorithm', d.algorithm,
                'entries_hash', d.entries_hash, 'reason', d.reason, 'drawn_at', d.drawn_at, 'drawn_by', p.full_name,
                'superseded_at', d.superseded_at) order by d.drawn_at desc)
            from public.lottery_draws d left join public.profiles p on p.id = d.drawn_by where d.lottery_id = lt.id), '[]'));
end
$function$;

CREATE OR REPLACE FUNCTION public.my_lead_directory(p_ids uuid[] DEFAULT NULL::uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.can_sync_calls() then
        return '[]';
    end if;
    return coalesce((
        with l as (
            select l.*, s.kind, s.name as stage_name
            from public.leads l join public.pipeline_stages s on s.id = l.stage_id
            where l.institution_id = inst and l.deleted_at is null and l.merged_into is null
              and (p_ids is null or l.id = any (p_ids))
              and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
            order by l.updated_at desc limit 10000
        ), keys as (
            select l.id, h.k from l cross join lateral unnest(array_remove(
                array[l.phone_hash, l.alt_phone_hash,
                      case when l.whatsapp_number is not null then private.sha256_hex(l.whatsapp_number) end,
                      case when l.whatsapp_username is not null then 'u:' || l.whatsapp_username end] || l.extra_phone_hashes, null)) as h(k)
        )
        select jsonb_agg(jsonb_build_object('hash', k.k, 'lead_id', l.id, 'name', l.name, 'rating', l.rating,
            'stage', case l.kind when 'won' then '🎓 Admitted' when 'lost' then '✕ Not Now' || coalesce(' · ' || r.name, '')
                                 when 'cancelled' then 'Admission cancelled' else l.stage_name end,
            'course', (select c.name from public.courses c where c.id = coalesce(l.pipeline_course_id, l.course_ids[1])),
            'last_note', left(l.notes, 120), 'next_call', l.next_follow_up_at,
            'owner', (select p.full_name from public.profiles p where p.id = l.assigned_to)))
        from keys k join l on l.id = k.id left join public.lost_reasons r on r.id = l.lost_reason_id), '[]');
end
$function$;

CREATE OR REPLACE FUNCTION public.my_wa_today()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    today date;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    today := (now() at time zone private.inst_tz(inst))::date;
    return jsonb_build_object(
        'total', public.wa_opens_report(today, today, auth.uid()) -> 'total',
        'unsure', coalesce((
            select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', x.id, 'at', x.opened_at, 'source', x.source, 'lead', x.lead,
                       'template', x.template, 'with_text', x.with_text, 'estimated', x.estimated_sent)) order by x.opened_at desc)
            from (select w.*, l.name as lead, t.name as template
                  from public.wa_opens w join public.leads l on l.id = w.lead_id
                  left join public.message_templates t on t.id = w.template_id
                  where w.institution_id = inst and w.user_id = auth.uid() and w.result = 'unknown'
                    and w.opened_at > now() - interval '7 days'
                    and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
                  order by w.opened_at desc limit 50) x), '[]'));
end
$function$;

CREATE OR REPLACE FUNCTION public.optouts_export(p_channel text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    full_numbers boolean := public.has_permission('consent.manage');
    rows jsonb;
begin
    if not public.has_permission('consent.view') or not public.has_permission('data.export') then
        raise exception 'You don''t have permission to export this list.' using errcode = '42501';
    end if;
    if p_channel is not null and p_channel not in ('sms', 'whatsapp', 'email') then
        raise exception 'Unknown channel.' using errcode = '22023';
    end if;
    rows := coalesce((select jsonb_agg(jsonb_build_object(
            'kind', x.kind, 'channel', x.channel, 'status', x.status, 'method', x.last_method, 'at', x.updated_at,
            'value', case when full_numbers then x.value_norm
                          else private.mask_target(case x.kind when 'email' then 'email' else 'phone' end, x.value_norm) end,
            'lead_name', l.name)
            order by x.updated_at desc)
        from (select c.*, p.kind, p.value_norm from public.contact_consent c join public.contact_points p on p.id = c.contact_point_id
              where c.institution_id = inst and c.status in ('opted_out', 'opted_out_all')
                and (p_channel is null or c.channel = p_channel)
              order by c.updated_at desc limit 20000) x
        left join lateral (
            select le.name from public.leads le
            where le.institution_id = inst and x.kind <> 'email' and x.value_norm is not null
              and le.phone_hash = private.sha256_hex(x.value_norm) and le.deleted_at is null and le.merged_into is null
              and private.lead_sees((select private.lead_view(inst)), le.institution_id, le.assigned_to, le.created_by, le.course_ids, le.deleted_at,
                                      le.merged_into, le.banked_at, le.branch_id)
            order by le.created_at desc limit 1) l on true), '[]');
    insert into public.audit_log (institution_id, actor_id, action, object_kind, after)
    values (inst, auth.uid(), 'optouts.export', 'contact_consent',
            jsonb_build_object('count', jsonb_array_length(rows), 'channel', p_channel, 'full_numbers', full_numbers));
    return rows;
end
$function$;

CREATE OR REPLACE FUNCTION public.optouts_list(p_channel text DEFAULT NULL::text, p_before timestamp with time zone DEFAULT NULL::timestamp with time zone, p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    full_numbers boolean := public.has_permission('consent.manage');
begin
    if not public.has_permission('consent.view') then
        raise exception 'You don''t have permission to see consent.' using errcode = '42501';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object(
            'contact_point_id', x.contact_point_id, 'kind', x.kind, 'channel', x.channel, 'status', x.status,
            'method', x.last_method, 'at', x.updated_at,
            'value', case when full_numbers then x.value_norm
                          else private.mask_target(case x.kind when 'email' then 'email' else 'phone' end, x.value_norm) end,
            'lead_id', l.id, 'lead_name', l.name)
            order by x.updated_at desc)
        from (select c.*, p.kind, p.value_norm from public.contact_consent c join public.contact_points p on p.id = c.contact_point_id
              where c.institution_id = inst and c.status in ('opted_out', 'opted_out_all')
                and (p_channel is null or c.channel = p_channel) and (p_before is null or c.updated_at < p_before)
              order by c.updated_at desc limit least(greatest(p_limit, 1), 50)) x
        left join lateral (
            select le.id, le.name from public.leads le
            where le.institution_id = inst and x.kind <> 'email' and x.value_norm is not null
              and le.phone_hash = private.sha256_hex(x.value_norm) and le.deleted_at is null and le.merged_into is null
              and private.lead_sees((select private.lead_view(inst)), le.institution_id, le.assigned_to, le.created_by, le.course_ids, le.deleted_at,
                                      le.merged_into, le.banked_at, le.branch_id)
            order by le.created_at desc limit 1) l on true), '[]');
end
$function$;

CREATE OR REPLACE FUNCTION public.paper_file_ok(p_name text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    select public.is_active_member() and exists (
        select 1 from public.lead_paper_files f join public.leads l on l.id = f.lead_id
        where f.storage_path = p_name and f.institution_id = public.current_institution_id() and f.status <> 'uploading'
          and private.lead_sees((select private.lead_view(public.current_institution_id())), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id))
$function$;

CREATE OR REPLACE FUNCTION private.builder_rows(p_institution_id uuid, p_source text, t0 timestamp with time zone, t1 timestamp with time zone, f jsonb, p_shift interval)
 RETURNS TABLE(ts timestamp with time zone, stage_id uuid, course_id uuid, source_id uuid, campaign_id uuid, branch_id uuid, person uuid, extra text, val numeric, ok boolean, days numeric, custom jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    with v as (
        select l.* from public.leads l
        where l.institution_id = p_institution_id and l.deleted_at is null and l.merged_into is null
          and private.lead_sees((select private.lead_view(p_institution_id)), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
          and private.lead_matches(l, f - 'stage_ids' - 'user_ids' - 'event_ids')
          and (not (f ? 'stage_ids') or l.stage_id::text in (select jsonb_array_elements_text(f -> 'stage_ids')))
          -- met at one of these events, the first time or later, as the event's own list counts (D366)
          and (not (f ? 'event_ids') or exists (select 1 from public.lead_events e where e.institution_id = p_institution_id
              and e.lead_id = l.id and e.event_id::text in (select jsonb_array_elements_text(f -> 'event_ids'))))
    ), r as (
        select l.created_at as ts, l.stage_id, coalesce(l.pipeline_course_id, l.course_ids[1]) as course_id, l.source_id, l.campaign_id,
            l.branch_id, l.assigned_to as person, null::text as extra, 1::numeric as val,
            (l.admitted_at is not null and l.cancelled_at is null) as ok,
            case when l.admitted_at is not null and l.cancelled_at is null
                then round((extract(epoch from l.admitted_at - l.created_at) / 86400)::numeric, 1) end as days,
            jsonb_build_object('lead', l.custom, 'student', l.student_custom) as custom
        from v l where p_source = 'leads' and l.created_at >= t0 and l.created_at < t1
        union all
        select l.admitted_at, l.stage_id, coalesce(l.admitted_course_id, l.pipeline_course_id), l.source_id, l.campaign_id, l.branch_id,
            coalesce(l.admitted_by, l.assigned_to), null, 1, true,
            round((extract(epoch from l.admitted_at - l.created_at) / 86400)::numeric, 1),
            jsonb_build_object('lead', l.custom, 'student', l.student_custom)
        from v l where p_source = 'admissions' and l.admitted_at >= t0 and l.admitted_at < t1 and l.cancelled_at is null
        union all
        select p.paid_at, l.stage_id, coalesce(p.course_id, l.admitted_course_id), l.source_id, l.campaign_id, l.branch_id,
            p.received_by, p.method, case when p.kind = 'refund' then -p.amount else p.amount end, p.kind = 'payment', null,
            jsonb_build_object('lead', l.custom, 'student', l.student_custom, 'payment', p.custom)
        from public.fee_payments p join v l on l.id = p.lead_id
        where p_source = 'payments' and p.institution_id = p_institution_id and p.voided_at is null
          and p.paid_at >= t0 and p.paid_at < t1
        union all
        select c.called_at, l.stage_id, coalesce(l.pipeline_course_id, l.course_ids[1]), l.source_id, l.campaign_id, l.branch_id,
            c.user_id, c.outcome, round(coalesce(c.duration_sec, 0) / 60.0, 2), c.outcome = 'connected', null,
            jsonb_build_object('lead', l.custom)
        from public.call_logs c join v l on l.id = c.lead_id
        where p_source = 'calls' and c.institution_id = p_institution_id and c.deleted_at is null and c.outcome <> 'message'
          and c.called_at >= t0 and c.called_at < t1
        union all
        select u.due_at, l.stage_id, coalesce(l.pipeline_course_id, l.course_ids[1]), l.source_id, l.campaign_id, l.branch_id,
            coalesce(u.completed_by, l.assigned_to), u.status, 1, u.status = 'done',
            case when u.completed_at is not null then round((extract(epoch from u.completed_at - u.due_at) / 86400)::numeric, 1) end,
            jsonb_build_object('lead', l.custom)
        from public.follow_ups u join v l on l.id = u.lead_id
        where p_source = 'followups' and u.institution_id = p_institution_id and u.due_at >= t0 and u.due_at < t1
    )
    select r.ts + p_shift, r.stage_id, r.course_id, r.source_id, r.campaign_id, r.branch_id, r.person, r.extra, r.val, r.ok, r.days, r.custom
    from r
    where not (f ? 'user_ids') or r.person::text in (select jsonb_array_elements_text(f -> 'user_ids'))
$function$;

CREATE OR REPLACE FUNCTION private.bulk_editable(p_ids uuid[])
 RETURNS SETOF leads
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if cardinality(coalesce(p_ids, '{}')) > 2000 then
        raise exception 'At most 2,000 leads at a time.' using errcode = '54000';
    end if;
    return query
        select l.* from public.leads l
        where l.institution_id = inst and l.id = any (p_ids) and l.deleted_at is null and l.merged_into is null
          and l.banked_at is null
          and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
          and public.can_edit_lead(inst, l.assigned_to);
end
$function$;

CREATE OR REPLACE FUNCTION private.export_ids(p_filters jsonb)
 RETURNS SETOF uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
      and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
    order by l.created_at desc, l.id;
end
$function$;

CREATE OR REPLACE FUNCTION private.merge_check(p_main uuid, p_others uuid[])
 RETURNS SETOF leads
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    n integer;
    won integer;
    main_kind text;
begin
    if not public.can_write() or not public.has_permission('leads.merge') then
        raise exception 'You are not allowed to merge leads. Ask an admin (Settings → Roles).' using errcode = '42501';
    end if;
    if coalesce(cardinality(p_others), 0) not between 1 and 10 or p_main = any (p_others) then
        raise exception 'Choose 2 to 11 different leads.' using errcode = '22023';
    end if;
    select count(*) into n from public.leads l
    where l.id = any (p_others || p_main) and l.institution_id = inst and l.deleted_at is null and l.merged_into is null
      and l.banked_at is null and public.can_edit_lead(inst, l.assigned_to)
      and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id);
    if n <> cardinality(p_others) + 1 then
        raise exception 'You can only merge leads you can see and change (or a lead was merged already).' using errcode = '42501';
    end if;
    select count(*) filter (where s.kind = 'won'), max(s.kind) filter (where l.id = p_main) into won, main_kind
    from public.leads l join public.pipeline_stages s on s.id = l.stage_id where l.id = any (p_others || p_main);
    if won > 1 then
        raise exception 'More than one of these leads is admitted. They can''t be merged.' using errcode = '55000';
    end if;
    if won = 1 and main_kind <> 'won' then
        raise exception 'Keep the admitted lead as the main one.' using errcode = '55000';
    end if;
    return query select * from public.leads where id = any (p_others || p_main)
        order by (id = p_main) desc, created_at for update;
end
$function$;

CREATE OR REPLACE FUNCTION private.my_file(p_id uuid)
 RETURNS lead_files
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    f public.lead_files;
begin
    select x.* into f from public.lead_files x join public.leads l on l.id = x.lead_id
    where x.id = p_id and x.institution_id = inst and x.deleted_at is null and public.is_active_member()
      and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
      and (x.uploaded_by = auth.uid() or private.files_view_all(inst));
    if f.id is null then
        raise exception 'File not found, or you may not open it.' using errcode = 'P0002';
    end if;
    return f;
end
$function$;

CREATE OR REPLACE FUNCTION private.not_now_base(p_institution_id uuid, p_from date, p_to date)
 RETURNS TABLE(id uuid, name text, reason_id uuid, sub_reason_id uuid, competitor_id uuid, competitor_text text, source_id uuid, assigned_to uuid, course_id uuid, lost_at timestamp with time zone, days_open integer)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    select l.id, l.name, l.lost_reason_id, l.lost_sub_reason_id, l.lost_competitor_id, l.lost_competitor_text,
           l.source_id, l.assigned_to, l.course_ids[1], l.lost_at,
           greatest(0, ((l.lost_at at time zone i.time_zone)::date - (l.created_at at time zone i.time_zone)::date))::integer
    from public.leads l
    join public.institutions i on i.id = l.institution_id
    where l.institution_id = p_institution_id and l.lost_reason_id is not null and l.deleted_at is null and l.merged_into is null
      and l.lost_at >= (p_from::timestamp at time zone i.time_zone) and l.lost_at < ((p_to + 1)::timestamp at time zone i.time_zone)
      and private.lead_sees((select private.lead_view(p_institution_id)), p_institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
$function$;

CREATE OR REPLACE FUNCTION private.referral_lead_hint(p_institution_id uuid, p_phone text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    select jsonb_build_object('exists', true,
        'id', case when private.lead_sees((select private.lead_view(p_institution_id)), p_institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into,
                                            l.banked_at, l.branch_id) then l.id end,
        'name', case when private.lead_sees((select private.lead_view(p_institution_id)), p_institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into,
                                              l.banked_at, l.branch_id) then l.name end,
        'assignee', (select p.full_name from public.profiles p where p.id = l.assigned_to),
        'referrer', (select r.name from public.referrers r where r.id = l.referred_by_referrer_id))
    from public.leads l
    where l.institution_id = p_institution_id and l.deleted_at is null and l.merged_into is null
      and (l.phone = p_phone or l.alt_phone = p_phone or p_phone = any (l.extra_phones))
    order by l.created_at limit 1
$function$;

CREATE OR REPLACE FUNCTION private.sms_ai_group_rows(p_institution_id uuid, p_skip integer)
 RETURNS TABLE(key text, lead_id uuid, skipped boolean, course_id uuid)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    with t as (select z as tz, (now() at time zone z)::date as today from private.inst_tz(p_institution_id) z),
    b as materialized (
        select l.id, l.admitted_at, l.cancelled_at, l.lost_at, l.created_at, l.last_contacted_at, l.rating,
            (l.next_follow_up_at at time zone t.tz)::date as next_day, t.today, t.tz,
            coalesce(l.admitted_course_id, l.pipeline_course_id, l.course_ids[1]) as course_id,
            coalesce(st.kind, 'open') as kind, coalesce(st.kind, 'open') = 'open' and l.closed_at is null as active,
            l.admitted_at is not null and l.cancelled_at is null as admitted,
            p_skip > 0 and exists (select 1 from public.sms_messages m where m.lead_id = l.id and m.status in ('queued', 'sending', 'sent')
                and m.created_at > now() - make_interval(days => p_skip)) as skipped
        from public.leads l cross join t
        left join public.pipeline_stages st on st.id = l.stage_id
        where l.institution_id = p_institution_id and l.deleted_at is null and l.merged_into is null
          and coalesce(public.bd_mobile(l.phone), public.bd_mobile(l.alt_phone)) is not null
          and private.lead_sees((select private.lead_view(p_institution_id)), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
    )
    select g.key, b.id, b.skipped, b.course_id
    from b cross join lateral (values
        ('call_today', b.active and b.next_day = b.today),
        ('call_late', b.active and b.next_day < b.today),
        ('new_not_called', b.active and b.created_at > now() - interval '3 days' and b.last_contacted_at is null),
        ('quiet_14', b.active and coalesce(b.last_contacted_at, b.created_at) < now() - interval '14 days'),
        ('visit_soon', b.active and exists (select 1 from public.lead_visits v where v.lead_id = b.id and v.status = 'planned'
            and v.planned_at > now() and (v.planned_at at time zone b.tz)::date <= b.today + 1)),
        ('hot', b.active and (b.rating = 'hot' or (public.ai_chance_can_view() and exists (select 1 from public.lead_chances c
            where c.lead_id = b.id and c.level = 'hot')))),
        ('papers_missing', b.admitted and private.papers_missing(b.id) > 0),
        ('new_students', b.admitted and b.admitted_at > now() - interval '7 days'),
        ('not_now_1_6m', b.kind = 'lost' and b.lost_at < now() - interval '1 month' and b.lost_at > now() - interval '6 months')
    ) as g(key, yes)
    where g.yes
$function$;

CREATE OR REPLACE FUNCTION private.sms_lead_rows(p_institution_id uuid, p jsonb)
 RETURNS TABLE(lead_id uuid, name text, phone text, alt_used boolean, raw_phone text, alt_phone text, visible boolean, in_group boolean, got_before boolean, created_at timestamp with time zone, stopped text, course text, stage text, student_ref text, fee_due numeric, owner text, owner_phone text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    grp text := coalesce(p ->> 'group', 'active');
    ids uuid[];
    lim integer := coalesce((private.sms_cfg(p_institution_id) ->> 'max_per_send')::int, 5000);
    q text := nullif(btrim(p ->> 'q'), '');
    stages uuid[];
    courses uuid[];
    mine boolean := coalesce((p ->> 'mine')::boolean, false);
    excl uuid[];
    flt jsonb := case when jsonb_typeof(p -> 'filter') = 'object' and p -> 'filter' <> '{}' then p -> 'filter' end;
    fids uuid[];
begin
    if grp not in ('active', 'not_now', 'admitted') then
        raise exception 'Choose Active, Not Now or Admitted.' using errcode = '22023';
    end if;
    if jsonb_typeof(p -> 'ids') = 'array' then
        ids := (select array_agg(distinct (e #>> '{}')::uuid) from jsonb_array_elements(p -> 'ids') e);
        if coalesce(cardinality(ids), 0) = 0 then
            return;
        end if;
    end if;
    if jsonb_typeof(p -> 'stage_ids') = 'array' then
        stages := (select array_agg((e #>> '{}')::uuid) from jsonb_array_elements(p -> 'stage_ids') e);
    end if;
    if jsonb_typeof(p -> 'course_ids') = 'array' then
        courses := (select array_agg((e #>> '{}')::uuid) from jsonb_array_elements(p -> 'course_ids') e);
    end if;
    if jsonb_typeof(p -> 'exclude') = 'array' then
        excl := (select array_agg((e #>> '{}')::uuid) from jsonb_array_elements(p -> 'exclude') e);
    end if;
    -- the filters of the Leads list (D312). This runs with the server's rights, so an AI level counts only for people
    -- who may see it; whose leads they are is checked below as always
    if ids is null and flt is not null then
        if not public.ai_chance_can_view() then
            flt := flt - 'ai_levels';
        end if;
        fids := array(select (e #>> '{}')::uuid from jsonb_array_elements(
            public.leads_list(flt || jsonb_build_object('ids_only', true, 'closed', 'all', 'limit', 20001)) -> 'ids') e);
    end if;
    return query
    with base as (
        select l.*, st.kind as stage_kind, st.name as stage_name,
            private.lead_sees((select private.lead_view(p_institution_id)), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) as vis,
            public.bd_mobile(l.phone) as m1, public.bd_mobile(l.alt_phone) as m2
        from public.leads l
        left join public.pipeline_stages st on st.id = l.stage_id
        where l.institution_id = p_institution_id and l.deleted_at is null and l.merged_into is null
          and (ids is null or l.id = any (ids))
          and (fids is null or l.id = any (fids))
          and (excl is null or not (l.id = any (excl)))
          and (ids is not null or (
                (q is null or l.name ilike '%' || q || '%' or l.phone like '%' || q || '%' or l.alt_phone like '%' || q || '%')
            and (stages is null or l.stage_id = any (stages))
            and (courses is null or l.course_ids && courses or l.admitted_course_id = any (courses))
            and (not mine or l.assigned_to = auth.uid())
            and case grp
                when 'admitted' then l.admitted_at is not null and l.cancelled_at is null
                when 'not_now' then st.kind = 'lost'
                else coalesce(st.kind, 'open') = 'open' and l.closed_at is null end))
        order by l.created_at desc
        limit lim + 1
    )
    select b.id, b.name, coalesce(b.m1, b.m2), b.m1 is null and b.m2 is not null, b.phone, b.alt_phone, b.vis,
        case grp
            when 'admitted' then b.admitted_at is not null and b.cancelled_at is null
            when 'not_now' then b.stage_kind = 'lost'
            else coalesce(b.stage_kind, 'open') = 'open' and b.closed_at is null end,
        exists (select 1 from public.sms_messages s where s.lead_id = b.id and s.status = 'sent'),
        b.created_at,
        case when coalesce(b.m1, b.m2) is null then null else private.sms_gate_peek(p_institution_id, coalesce(b.m1, b.m2)) end,
        c.name, b.stage_name, b.student_ref,
        case when b.admitted_at is not null then b.fee_due end,
        o.full_name, coalesce(o.phone, o.whatsapp_number)
    from base b
    left join public.courses c on c.id = coalesce(b.admitted_course_id, b.pipeline_course_id, b.course_ids[1])
    left join public.profiles o on o.id = b.assigned_to;
end
$function$;

CREATE OR REPLACE FUNCTION public.referrer_get(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    r public.referrers;
    rewards boolean := private.referrals_can('rewards');
begin
    if not private.referrals_can('view') then
        raise exception 'You don''t have access to Referrals.' using errcode = '42501';
    end if;
    select * into r from public.referrers where id = p_id and institution_id = inst;
    if r.id is null then
        raise exception 'This referrer no longer exists.' using errcode = 'P0002';
    end if;
    return jsonb_build_object(
        'id', r.id, 'name', r.name, 'phone', r.phone, 'whatsapp', r.whatsapp, 'email', r.email,
        'course_id', r.course_id, 'course', (select name from public.courses where id = r.course_id),
        'course_bn', (select name_bn from public.courses where id = r.course_id),
        'course_name_old', r.course_name_old, 'session', r.session, 'passing_year', r.passing_year, 'student_ref', r.student_ref,
        'notes', r.notes, 'ref_code', r.ref_code, 'deleted', r.deleted_at is not null,
        'lead', (select jsonb_build_object('id', l.id, 'name', l.name) from public.leads l where l.id = r.lead_id
                 and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)),
        'can_manage', private.referrals_can('manage'),
        'can_rewards', rewards,
        'counts', jsonb_build_object(
            'referrals', (select count(*) from public.referrals where referrer_id = r.id),
            'leads', (select count(*) from public.leads where referred_by_referrer_id = r.id and deleted_at is null and merged_into is null),
            'admitted', (select count(*) from public.leads where referred_by_referrer_id = r.id and deleted_at is null
                         and merged_into is null and admitted_at is not null),
            'reward_due', case when rewards then (select coalesce(sum(amount), 0) from public.referral_rewards
                                                  where referrer_id = r.id and status = 'due') end),
        'referrals', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'phone', x.phone,
                'course', co.name, 'course_bn', co.name_bn, 'status', x.status, 'reject_reason', x.reject_reason,
                'channel', x.channel, 'created_at', x.created_at, 'lead_id', x.lead_id) order by x.created_at desc), '[]')
            from (select * from public.referrals where referrer_id = r.id order by created_at desc limit 100) x
            left join public.courses co on co.id = x.course_id),
        -- leads credited to this referrer (also those linked from the lead page), newest first
        'leads', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name,
                'course', co.name, 'course_bn', co.name_bn, 'admitted_at', l.admitted_at,
                'visible', private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id),
                'thanked', exists (select 1 from public.referrer_events e where e.referrer_id = r.id and e.kind = 'thanked'
                                   and e.data ->> 'lead_id' = l.id::text)) order by l.created_at desc), '[]')
            from (select * from public.leads where referred_by_referrer_id = r.id and deleted_at is null and merged_into is null
                  order by created_at desc limit 100) l
            left join public.courses co on co.id = coalesce(l.admitted_course_id, l.pipeline_course_id)),
        'rewards', case when rewards then (select coalesce(jsonb_agg(jsonb_build_object('id', w.id, 'kind', w.kind, 'tier_at', w.tier_at,
                'amount', w.amount, 'status', w.status, 'flagged', w.flagged, 'paid_at', w.paid_at, 'method', w.method, 'note', w.note,
                'created_at', w.created_at, 'lead', l.name, 'course', co.name, 'course_bn', co.name_bn) order by w.created_at desc), '[]')
            from public.referral_rewards w left join public.leads l on l.id = w.lead_id left join public.courses co on co.id = w.course_id
            where w.referrer_id = r.id) end,
        'history', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'kind', e.kind, 'body', e.body, 'data', e.data,
                'by', p.full_name, 'at', e.happened_at) order by e.happened_at desc, e.id desc), '[]')
            from (select * from public.referrer_events where referrer_id = r.id order by happened_at desc, id desc limit 100) e
            left join public.profiles p on p.id = e.by_user));
end
$function$;

CREATE OR REPLACE FUNCTION public.students_list(p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
          and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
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
$function$;

CREATE OR REPLACE FUNCTION public.students_summary(p_year_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    month_start timestamptz := date_trunc('month', now() at time zone tz) at time zone tz;
    out jsonb;
begin
    if not public.can_see_students() then
        raise exception 'You can''t see the Students tab.' using errcode = '42501';
    end if;
    select jsonb_build_object(
            'students', count(*),
            'new_month', count(*) filter (where l.admitted_at >= month_start),
            'mine', count(*) filter (where l.assigned_to = auth.uid()),
            'papers_missing', count(*) filter (where private.papers_missing(l.id) > 0),
            'fee_due', count(*) filter (where coalesce(l.fee_due, 0) > 0),
            'steps_ready', count(*) filter (where l.wf_next_ready),
            'not_confirmed', count(*) filter (where l.wf_next is not null),
            'confirmed', count(*) filter (where l.wf_confirmed_at is not null),
            'no_section', count(*) filter (where l.admitted_section_id is null and exists (
                select 1 from public.batch_sections x where x.batch_id = l.admitted_batch_id and x.is_active)))
    into out
    from public.leads l
    where l.institution_id = inst and l.admitted_at is not null and l.deleted_at is null and l.merged_into is null
      and (p_year_id is null or l.academic_year_id = p_year_id)
      and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id);
    return out || jsonb_build_object(
        'seats', coalesce((select jsonb_agg(jsonb_build_object('batch_id', b.id, 'course', c.name, 'batch', b.name,
                    'taken', private.batch_taken(b.id), 'capacity', b.seat_capacity)
                order by c.sort_order, c.name, b.sort_order, b.name)
            from public.batches b join public.courses c on c.id = b.course_id
            where b.institution_id = inst and b.is_active and c.is_active and b.seat_capacity is not null
              and b.status <> 'closed'), '[]'),
        'years', coalesce((select jsonb_agg(jsonb_build_object('id', y.id, 'name', y.name || coalesce(' · ' || v.name, ''), 'status', y.status,
                    'is_current', y.is_current) order by y.start_date desc)
            from public.academic_years y left join public.institution_levels v on v.id = y.level_id
            where y.institution_id = inst and y.status <> 'archived'), '[]'));
end
$function$;

CREATE OR REPLACE FUNCTION public.sync_phone_calls(p_device_id text, p_calls jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    me uuid := auth.uid();
    cfg jsonb := private.setting(inst, 'call_sync');
    c jsonb;
    dir text;
    lead uuid;
    hand uuid;
    added integer := 0;
    matched integer := 0;
    held integer := 0;
    ignored integer := 0;
    v_at timestamptz;
begin
    if not public.can_sync_calls() or not public.can_write() then
        raise exception 'Call log sync is not turned on for you.' using errcode = '42501';
    end if;
    if coalesce(p_device_id, '') = '' or jsonb_typeof(p_calls) <> 'array' or jsonb_array_length(p_calls) > 200 then
        raise exception 'Send at most 200 calls with this phone''s id.' using errcode = '22023';
    end if;
    for c in select * from jsonb_array_elements(p_calls) loop
        dir := c ->> 'direction';
        v_at := (c ->> 'called_at')::timestamptz;
        if dir not in ('outgoing', 'incoming', 'missed', 'rejected') or coalesce(c ->> 'hash', '') !~ '^[0-9a-f]{64}$'
           or coalesce(c ->> 'id', '') = '' or v_at is null or v_at > now() + interval '5 minutes'
           or (dir <> 'outgoing' and not coalesce((cfg ->> 'incoming')::boolean, true))
           or exists (select 1 from public.call_logs where user_id = me and device_id = p_device_id and device_call_id = c ->> 'id') then
            ignored := ignored + 1;
            continue;
        end if;
        select l.id into lead from public.leads l
        where l.institution_id = inst and l.deleted_at is null and l.merged_into is null
          and (l.phone_hash = c ->> 'hash' or l.alt_phone_hash = c ->> 'hash' or (c ->> 'hash') = any (l.extra_phone_hashes))
          and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
        order by l.updated_at desc limit 1;
        if lead is null then
            if coalesce((cfg ->> 'hold_calls')::boolean, true)
               and v_at > now() - make_interval(days => greatest(coalesce((cfg ->> 'hold_days')::int, 15), 1)) then
                insert into public.held_calls (institution_id, user_id, device_id, device_call_id, phone_hash, direction, duration_sec,
                    called_at, sim_label)
                values (inst, me, p_device_id, c ->> 'id', c ->> 'hash', dir, (c ->> 'duration_sec')::int, v_at, left(c ->> 'sim', 60))
                on conflict do nothing;
                held := held + 1;
            else
                ignored := ignored + 1;
            end if;
            continue;
        end if;
        -- a hand-written call by me within ±10 minutes takes the phone's details
        select id into hand from public.call_logs
        where lead_id = lead and user_id = me and device_call_id is null and channel = 'phone' and deleted_at is null
          and called_at between v_at - interval '10 minutes' and v_at + interval '10 minutes'
        order by abs(extract(epoch from called_at - v_at)) limit 1;
        if hand is not null then
            update public.call_logs set device_id = p_device_id, device_call_id = c ->> 'id', duration_sec = (c ->> 'duration_sec')::int,
                direction = dir, sim_label = left(c ->> 'sim', 60), phone_verified = true
            where id = hand;
            matched := matched + 1;
            continue;
        end if;
        insert into public.call_logs (institution_id, lead_id, user_id, called_at, outcome, duration_sec, direction, source, channel,
            device_id, device_call_id, sim_label, phone_verified)
        values (inst, lead, me, v_at,
            private.phone_outcome(dir, (c ->> 'duration_sec')::int, coalesce((cfg ->> 'connected_min_sec')::int, 5)),
            (c ->> 'duration_sec')::int, dir, 'phone', 'phone', p_device_id, c ->> 'id', left(c ->> 'sim', 60), true)
        on conflict (user_id, device_id, device_call_id) where device_call_id is not null do nothing;
        added := added + 1;
    end loop;
    return jsonb_build_object('added', added, 'matched', matched, 'held', held, 'ignored', ignored);
end
$function$;

CREATE OR REPLACE FUNCTION public.team_lost(p_from date, p_to date, p_limit integer DEFAULT 300)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    tz text;
    t0 timestamptz;
    t1 timestamptz;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    perform private.check_period(p_from, p_to);
    tz := private.inst_tz(inst);
    t0 := p_from::timestamp at time zone tz;
    t1 := (p_to + 1)::timestamp at time zone tz;
    return (
        with moves as (
            select h.id, h.changed_by, h.changed_at, h.note, l.id as lead_id, l.name as lead, ls.kind <> 'lost' as reopened,
                rs.name as reason, rs.name_bn as reason_bn
            from public.lead_stage_history h
            join public.pipeline_stages st on st.id = h.to_stage_id and st.kind = 'lost'
            join public.leads l on l.id = h.lead_id
            join public.pipeline_stages ls on ls.id = l.stage_id
            left join public.lost_reasons rs on rs.id = l.lost_reason_id
            where h.institution_id = inst and h.changed_at >= t0 and h.changed_at < t1 and h.changed_by is not null
              and public.can_see_activity(h.changed_by)
              and private.lead_sees((select private.lead_view(inst)), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
        )
        select jsonb_build_object('total', (select count(*) from moves),
            'shown', least((select count(*) from moves), greatest(coalesce(p_limit, 300), 1)),
            'rows', coalesce((select jsonb_agg(jsonb_build_object('user_id', x.changed_by, 'name', coalesce(pr.full_name, '—'),
                    'lead_id', x.lead_id, 'lead', x.lead, 'at', x.changed_at, 'note', x.note, 'reason', x.reason, 'reason_bn', x.reason_bn,
                    'reopened', x.reopened) order by x.changed_at desc)
                from (select * from moves order by changed_at desc limit greatest(coalesce(p_limit, 300), 1)) x
                left join public.profiles pr on pr.id = x.changed_by), '[]'))
    );
end
$function$;

CREATE OR REPLACE FUNCTION public.template_context(p_lead_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
        and private.lead_sees((select private.lead_view(inst)), inst, x.assigned_to, x.created_by, x.course_ids, x.deleted_at, x.merged_into, x.banked_at, x.branch_id);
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
$function$;

CREATE OR REPLACE FUNCTION public.templates_list(p_channel text DEFAULT NULL::text, p_lead_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    me uuid := auth.uid();
    cfg jsonb;
    courses uuid[];
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    cfg := private.setting(inst, 'message_templates');
    if p_lead_id is not null then
        select l.course_ids || coalesce(array[l.pipeline_course_id], '{}') into courses from public.leads l
        where l.id = p_lead_id and l.institution_id = inst
          and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id);
        if not found then
            raise exception 'Lead not found.' using errcode = 'P0002';
        end if;
    end if;
    return jsonb_build_object(
        'enabled', coalesce((cfg ->> 'enabled')::boolean, true),
        'tap', coalesce(cfg ->> 'tap', 'sheet'),
        'can_use', private.can_use_templates(inst, me),
        'can_manage', public.has_permission('settings.manage'),
        'settings', case when public.has_permission('settings.manage') then cfg end,
        'templates', case when private.can_use_templates(inst, me) or public.has_permission('settings.manage') then
            coalesce((select jsonb_agg(private.template_row(t) order by
                    case when p_lead_id is null then 0 else -t.use_count end, not t.is_shared, t.sort_order, lower(t.name))
                from public.message_templates t
                where t.institution_id = inst and (t.is_shared or t.owner_id = me)
                  and (p_lead_id is null or (t.is_active
                       and (p_channel is null or p_channel = any (t.channels))
                       and (cardinality(t.course_ids) = 0 or t.course_ids && courses)))), '[]')
            else '[]' end);
end
$function$;

CREATE OR REPLACE FUNCTION public.test_get(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    t public.admission_tests;
    v_merit jsonb;
begin
    select * into t from public.admission_tests where id = p_id and institution_id = inst;
    if t.id is null or not public.is_active_member() then
        raise exception 'Test not found.' using errcode = 'P0002';
    end if;
    select list into v_merit from public.merit_lists where test_id = t.id and is_current;
    return private.test_row(t) || jsonb_build_object(
        'can_manage', public.has_permission('tests.manage') and public.can_write(),
        'can_mark', (public.has_permission('tests.marks_entry') or public.has_permission('tests.manage')) and public.can_write(),
        'candidates', coalesce((select jsonb_agg(jsonb_build_object('lead_id', m.lead_id, 'lead', l.name, 'phone', l.phone,
                'admit_card_no', m.admit_card_no, 'room', m.room, 'marks', m.marks, 'absent', m.absent,
                'slot_at', sl.starts_at, 'self_booked', m.self_booked, 'answer', oa.answer,
                'rank', r.rank, 'status', x ->> 'status', 'wait_no', (x ->> 'wait_no')::int)
                order by r.rank nulls last, length(m.admit_card_no), m.admit_card_no)
            from public.test_marks m
            join public.leads l on l.id = m.lead_id
            left join public.test_slots sl on sl.id = m.slot_id
            left join public.offer_answers oa on oa.test_id = m.test_id and oa.lead_id = m.lead_id
            left join private.test_rank(t.id) r on r.lead_id = m.lead_id
            left join lateral (select y from jsonb_array_elements(coalesce(v_merit, '[]')) y where y ->> 'lead_id' = m.lead_id::text) z(x) on true
            where m.test_id = t.id
              and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)), '[]'));
end
$function$;

CREATE OR REPLACE FUNCTION public.today_visits()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    day_end timestamptz := (((now() at time zone tz)::date + 1)::timestamp) at time zone tz;
begin
    if not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return coalesce((
        select jsonb_agg(jsonb_build_object('lead_id', l.id, 'name', l.name, 'phone', l.phone, 'at', v.planned_at,
                                            'late', v.planned_at < now(), 'note', v.note) order by v.planned_at)
        from public.lead_visits v join public.leads l on l.id = v.lead_id
        where v.institution_id = inst and v.status = 'planned' and v.planned_at < day_end
          and l.deleted_at is null and l.merged_into is null
          and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)), '[]');
end
$function$;

CREATE OR REPLACE FUNCTION public.touch_lead(p_lead_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
    insert into public.lead_views (institution_id, user_id, lead_id)
    select l.institution_id, auth.uid(), l.id from public.leads l
    where l.id = p_lead_id and l.institution_id = public.current_institution_id() and public.is_active_member()
      and private.lead_sees((select private.lead_view(public.current_institution_id())), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
    on conflict (user_id, lead_id) do update set viewed_at = now()
$function$;

CREATE OR REPLACE FUNCTION public.waitlist_list(p_year_id uuid DEFAULT NULL::uuid, p_course_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return jsonb_build_object('can_edit', public.can_mark_admitted(),
        'rows', coalesce((select jsonb_agg(private.waitlist_row(e)
                order by c.sort_order, c.name, b.name nulls last, e.status desc, e.priority desc, e.added_at, e.id)
            from public.waitlist_entries e
            join public.leads l on l.id = e.lead_id
            left join public.courses c on c.id = e.course_id
            left join public.batches b on b.id = e.batch_id
            where e.institution_id = inst and e.status in ('waiting', 'offered')
              and (p_year_id is null or e.academic_year_id is not distinct from p_year_id)
              and (p_course_id is null or e.course_id = p_course_id)
              and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)), '[]'));
end
$function$;

CREATE OR REPLACE FUNCTION public.whatsapp_log(p_from date, p_to date, p_kind text DEFAULT 'all'::text, p_before timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    rows jsonb;
    summary jsonb;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if coalesce(p_kind, 'all') not in ('all', 'calls', 'messages') then
        raise exception 'Unknown kind.' using errcode = '22023';
    end if;
    with base as (
        select c.*, l.name as lead_name, coalesce(l.phone, l.whatsapp_number, '@' || l.whatsapp_username) as contact
        from public.call_logs c
        join public.leads l on l.id = c.lead_id
        where c.institution_id = inst and c.channel = 'whatsapp' and c.deleted_at is null
          and c.called_at >= (p_from::timestamp at time zone tz) and c.called_at < ((p_to + 1)::timestamp at time zone tz)
          and l.deleted_at is null and l.merged_into is null
          and private.lead_sees((select private.lead_view(inst)), inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
          and (coalesce(p_kind, 'all') = 'all' or (p_kind = 'messages') = (c.media = 'message'))
    )
    select
        (select coalesce(jsonb_agg(jsonb_build_object(
                'id', b.id, 'at', b.called_at, 'lead_id', b.lead_id, 'lead', b.lead_name, 'contact', b.contact,
                'user', private.person_name(b.user_id), 'direction', b.direction, 'media', b.media, 'outcome', b.outcome,
                'duration_sec', b.duration_sec, 'notes', b.notes,
                'can_delete', b.source = 'app' and b.device_call_id is null and private.can_delete_entry(b.user_id, b.created_at))
                order by b.called_at desc, b.id), '[]')
         from (select * from base where p_before is null or called_at < p_before order by called_at desc, id limit 40) b),
        jsonb_build_object(
            'calls', (select count(*) from base where media <> 'message'),
            'connected', (select count(*) from base where media <> 'message' and outcome = 'connected'),
            'messages', (select count(*) from base where media = 'message'))
    into rows, summary;
    return jsonb_build_object('rows', rows, 'summary', summary);
end
$function$;

CREATE OR REPLACE FUNCTION public.leads_added(p_from date, p_to date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := public.current_institution_id();
    tz text;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    perform private.check_period(p_from, p_to);
    tz := private.inst_tz(inst);
    return coalesce((
        select jsonb_agg(jsonb_build_object('user_id', g.created_by, 'name', coalesce(pr.full_name, '—'), 'total', g.total,
                'imported', g.imported) order by g.total desc)
        from (select l.created_by, count(*) as total, count(*) filter (where l.import_batch_id is not null) as imported
              from public.leads l
              where l.institution_id = inst and l.deleted_at is null and l.created_by is not null
                and l.created_at >= p_from::timestamp at time zone tz and l.created_at < (p_to + 1)::timestamp at time zone tz
              group by l.created_by offset 0) g
        left join public.profiles pr on pr.id = g.created_by
        -- asked once per person, not once per lead: offset 0 keeps the test out of the count (D396)
        where public.can_see_activity(g.created_by)), '[]');
end
$function$;

CREATE OR REPLACE FUNCTION private.contrib_shares(p_lead uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
    if exists (select 1 from public.admission_shares where lead_id = p_lead) then
        return (select jsonb_build_object('method', min(s.method), 'shares', jsonb_agg(jsonb_build_object('user_id', s.user_id,
                'name', coalesce(p.full_name, '—'), 'share', s.share, 'reason', s.reason) order by s.share desc))
            from public.admission_shares s left join public.profiles p on p.id = s.user_id where s.lead_id = p_lead);
    end if;
    -- the work is counted once, not once for the total and again for the shares (D396)
    return coalesce((with w as materialized (select x.*, sum(x.points) over () as total from private.contrib_work(p_lead) x)
        select jsonb_build_object('method', 'auto', 'shares', jsonb_agg(jsonb_build_object('user_id', w.user_id,
            'name', coalesce(p.full_name, '—'), 'share', round(w.points / w.total, 4),
            'reason', concat_ws(' · ',
                case when w.calls > 0 then w.calls || ' calls' end,
                case when w.talked > 0 then w.talked || ' talked' end,
                case when w.talk_min > 0 then w.talk_min || ' min' end,
                case when w.notes > 0 then w.notes || ' notes' end,
                case when w.moves > 0 then w.moves || ' stage moves' end,
                case when w.visits > 0 then w.visits || ' visits' end,
                case when w.pressed then 'pressed Admitted' end)) order by w.points desc))
        from w left join public.profiles p on p.id = w.user_id where w.points > 0 having count(*) > 0),
        jsonb_build_object('method', 'none', 'shares', '[]'::jsonb));
end
$function$;

CREATE OR REPLACE FUNCTION private.contrib_rows(p_institution_id uuid, p_from date, p_to date, p_course uuid)
 RETURNS TABLE(lead_id uuid, name text, student_ref text, course text, course_bn text, source text, source_bn text, admitted_at timestamp with time zone, method text, shares jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    select l.id, l.name, l.student_ref, c.name, c.name_bn, s.name, s.name_bn, l.admitted_at,
        x ->> 'method', x -> 'shares'
    from public.leads l
    left join public.courses c on c.id = l.admitted_course_id
    left join public.lead_sources s on s.id = l.source_id
    cross join lateral (select private.contrib_shares(l.id) as x) z
    where l.institution_id = p_institution_id and l.admitted_at is not null and l.cancelled_at is null and l.deleted_at is null
      and l.admitted_at >= p_from::timestamp at time zone (select private.inst_tz(p_institution_id))
      and l.admitted_at < (p_to + 1)::timestamp at time zone (select private.inst_tz(p_institution_id))
      and (p_course is null or l.admitted_course_id = p_course)
$function$;

CREATE OR REPLACE FUNCTION private.sms_ai_group_rows(p_institution_id uuid, p_skip integer)
 RETURNS TABLE(key text, lead_id uuid, skipped boolean, course_id uuid)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    with t as (select z as tz, (now() at time zone z)::date as today from private.inst_tz(p_institution_id) z),
    b as materialized (
        select l.id, l.admitted_at, l.cancelled_at, l.lost_at, l.created_at, l.last_contacted_at, l.rating,
            (l.next_follow_up_at at time zone t.tz)::date as next_day, t.today, t.tz,
            coalesce(l.admitted_course_id, l.pipeline_course_id, l.course_ids[1]) as course_id,
            coalesce(st.kind, 'open') as kind, coalesce(st.kind, 'open') = 'open' and l.closed_at is null as active,
            l.admitted_at is not null and l.cancelled_at is null as admitted,
            p_skip > 0 and exists (select 1 from public.sms_messages m where m.lead_id = l.id and m.status in ('queued', 'sending', 'sent')
                and m.created_at > now() - make_interval(days => p_skip)) as skipped
        from public.leads l cross join t
        left join public.pipeline_stages st on st.id = l.stage_id
        where l.institution_id = p_institution_id and l.deleted_at is null and l.merged_into is null
          and coalesce(public.bd_mobile(l.phone), public.bd_mobile(l.alt_phone)) is not null
          and private.lead_sees((select private.lead_view(p_institution_id)), l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
    )
    select g.key, b.id, b.skipped, b.course_id
    from b cross join lateral (values
        ('call_today', b.active and b.next_day = b.today),
        ('call_late', b.active and b.next_day < b.today),
        ('new_not_called', b.active and b.created_at > now() - interval '3 days' and b.last_contacted_at is null),
        ('quiet_14', b.active and coalesce(b.last_contacted_at, b.created_at) < now() - interval '14 days'),
        ('visit_soon', b.active and exists (select 1 from public.lead_visits v where v.lead_id = b.id and v.status = 'planned'
            and v.planned_at > now() and (v.planned_at at time zone b.tz)::date <= b.today + 1)),
        ('hot', b.active and (b.rating = 'hot' or ((select public.ai_chance_can_view()) and exists (select 1 from public.lead_chances c
            where c.lead_id = b.id and c.level = 'hot')))),
        ('papers_missing', b.admitted and private.papers_missing(b.id) > 0),
        ('new_students', b.admitted and b.admitted_at > now() - interval '7 days'),
        ('not_now_1_6m', b.kind = 'lost' and b.lost_at < now() - interval '1 month' and b.lost_at > now() - interval '6 months')
    ) as g(key, yes)
    where g.yes
$function$;


-- The planner thinks the visibility rules are far more expensive than they are and compiles big reports to machine code:
-- 7 seconds of compiling for 1 second of work. New connections do without; the role's setting reaches the API at once.
do $$
begin
    execute format('alter database %I set jit = off', current_database());
exception when insufficient_privilege then
    raise notice 'jit stays as it is for the database';
end
$$;
do $$
begin
    alter role authenticated set jit = off;
exception when insufficient_privilege then
    raise notice 'jit stays as it is for the role';
end
$$;

-- A background job goes on when one institution, person or lead fails: what failed is written down, the rest is done.
-- lint: platform-table tick_errors
create table private.tick_errors (
    id bigint generated always as identity primary key,
    tick text not null,
    tenant_id uuid references public.institutions (id) on delete cascade, -- null: not known
    error text not null,
    times integer not null default 1,
    first_at timestamptz not null default now(),
    last_at timestamptz not null default now()
);
create unique index tick_errors_tenant_key on private.tick_errors (tenant_id, tick) nulls not distinct;
alter table private.tick_errors enable row level security;
revoke all on private.tick_errors from public, anon, authenticated;

-- p_item: the row the job was working on; its institution is found in it
create or replace function private.tick_failed(p_tick text, p_item jsonb, p_error text) returns void
language plpgsql security definer set search_path = '' as $$
declare
    v_inst uuid;
begin
    raise warning '% skipped one: %', p_tick, p_error;
    if jsonb_typeof(p_item) = 'object' then
        select i.id into v_inst from public.institutions i
        where i.id::text = coalesce(p_item ->> 'institution_id', p_item ->> 'inst', p_item ->> 'id');
    end if;
    insert into private.tick_errors as t (tick, tenant_id, error) values (p_tick, v_inst, left(coalesce(p_error, ''), 300))
    on conflict (tenant_id, tick) do update set error = excluded.error, last_at = now(),
        -- a new count after a quiet day
        times = case when t.last_at < now() - interval '1 day' then 1 else t.times + 1 end,
        first_at = case when t.last_at < now() - interval '1 day' then now() else t.first_at end;
exception when others then
    raise warning '%: the failure could not be written down: %', p_tick, sqlerrm;
end
$$;
revoke all on function private.tick_failed(text, jsonb, text) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION private.ai_chance_daily()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    r record;
    cfg jsonb;
    n integer;
    total integer := 0;
    lid uuid;
begin
    for r in select i.id, i.time_zone from public.institutions i
             where private.module_enabled(i.id, 'ai') loop
        begin
        cfg := private.ai_chance_cfg(r.id);
        continue when not coalesce((cfg ->> 'enabled')::boolean, true) or not coalesce((cfg #>> '{daily_run,on}')::boolean, true);
        continue when extract(hour from now() at time zone r.time_zone)::int <> coalesce((cfg #>> '{daily_run,hour}')::int, 7);
        continue when exists (select 1 from public.ai_chance_runs x where x.institution_id = r.id
                              and x.last_daily = (now() at time zone r.time_zone)::date);
        continue when not private.ai_chance_ready(r.id);
        n := 0;
        for lid in
            select g.lead_id from private.ai_chance_group(r.id, 'changed', null) g where coalesce((cfg #>> '{daily_run,changed}')::boolean, true)
            union
            select g.lead_id from private.ai_chance_group(r.id, 'never', null) g where coalesce((cfg #>> '{daily_run,never}')::boolean, false)
            union
            select g.lead_id from private.ai_chance_group(r.id, 'older', coalesce((cfg #>> '{daily_run,older_days}')::int, 15)) g
            where coalesce((cfg #>> '{daily_run,older}')::boolean, false)
            limit 5000
        loop
            perform private.ai_chance_enqueue(r.id, lid, 'auto', now());
            n := n + 1;
        end loop;
        insert into public.ai_chance_runs (institution_id, last_daily, last_daily_at, last_daily_queued)
        values (r.id, (now() at time zone r.time_zone)::date, now(), n)
        on conflict (institution_id) do update set last_daily = excluded.last_daily, last_daily_at = now(), last_daily_queued = n;
        total := total + n;
        exception when others then
            perform private.tick_failed('ai_chance_daily', to_jsonb(r), sqlerrm);
        end;
    end loop;
    if total > 0 then
        perform private.ai_kick(true);
    end if;
    return total;
end
$function$;

CREATE OR REPLACE FUNCTION private.announcements_tick()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    a public.announcements;
    m record;
    n integer := 0;
begin
    for a in select * from public.announcements where push and pushed_at is null and starts_at <= now()
             and (ends_at is null or ends_at > now()) loop
        begin
        update public.announcements set pushed_at = now() where id = a.id;
        for m in select ms.institution_id, ms.user_id from public.memberships ms
                 join public.institutions i on i.id = ms.institution_id
                 where ms.status = 'active' and i.status not in ('deleted', 'pending_deletion', 'suspended')
                   and private.announcement_for(a.audience, ms.institution_id, ms.role_key) loop
            perform private.notify_i18n(m.institution_id, m.user_id, 'announcement', jsonb_build_object(
                'en', jsonb_build_object('title', a.title_en, 'body', left(a.body_en, 200)),
                'bn', jsonb_build_object('title', a.title_bn, 'body', left(a.body_bn, 200))),
                jsonb_build_object('route', coalesce(case when a.button_url like '/%' then a.button_url end, '/')),
                'announcement:' || a.id, a.severity = 'critical');
            n := n + 1;
        end loop;
        exception when others then
            perform private.tick_failed('announcements_tick', to_jsonb(a), sqlerrm);
        end;
    end loop;
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.approvals_tick()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    r public.approval_requests;
begin
    for r in select * from public.approval_requests where status = 'pending'
             and step_started_at + make_interval(hours => timeout_hours) <= now() for update skip locked loop
        begin
        if not r.escalated then
            update public.approval_requests set escalated = true, step_started_at = clock_timestamp() where id = r.id returning * into r;
            if r.lead_id is not null then
                insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
                values (r.institution_id, r.lead_id, null, 'approval_escalated', jsonb_build_object('request_id', r.id,
                    'kind', r.subject_kind, 'summary', r.summary, 'step', r.current_step));
            end if;
            perform private.approval_tell_step(r);
        else
            update public.approval_requests set status = 'expired', decided_at = now() where id = r.id returning * into r;
            perform private.approval_drop(r, 'expired', 'No answer in time');
            if r.lead_id is not null then
                insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
                values (r.institution_id, r.lead_id, null, 'approval_expired', jsonb_build_object('request_id', r.id,
                    'kind', r.subject_kind, 'summary', r.summary));
            end if;
            perform private.approval_tell_requester(r, '⌛ No answer in time: ', '⌛ সময়মতো উত্তর আসেনি: ', null);
        end if;
        exception when others then
            perform private.tick_failed('approvals_tick', to_jsonb(r), sqlerrm);
        end;
    end loop;
end
$function$;

CREATE OR REPLACE FUNCTION private.billing_daily()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    r record;
    v public.plan_versions;
    i public.invoices;
    d integer;
    n integer := 0;
begin
    for r in select id, trial_ends_at from public.institutions
             where status = 'trial' and not is_practice and trial_ends_at between now() and now() + interval '7 days 1 hour' loop
        begin
        d := ceil(extract(epoch from r.trial_ends_at - now()) / 86400)::int;
        if d in (7, 3, 1) then
            perform private.billing_notice(r.id, 'trial-' || d, jsonb_build_object(
                'en', jsonb_build_object('title', format('Your trial ends in %s day%s', d, case when d = 1 then '' else 's' end),
                    'body', 'Choose a plan under More → Plan and usage to keep working.'),
                'bn', jsonb_build_object('title', format('আপনার ট্রায়াল %s দিনে শেষ হবে', d),
                    'body', 'কাজ চালু রাখতে More → প্ল্যান ও ব্যবহার থেকে একটি প্ল্যান বেছে নিন।')));
            n := n + 1;
        end if;
        exception when others then
            perform private.tick_failed('billing_daily', to_jsonb(r), sqlerrm);
        end;
    end loop;
    for r in select s.institution_id, coalesce(s.next_plan_version_id, s.plan_version_id) plan_version_id,
                    coalesce(s.next_period, s.period) period, i2.paid_until
             from public.subscriptions s
             join public.institutions i2 on i2.id = s.institution_id
             where i2.status = 'active' and not i2.is_practice and s.auto_renew
               and i2.paid_until between now() and now() + interval '7 days'
               and not exists (select 1 from public.invoices x where x.institution_id = s.institution_id and x.kind = 'renewal'
                               and x.period_start = i2.paid_until and x.status in ('open', 'paid')) loop
        begin
        select * into v from public.plan_versions where id = r.plan_version_id;
        continue when coalesce(case when r.period = 'yearly' then v.price_yearly_bdt else v.price_monthly_bdt end, 0) <= 0;
        i := private.invoice_create(r.institution_id, 'renewal', v, r.period, null, r.paid_until, '{}');
        update public.invoices set due_at = r.paid_until where id = i.id;
        perform private.billing_notice(r.institution_id, 'renewal-' || i.number, jsonb_build_object(
            'en', jsonb_build_object('title', format('Your plan renews on %s', to_char(r.paid_until at time zone 'Asia/Dhaka', 'DD Mon')),
                'body', format('Pay ৳%s under More → Plan and usage.', i.total)),
            'bn', jsonb_build_object('title', format('%s তারিখে প্ল্যান নবায়ন', to_char(r.paid_until at time zone 'Asia/Dhaka', 'DD Mon')),
                'body', format('More → প্ল্যান ও ব্যবহার থেকে ৳%s পরিশোধ করুন।', i.total))));
        n := n + 1;
        exception when others then
            perform private.tick_failed('billing_daily', to_jsonb(r), sqlerrm);
        end;
    end loop;
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.credit_level_tick()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    i record;
    r record;
    m record;
begin
    for i in select x.id, private.inst_tz(x.id) as tz from public.institutions x where x.status in ('trial', 'active', 'past_due', 'grace') loop
        begin
        continue when not private.credits_on(i.id) or not coalesce((private.credit_cfg(i.id) ->> 'rank_on')::boolean, true);
        for r in select * from private.credit_board(i.id, private.credit_start(i.id), (now() at time zone i.tz)::date) loop
            select * into m from private.credit_milestones(i.id) where value <= r.total order by value desc limit 1;
            continue when not found;
            perform private.notify_i18n(i.id, r.user_id, 'leaderboard',
                jsonb_build_object(
                    'en', jsonb_build_object('title', m.icon || ' You reached ' || m.name || '!', 'body', r.total || ' credits in all. Next level: keep going!'),
                    'bn', jsonb_build_object('title', m.icon || ' আপনি ' || m.name || ' এ পৌঁছেছেন!', 'body', 'মোট ' || r.total || ' ক্রেডিট। পরের ধাপে চলুন!')),
                jsonb_build_object('route', '/leaderboard'), 'lb-level:' || m.value);
        end loop;
        exception when others then
            perform private.tick_failed('credit_level_tick', to_jsonb(i), sqlerrm);
        end;
    end loop;
end
$function$;

CREATE OR REPLACE FUNCTION private.credit_tick()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    i record;
    cfg jsonb;
    lt timestamp;
    today date;
    wk date;
    w record;
    r record;
    above integer;
begin
    delete from public.credit_cache where made_at < now() - interval '1 hour';
    for i in select x.id, private.inst_tz(x.id) as tz from public.institutions x where x.status in ('trial', 'active', 'past_due', 'grace') loop
        begin
        continue when not private.credits_on(i.id);
        cfg := private.credit_cfg(i.id);
        lt := now() at time zone i.tz;
        today := lt::date;
        wk := private.week_start(today);
        -- 👑 winner (default Friday 14)
        if coalesce((cfg -> 'winner' ->> 'on')::boolean, true)
           and extract(dow from lt) = coalesce((cfg -> 'winner' ->> 'dow')::int, 5)
           and extract(hour from lt) = coalesce((cfg -> 'winner' ->> 'hour')::int, 14) then
            select * into w from private.credit_board(i.id, wk, today) where rank = 1 order by user_id limit 1;
            if found then
                insert into public.credit_winners (institution_id, week_start, user_id, total) values (i.id, wk, w.user_id, w.total)
                on conflict (institution_id, week_start) do update set user_id = excluded.user_id, total = excluded.total;
                for r in select * from private.credit_board(i.id, wk, today) loop
                    if r.user_id = w.user_id then
                        perform private.notify_i18n(i.id, r.user_id, 'leaderboard',
                            jsonb_build_object('en', jsonb_build_object('title', '👑 You are the winner of the week!', 'body', r.total || ' credits. Well done!'),
                                               'bn', jsonb_build_object('title', '👑 আপনি এই সপ্তাহের বিজয়ী!', 'body', r.total || ' ক্রেডিট। দারুণ!')),
                            jsonb_build_object('route', '/leaderboard'), 'lb-winner:' || wk);
                    else
                        perform private.notify_i18n(i.id, r.user_id, 'leaderboard',
                            jsonb_build_object(
                                'en', jsonb_build_object('title', '🏆 This week''s top: ' || coalesce(split_part((select full_name from public.profiles
                                    where id = w.user_id), ' ', 1), '—') || ' (' || w.total || ' credits)',
                                    'body', 'You are #' || r.rank || ' with ' || r.total || ' credits.'),
                                'bn', jsonb_build_object('title', '🏆 এই সপ্তাহের শীর্ষে: ' || coalesce(split_part((select full_name from public.profiles
                                    where id = w.user_id), ' ', 1), '—') || ' (' || w.total || ' ক্রেডিট)',
                                    'body', 'আপনি #' || r.rank || ', ' || r.total || ' ক্রেডিট।')),
                            jsonb_build_object('route', '/leaderboard'), 'lb-winner:' || wk);
                    end if;
                end loop;
            end if;
        end if;
        -- 🥇 top three, 09:00–21:59, once per rank a day
        if coalesce((cfg ->> 'rank_on')::boolean, true) and extract(hour from lt) between 9 and 21 then
            for r in select * from private.credit_board(i.id, wk, today) where rank <= 3 loop
                perform private.notify_i18n(i.id, r.user_id, 'leaderboard',
                    jsonb_build_object(
                        'en', jsonb_build_object('title', (array['🥇', '🥈', '🥉'])[r.rank] || ' You are now #' || r.rank || ' this week!',
                            'body', r.total || ' credits. Keep going!'),
                        'bn', jsonb_build_object('title', (array['🥇', '🥈', '🥉'])[r.rank] || ' আপনি এখন এই সপ্তাহে #' || r.rank || '!',
                            'body', r.total || ' ক্রেডিট। চালিয়ে যান!')),
                    jsonb_build_object('route', '/leaderboard'), 'lb-rank:' || today || ':' || r.rank);
            end loop;
        end if;
        -- 💪 nudge (default 16:00, gap 50)
        if coalesce((cfg -> 'nudge' ->> 'on')::boolean, true) and extract(hour from lt) = coalesce((cfg -> 'nudge' ->> 'hour')::int, 16) then
            for r in select * from private.credit_board(i.id, wk, today) where rank > 1 loop
                select min(b.total) into above from private.credit_board(i.id, wk, today) b where b.total > r.total;
                continue when above is null or above - r.total > coalesce((cfg -> 'nudge' ->> 'gap')::int, 50);
                perform private.notify_i18n(i.id, r.user_id, 'leaderboard',
                    jsonb_build_object(
                        'en', jsonb_build_object('title', '💪 Only ' || (above - r.total) || ' credits to #' || (r.rank - 1) || '!',
                            'body', 'You are #' || r.rank || ' this week with ' || r.total || ' credits. A few more calls today?'),
                        'bn', jsonb_build_object('title', '💪 #' || (r.rank - 1) || ' হতে আর মাত্র ' || (above - r.total) || ' ক্রেডিট!',
                            'body', 'এই সপ্তাহে আপনি #' || r.rank || ', ' || r.total || ' ক্রেডিট। আজ আর কয়েকটা কল?')),
                    jsonb_build_object('route', '/leaderboard'), 'lb-nudge:' || today);
            end loop;
        end if;
        exception when others then
            perform private.tick_failed('credit_tick', to_jsonb(i), sqlerrm);
        end;
    end loop;
end
$function$;

CREATE OR REPLACE FUNCTION private.credits_daily()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    lot record;
    r record;
    k text;
    n integer := 0;
begin
    for lot in select id, institution_id, kind, remaining, reason from public.credit_ledger
               where remaining > 0 and expires_at is not null and expires_at <= now() for update loop
        begin
        update public.credit_ledger set remaining = 0 where id = lot.id;
        insert into public.credit_ledger (institution_id, kind, delta, reason, ref)
        values (lot.institution_id, lot.kind, -lot.remaining, 'expiry', lot.reason);
        update public.credit_wallets set balance = greatest(balance - lot.remaining, 0),
            reference = greatest(reference - lot.remaining, 0), updated_at = now()
        where institution_id = lot.institution_id and kind = lot.kind;
        n := n + 1;
        exception when others then
            perform private.tick_failed('credits_daily', to_jsonb(lot), sqlerrm);
        end;
    end loop;
    for r in select s.institution_id, v.included_credits from public.subscriptions s
             join public.plan_versions v on v.id = s.plan_version_id
             join public.institutions i on i.id = s.institution_id
             where i.status in ('trial', 'active', 'past_due') and not i.is_practice and v.included_credits <> '{}' loop
        begin
        foreach k in array array['sms', 'ai'] loop
            continue when coalesce((r.included_credits ->> k)::int, 0) <= 0;
            continue when exists (select 1 from public.credit_wallets w where w.institution_id = r.institution_id and w.kind = k
                                  and w.included_at > now() - interval '1 month');
            -- the previous month's included lot ends now
            update public.credit_ledger set expires_at = now() where institution_id = r.institution_id and kind = k
                and reason = 'included' and remaining > 0;
            perform private.credit_expire_now(r.institution_id, k);
            perform private.credit_add(r.institution_id, k, (r.included_credits ->> k)::int, 'included', to_char(now(), 'YYYY-MM'),
                now() + interval '1 month' + interval '1 day');
            update public.credit_wallets set included_at = now() where institution_id = r.institution_id and kind = k;
            n := n + 1;
        end loop;
        exception when others then
            perform private.tick_failed('credits_daily', to_jsonb(r), sqlerrm);
        end;
    end loop;
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.email_tick()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    i uuid;
    mid bigint;
    n integer := 0;
begin
    if not exists (select 1 from public.email_messages where status in ('queued', 'sending')) then
        return 0;
    end if;
    perform private.email_read_answers();
    for i in select distinct institution_id from public.email_messages where status = 'queued' loop
        begin
        if not coalesce((private.email_cfg(i) ->> 'enabled')::boolean, false) or private.email_ready(i) is null then
            continue;
        end if;
        for mid in
            select id from public.email_messages
            where institution_id = i and status = 'queued' and (not_before is null or not_before <= now())
            order by id
            limit coalesce((private.email_cfg(i) ->> 'per_minute')::int, 60)
            for update skip locked
        loop
            perform private.email_dispatch(mid);
            n := n + 1;
        end loop;
        exception when others then
            perform private.tick_failed('email_tick', to_jsonb(i), sqlerrm);
        end;
    end loop;
    -- a wake-up call that got lost is made again
    if exists (select 1 from public.email_messages where status = 'sending' and via_worker and worker_at is null) then
        perform private.email_kick();
    end if;
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.event_tick()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    e public.events;
    n integer := 0;
    plan jsonb;
begin
    for e in select * from public.events where status = 'open' and end_at + interval '2 hours' < now() loop
        begin
        if e.assign_mode = 'share' then
            perform set_config('app.lead_system_write', 'on', true);
            plan := private.event_share(e, true);
            perform set_config('app.lead_system_write', 'off', true);
            perform private.event_share_tell(e, plan);
        end if;
        update public.events set status = 'closed', closed_at = now(), updated_at = now() where id = e.id;
        n := n + 1;
        exception when others then
            perform private.tick_failed('event_tick', to_jsonb(e), sqlerrm);
        end;
    end loop;
    perform private.event_morning();
    return n + private.event_follow_tick();
end
$function$;

CREATE OR REPLACE FUNCTION private.fee_discounts_tick()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    d record;
    k integer := 0;
begin
    for d in
        select x.*, l.name as lead_name, c.name as course_name from public.fee_discounts x
        join public.lead_negotiations n on n.id = x.negotiation_id and n.status = 'open'
        join public.leads l on l.id = x.lead_id
        join public.courses c on c.id = x.course_id
        where x.status = 'approved' and not x.expiry_told and x.expires_at <= now() and x.expires_at > now() - interval '1 day'
        for update of x skip locked
    loop
        begin
        update public.fee_discounts set expiry_told = true where id = d.id;
        perform private.refresh_lead_fee(d.lead_id);
        if d.requested_by is not null then
            perform private.notify_i18n(d.institution_id, d.requested_by, 'discount',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '⌛ Discount ran out: ' || d.lead_name,
                        'body', '৳' || d.amount || ' off ' || coalesce(d.fee_name, 'the whole fee') || ' is no longer valid. Ask again if needed.'),
                    'bn', jsonb_build_object('title', '⌛ ছাড়ের মেয়াদ শেষ: ' || d.lead_name,
                        'body', '৳' || d.amount || ' ছাড় (' || coalesce(d.fee_name, 'পুরো ফি') || ') আর নেই। দরকার হলে আবার চান।')),
                jsonb_build_object('lead_id', d.lead_id), 'discount-expired:' || d.id, false);
        end if;
        k := k + 1;
        exception when others then
            perform private.tick_failed('fee_discounts_tick', to_jsonb(d), sqlerrm);
        end;
    end loop;
    -- older ones are only marked
    update public.fee_discounts set expiry_told = true
    where status = 'approved' and not expiry_told and expires_at <= now() - interval '1 day';
    return k;
end
$function$;

CREATE OR REPLACE FUNCTION private.feedback_tick()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    r public.applicant_feedback_requests;
    l public.leads;
    cfg jsonb;
    host text := (select value from private.platform_config where key = 'web_host');
    inst_name text;
    inst_slug text;
    v_lang text;
    phone text;
    prov uuid;
    s public.sms_senders;
    pt uuid;
    gate jsonb;
    tok text;
    body text;
    bid uuid;
    mid bigint;
    n integer := 0;
    v_by text;
    v_email text;
    v_why text;
    k text;
begin
    for r in
        select * from public.applicant_feedback_requests
        where status = 'waiting' and deliver_after <= now()
        order by deliver_after
        limit 200
        for update skip locked
    loop
        begin
        cfg := private.setting(r.institution_id, 'applicant_feedback');
        select * into l from public.leads where id = r.lead_id;
        if not coalesce((cfg ->> 'enabled')::boolean, false) then
            perform private.feedback_skip(r.id, 'off');
            continue;
        end if;
        if l.id is null or l.deleted_at is not null or l.merged_into is not null then
            perform private.feedback_skip(r.id, 'lead_gone');
            continue;
        end if;
        -- never after a Not Now for a contact reason (wrong number, unreachable)
        if l.lost_at is not null and exists (select 1 from public.lost_reasons x
                                             where x.id = l.lost_reason_id and x.group_key = 'contact') then
            perform private.feedback_skip(r.id, 'contact');
            continue;
        end if;
        if host is null then
            perform private.feedback_skip(r.id, 'no_link');
            continue;
        end if;
        v_by := null;
        v_why := null;
        gate := null;
        -- by email when chosen; "email_sms" goes on to the SMS when the email can't go
        if coalesce(cfg ->> 'channel', 'sms') in ('email', 'email_sms') then
            v_email := private.email_norm(l.email);
            prov := private.email_ready(r.institution_id);
            if v_email is null then
                v_why := 'no_email';
            elsif prov is null or not coalesce((private.email_cfg(r.institution_id) ->> 'enabled')::boolean, false) then
                v_why := 'email_off';
            elsif exists (select 1 from public.email_suppressions x where x.institution_id = r.institution_id and x.email = v_email
                          and (x.until is null or x.until > now())) then
                v_why := 'bounced';
            else
                pt := private.contact_point(r.institution_id, 'email', v_email, true);
                if private.consent_status(pt, 'email') in ('opted_out', 'opted_out_all') then
                    v_why := 'opted_out';
                else
                    gate := private.message_reserve(r.institution_id, pt, 'email', 'transactional', 'system', r.id::text, 'feedback', now());
                    if coalesce((gate ->> 'allow')::boolean, false) then
                        v_by := 'email';
                    else
                        v_why := coalesce(gate ->> 'reason', 'blocked');
                    end if;
                end if;
            end if;
        end if;
        if v_by is null and coalesce(cfg ->> 'channel', 'sms') <> 'email' then
            phone := coalesce(public.bd_mobile(l.phone), public.bd_mobile(l.alt_phone));
            if phone is null then
                perform private.feedback_skip(r.id, 'no_number');
                continue;
            end if;
            prov := private.sms_ready(r.institution_id);
            s := null;
            if prov is not null and coalesce((private.sms_cfg(r.institution_id) ->> 'enabled')::boolean, false) then
                select * into s from public.sms_senders
                where institution_id = r.institution_id and provider_id = prov and is_active
                order by is_default desc, created_at limit 1;
            end if;
            if s.id is null then
                perform private.feedback_skip(r.id, 'sms_off');
                continue;
            end if;
            pt := private.contact_point(r.institution_id, 'phone', phone, true);
            -- an opt-out stops feedback requests even where it would let other transactional SMS through
            if private.consent_status(pt, 'sms') in ('opted_out', 'opted_out_all') then
                perform private.feedback_skip(r.id, 'opted_out');
                continue;
            end if;
            gate := private.message_reserve(r.institution_id, pt, 'sms', 'transactional', 'system', r.id::text, 'feedback', now());
            if not coalesce((gate ->> 'allow')::boolean, false) then
                perform private.feedback_skip(r.id, coalesce(gate ->> 'reason', 'blocked'));
                continue;
            end if;
            v_by := 'sms';
        end if;
        if v_by is null then
            perform private.feedback_skip(r.id, coalesce(v_why, 'blocked'));
            continue;
        end if;

        v_lang := coalesce(private.setting(r.institution_id, 'comms_default_language') #>> '{}', 'bn');
        if v_lang not in ('bn', 'en') then
            v_lang := 'bn';
        end if;
        select i.slug, case when v_lang = 'en' then i.name else coalesce(i.name_bn, i.name) end into inst_slug, inst_name
        from public.institutions i where i.id = r.institution_id;
        tok := rtrim(translate(encode(extensions.gen_random_bytes(16), 'base64'), '+/', '-_'), '=');
        k := case when r.kind = 'test' then 'test_' else '' end;
        body := left(btrim(replace(replace(replace(replace(cfg ->> (k || 'message_' || v_lang),
            '{feedback_link}', 'https://' || host || '/i/' || inst_slug || '/f/' || tok),
            '{institution_name}', inst_name),
            '{first_name}', coalesce(split_part(btrim(l.name), ' ', 1), '')),
            '{name}', coalesce(btrim(l.name), ''))), 1600);

        if v_by = 'email' then
            insert into public.email_messages (institution_id, lead_id, provider_id, category, to_email, subject, body, ledger_id, not_before)
            values (r.institution_id, l.id, prov, 'transactional', v_email,
                left(replace(cfg ->> (k || 'question_' || v_lang), '{institution_name}', inst_name), 150), body,
                (gate ->> 'ledger_id')::bigint, nullif(gate ->> 'not_before', '')::timestamptz)
            returning id into mid;
        else
            select b.id into bid from public.sms_batches b
            where b.institution_id = r.institution_id and b.audience = 'feedback' and b.status = 'sending'
              and b.provider_id = prov and b.sender_ref = s.id
              and b.created_at >= ((now() at time zone private.inst_tz(r.institution_id))::date::timestamp
                                   at time zone private.inst_tz(r.institution_id))
            order by b.created_at desc limit 1;
            if bid is null then
                insert into public.sms_batches (institution_id, audience, name, message, sender_ref, sender_text, sender_kind, provider_id)
                values (r.institution_id, 'feedback', 'Applicant feedback', left(cfg ->> (k || 'message_' || v_lang), 1000),
                    s.id, s.sender_id, s.kind, prov)
                returning id into bid;
            end if;
            insert into public.sms_messages (institution_id, batch_id, lead_id, name, phone, body, parts, ledger_id, not_before)
            values (r.institution_id, bid, l.id, left(l.name, 120), phone, body, public.sms_parts(body), (gate ->> 'ledger_id')::bigint,
                nullif(gate ->> 'not_before', '')::timestamptz)
            returning id into mid;
            update public.sms_batches set total = total + 1 where id = bid;
        end if;

        update public.applicant_feedback_requests
        set status = 'sent', token_hash = private.sha256_hex(tok), lang = v_lang, channel = v_by,
            message_id = case when v_by = 'sms' then mid end, email_id = case when v_by = 'email' then mid end,
            sent_at = now(), expires_at = now() + interval '14 days'
        where id = r.id;
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (r.institution_id, r.lead_id, null, 'feedback_sent', jsonb_build_object('kind', r.kind, 'channel', v_by));
        n := n + 1;
        exception when others then
            perform private.tick_failed('feedback_tick', to_jsonb(r), sqlerrm);
        end;
    end loop;
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.follow_up_tick()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    r record;
    n integer := 0;
begin
    for r in
        select f.id, f.institution_id, f.lead_id, f.due_at, f.note, f.reminded_at, l.name, l.phone,
               coalesce(l.assigned_to, f.created_by) as who, i.time_zone,
               coalesce((private.setting(f.institution_id, 'follow_up_reminders') ->> 'early_minutes')::int, 10) as early,
               coalesce((private.setting(f.institution_id, 'follow_up_reminders') ->> 'late_minutes')::int, 15) as late
        from public.follow_ups f
        join public.leads l on l.id = f.lead_id
        join public.institutions i on i.id = f.institution_id
        where f.status = 'pending' and f.due_at between now() - interval '1 day' and now() + interval '2 hours'
          and l.deleted_at is null and (f.reminded_at is null or f.late_reminded_at is null)
          and i.status in ('trial', 'active', 'past_due', 'grace')
    loop
        begin
        continue when r.who is null;
        if r.reminded_at is null and r.due_at <= now() + make_interval(mins => r.early) and r.due_at > now() - interval '1 minute' then
            perform private.notify_i18n(r.institution_id, r.who, 'follow_up',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '⏰ Call ' || r.name || ' at ' || to_char(r.due_at at time zone r.time_zone, 'FMHH12:MI AM'),
                                             'body', concat_ws(' · ', r.phone, r.note)),
                    'bn', jsonb_build_object('title', '⏰ ' || to_char(r.due_at at time zone r.time_zone, 'FMHH12:MI AM') || '-এ ' || r.name || '-কে কল করুন',
                                             'body', concat_ws(' · ', r.phone, r.note))),
                jsonb_build_object('lead_id', r.lead_id), 'fu:' || r.id, false);
            update public.follow_ups set reminded_at = now() where id = r.id;
            n := n + 1;
        elsif r.due_at <= now() - make_interval(mins => r.late) then
            perform private.notify_i18n(r.institution_id, r.who, 'follow_up',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '⚠ Call ' || r.name || ' is late', 'body', concat_ws(' · ', r.phone, r.note)),
                    'bn', jsonb_build_object('title', '⚠ ' || r.name || '-কে কল করার সময় পেরিয়ে গেছে', 'body', concat_ws(' · ', r.phone, r.note))),
                jsonb_build_object('lead_id', r.lead_id), 'fu-late:' || r.id, false);
            update public.follow_ups set late_reminded_at = now(), reminded_at = coalesce(reminded_at, now()) where id = r.id;
            n := n + 1;
        end if;
        exception when others then
            perform private.tick_failed('follow_up_tick', to_jsonb(r), sqlerrm);
        end;
    end loop;
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.form_held_digest()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    r record;
    sent integer := 0;
    slot text := to_char(date_trunc('hour', now()) - make_interval(hours => extract(hour from now())::int % 2), 'YYYYMMDDHH24');
begin
    for r in
        select e.institution_id, count(*) as n
        from public.public_form_entries e
        where e.status = 'held' and e.created_at > now() - interval '2 hours'
        group by e.institution_id
    loop
        begin
        perform private.notify_i18n(r.institution_id, m.user_id, 'form_held',
            jsonb_build_object('en', jsonb_build_object('title', '🛡 ' || r.n || ' form entries are waiting for review'),
                               'bn', jsonb_build_object('title', '🛡 ' || r.n || 'টি ফর্ম এন্ট্রি দেখার অপেক্ষায়')),
            jsonb_build_object('route', '/forms/held'), 'form_held:' || slot, false)
        from public.memberships m
        join public.roles ro on ro.institution_id = m.institution_id and ro.key = m.role_key
        where m.institution_id = r.institution_id and m.status = 'active'
          and ('*' = any (ro.permissions) or 'forms.review' = any (ro.permissions));
        sent := sent + 1;
        exception when others then
            perform private.tick_failed('form_held_digest', to_jsonb(r), sqlerrm);
        end;
    end loop;
    return sent;
end
$function$;

CREATE OR REPLACE FUNCTION private.handover_reminders_tick()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    r record;
    n integer := 0;
begin
    for r in
        with due as (
            update public.lead_handover_tasks t set reminded_at = now()
            from public.lead_handovers h, public.leads l, public.institutions i
            where h.id = t.handover_id and l.id = h.lead_id and i.id = h.institution_id
              and t.done_at is null and t.reminded_at is null
              and t.due_at <= now() and t.due_at > now() - interval '1 day'
              and h.status = 'open' and l.deleted_at is null and l.merged_into is null
              and i.status in ('trial', 'active', 'past_due', 'grace')
            returning t.institution_id, h.batch_id, h.to_user, t.title, t.due_at, h.urgent, h.id as handover_id, l.name
        )
        select institution_id, batch_id, to_user, title, due_at, bool_or(urgent) as urgent,
               array_agg(handover_id order by name) as ids, array_agg(name order by name) as names
        from due group by institution_id, batch_id, to_user, title, due_at
    loop
        begin
        if cardinality(r.ids) = 1 then
            perform private.notify_i18n(r.institution_id, r.to_user, 'handover',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '⏰ ' || r.title, 'body', r.names[1] || ' · due ' || private.handover_when(r.institution_id, r.due_at)),
                    'bn', jsonb_build_object('title', '⏰ ' || r.title, 'body', r.names[1] || ' · সময় ' || private.handover_when(r.institution_id, r.due_at))),
                jsonb_build_object('handover_id', r.ids[1]), 'ho-rem:' || r.ids[1] || ':' || md5(r.title || r.due_at::text), r.urgent);
        else
            perform private.notify_i18n(r.institution_id, r.to_user, 'handover',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '⏰ ' || cardinality(r.ids) || ' leads: ' || r.title,
                                             'body', 'Due ' || private.handover_when(r.institution_id, r.due_at) || ' · ' || r.names[1]
                                                     || ' and ' || (cardinality(r.ids) - 1) || ' others'),
                    'bn', jsonb_build_object('title', '⏰ ' || cardinality(r.ids) || 'টি লিড: ' || r.title,
                                             'body', 'সময় ' || private.handover_when(r.institution_id, r.due_at) || ' · ' || r.names[1]
                                                     || ' ও আরও ' || (cardinality(r.ids) - 1) || 'টি')),
                jsonb_build_object('handover_ids', to_jsonb(r.ids)), 'ho-rem:' || r.batch_id || ':' || md5(r.title || r.due_at::text), r.urgent);
        end if;
        n := n + 1;
        exception when others then
            perform private.tick_failed('handover_reminders_tick', to_jsonb(r), sqlerrm);
        end;
    end loop;
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.lead_scores_nightly()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    i record;
    n integer := 0;
begin
    for i in select id from public.institutions
             where status in ('trial', 'active', 'past_due', 'grace')
               and extract(hour from now() at time zone time_zone) = 2 loop
        begin
        n := n + private.refresh_lead_scores(array(
            select l.id from public.leads l join public.pipeline_stages s on s.id = l.stage_id
            where l.institution_id = i.id and l.deleted_at is null and l.merged_into is null and s.kind = 'open'));
        exception when others then
            perform private.tick_failed('lead_scores_nightly', to_jsonb(i), sqlerrm);
        end;
    end loop;
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.no_contact_tick()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    i record;
    r record;
    cfg jsonb;
    local timestamp;
    sent integer := 0;
begin
    for i in select id, coalesce(time_zone, 'Asia/Dhaka') as tz from public.institutions
             where status in ('active', 'trial', 'past_due', 'grace') loop
        begin
        cfg := private.setting(i.id, 'no_contact');
        continue when not coalesce((cfg ->> 'enabled')::boolean, true)
            or not exists (select 1 from jsonb_each_text(coalesce(cfg -> 'stages', '{}')) e where e.value::int > 0);
        local := now() at time zone i.tz;
        continue when extract(hour from local)
            <> extract(hour from coalesce(private.setting(i.id, 'office_calendar') ->> 'opens', '09:00')::time);
        continue when not private.is_working_day(i.id, local::date);
        for r in select * from private.no_contact_waiting(i.id) loop
            perform private.notify_i18n(i.id, r.owner, 'no_contact',
                case when r.n = 1 then
                    jsonb_build_object('en', jsonb_build_object('title', '⏳ No contact with ' || r.one_name || ' for too long', 'body', 'Call or set the next call.'),
                                       'bn', jsonb_build_object('title', '⏳ ' || r.one_name || '-এর সঙ্গে অনেকদিন কথা হয়নি', 'body', 'কল করুন বা পরের কল ঠিক করুন।'))
                else
                    jsonb_build_object('en', jsonb_build_object('title', '⏳ ' || r.n || ' leads not contacted for too long', 'body', 'Tap to see them.'),
                                       'bn', jsonb_build_object('title', '⏳ ' || r.n || 'টি লিডের সঙ্গে অনেকদিন কথা হয়নি', 'body', 'দেখতে চাপুন।'))
                end,
                case when r.n = 1 then jsonb_build_object('lead_id', r.ids[1]) else jsonb_build_object('lead_ids', to_jsonb(r.ids)) end,
                'no_contact:' || local::date, false);
            sent := sent + 1;
        end loop;
        exception when others then
            perform private.tick_failed('no_contact_tick', to_jsonb(i), sqlerrm);
        end;
    end loop;
    return sent;
end
$function$;

CREATE OR REPLACE FUNCTION private.plan_limits_tick()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    r record;
    m jsonb;
    lvl integer;
    mon date := date_trunc('month', now() at time zone 'Asia/Dhaka')::date;
    n integer := 0;
    who uuid;
begin
    for r in select s.institution_id from public.subscriptions s join public.institutions i on i.id = s.institution_id
             where not i.is_practice and i.status not in ('deleted', 'deleting', 'suspended') loop
        begin
        for m in select * from jsonb_array_elements(private.plan_meters_of(r.institution_id)) loop
            lvl := case m ->> 'level' when 'full' then 100 when 'warn' then 80 end;
            continue when lvl is null;
            continue when exists (select 1 from public.plan_limit_notices where institution_id = r.institution_id
                                  and meter = m ->> 'meter' and level >= lvl and month = mon);
            insert into public.plan_limit_notices (institution_id, meter, level, month) values (r.institution_id, m ->> 'meter', lvl, mon);
            for who in select ms.user_id from public.memberships ms where ms.institution_id = r.institution_id and ms.status = 'active'
                         and ms.role_key = 'owner' loop
                perform private.notify_i18n(r.institution_id, who, 'plan_limit',
                    jsonb_build_object(
                        'en', jsonb_build_object('title', case lvl when 100 then '⛔ Plan limit reached' else '⚠️ Plan limit at 80 %' end,
                                                 'body', format('%s: %s of %s', m ->> 'meter', m ->> 'used', m ->> 'max')),
                        'bn', jsonb_build_object('title', case lvl when 100 then '⛔ প্ল্যানের সীমা শেষ' else '⚠️ প্ল্যানের সীমার ৮০%' end,
                                                 'body', format('%s: %s / %s', m ->> 'meter', m ->> 'used', m ->> 'max'))),
                    jsonb_build_object('route', '/plan'), 'plan_limit:' || (m ->> 'meter') || ':' || lvl || ':' || mon, lvl = 100);
                n := n + 1;
            end loop;
        end loop;
        exception when others then
            perform private.tick_failed('plan_limits_tick', to_jsonb(r), sqlerrm);
        end;
    end loop;
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.practice_cleanup()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    r record;
    n integer := 0;
begin
    for r in select id from public.institutions where practice_of is not null and status <> 'deleted'
             and coalesce(last_used_at, created_at) < now() - interval '90 days' loop
        begin
        perform private.tenant_delete(r.id, null);
        -- the row itself goes too, so the live institution can start a fresh space
        delete from public.deletion_certificates where deleted_institution_id = r.id;
        delete from public.institutions where id = r.id;
        n := n + 1;
        exception when others then
            perform private.tick_failed('practice_cleanup', to_jsonb(r), sqlerrm);
        end;
    end loop;
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.report_schedule_tick()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    s record;
    tz text;
    d date;
    cfg jsonb;
    pr daterange;
    req jsonb;
    who uuid;
    res jsonb;
    nid uuid;
    mail boolean;
begin
    for s in select x.*, r.name as report, r.config from public.report_schedules x join public.saved_reports r on r.id = x.report_id
             join public.institutions i on i.id = x.institution_id
             where x.active and i.status not in ('suspended', 'deleted', 'pending_deletion') loop
        begin
        tz := private.inst_tz(s.institution_id);
        d := (now() at time zone tz)::date;
        continue when extract(hour from now() at time zone tz)::int <> s.hour;
        continue when s.frequency = 'weekly' and extract(dow from d)::int <> s.weekday;
        -- a day the month does not have means its last day
        continue when s.frequency = 'monthly' and extract(day from d)::int
            <> least(s.month_day, extract(day from date_trunc('month', d) + interval '1 month' - interval '1 day')::int);
        continue when s.last_key is not distinct from d::text;
        update public.report_schedules set last_key = d::text, last_sent_at = now() where id = s.id;
        cfg := s.config;
        pr := private.report_period(cfg ->> 'period', d);
        req := jsonb_build_object('source', cfg -> 'source', 'measure', cfg -> 'measure', 'group_by', coalesce(cfg -> 'group_by', '[]'),
            'filters', coalesce(cfg -> 'filters', '{}'), 'prev_year', coalesce(cfg -> 'prev_year', 'false'),
            'from', lower(pr), 'to', upper(pr) - 1);
        mail := s.by_email and private.report_email_ready(s.institution_id);
        foreach who in array s.recipients loop
            res := private.report_run_as(s.institution_id, who, req);
            continue when res is null;
            nid := private.notify_i18n(s.institution_id, who, 'report',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '📊 ' || s.report, 'body', private.report_notice_body(res, false)),
                    'bn', jsonb_build_object('title', '📊 ' || s.report, 'body', private.report_notice_body(res, true))),
                jsonb_build_object('route', '/builder', 'report_id', s.report_id),
                'report:' || s.id || ':' || d);
            -- no notice (left the institution, or muted these) means no email either
            if mail and nid is not null then
                perform private.report_email(s.institution_id, who, s.report, res, s.files);
            end if;
        end loop;
        exception when others then
            perform private.tick_failed('report_schedule_tick', to_jsonb(s), sqlerrm);
        end;
    end loop;
end
$function$;

CREATE OR REPLACE FUNCTION private.scorecard_tick()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    i record;
    who uuid;
    s jsonb;
    n jsonb;
    b jsonb;
    wk date;
begin
    for i in select x.id, private.inst_tz(x.id) as tz from public.institutions x where x.status in ('trial', 'active', 'past_due', 'grace') loop
        begin
        continue when coalesce((private.setting(i.id, 'reports') ->> 'weekly')::boolean, true) is not true;
        continue when extract(dow from now() at time zone i.tz) <> 6 or extract(hour from now() at time zone i.tz) <> 9;
        wk := private.week_start((now() at time zone i.tz)::date - 7);
        for who in select m.user_id from public.memberships m where m.institution_id = i.id and m.status = 'active'
                and (private.user_has_permission(i.id, m.user_id, 'settings.manage')
                     or private.user_has_permission(i.id, m.user_id, 'leads.view_team')) loop
            s := private.scorecard_for(i.id, who, wk);
            continue when jsonb_array_length(s -> 'people') = 0;
            n := s -> 'total' -> 'now';
            b := s -> 'total' -> 'before';
            perform private.notify_i18n(i.id, who, 'scorecard',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '🏁 Last week''s scorecard',
                        'body', 'Admissions ' || (n ->> 'admitted') || ' (' || to_char((n ->> 'admitted')::int - (b ->> 'admitted')::int, 'S9999') || ')'
                            || ' · taken ৳' || (n ->> 'taken') || ' · calls ' || (n ->> 'calls') || ' · new leads ' || (n ->> 'leads')),
                    'bn', jsonb_build_object('title', '🏁 গত সপ্তাহের স্কোরকার্ড',
                        'body', 'ভর্তি ' || (n ->> 'admitted') || ' (' || to_char((n ->> 'admitted')::int - (b ->> 'admitted')::int, 'S9999') || ')'
                            || ' · জমা ৳' || (n ->> 'taken') || ' · কল ' || (n ->> 'calls') || ' · নতুন লিড ' || (n ->> 'leads'))),
                jsonb_build_object('route', '/scorecard', 'week', wk),
                'scorecard:' || wk);
        end loop;
        exception when others then
            perform private.tick_failed('scorecard_tick', to_jsonb(i), sqlerrm);
        end;
    end loop;
end
$function$;

CREATE OR REPLACE FUNCTION private.selection_tick()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    e public.lottery_entries;
    a public.external_applications;
begin
    for e in select x.* from public.lottery_entries x join public.lotteries lt on lt.id = x.lottery_id
             where lt.status = 'published' and x.result = 'won' and x.confirm_by <= now()
             for update of x skip locked loop
        begin
        update public.lottery_entries set result = 'expired', decided_at = now() where id = e.id;
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (e.institution_id, e.lead_id, null, 'lottery_expired', jsonb_build_object('lottery_id', e.lottery_id, 'serial', e.serial));
        perform private.selection_tell(e.lead_id, '⌛ Lottery seat not confirmed in time', '⌛ লটারির আসন সময়মতো নিশ্চিত হয়নি',
            'lottery-expired:' || e.id);
        perform private.lottery_call_next(e.lottery_id, 1);
        exception when others then
            perform private.tick_failed('selection_tick', to_jsonb(e), sqlerrm);
        end;
    end loop;
    for a in select x.* from public.external_applications x join public.leads l on l.id = x.lead_id
             where x.result in ('pending', 'nominated', 'migrated_in') and x.deadline_on is not null
               and x.deadline_on between (now() at time zone 'Asia/Dhaka')::date and (now() at time zone 'Asia/Dhaka')::date + 1
               and l.deleted_at is null loop
        begin
        perform private.selection_tell(a.lead_id, '⏰ Portal deadline ' || to_char(a.deadline_on, 'DD Mon'),
            '⏰ পোর্টালের শেষ তারিখ ' || to_char(a.deadline_on, 'DD/MM'), 'portal-deadline:' || a.id || ':' || a.deadline_on);
        exception when others then
            perform private.tick_failed('selection_tick', to_jsonb(a), sqlerrm);
        end;
    end loop;
end
$function$;

CREATE OR REPLACE FUNCTION private.session_expiry()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    r record;
    n integer := 0;
begin
    for r in
        select s.user_id, s.session_id,
               case when s.created_at < now() - make_interval(days => coalesce((p #>> '{sessions,absolute_days}')::int, 30))
                    then 'expired' else 'idle' end as reason
        from public.user_sessions s
        left join public.session_context c on c.session_id = s.session_id
        cross join lateral (select private.setting(c.institution_id, 'security_policy') as p) pol
        where s.revoked_at is null
          and (s.created_at < now() - make_interval(days => coalesce((p #>> '{sessions,absolute_days}')::int, 30))
               or (coalesce((p #>> '{sessions,idle_days}')::int, 0) > 0
                   and s.last_seen_at < now() - make_interval(days => (p #>> '{sessions,idle_days}')::int)))
        limit 1000
    loop
        begin
        n := n + private.revoke_sessions(r.user_id, array[r.session_id], r.reason);
        exception when others then
            perform private.tick_failed('session_expiry', to_jsonb(r), sqlerrm);
        end;
    end loop;
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.sms_tick()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    i uuid;
    n integer := 0;
begin
    if not exists (select 1 from public.sms_messages where status in ('queued', 'sending')) then
        return 0;
    end if;
    perform private.sms_read_answers();
    for i in select distinct institution_id from public.sms_messages where status = 'queued' loop
        begin
        n := n + private.sms_send_some(i);
        exception when others then
            perform private.tick_failed('sms_tick', to_jsonb(i), sqlerrm);
        end;
    end loop;
    perform private.sms_close_batches();
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.speed_to_lead_tick()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid;
    cfg jsonb;
    pol jsonb;
    r record;
    sent integer := 0;
    n integer;
    cnt integer;
    ids uuid[];
    who uuid;
    wk boolean;
begin
    for inst in select i.id from public.institutions i where i.status in ('active', 'trial', 'past_due', 'grace')
                and exists (select 1 from public.leads l where l.institution_id = i.id and l.created_at > now() - interval '10 days') loop
        begin
        cfg := private.setting(inst, 'speed_to_lead');
        wk := coalesce((cfg ->> 'working_hours_only')::boolean, false);
        if coalesce((cfg ->> 'enabled')::boolean, true) and coalesce((private.assignment_policy(inst) ->> 'enabled')::boolean, true) then
            -- 1. the owner
            for r in select w.owner, count(*)::int as n, min(w.name) as one_name, array_agg(w.lead_id) as ids
                     from private.speed_waiting(inst, coalesce((cfg ->> 'minutes')::int, 15), 'owner', wk) w
                     group by w.owner loop
                perform private.notify_i18n(inst, r.owner, 'speed_to_lead',
                    case when r.n = 1 then
                        jsonb_build_object('en', jsonb_build_object('title', '⚡ ' || r.one_name || ' is waiting for a call', 'body', 'Call now while they are keen.'),
                                           'bn', jsonb_build_object('title', '⚡ ' || r.one_name || ' কলের অপেক্ষায়', 'body', 'আগ্রহ থাকতেই এখন কল করুন।'))
                    else
                        jsonb_build_object('en', jsonb_build_object('title', '⚡ ' || r.n || ' new leads are waiting for a call', 'body', 'Tap to see them.'),
                                           'bn', jsonb_build_object('title', '⚡ ' || r.n || 'টি নতুন লিড কলের অপেক্ষায়', 'body', 'দেখতে চাপুন।'))
                    end,
                    case when r.n = 1 then jsonb_build_object('lead_id', r.ids[1]) else jsonb_build_object('lead_ids', to_jsonb(r.ids)) end,
                    'speed:owner:' || r.ids[1], false);
                insert into public.lead_speed_alerts (institution_id, lead_id, step)
                select inst, x, 'owner' from unnest(r.ids) x on conflict do nothing;
                sent := sent + r.n;
            end loop;
            -- 2. the owner's Team Lead
            if (cfg ->> 'team_lead_hours') is not null or not cfg ? 'team_lead_hours' then
                n := coalesce((cfg ->> 'team_lead_hours')::int, 4);
                for r in select m.team_lead_id as tl, count(*)::int as n, array_agg(w.lead_id) as ids
                         from private.speed_waiting(inst, n * 60, 'team_lead', wk) w
                         join public.memberships m on m.institution_id = inst and m.user_id = w.owner
                         where m.team_lead_id is not null and m.team_lead_id <> w.owner
                         group by m.team_lead_id loop
                    perform private.notify_i18n(inst, r.tl, 'speed_to_lead',
                        jsonb_build_object('en', jsonb_build_object('title', '⚡ Team: ' || r.n || ' new leads not called for ' || n || ' h', 'body', 'Tap to see them.'),
                                           'bn', jsonb_build_object('title', '⚡ টিম: ' || r.n || 'টি নতুন লিডে ' || n || ' ঘণ্টা কল হয়নি', 'body', 'দেখতে চাপুন।')),
                        jsonb_build_object('lead_ids', to_jsonb(r.ids)), 'speed:tl:' || r.ids[1], false);
                    insert into public.lead_speed_alerts (institution_id, lead_id, step)
                    select inst, x, 'team_lead' from unnest(r.ids) x on conflict do nothing;
                end loop;
            end if;
            -- 3. admins
            if (cfg ->> 'admin_hours') is not null or not cfg ? 'admin_hours' then
                n := coalesce((cfg ->> 'admin_hours')::int, 24);
                select count(*)::int, array_agg(w.lead_id) into cnt, ids
                from private.speed_waiting(inst, n * 60, 'admin', wk) w;
                if cnt > 0 then
                    for who in select m.user_id from public.memberships m where m.institution_id = inst and m.status = 'active'
                               and private.user_has_permission(inst, m.user_id, 'settings.manage') loop
                        perform private.notify_i18n(inst, who, 'speed_to_lead',
                            jsonb_build_object('en', jsonb_build_object('title', '⚡ ' || cnt || ' new leads not called for ' || n || ' h', 'body', 'Tap to see them.'),
                                               'bn', jsonb_build_object('title', '⚡ ' || cnt || 'টি নতুন লিডে ' || n || ' ঘণ্টা কল হয়নি', 'body', 'দেখতে চাপুন।')),
                            jsonb_build_object('lead_ids', to_jsonb(ids)), 'speed:admin:' || ids[1], false);
                    end loop;
                    insert into public.lead_speed_alerts (institution_id, lead_id, step)
                    select inst, x, 'admin' from unnest(ids) x on conflict do nothing;
                end if;
            end if;
        end if;

        -- "Leads added by admins go to" someone no longer active: admins hear once a day
        pol := private.assignment_policy(inst);
        if coalesce((pol ->> 'admin_auto')::boolean, false) and (pol ->> 'admin_auto_user_id') is not null
           and not exists (select 1 from public.memberships m where m.institution_id = inst
                           and m.user_id = (pol ->> 'admin_auto_user_id')::uuid and m.status = 'active') then
            for who in select m.user_id from public.memberships m where m.institution_id = inst and m.status = 'active'
                       and private.user_has_permission(inst, m.user_id, 'config.assignment') loop
                perform private.notify_i18n(inst, who, 'speed_to_lead',
                    jsonb_build_object(
                        'en', jsonb_build_object('title', 'Leads added by admins go to ' || coalesce(private.person_name((pol ->> 'admin_auto_user_id')::uuid), 'someone')
                            || ', who is no longer active.', 'body', 'Choose someone else in Settings → Lead assignment.'),
                        'bn', jsonb_build_object('title', 'অ্যাডমিনদের যোগ করা লিড যায় ' || coalesce(private.person_name((pol ->> 'admin_auto_user_id')::uuid), 'একজনের')
                            || ' কাছে, যিনি আর সক্রিয় নন।', 'body', 'সেটিংস → লিড বণ্টনে অন্য কাউকে বাছুন।')),
                    jsonb_build_object('open', 'assignment'), 'admin_auto_gone:' || (now() at time zone 'Asia/Dhaka')::date, false);
            end loop;
        end if;
        exception when others then
            perform private.tick_failed('speed_to_lead_tick', to_jsonb(inst), sqlerrm);
        end;
    end loop;
    delete from public.lead_speed_alerts where sent_at < now() - interval '14 days';
    return sent;
end
$function$;

CREATE OR REPLACE FUNCTION private.subscription_lifecycle()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    r record;
    n integer := 0;
    grace integer := private.platform_number('grace_days', 14);
    trial_grace integer := private.platform_number('trial_grace_days', 7);
    read_only_days integer := private.platform_number('read_only_days', 30);
    pending_days integer := private.platform_number('pending_deletion_days', 7);
    past_due_days integer := private.platform_number('past_due_days', 7);
    tag text;
begin
    -- a plan paid ahead (or scheduled and paid) starts when its date comes
    for r in select s.institution_id, s.next_plan_version_id, s.next_period, i.paid_until from public.subscriptions s
             join public.institutions i on i.id = s.institution_id
             where s.next_at <= now() and s.next_plan_version_id is not null and i.paid_until > s.next_at
    loop
        begin
        perform private.subscription_apply(r.institution_id, r.next_plan_version_id, r.next_period, r.paid_until);
        n := n + 1;
        exception when others then
            perform private.tick_failed('subscription_lifecycle', to_jsonb(r), sqlerrm);
        end;
    end loop;
    -- an upgrade nobody paid for lapses with the period it was for
    update public.invoices set status = 'void' where kind = 'upgrade' and status = 'open' and period_end <= now();

    -- trial ended → grace
    for r in select id from public.institutions where status = 'trial' and trial_ends_at <= now() loop
        begin
        perform private.set_institution_status(r.id, 'grace', 'trial_ended');
        perform private.billing_notice(r.id, 'grace-start',
            '{"en": {"title": "Your plan has ended", "body": "Renew soon to keep working without interruption."},
              "bn": {"title": "আপনার প্ল্যানের মেয়াদ শেষ", "body": "কাজ চালু রাখতে দ্রুত নবায়ন করুন।"}}');
        n := n + 1;
        exception when others then
            perform private.tick_failed('subscription_lifecycle', to_jsonb(r), sqlerrm);
        end;
    end loop;
    -- the paid period ended: unpaid → past due; auto-renew off → straight to grace
    for r in select i.id, i.paid_until, coalesce(s.auto_renew, true) auto_renew from public.institutions i
             left join public.subscriptions s on s.institution_id = i.id
             where i.status = 'active' and i.paid_until <= now()
    loop
        begin
        tag := to_char(r.paid_until at time zone 'Asia/Dhaka', 'YYYYMMDD');
        if r.auto_renew then
            perform private.set_institution_status(r.id, 'past_due', 'unpaid');
            perform private.billing_notice(r.id, 'past-due-' || tag, jsonb_build_object(
                'en', jsonb_build_object('title', '⚠️ Payment due', 'body',
                    format('Your plan ended on %s. Pay under More → Plan and usage within %s days to avoid limits.',
                        to_char(r.paid_until at time zone 'Asia/Dhaka', 'DD Mon'), past_due_days)),
                'bn', jsonb_build_object('title', '⚠️ পেমেন্ট বাকি', 'body',
                    format('%s তারিখে প্ল্যানের মেয়াদ শেষ হয়েছে। সীমাবদ্ধতা এড়াতে %s দিনের মধ্যে More → প্ল্যান ও ব্যবহার থেকে পরিশোধ করুন।',
                        to_char(r.paid_until at time zone 'Asia/Dhaka', 'DD-MM-YYYY'), past_due_days))));
        else
            perform private.set_institution_status(r.id, 'grace', 'cancelled');
            perform private.billing_notice(r.id, 'grace-' || tag,
                '{"en": {"title": "Your plan has ended", "body": "Auto-renew was off. Choose a plan to keep working."},
                  "bn": {"title": "আপনার প্ল্যানের মেয়াদ শেষ", "body": "স্বয়ংক্রিয় নবায়ন বন্ধ ছিল। কাজ চালু রাখতে একটি প্ল্যান বেছে নিন।"}}');
        end if;
        n := n + 1;
        exception when others then
            perform private.tick_failed('subscription_lifecycle', to_jsonb(r), sqlerrm);
        end;
    end loop;
    -- past due long enough → grace
    for r in select id, paid_until from public.institutions
             where status = 'past_due' and status_changed_at <= now() - make_interval(days => past_due_days)
    loop
        begin
        perform private.set_institution_status(r.id, 'grace', 'unpaid');
        perform private.billing_notice(r.id, 'grace-' || coalesce(to_char(r.paid_until at time zone 'Asia/Dhaka', 'YYYYMMDD'), 'x'),
            '{"en": {"title": "Your plan has ended", "body": "Renew soon to keep working without interruption."},
              "bn": {"title": "আপনার প্ল্যানের মেয়াদ শেষ", "body": "কাজ চালু রাখতে দ্রুত নবায়ন করুন।"}}');
        n := n + 1;
        exception when others then
            perform private.tick_failed('subscription_lifecycle', to_jsonb(r), sqlerrm);
        end;
    end loop;
    -- grace over → read-only (trial grace is shorter)
    for r in select i.id, i.paid_until from public.institutions i
             where i.status = 'grace'
               and i.status_changed_at <= now() - make_interval(days => case when i.paid_until is null then trial_grace else grace end)
    loop
        begin
        perform private.set_institution_status(r.id, 'read_only', 'grace_ended');
        perform private.billing_notice(r.id, 'read-only-' || coalesce(to_char(r.paid_until at time zone 'Asia/Dhaka', 'YYYYMMDD'), 'trial'),
            '{"en": {"title": "Your institution is read-only", "body": "Members can view and export. Renew to make changes again."},
              "bn": {"title": "আপনার প্রতিষ্ঠান এখন শুধু দেখা যাবে", "body": "সদস্যরা দেখতে ও এক্সপোর্ট করতে পারবেন। আবার পরিবর্তন করতে নবায়ন করুন।"}}');
        n := n + 1;
        exception when others then
            perform private.tick_failed('subscription_lifecycle', to_jsonb(r), sqlerrm);
        end;
    end loop;
    -- read-only over, or a requested closing date reached → pending deletion
    for r in select id from public.institutions
             where (status = 'read_only' and status_changed_at <= now() - make_interval(days => read_only_days))
                or (status = 'closing' and closing_at <= now())
    loop
        begin
        perform private.set_institution_status(r.id, 'pending_deletion', 'scheduled');
        perform private.billing_notice(r.id, 'pending-deletion-start', jsonb_build_object(
            'en', jsonb_build_object('title', 'Your data will be deleted on ' ||
                  to_char((now() + make_interval(days => pending_days)) at time zone 'Asia/Dhaka', 'DD Mon') || '. Export it now.'),
            'bn', jsonb_build_object('title', to_char((now() + make_interval(days => pending_days)) at time zone 'Asia/Dhaka', 'DD-MM-YYYY')
                  || ' তারিখে আপনার ডেটা মুছে ফেলা হবে। এখনই এক্সপোর্ট করুন।')));
        n := n + 1;
        exception when others then
            perform private.tick_failed('subscription_lifecycle', to_jsonb(r), sqlerrm);
        end;
    end loop;
    -- pending deletion over → delete (no export running)
    for r in select i.id from public.institutions i
             where i.status = 'pending_deletion' and i.status_changed_at <= now() - make_interval(days => pending_days)
               and not exists (select 1 from public.export_jobs j where j.institution_id = i.id and j.status in ('queued', 'running'))
    loop
        begin
        perform private.tenant_delete(r.id, null);
        n := n + 1;
        exception when others then
            perform private.tick_failed('subscription_lifecycle', to_jsonb(r), sqlerrm);
        end;
    end loop;
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.test_reminder_tick()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    r record;
    tz text;
    prov uuid;
    s public.sms_senders;
    phone text;
    pt uuid;
    gate jsonb;
    v_lang text;
    v_inst text;
    v_when text;
    body text;
    bid uuid;
    n integer := 0;
begin
    for r in
        select m.id, m.admit_card_no, m.room, t.institution_id, t.id as test_id, t.name as test, x.at, x.place,
               l.id as lead_id, l.name, l.phone, l.alt_phone
        from public.admission_tests t
        join public.test_marks m on m.test_id = t.id and m.institution_id = t.institution_id
        join public.leads l on l.id = m.lead_id
        left join public.test_slots sl on sl.id = m.slot_id
        cross join lateral (select coalesce(sl.starts_at, t.held_at) as at, coalesce(sl.place, t.centre) as place) x
        where t.remind_sms and t.status = 'draft' and not m.absent and m.marks is null
          and x.at > now() + interval '2 hours' and x.at < now() + interval '2 days'
          and m.reminded_for is distinct from x.at
          and l.deleted_at is null and l.merged_into is null and l.lost_at is null
          and now() >= (((x.at at time zone private.inst_tz(t.institution_id))::date - 1) + time '17:00')
                       at time zone private.inst_tz(t.institution_id)
        order by x.at, m.id
        limit 300
        for update of m skip locked
    loop
        begin
        prov := private.sms_ready(r.institution_id);
        s := null;
        if prov is not null and coalesce((private.sms_cfg(r.institution_id) ->> 'enabled')::boolean, false) then
            select * into s from public.sms_senders
            where institution_id = r.institution_id and provider_id = prov and is_active
            order by is_default desc, created_at limit 1;
        end if;
        -- not marked: it goes when SMS works again, if there is still time
        continue when s.id is null;
        update public.test_marks set reminded_for = r.at where id = r.id;
        phone := coalesce(public.bd_mobile(r.phone), public.bd_mobile(r.alt_phone));
        continue when phone is null;
        pt := private.contact_point(r.institution_id, 'phone', phone, true);
        gate := private.can_message(r.institution_id, pt, 'sms', 'transactional', now());
        -- quiet hours that end too near the test: no use to anybody
        continue when (gate ->> 'not_before')::timestamptz > r.at - interval '1 hour';
        gate := private.message_reserve(r.institution_id, pt, 'sms', 'transactional', 'system', r.id::text, 'test_reminder', now());
        continue when not coalesce((gate ->> 'allow')::boolean, false);

        tz := private.inst_tz(r.institution_id);
        v_lang := coalesce(private.setting(r.institution_id, 'comms_default_language') #>> '{}', 'bn');
        select case when v_lang = 'en' then i.name else coalesce(i.name_bn, i.name) end into v_inst
        from public.institutions i where i.id = r.institution_id;
        if v_lang = 'en' then
            v_when := to_char(r.at at time zone tz, 'DD/MM/YYYY, FMHH12:MI AM');
            body := format('%s: your %s is on %s%s. Admit card no. %s%s. Please bring it with you.', v_inst, r.test, v_when,
                coalesce(', ' || r.place, ''), r.admit_card_no, coalesce(', room ' || r.room, ''));
        else
            v_when := translate(to_char(r.at at time zone tz, 'DD/MM/YYYY, FMHH12:MI'), '0123456789', '০১২৩৪৫৬৭৮৯');
            v_when := replace(v_when, ', ', ', ' || case
                when extract(hour from r.at at time zone tz) < 12 then 'সকাল '
                when extract(hour from r.at at time zone tz) < 15 then 'দুপুর '
                when extract(hour from r.at at time zone tz) < 18 then 'বিকাল ' else 'সন্ধ্যা ' end);
            body := format('%s: আপনার %s %s%s। প্রবেশপত্র নম্বর %s%s। প্রবেশপত্র সঙ্গে আনুন।', v_inst, r.test, v_when,
                coalesce(', ' || r.place, ''), r.admit_card_no, coalesce(', কক্ষ ' || r.room, ''));
        end if;

        select b.id into bid from public.sms_batches b
        where b.institution_id = r.institution_id and b.audience = 'test_reminder' and b.status = 'sending'
          and b.provider_id = prov and b.sender_ref = s.id and b.name = left(r.test, 80)
          and b.created_at > now() - interval '12 hours'
        order by b.created_at desc limit 1;
        if bid is null then
            insert into public.sms_batches (institution_id, audience, name, message, sender_ref, sender_text, sender_kind, provider_id)
            values (r.institution_id, 'test_reminder', left(r.test, 80), left(body, 1000), s.id, s.sender_id, s.kind, prov)
            returning id into bid;
        end if;
        insert into public.sms_messages (institution_id, batch_id, lead_id, name, phone, body, parts, ledger_id, not_before)
        values (r.institution_id, bid, r.lead_id, left(r.name, 120), phone, body, public.sms_parts(body),
            (gate ->> 'ledger_id')::bigint, nullif(gate ->> 'not_before', '')::timestamptz);
        update public.sms_batches set total = total + 1 where id = bid;
        n := n + 1;
        exception when others then
            perform private.tick_failed('test_reminder_tick', to_jsonb(r), sqlerrm);
        end;
    end loop;
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.visit_reminders_tick()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    r record;
    n integer := 0;
begin
    -- an hour before
    for r in
        update public.lead_visits v set reminded_at = now()
        from public.leads l, public.institutions i
        where l.id = v.lead_id and i.id = v.institution_id and v.status = 'planned' and v.reminded_at is null
          and v.planned_at between now() and now() + interval '1 hour'
          and l.deleted_at is null and i.status in ('trial', 'active', 'past_due', 'grace')
        returning v.id, v.institution_id, v.lead_id, v.planned_at, l.name, coalesce(l.assigned_to, v.created_by) as who, i.time_zone
    loop
        begin
        continue when r.who is null;
        perform private.notify_i18n(r.institution_id, r.who, 'visit',
            jsonb_build_object(
                'en', jsonb_build_object('title', '🏫 ' || r.name || ' visits at ' || to_char(r.planned_at at time zone r.time_zone, 'FMHH12:MI AM'), 'body', ''),
                'bn', jsonb_build_object('title', '🏫 ' || r.name || ' ' || to_char(r.planned_at at time zone r.time_zone, 'FMHH12:MI AM') || '-এ ক্যাম্পাসে আসবে', 'body', '')),
            jsonb_build_object('lead_id', r.lead_id), 'visit-1h:' || r.id, false);
        n := n + 1;
        exception when others then
            perform private.tick_failed('visit_reminders_tick', to_jsonb(r), sqlerrm);
        end;
    end loop;

    -- from 9 am local: one digest per person per day
    for r in
        select v.institution_id, coalesce(l.assigned_to, v.created_by) as who, (now() at time zone i.time_zone)::date as day,
               count(*) as cnt, min(l.name) as first_name
        from public.lead_visits v
        join public.leads l on l.id = v.lead_id
        join public.institutions i on i.id = v.institution_id
        where v.status = 'planned' and l.deleted_at is null
          and i.status in ('trial', 'active', 'past_due', 'grace')
          and (now() at time zone i.time_zone)::time >= time '09:00'
          and (v.planned_at at time zone i.time_zone)::date = (now() at time zone i.time_zone)::date
          and not exists (select 1 from public.notifications nn where nn.institution_id = v.institution_id
                          and nn.user_id = coalesce(l.assigned_to, v.created_by)
                          and nn.dedupe = 'visit-day:' || (now() at time zone i.time_zone)::date)
        group by v.institution_id, coalesce(l.assigned_to, v.created_by), (now() at time zone i.time_zone)::date
    loop
        begin
        continue when r.who is null;
        perform private.notify_i18n(r.institution_id, r.who, 'visit',
            case when r.cnt = 1 then jsonb_build_object(
                'en', jsonb_build_object('title', '🏫 ' || r.first_name || ' visits today', 'body', 'See Home for the times.'),
                'bn', jsonb_build_object('title', '🏫 ' || r.first_name || ' আজ ক্যাম্পাসে আসবে', 'body', 'সময় দেখতে Home দেখুন।'))
            else jsonb_build_object(
                'en', jsonb_build_object('title', '🏫 ' || r.cnt || ' campus visits today', 'body', 'See Home for the times.'),
                'bn', jsonb_build_object('title', '🏫 আজ ' || r.cnt || 'টি ক্যাম্পাস ভিজিট', 'body', 'সময় দেখতে Home দেখুন।')) end,
            '{}', 'visit-day:' || r.day, false);
        n := n + 1;
        exception when others then
            perform private.tick_failed('visit_reminders_tick', to_jsonb(r), sqlerrm);
        end;
    end loop;
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.waitlist_tick()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    e public.waitlist_entries;
begin
    for e in select * from public.waitlist_entries where status = 'offered' and offer_expires_at <= now() for update skip locked loop
        begin
        update public.waitlist_entries set status = 'expired', closed_at = now() where id = e.id;
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (e.institution_id, e.lead_id, null, 'waitlist_expired', jsonb_build_object('batch_id', e.batch_id));
        perform private.waitlist_tell(e, '⌛ The held seat ran out', '⌛ রাখা আসনের সময় শেষ', 'waitlist-expired:' || e.id);
        if e.batch_id is not null then
            perform private.waitlist_offer_next(e.batch_id);
        end if;
        exception when others then
            perform private.tick_failed('waitlist_tick', to_jsonb(e), sqlerrm);
        end;
    end loop;
end
$function$;

CREATE OR REPLACE FUNCTION private.webhooks_tick()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    d public.webhook_deliveries;
    a record;
    url text;
    secret text;
    t text;
    rid bigint;
    n integer := 0;
begin
    -- answers to what was sent
    for d in select * from public.webhook_deliveries where status = 'sent' order by sent_at limit 200 loop
        begin
        select * into a from private.web_answer(d.request_id) limit 1;
        if a is null then
            if d.sent_at < now() - interval '2 minutes' then
                perform private.webhook_failed(d, null, 'No answer');
            end if;
        elsif coalesce(a.timed_out, false) or a.status_code is null or a.status_code not between 200 and 299 then
            perform private.webhook_failed(d, a.status_code, coalesce(a.error_msg, left(a.content, 300), 'Timed out'));
        else
            update public.webhook_deliveries set status = 'ok', response_code = a.status_code, response_text = left(a.content, 500),
                done_at = now() where id = d.id;
            update public.webhooks set fail_streak = 0, last_ok_at = now(), last_error = null where id = d.webhook_id;
        end if;
        exception when others then
            perform private.tick_failed('webhooks_tick', to_jsonb(d), sqlerrm);
        end;
    end loop;
    if not private.web_ready() then
        return 0;
    end if;
    -- what is due
    for d in select dl.* from public.webhook_deliveries dl join public.webhooks w on w.id = dl.webhook_id
             where dl.status in ('pending', 'failed') and dl.next_at <= now() and (w.active or dl.event = 'test.ping')
             order by dl.next_at limit 100 loop
        begin
        select w.url, s.secret into url, secret from public.webhooks w join private.webhook_secrets s on s.webhook_id = w.id
        where w.id = d.webhook_id;
        t := extract(epoch from now())::bigint::text;
        rid := private.web_post_json(url, jsonb_build_object(
                'Content-Type', 'application/json',
                'User-Agent', 'AdmissionTracker-Webhook/1',
                'X-AT-Event', d.event,
                'X-AT-Delivery', d.id::text,
                'X-AT-Signature', 't=' || t || ',v1=' || encode(extensions.hmac(t || '.' || (d.payload || jsonb_build_object('id', d.id))::text,
                    secret, 'sha256'), 'hex')),
            d.payload || jsonb_build_object('id', d.id), 10000);
        update public.webhook_deliveries set status = 'sent', request_id = rid, sent_at = now(), attempts = attempts + 1 where id = d.id;
        n := n + 1;
        exception when others then
            perform private.tick_failed('webhooks_tick', to_jsonb(d), sqlerrm);
        end;
    end loop;
    delete from public.webhook_deliveries where created_at < now() - interval '30 days' and status in ('ok', 'dead');
    delete from private.api_key_hits where minute < now() - interval '1 hour';
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.rule_scan()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    r public.rules;
    n integer := 0;
    k integer;
begin
    for r in select * from public.rules where status = 'active' and trigger_type in ('no_contact', 'overdue', 'not_called') loop
        begin
        if r.trigger_type = 'no_contact' then
            insert into public.rule_queue (institution_id, rule_id, lead_id, event, dedupe_key)
            select r.institution_id, r.id, l.id, jsonb_build_object('type', 'no_contact'),
                'no_contact:' || l.id || ':' || extract(epoch from coalesce(l.last_contacted_at, l.created_at))::bigint
            from public.leads l join public.pipeline_stages s on s.id = l.stage_id
            where l.institution_id = r.institution_id and l.deleted_at is null and l.merged_into is null and l.banked_at is null
              and not l.is_demo and s.kind in ('open', 'lost')
              and coalesce(l.last_contacted_at, l.created_at) < now() - make_interval(days => (r.trigger ->> 'days')::int)
              and (l.next_follow_up_at is null or l.next_follow_up_at <= now())
            order by coalesce(l.last_contacted_at, l.created_at)
            limit 500
            on conflict (institution_id, rule_id, dedupe_key) do nothing;
        elsif r.trigger_type = 'overdue' then
            insert into public.rule_queue (institution_id, rule_id, lead_id, event, dedupe_key)
            select r.institution_id, r.id, l.id, jsonb_build_object('type', 'overdue'),
                'overdue:' || l.id || ':' || extract(epoch from l.next_follow_up_at)::bigint
            from public.leads l join public.pipeline_stages s on s.id = l.stage_id
            where l.institution_id = r.institution_id and l.deleted_at is null and l.merged_into is null and not l.is_demo
              and s.kind in ('open', 'lost') and l.next_follow_up_at is not null
              and l.next_follow_up_at < now() - make_interval(hours => (r.trigger ->> 'hours')::int)
              and l.next_follow_up_at > now() - interval '30 days'
            limit 500
            on conflict (institution_id, rule_id, dedupe_key) do nothing;
        else
            insert into public.rule_queue (institution_id, rule_id, lead_id, event, dedupe_key)
            select r.institution_id, r.id, l.id, jsonb_build_object('type', 'not_called'), 'not_called:' || l.id
            from public.leads l join public.pipeline_stages s on s.id = l.stage_id
            where l.institution_id = r.institution_id and l.deleted_at is null and l.merged_into is null and not l.is_demo
              and s.kind = 'open' and l.last_contacted_at is null
              and l.created_at < now() - make_interval(hours => (r.trigger ->> 'hours')::int)
              and l.created_at > now() - interval '7 days'
            limit 500
            on conflict (institution_id, rule_id, dedupe_key) do nothing;
        end if;
        get diagnostics k = row_count;
        n := n + k;
        exception when others then
            perform private.tick_failed('rule_scan', to_jsonb(r), sqlerrm);
        end;
    end loop;
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.sms_read_answers()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    m record;
    r record;
    problem text;
    n integer := 0;
begin
    for m in select s.id, s.request_id, s.institution_id, s.batch_id, s.credits,
                    case when p.is_platform then (select ps.sms ->> 'success_match' from private.platform_service ps) else p.success_match end as success_match
             from public.sms_messages s
             left join public.sms_batches b on b.id = s.batch_id left join public.sms_providers p on p.id = b.provider_id
             where s.status = 'sending' and s.request_id is not null loop
        begin
        select * into r from private.web_answer(m.request_id) a;
        if not found then
            continue;
        end if;
        problem := private.sms_problem(r.status_code, r.content, r.error_msg, r.timed_out, m.success_match);
        update public.sms_messages set status = case when problem is null then 'sent' else 'failed' end,
            http_status = r.status_code, response = left(regexp_replace(coalesce(r.content, ''), '\s+', ' ', 'g'), 1000),
            provider_ref = coalesce(provider_ref, private.sms_ref(r.content)),
            error = problem, sent_at = case when problem is null then now() end, done_at = now()
        where id = m.id;
        -- the SMS company refused it: the credit comes back
        if problem is not null and m.credits > 0 then
            perform private.credit_return(m.institution_id, 'sms', m.credits, 'sms:' || m.batch_id);
            update public.sms_messages set credits = 0 where id = m.id;
        end if;
        n := n + 1;
        exception when others then
            perform private.tick_failed('sms_read_answers', to_jsonb(m), sqlerrm);
        end;
    end loop;
    -- done_at holds the time it was handed to the SMS company
    update public.sms_messages set status = 'failed', error = 'No answer from the SMS company.', done_at = now()
    where status = 'sending' and done_at < now() - interval '15 minutes';
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.email_read_answers()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    m record;
    r record;
    n integer := 0;
begin
    for m in select id, request_id, tries from public.email_messages where status = 'sending' and request_id is not null loop
        begin
        select * into r from private.web_answer(m.request_id) a;
        if not found then
            continue;
        end if;
        perform private.email_finish(m.id, r.status_code, r.content, r.error_msg, r.timed_out);
        n := n + 1;
        exception when others then
            perform private.tick_failed('email_read_answers', to_jsonb(m), sqlerrm);
        end;
    end loop;
    update public.email_messages set status = 'failed', error = 'No answer from the email service.', done_at = now()
    where status = 'sending' and done_at < now() - interval '15 minutes';
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.sms_send_some(p_institution_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    cfg jsonb := private.sms_cfg(p_institution_id);
    mid bigint;
    n integer := 0;
begin
    if not coalesce((cfg ->> 'enabled')::boolean, false) or private.sms_ready(p_institution_id) is null then
        return 0;
    end if;
    -- the platform's service with no credit left: everything waits (D321)
    if private.sms_platform_on(p_institution_id) and private.credit_left(p_institution_id, 'sms') = 0 then
        update public.sms_messages set error = 'Waiting for SMS credit'
        where institution_id = p_institution_id and status = 'queued' and error is distinct from 'Waiting for SMS credit';
        return 0;
    end if;
    for mid in
        select s.id from public.sms_messages s join public.sms_batches b on b.id = s.batch_id
        where s.institution_id = p_institution_id and s.status = 'queued' and b.status = 'sending'
          and (b.scheduled_at is null or b.scheduled_at <= now())
          and (s.not_before is null or s.not_before <= now())
        order by s.id
        limit coalesce((cfg ->> 'per_minute')::int, 60)
        for update of s skip locked
    loop
        begin
        perform private.sms_dispatch(mid);
        n := n + 1;
        exception when others then
            perform private.tick_failed('sms_send_some', to_jsonb(mid), sqlerrm);
        end;
    end loop;
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.event_morning()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    r record;
    n integer := 0;
begin
    for r in select e.institution_id, e.id, e.name, e.venue, s.user_id, t.today, to_char(e.start_at at time zone t.tz, 'HH24:MI') as starts
             from public.events e
             cross join lateral (select z as tz, (now() at time zone z)::date as today, now() at time zone z as clock
                                 from private.inst_tz(e.institution_id) z) t
             join public.event_staff s on s.event_id = e.id
             where e.status = 'open' and e.end_at > now() and e.start_at < now() + interval '1 day'
               and t.today between (e.start_at at time zone t.tz)::date and (e.end_at at time zone t.tz)::date
               and t.clock >= least(t.today + time '08:00', case when (e.start_at at time zone t.tz)::date = t.today
                                                                 then (e.start_at at time zone t.tz) - interval '2 hours' end) loop
        begin
        if private.notify_i18n(r.institution_id, r.user_id, 'event', jsonb_build_object(
                'en', jsonb_build_object('title', '🎪 Today: ' || r.name, 'body', concat_ws(' · ', r.starts, r.venue, 'Open the event once while you have internet.')),
                'bn', jsonb_build_object('title', '🎪 আজ: ' || r.name, 'body', concat_ws(' · ', r.starts, r.venue, 'ইন্টারনেট থাকতে ইভেন্টটি একবার খুলে রাখুন।'))),
                jsonb_build_object('route', '/event', 'event_id', r.id), 'event_day:' || r.id || ':' || r.today) is not null then
            n := n + 1;
        end if;
        exception when others then
            perform private.tick_failed('event_morning', to_jsonb(r), sqlerrm);
        end;
    end loop;
    return n;
end
$function$;

CREATE OR REPLACE FUNCTION private.event_follow_tick()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    e public.events;
    x record;
    out text;
    n integer := 0;
begin
    for e in select v.* from public.events v join public.institutions i on i.id = v.institution_id
             where (v.follow_call_at is not null or v.follow_sms is not null) and v.end_at > now() - interval '3 days'
               and private.event_over(v) between now() - interval '3 days' and now()
               and i.status not in ('suspended', 'deleted', 'pending_deletion') and private.module_enabled(v.institution_id, 'events') loop
        begin
        perform set_config('app.lead_system_write', 'on', true);
        if e.follow_call_at is not null then
            for x in select ev.id, ev.lead_id, (select bool_or(y.rating = 'hot') from public.lead_events y
                                                where y.event_id = e.id and y.lead_id = ev.lead_id) as hot,
                            row_number() over (partition by ev.lead_id order by ev.id) = 1 as first
                     from public.lead_events ev where ev.event_id = e.id and ev.follow_call is null order by ev.id limit 1000 loop
                begin
                    out := case when x.first then private.event_follow_call(e, x.lead_id, coalesce(x.hot, false)) else 'repeat' end;
                exception when others then
                    out := 'error';
                end;
                update public.lead_events set follow_call = out where id = x.id;
                n := n + 1;
            end loop;
        end if;
        if e.follow_sms is not null and private.event_over(e) + interval '2 hours' <= now() then
            for x in select ev.id, ev.lead_id, not exists (select 1 from public.lead_events y where y.event_id = e.id
                                                           and y.lead_id = ev.lead_id and y.id < ev.id) as first
                     from public.lead_events ev where ev.event_id = e.id and ev.follow_sms is null order by ev.id limit 1000 loop
                begin
                    out := case when x.first then private.event_follow_sms(e, x.lead_id) else 'repeat' end;
                exception when others then
                    out := 'error';
                end;
                update public.lead_events set follow_sms = out where id = x.id;
                n := n + 1;
            end loop;
        end if;
        perform set_config('app.lead_system_write', 'off', true);
        exception when others then
            perform private.tick_failed('event_follow_tick', to_jsonb(e), sqlerrm);
        end;
    end loop;
    return n;
end
$function$;

-- One number at a time: two requests for the same number wait for each other, so the second finds the first one's lead.
create or replace function private.phone_lock(p_institution_id uuid, p_phone text) returns void
language sql security definer set search_path = '' as $$
    select pg_advisory_xact_lock(hashtextextended('phone:' || p_institution_id::text || ':' || coalesce(p_phone, ''), 0))
$$;
revoke all on function private.phone_lock(uuid, text) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION private.event_record(e events, p jsonb, p_channel text, p_by uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_phone text := public.bd_mobile(p ->> 'phone');
    v_name text := left(btrim(coalesce(p ->> 'name', '')), 120);
    known uuid;
    v_id uuid;
    v_course uuid;
    v_rating text := case when p ->> 'rating' in ('hot', 'warm', 'cold') then p ->> 'rating' end;
    v_note text;
    -- a lead written down without internet keeps its own time; its id stops it from being counted twice (D319)
    v_client uuid := case when p_channel = 'staff' then nullif(p ->> 'client_id', '')::uuid end;
    v_at timestamptz := case when p_channel = 'staff' then least((p ->> 'captured_at')::timestamptz, now()) end;
begin
    -- the form pressed twice at once makes one lead (D396)
    perform private.phone_lock(e.institution_id, v_phone);
    known := private.event_known_lead(e.institution_id, v_phone);
    v_at := coalesce(v_at, now());
    v_course := (select c.id from public.courses c where c.institution_id = e.institution_id and c.is_active
                 and c.id::text = p ->> 'course_id' and (cardinality(e.course_ids) = 0 or c.id = any (e.course_ids)));
    v_note := nullif(concat_ws(E'\n', nullif(btrim(coalesce(p ->> 'note', '')), ''),
        case when nullif(p ->> 'education', '') is not null then 'Education: ' || (p ->> 'education') end), '');
    if known is not null then
        insert into public.lead_events (institution_id, lead_id, event_id, channel, is_new, rating, captured_by, captured_at, client_id)
        values (e.institution_id, known, e.id, p_channel, false, v_rating, p_by, v_at, v_client);
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (e.institution_id, known, p_by, 'event_met_again', jsonb_build_object('event_id', e.id, 'event', e.name,
            'channel', p_channel, 'note', left(v_note, 500)));
        return jsonb_build_object('lead_id', known, 'is_new', false);
    end if;
    perform set_config('app.lead_system_write', 'on', true);
    v_id := private.lead_insert(e.institution_id, jsonb_strip_nulls(jsonb_build_object(
        'name', coalesce(nullif(v_name, ''), 'Caller ' || left(v_phone, 3) || '…' || right(v_phone, 3)),
        'phone', v_phone,
        'guardian_phone', public.bd_mobile(p ->> 'guardian_phone'),
        'area', left(nullif(btrim(coalesce(p ->> 'area', '')), ''), 120),
        'notes', left(v_note, 5000),
        'rating', v_rating,
        'source_id', coalesce(e.source_id, private.event_source(e.institution_id)),
        'campaign_id', e.campaign_id,
        'assigned_to', case when e.assign_mode = 'capturer' then p_by end,
        'assignment_method', case when e.assign_mode = 'capturer' and p_by is not null then 'system' end,
        'created_by', p_by)));
    update public.leads set event_id = e.id, academic_year_id = coalesce(e.academic_year_id, academic_year_id) where id = v_id;
    if v_course is not null then
        perform private.lead_set_courses(e.institution_id, v_id, array[v_course], false);
    end if;
    perform set_config('app.lead_system_write', 'off', true);
    insert into public.lead_events (institution_id, lead_id, event_id, channel, is_new, rating, captured_by, captured_at, client_id)
    values (e.institution_id, v_id, e.id, p_channel, true, v_rating, p_by, v_at, v_client);
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (e.institution_id, v_id, p_by, 'event_captured', jsonb_build_object('event_id', e.id, 'event', e.name, 'channel', p_channel));
    return jsonb_build_object('lead_id', v_id, 'is_new', true);
end
$function$;

CREATE OR REPLACE FUNCTION private.form_entry_accepted(p_entry_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    e public.public_form_entries;
    existing uuid;
    v_id uuid;
    course uuid;
    ref jsonb;
    limit_to uuid[];
    v_note text;
    r public.referrers;
    u uuid;
    clean jsonb;
    v_branch uuid;
begin
    select * into e from public.public_form_entries where id = p_entry_id;
    if e.id is null or e.form_key not in ('public_apply', 'public_refer') then
        return null;
    end if;
    if nullif(e.fields ->> 'ref', '') is not null and private.referral_links_on(e.institution_id) then
        ref := private.referral_link_resolve(e.institution_id, e.fields ->> 'ref');
    end if;
    if ref is not null then
        limit_to := array(select jsonb_array_elements_text(ref -> 'courses')::uuid);
        course := (select id from public.courses where institution_id = e.institution_id and is_active
                   and id::text = e.fields ->> 'course_id'
                   and (cardinality(limit_to) = 0 or id = any (limit_to)));
        if course is null and cardinality(limit_to) = 1 then
            course := limit_to[1];
        end if;
        v_note := nullif(concat_ws(E'\n',
            nullif(btrim(coalesce(e.fields ->> 'note', '')), ''),
            case when nullif(e.fields ->> 'call_time', '') is not null then 'Call time: ' || (e.fields ->> 'call_time') end,
            case when nullif(e.fields ->> 'education', '') is not null then 'Education: ' || (e.fields ->> 'education') end), '');
        select * into r from public.referrers where id = (ref ->> 'referrer_id')::uuid;
        insert into public.referrals (institution_id, referrer_id, name, phone, course_id, area, note, channel, link_code, link_courses)
        values (e.institution_id, r.id, left(coalesce(nullif(btrim(e.fields ->> 'name'), ''), 'Web applicant'), 80), e.phone_norm,
            course, left(nullif(btrim(coalesce(e.fields ->> 'area', '')), ''), 80), left(v_note, 500), 'referrer_link',
            ref ->> 'code', limit_to)
        on conflict (institution_id, phone) where status = 'new' do nothing
        returning id into v_id;
        if v_id is not null then
            perform private.referrer_log(r.id, 'referral', left(btrim(e.fields ->> 'name'), 80),
                jsonb_build_object('referral_id', v_id, 'channel', 'referrer_link', 'code', ref ->> 'code'));
            for u in select private.referral_managers(e.institution_id) loop
                perform private.notify_i18n(e.institution_id, u, 'referral', jsonb_build_object(
                    'en', jsonb_build_object('title', '🔗 New referral through ' || r.name || '''s link', 'body', left(btrim(e.fields ->> 'name'), 80)),
                    'bn', jsonb_build_object('title', '🔗 ' || r.name || '-এর লিংকে নতুন রেফারেল', 'body', left(btrim(e.fields ->> 'name'), 80))),
                    jsonb_build_object('route', '/referrals'), 'referral:' || v_id);
            end loop;
        end if;
        return null;
    end if;
    if e.form_key <> 'public_apply' then
        return null;
    end if;
    perform private.phone_lock(e.institution_id, e.phone_norm);
    select id into existing from public.leads
    where institution_id = e.institution_id and deleted_at is null and merged_into is null
      and (phone = e.phone_norm or alt_phone = e.phone_norm or e.phone_norm = any (extra_phones))
    order by created_at limit 1;
    if existing is not null then
        insert into public.lead_activity (institution_id, lead_id, action, details)
        values (e.institution_id, existing, 'web_form', jsonb_build_object('again', true, 'entry_id', e.id,
            'reviewed_by', e.reviewed_by, 'note', left(e.fields ->> 'note', 500)));
        return existing;
    end if;
    -- values for the custom fields this form shows (D230); a value the field refuses is dropped, not the lead
    clean := private.form_custom_values(e.institution_id, e.form_key, e.fields -> 'custom',
        jsonb_build_object('course', e.fields -> 'course_id', 'branch', e.fields -> 'branch_id'));
    course := (select id from public.courses where institution_id = e.institution_id and is_active
               and id::text = e.fields ->> 'course_id');
    -- the class's own branch, else the branch picked on the page (D290)
    v_branch := coalesce((select branch_id from public.courses where id = course),
        (select id from public.branches where institution_id = e.institution_id and is_active
         and id::text = e.fields ->> 'branch_id'));
    perform set_config('app.lead_system_write', 'on', true);
    v_id := private.lead_insert(e.institution_id, jsonb_strip_nulls(jsonb_build_object(
        'name', left(coalesce(nullif(btrim(e.fields ->> 'name'), ''), 'Web applicant'), 120),
        'phone', e.phone_norm, 'email', nullif(lower(btrim(e.fields ->> 'email')), ''),
        'area', left(e.fields ->> 'area', 120), 'notes', left(e.fields ->> 'note', 5000),
        'source_id', (select id from public.lead_sources where institution_id = e.institution_id and key = 'website'),
        'assignment_method', 'form', 'branch_id', v_branch, 'custom', clean)));
    if course is not null then
        insert into public.lead_courses (lead_id, course_id, institution_id) values (v_id, course, e.institution_id);
        update public.leads set course_ids = array[course], pipeline_course_id = course where id = v_id;
    end if;
    perform set_config('app.lead_system_write', 'off', true);
    insert into public.lead_activity (institution_id, lead_id, action, details)
    values (e.institution_id, v_id, 'web_form', jsonb_build_object('entry_id', e.id, 'reviewed_by', e.reviewed_by));
    return v_id;
end
$function$;

CREATE OR REPLACE FUNCTION public.api_lead_create(p_key text, p_lead jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    k public.api_keys;
    hits integer;
    v_phone text;
    v_email text;
    existing uuid;
    v_id uuid;
    course uuid;
    src uuid;
begin
    select ak.* into k from private.api_key_hashes h join public.api_keys ak on ak.id = h.key_id
    where h.hash = private.sha256_hex(coalesce(p_key, '')) and ak.revoked_at is null;
    if k.id is null or not ('leads.create' = any (k.scopes))
       or exists (select 1 from public.institutions i where i.id = k.institution_id and i.status not in ('active', 'trial')) then
        raise exception 'Invalid API key.' using errcode = '28000';
    end if;
    insert into private.api_key_hits (key_id, minute, n) values (k.id, date_trunc('minute', now()), 1)
    on conflict (key_id, minute) do update set n = private.api_key_hits.n + 1
    returning n into hits;
    if hits > 60 then
        raise exception 'Too many requests. Try again in a minute.' using errcode = '54000';
    end if;
    update public.api_keys set last_used_at = now(), use_count = use_count + 1 where id = k.id;
    if jsonb_typeof(p_lead) is distinct from 'object' then
        raise exception 'Send a JSON object.' using errcode = '22023';
    end if;
    v_phone := public.bd_mobile(p_lead ->> 'phone');
    if v_phone is null then
        raise exception 'phone must be a Bangladesh mobile number.' using errcode = '22023';
    end if;
    v_email := nullif(lower(btrim(coalesce(p_lead ->> 'email', ''))), '');
    if v_email is not null and v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
        raise exception 'email is not valid.' using errcode = '22023';
    end if;
    perform private.phone_lock(k.institution_id, v_phone);
    select id into existing from public.leads
    where institution_id = k.institution_id and deleted_at is null and merged_into is null
      and (phone = v_phone or alt_phone = v_phone or v_phone = any (extra_phones))
    order by created_at limit 1;
    if existing is not null then
        insert into public.lead_activity (institution_id, lead_id, action, details)
        values (k.institution_id, existing, 'api', jsonb_build_object('again', true, 'key', k.name,
            'external_id', left(p_lead ->> 'external_id', 100), 'note', left(p_lead ->> 'note', 500)));
        return jsonb_build_object('id', existing, 'duplicate', true);
    end if;
    src := coalesce((select id from public.lead_sources where institution_id = k.institution_id and key = p_lead ->> 'source'),
        k.source_id, (select id from public.lead_sources where institution_id = k.institution_id and key = 'website'));
    perform set_config('app.lead_system_write', 'on', true);
    v_id := private.lead_insert(k.institution_id, jsonb_strip_nulls(jsonb_build_object(
        'name', left(coalesce(nullif(btrim(p_lead ->> 'name'), ''), 'Web applicant'), 120),
        'phone', v_phone, 'email', v_email, 'area', left(nullif(btrim(p_lead ->> 'area'), ''), 120),
        'notes', left(nullif(btrim(p_lead ->> 'note'), ''), 5000), 'source_id', src, 'assignment_method', 'form')));
    course := (select id from public.courses where institution_id = k.institution_id and is_active
               and (id::text = p_lead ->> 'course' or lower(name) = lower(btrim(p_lead ->> 'course'))) limit 1);
    if course is not null then
        insert into public.lead_courses (lead_id, course_id, institution_id) values (v_id, course, k.institution_id);
        update public.leads set course_ids = array[course], pipeline_course_id = course where id = v_id;
    end if;
    perform set_config('app.lead_system_write', 'off', true);
    insert into public.lead_activity (institution_id, lead_id, action, details)
    values (k.institution_id, v_id, 'api', jsonb_build_object('key', k.name, 'external_id', left(p_lead ->> 'external_id', 100)));
    return jsonb_build_object('id', v_id, 'duplicate', false);
end
$function$;

CREATE OR REPLACE FUNCTION private.outside_lead_save(p_inst uuid, p_v jsonb, p_note text, p_source uuid, p_campaign uuid, p_campaign_name text, p_course uuid, p_label text, p_ext text, OUT lead_id uuid, OUT again boolean)
 RETURNS record
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v jsonb := p_v;
    note text := coalesce(p_note, '');
    raw_phone text := nullif(btrim(p_v ->> 'phone'), '');
    v_phone text;
    v_wa text;
    v_campaign uuid := p_campaign;
begin
    if raw_phone is null then
        return;
    end if;
    v_phone := public.bd_mobile(raw_phone);
    if v_phone is null then
        note := 'Number needs checking: ' || raw_phone || E'\n' || note;
        -- a number of another country can still be written to on WhatsApp
        v_wa := '+' || regexp_replace(regexp_replace(raw_phone, '[^0-9+]', '', 'g'), '^(\+|00)', '');
        if raw_phone !~ '^\s*(\+|00)' or v_wa !~ '^\+[1-9][0-9]{9,14}$' or v_wa like '+880%' then
            v_wa := null;
        end if;
    end if;
    if v ->> 'email' is not null and lower(v ->> 'email') !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
        note := note || 'Email: ' || (v ->> 'email') || E'\n';
        v := v - 'email';
    end if;
    if v ->> 'alt_phone' is not null and public.bd_mobile(v ->> 'alt_phone') is null then
        note := note || 'Phone: ' || (v ->> 'alt_phone') || E'\n';
    end if;
    if v ->> 'guardian_phone' is not null and public.bd_mobile(v ->> 'guardian_phone') is null then
        note := note || 'Guardian: ' || (v ->> 'guardian_phone') || E'\n';
    end if;
    perform private.phone_lock(p_inst, coalesce(v_phone, v_wa));
    select l.id into lead_id from public.leads l
    where l.institution_id = p_inst and l.deleted_at is null and l.merged_into is null
      and (l.phone = v_phone or l.alt_phone = v_phone or v_phone = any (l.extra_phones) or l.whatsapp_number = v_wa)
    order by l.created_at limit 1;
    again := lead_id is not null;
    if not again then
        if v_campaign is null and btrim(coalesce(p_campaign_name, '')) <> '' then
            select id into v_campaign from public.campaigns
            where institution_id = p_inst and lower(name) = lower(btrim(left(btrim(p_campaign_name), 80))) limit 1;
            if v_campaign is null then
                insert into public.campaigns (institution_id, source_id, name) values (p_inst, p_source, btrim(left(btrim(p_campaign_name), 80)))
                returning id into v_campaign;
            end if;
        end if;
        perform set_config('app.lead_system_write', 'on', true), set_config('app.lead_without_number', 'on', true);
        lead_id := private.lead_insert(p_inst, jsonb_strip_nulls(jsonb_build_object(
            'name', left(coalesce(v ->> 'name', nullif(concat_ws(' ', v ->> 'first', v ->> 'last'), ''), 'New lead'), 120),
            'phone', v_phone, 'whatsapp_number', v_wa, 'alt_phone', public.bd_mobile(v ->> 'alt_phone'), 'email', lower(v ->> 'email'),
            'area', left(v ->> 'area', 120), 'guardian_name', left(v ->> 'guardian_name', 120),
            'guardian_phone', public.bd_mobile(v ->> 'guardian_phone'), 'notes', nullif(left(btrim(note, E'\n'), 5000), ''),
            'campaign_id', v_campaign, 'assignment_method', 'form', 'source_id', p_source)));
        if p_course is not null then
            insert into public.lead_courses (lead_id, course_id, institution_id) values (outside_lead_save.lead_id, p_course, p_inst);
            update public.leads set course_ids = array[p_course], pipeline_course_id = p_course where id = outside_lead_save.lead_id;
        end if;
        perform set_config('app.lead_system_write', 'off', true), set_config('app.lead_without_number', 'off', true);
    end if;
    insert into public.lead_activity (institution_id, lead_id, action, details)
    values (p_inst, outside_lead_save.lead_id, 'api', jsonb_strip_nulls(jsonb_build_object('key', p_label,
        'again', case when again then true end, 'external_id', left(p_ext, 100), 'note', case when again then left(btrim(note, E'\n'), 500) end)));
end
$function$;

CREATE OR REPLACE FUNCTION private.sup_chat_read_one(p_institution_id uuid, p_viewer uuid, p_kind text, p_query text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    people uuid[] := private.sup_people(p_institution_id, p_viewer);
    tz text := coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka');
    today date := (now() at time zone tz)::date;
    day_start timestamptz := today::timestamp at time zone tz;
    m date := date_trunc('month', today)::date;
    m_from timestamptz := m::timestamp at time zone tz;
    q text := left(btrim(coalesce(p_query, '')), 80);
begin
    case p_kind
    when 'overview' then
        return jsonb_build_object('today', private.sup_report_input(p_institution_id, people, day_start, now()),
            'last_30_days', private.sup_report_input(p_institution_id, people, now() - interval '30 days', now()) - 'people',
            'all_time', (select jsonb_build_object('leads', count(*), 'admitted', count(*) filter (where admitted_at is not null and cancelled_at is null),
                                                   'open', count(*) filter (where private.sup_open_lead(l)))
                         from public.leads l where l.institution_id = p_institution_id and l.deleted_at is null
                           and (l.assigned_to = any (people) or private.is_admin_member(p_institution_id, p_viewer))));
    when 'team' then
        return private.sup_report_input(p_institution_id, people, now() - interval '7 days', now());
    when 'person' then
        return (select coalesce(jsonb_agg(jsonb_build_object('id', u.user_id, 'name', private.person_name(u.user_id),
                    'last_30_days', private.sup_report_input(p_institution_id, array[u.user_id], now() - interval '30 days', now()) -> 'people',
                    'open_findings', (select coalesce(jsonb_agg(jsonb_build_object('rule', f.rule, 'severity', f.severity, 'info', f.info)), '[]')
                                      from (select * from public.supervisor_findings f where f.institution_id = p_institution_id
                                            and f.status = 'open' and f.user_id = u.user_id order by f.created_at desc limit 10) f))), '[]')
                from (select mb.user_id from public.memberships mb
                      where mb.institution_id = p_institution_id and mb.status = 'active' and mb.user_id = any (people)
                        and private.person_name(mb.user_id) ilike '%' || q || '%' limit 3) u);
    when 'lead' then
        return (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name, 'student_id', l.student_ref,
                    'stage', (select s.name from public.pipeline_stages s where s.id = l.stage_id), 'score', l.score,
                    'with', private.sup_first_name(l.assigned_to), 'with_id', l.assigned_to,
                    'created', to_char(l.created_at at time zone tz, 'YYYY-MM-DD'),
                    'last_contacted', to_char(l.last_contacted_at at time zone tz, 'YYYY-MM-DD HH24:MI'),
                    'next_follow_up', to_char(l.next_follow_up_at at time zone tz, 'YYYY-MM-DD HH24:MI'),
                    'call_attempts', l.call_attempts, 'admitted', l.admitted_at is not null and l.cancelled_at is null,
                    'not_now', l.lost_at is not null, 'fee_due', l.fee_due,
                    'notes', (select coalesce(jsonb_agg(jsonb_build_object('at', to_char(c.called_at at time zone tz, 'YYYY-MM-DD'),
                                                                          'outcome', c.outcome, 'note', left(public.ai_mask(c.notes), 300))
                                                       order by c.called_at desc), '[]')
                              from (select * from public.call_logs c where c.lead_id = l.id and c.deleted_at is null
                                    order by c.called_at desc limit 5) c),
                    'read', (select coalesce(jsonb_agg(jsonb_build_object('promise_on', n.promise_on, 'promise', n.promise_text,
                                                                         'objections', n.objections, 'interest', n.interest)
                                                      order by n.note_at desc), '[]')
                             from (select * from public.note_insights n where n.lead_id = l.id and n.status = 'done'
                                   order by n.note_at desc limit 3) n))), '[]')
                from (select * from public.leads l where l.institution_id = p_institution_id and l.deleted_at is null and length(q) >= 2
                        and (l.name ilike '%' || q || '%' or l.student_ref = q)
                        and (l.assigned_to = any (people) or private.is_admin_member(p_institution_id, p_viewer))
                      order by l.updated_at desc limit 5) l);
    when 'pipeline' then
        return jsonb_build_object('by_stage', (select coalesce(jsonb_object_agg(coalesce(s.name, '—'), x.n), '{}') from (
                    select l.stage_id, count(*) as n from public.leads l where l.institution_id = p_institution_id
                    and private.sup_open_lead(l) and (l.assigned_to = any (people) or private.is_admin_member(p_institution_id, p_viewer))
                    group by l.stage_id) x left join public.pipeline_stages s on s.id = x.stage_id),
            'by_course', (select coalesce(jsonb_object_agg(coalesce(c.name, '—'), x.n), '{}') from (
                    select l.pipeline_course_id, count(*) as n from public.leads l where l.institution_id = p_institution_id
                    and private.sup_open_lead(l) and (l.assigned_to = any (people) or private.is_admin_member(p_institution_id, p_viewer))
                    group by l.pipeline_course_id) x left join public.courses c on c.id = x.pipeline_course_id));
    when 'forecast' then
        return jsonb_build_object('month', m, 'days_left', greatest((m + interval '1 month')::date - today, 0),
            'courses', (select coalesce(jsonb_agg(jsonb_build_object('course', c.name, 'target', t.target,
                            'admitted', (select count(*) from public.leads l where l.institution_id = p_institution_id and l.cancelled_at is null
                                         and l.admitted_at >= m_from and coalesce(l.admitted_course_id, l.pipeline_course_id) = c.id))), '[]')
                        from public.courses c left join public.admission_targets t on t.institution_id = p_institution_id
                             and t.month = m and t.course_id = c.id
                        where c.institution_id = p_institution_id and coalesce(c.is_active, true)));
    when 'objections' then
        return jsonb_build_object('counts', (select coalesce(jsonb_object_agg(k, n), '{}') from (
                    select k, count(*) as n from public.note_insights ni, unnest(ni.objections) k
                    where ni.institution_id = p_institution_id and ni.note_at > now() - interval '30 days' and ni.user_id = any (people)
                    group by k) o),
            'playbook', coalesce(private.setting(p_institution_id, 'supervisor_playbook') -> 'items', '[]'));
    when 'not_now' then
        return (select coalesce(jsonb_object_agg(coalesce(r.name, '—'), x.n), '{}') from (
                    select l.lost_reason_id, count(*) as n from public.leads l where l.institution_id = p_institution_id
                    and l.lost_at > now() - interval '30 days' and (l.lost_by = any (people) or l.assigned_to = any (people))
                    group by l.lost_reason_id) x left join public.lost_reasons r on r.id = x.lost_reason_id);
    when 'fees' then
        return jsonb_build_object(
            'collected_30_days', (select coalesce(sum(case when p.kind = 'refund' then -p.amount else p.amount end), 0) from public.fee_payments p where p.institution_id = p_institution_id
                                  and p.voided_at is null and p.paid_at > now() - interval '30 days'),
            'due_total', (select coalesce(sum(l.fee_due), 0) from public.leads l where l.institution_id = p_institution_id
                          and l.admitted_at is not null and l.cancelled_at is null and l.deleted_at is null),
            'students_with_due', (select count(*) from public.leads l where l.institution_id = p_institution_id and l.fee_due > 0
                                  and l.admitted_at is not null and l.cancelled_at is null and l.deleted_at is null));
    when 'bank' then
        return (select jsonb_build_object('waiting', count(*) filter (where b.status = 'available'), 'total', count(*),
                                          'pulled_30_days', count(*) filter (where b.last_pulled_at > now() - interval '30 days'))
                from public.lead_bank b where b.institution_id = p_institution_id);
    when 'findings' then
        return (select coalesce(jsonb_agg(jsonb_build_object('rule', f.rule, 'severity', f.severity,
                    'person', private.sup_first_name(f.user_id), 'person_id', f.user_id, 'lead_id', f.lead_id, 'info', f.info)), '[]')
                from (select * from public.supervisor_findings f where f.institution_id = p_institution_id and f.status = 'open'
                      and (f.user_id is null or f.user_id = any (people))
                      order by array_position(array['urgent', 'today', 'improve'], f.severity), f.created_at desc limit 25) f);
    when 'reports' then
        return (select coalesce(jsonb_agg(jsonb_build_object('kind', r.kind, 'period', r.period, 'data', r.data)), '[]')
                from (select * from public.supervisor_reports r where r.institution_id = p_institution_id and r.kind in ('daily', 'weekly')
                      and r.reader is null order by r.created_at desc limit 3) r);
    when 'activity' then
        return (select coalesce(jsonb_agg(jsonb_build_object('day', d, 'calls', (select count(*) from public.call_logs c
                    where c.institution_id = p_institution_id and c.deleted_at is null and c.user_id = any (people)
                      and (c.called_at at time zone tz)::date = d),
                    'admitted', (select count(*) from public.leads l where l.institution_id = p_institution_id and l.cancelled_at is null
                      and (l.admitted_at at time zone tz)::date = d)) order by d), '[]')
                from generate_series(today - 6, today, interval '1 day') g(d0), lateral (select g.d0::date as d) x);
    else
        return null;
    end case;
end
$function$;

CREATE OR REPLACE FUNCTION public.supervisor_targets(p_month date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inst uuid := private.sup_require();
    m date := date_trunc('month', coalesce(p_month, (now() at time zone private.inst_tz(inst))::date))::date;
begin
    if not public.sup_is_manager() then
        raise exception 'Only Team Leads and admins see the targets.' using errcode = '42501';
    end if;
    return jsonb_build_object('month', m, 'can_edit', public.sup_is_admin(),
        'courses', (select coalesce(jsonb_agg(jsonb_build_object('course_id', c.id, 'name', c.name, 'target', t.target)
                                              order by c.name), '[]')
                    from public.courses c
                    left join public.admission_targets t on t.institution_id = inst and t.month = m and t.course_id = c.id
                    where c.institution_id = inst and coalesce(c.is_active, true)));
end
$function$;

CREATE OR REPLACE FUNCTION public.mark_invitation_sent(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    inv public.invitations;
begin
    if not public.can_write() or not public.has_permission('members.invite') then
        raise exception 'You don''t have permission to manage invites.' using errcode = '42501';
    end if;
    select * into inv from public.invitations
    where id = p_id and institution_id = public.current_institution_id() and status = 'pending'
    for update;
    if not found then
        raise exception 'This invite is no longer pending.' using errcode = '22023';
    end if;
    if inv.last_sent_at > now() - interval '60 seconds' then
        return jsonb_build_object('sent', false,
            'wait_seconds', ceil(extract(epoch from inv.last_sent_at + interval '60 seconds' - now()))::int);
    end if;
    if (inv.last_sent_at at time zone private.inst_tz(inv.institution_id))::date = (now() at time zone private.inst_tz(inv.institution_id))::date and inv.send_count >= 5 then
        raise exception 'This invite was sent 5 times today. Try again tomorrow.' using errcode = '54000';
    end if;
    update public.invitations
    set send_count = case when (last_sent_at at time zone private.inst_tz(institution_id))::date = (now() at time zone private.inst_tz(institution_id))::date then send_count + 1 else 1 end,
        last_sent_at = now()
    where id = p_id;
    return jsonb_build_object('sent', true);
end
$function$;

CREATE OR REPLACE FUNCTION public.platform_dashboard(p_days integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    since timestamptz := now() - make_interval(days => least(greatest(coalesce(p_days, 30), 1), 366));
    cron_failures jsonb := '[]';
begin
    if not public.has_platform_permission('platform.institutions.read') then
        raise exception 'You don''t have permission.' using errcode = '42501';
    end if;
    if to_regclass('cron.job_run_details') is not null then
        execute $q$select coalesce(jsonb_agg(jsonb_build_object('job', j.jobname, 'failures', x.n) order by x.n desc), '[]')
                  from (select jobid, count(*) as n from cron.job_run_details
                        where status = 'failed' and start_time > now() - interval '24 hours' group by jobid) x
                  join cron.job j on j.jobid = x.jobid$q$ into cron_failures;
    end if;
    return jsonb_build_object(
        'days', extract(day from now() - since)::int,
        'institutions', (select jsonb_build_object(
                'total', count(*) filter (where status <> 'deleted'),
                'by_status', coalesce(jsonb_object_agg(status, n) filter (where status is not null), '{}'),
                'new', sum(new_n),
                'trials_ending', sum(ending_n))
            from (select status, count(*) as n, count(*) filter (where created_at >= since) as new_n,
                         count(*) filter (where status = 'trial' and trial_ends_at between now() and now() + interval '7 days') as ending_n
                  from public.institutions where not is_practice group by status) s),
        'revenue', (select jsonb_build_object(
                'mrr', coalesce(round(sum(case when s.period = 'yearly' then coalesce(v.price_yearly_bdt, 0) / 12
                                               else coalesce(v.price_monthly_bdt, 0) end)), 0),
                'paying', count(*))
            from public.subscriptions s join public.plan_versions v on v.id = s.plan_version_id
            join public.institutions i on i.id = s.institution_id
            where i.status in ('active', 'past_due', 'grace') and not i.is_practice),
        'usage', jsonb_build_object(
            'dau', (select count(distinct user_id) from public.app_sessions where last_seen_at > now() - interval '1 day'),
            'wau', (select count(distinct user_id) from public.app_sessions where last_seen_at > now() - interval '7 days'),
            'mau', (select count(distinct user_id) from public.app_sessions where last_seen_at > now() - interval '30 days'),
            'leads', (select count(*) from public.leads l where l.created_at >= since and not l.is_demo),
            'admissions', (select count(*) from public.leads l where l.admitted_at >= since and not l.is_demo),
            'sms', (select count(*) from public.message_ledger m where m.channel = 'sms' and m.status = 'sent' and m.created_at >= since),
            'ai_runs', (select coalesce(sum(runs), 0) from public.ai_usage_daily where day >= since::date),
            'ai_cost_usd', (select coalesce(round(sum(cost_usd), 2), 0) from public.ai_usage_daily where day >= since::date)),
        'health', jsonb_build_object(
            'cron_failures', cron_failures,
            -- jobs that went on without one institution (D396)
            'tick_errors', (select coalesce(jsonb_agg(jsonb_build_object('job', x.tick, 'id', x.tenant_id, 'name', i.name, 'n', x.times)
                    order by x.last_at desc), '[]')
                from (select * from private.tick_errors where last_at > now() - interval '24 hours' order by last_at desc limit 20) x
                left join public.institutions i on i.id = x.tenant_id),
            'open_crashes', (select count(*) from public.crash_reports where status = 'open'),
            'open_topics', (select count(*) from public.feedback where status in ('new', 'seen', 'working')),
            'dead_webhooks_24h', (select count(*) from public.webhook_deliveries where status = 'dead' and done_at > now() - interval '24 hours'),
            'sms_failed', (select count(*) from public.message_ledger m where m.channel = 'sms' and m.status = 'failed' and m.created_at >= since),
            -- whose they are, the most first
            'dead_webhooks_of', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'n', x.n) order by x.n desc, x.name), '[]')
                from (select i.id, i.name, count(*) as n from public.webhook_deliveries w join public.institutions i on i.id = w.institution_id
                      where w.status = 'dead' and w.done_at > now() - interval '24 hours'
                      group by i.id, i.name order by n desc, i.name limit 5) x),
            'sms_failed_of', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'n', x.n) order by x.n desc, x.name), '[]')
                from (select i.id, i.name, count(*) as n from public.message_ledger m join public.institutions i on i.id = m.institution_id
                      where m.channel = 'sms' and m.status = 'failed' and m.created_at >= since
                      group by i.id, i.name order by n desc, i.name limit 5) x),
            'credits_low', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'kind', x.kind, 'left', x.balance)
                    order by x.balance, x.name, x.kind), '[]') from private.credits_low() x)),
        'daily', (select coalesce(jsonb_agg(jsonb_build_object('day', d::date, 'institutions',
                    (select count(*) from public.institutions i where not i.is_practice and i.created_at >= d and i.created_at < d + interval '1 day'),
                    'leads', (select count(*) from public.leads l where not l.is_demo and l.created_at >= d and l.created_at < d + interval '1 day'))
                  order by d), '[]')
            from generate_series(date_trunc('day', since at time zone 'Asia/Dhaka') at time zone 'Asia/Dhaka', now(), interval '1 day') d)
    );
end
$function$;

drop function public.ai_worker_usage(uuid, text, text, text, bigint, bigint, bigint, bigint);
CREATE OR REPLACE FUNCTION public.ai_worker_usage(p_institution_id uuid, p_feature text, p_provider text, p_model text, p_in bigint, p_out bigint, p_cache_read bigint DEFAULT 0, p_cache_write bigint DEFAULT 0, p_failed boolean DEFAULT false)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    v_day date := (select (now() at time zone time_zone)::date from public.institutions where id = p_institution_id);
begin
    insert into public.ai_usage_daily (institution_id, day, feature, provider, model, runs, tokens_in, tokens_out, cache_read, cache_write, cost_usd)
    values (p_institution_id, v_day, p_feature, p_provider, p_model, case when p_failed then 0 else 1 end, coalesce(p_in, 0), coalesce(p_out, 0),
            coalesce(p_cache_read, 0), coalesce(p_cache_write, 0),
            private.ai_model_cost(p_provider, p_model, p_in, p_out, p_cache_read, p_cache_write))
    on conflict (institution_id, day, feature, provider, model) do update set
        runs = public.ai_usage_daily.runs + excluded.runs,
        tokens_in = public.ai_usage_daily.tokens_in + excluded.tokens_in,
        tokens_out = public.ai_usage_daily.tokens_out + excluded.tokens_out,
        cache_read = public.ai_usage_daily.cache_read + excluded.cache_read,
        cache_write = public.ai_usage_daily.cache_write + excluded.cache_write,
        cost_usd = public.ai_usage_daily.cost_usd + excluded.cost_usd;
    -- an answer that was cut short or refused: its tokens were paid for, but it is no answer (D396)
    if p_failed then
        return;
    end if;
    update public.ai_provider_status set last_ok_at = now(),
        last_problem = case when last_problem in ('busy', 'quota', 'error') then null else last_problem end
    where institution_id = p_institution_id and provider = p_provider;
    -- the platform's key: one credit per answer (D321)
    if private.ai_platform_on(p_institution_id) then
        perform private.credit_spend(p_institution_id, 'ai', 1, 'ai:' || p_feature || ':' || v_day);
    end if;
end
$function$;
revoke all on function public.ai_worker_usage(uuid, text, text, text, bigint, bigint, bigint, bigint, boolean) from public, anon, authenticated;
grant execute on function public.ai_worker_usage(uuid, text, text, text, bigint, bigint, bigint, bigint, boolean) to service_role;

