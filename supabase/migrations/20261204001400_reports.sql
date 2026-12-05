-- 4-B: Home numbers and Reports (§4.2 5.1, 5.3–5.5). The report functions run as the caller
-- (security invoker), so every count follows the person's own lead visibility. D165–D166.

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('reports',
     '{"type": "object", "additionalProperties": false, "properties": {
        "who": {"enum": ["everyone", "roles", "people"]},
        "roles": {"type": "array", "items": {"type": "string"}, "maxItems": 50},
        "people": {"type": "array", "items": {"type": "string"}, "maxItems": 500},
        "home_card": {"type": "boolean"},
        "parts": {"type": "object", "additionalProperties": {"type": "boolean"}},
        "weekly": {"type": "boolean"}}}',
     '{"who": "everyone", "roles": [], "people": [], "home_card": true, "parts": {}, "weekly": true}',
     'Reports: who can see them, the Home card and the parts shown (§4.2 5.4).', 'settings.manage');

-- Admins always; otherwise the "who" rule (§4.2 5.4).
create or replace function public.can_see_reports()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    with cfg as (select coalesce(private.setting(public.current_institution_id(), 'reports'), '{}') as v)
    select coalesce(public.is_active_member() and (
        public.has_permission('settings.manage')
        or (select coalesce(v ->> 'who', 'everyone') = 'everyone' from cfg)
        or (select v ->> 'who' = 'roles' and coalesce(v -> 'roles', '[]') ? public.current_role_key() from cfg)
        or (select v ->> 'who' = 'people' and coalesce(v -> 'people', '[]') ? auth.uid()::text from cfg)), false)
$$;

-- Whether the caller sees the whole team's numbers (TodayStats caption, Reports "Person" filter).
create or replace function public.reports_team_view()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(public.has_permission('settings.manage') or public.has_permission('leads.view_all')
        or public.has_permission('reports.view_all') or public.has_permission('leads.view_team'), false)
$$;

create or replace function public.reports_cfg()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'can_see', public.can_see_reports(),
        'team', public.reports_team_view(),
        'money', public.has_permission('settings.manage') or public.has_permission('payments.manage'),
        'home_card', coalesce((private.setting(public.current_institution_id(), 'reports') ->> 'home_card')::boolean, true),
        'parts', coalesce(private.setting(public.current_institution_id(), 'reports') -> 'parts', '{}'))
$$;

-- TodayStats (§4.2 5.1): one call for the Home tiles. "You" unless the caller sees the team.
create or replace function public.home_summary()
returns jsonb
language plpgsql
stable
security invoker
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text;
    t0 timestamptz;
    t1 timestamptz;
    team boolean := public.reports_team_view();
    me uuid := auth.uid();
    money boolean := public.has_permission('settings.manage') or public.has_permission('payments.manage');
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    tz := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    t0 := (now() at time zone tz)::date::timestamp at time zone tz;
    t1 := t0 + interval '1 day';
    return (
        with c as (
            select * from public.call_logs
            where institution_id = inst and called_at >= t0 and called_at < t1 and channel = 'phone' and outcome <> 'message'
              and (team or user_id = me)
        )
        select jsonb_build_object(
            'scope', case when team then 'team' else 'you' end,
            'calls', (select count(*) from c),
            'answered', (select count(*) from c where outcome = 'connected'),
            'talk_sec', coalesce((select sum(duration_sec) from c where outcome = 'connected'), 0),
            'leads_today', (select count(*) from public.leads l where l.institution_id = inst and l.created_at >= t0
                and l.created_at < t1 and l.deleted_at is null and l.merged_into is null and (team or l.assigned_to = me or l.created_by = me)),
            'admitted_today', (select count(*) from public.leads l where l.institution_id = inst and l.admitted_at >= t0
                and l.admitted_at < t1 and l.cancelled_at is null and l.deleted_at is null and (team or l.admitted_by = me or l.assigned_to = me)),
            'visits_today', (select count(*) from public.lead_visits v where v.institution_id = inst and v.planned_at >= t0
                and v.planned_at < t1 and v.status in ('planned', 'visited', 'missed')
                and (team or exists (select 1 from public.leads l where l.id = v.lead_id and l.assigned_to = me))),
            'taken_today', case when money then coalesce((select sum(case when f.kind = 'refund' then -f.amount else f.amount end)
                from public.fee_payments f where f.institution_id = inst and f.paid_at >= t0 and f.paid_at < t1
                  and f.voided_at is null), 0) end)
    );
end
$$;

-- The Reports screen (§4.2 5.3): summary, pipeline, visits, sources, team, added by and Not Now.
-- p_user filters by the person the lead is assigned to; p_course by the course on the lead.
create or replace function public.lead_report(p_from date, p_to date, p_user uuid default null, p_course uuid default null)
returns jsonb
language plpgsql
stable
security invoker
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text;
    t0 timestamptz;
    t1 timestamptz;
    days integer;
    team boolean := public.reports_team_view();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if not public.can_see_reports() then
        raise exception 'Reports are not open to you. Ask an admin (Settings → Reports).' using errcode = '42501';
    end if;
    if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 366 then
        raise exception 'Choose dates up to a year apart.' using errcode = '22023';
    end if;
    tz := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    t0 := p_from::timestamp at time zone tz;
    t1 := (p_to + 1)::timestamp at time zone tz;
    days := p_to - p_from + 1;
    return (
        with v as (
            -- every lead the caller may see, with the filters
            select l.*, st.kind as stage_kind
            from public.leads l join public.pipeline_stages st on st.id = l.stage_id
            where l.institution_id = inst and l.deleted_at is null and l.merged_into is null
              and (p_user is null or l.assigned_to = p_user)
              and (p_course is null or p_course = any (l.course_ids) or l.admitted_course_id = p_course)
        ), p as (
            select * from v where created_at >= t0 and created_at < t1
        ), adm as (
            select * from v where admitted_at >= t0 and admitted_at < t1 and cancelled_at is null
        ), c as (
            select k.* from public.call_logs k
            where k.institution_id = inst and k.called_at >= t0 and k.called_at < t1 and k.channel = 'phone'
              and k.outcome <> 'message' and (p_user is null or k.user_id = p_user)
              and (p_course is null or exists (select 1 from v where v.id = k.lead_id))
        ), vis as (
            select p.id, p.admitted_at,
                bool_or(x.status = 'visited') as visited,
                bool_or(x.status = 'missed') as missed,
                bool_or(x.status = 'planned') as planned
            from p join public.lead_visits x on x.lead_id = p.id
            group by p.id, p.admitted_at
        )
        select jsonb_build_object(
            'from', p_from, 'to', p_to, 'team_view', team,
            'summary', jsonb_build_object(
                'new', (select count(*) from p),
                'contacted', (select count(*) from p where last_contacted_at is not null),
                'admitted', (select count(*) from adm),
                'cohort_admitted', (select count(*) from p where admitted_at is not null and cancelled_at is null),
                'not_now', (select count(*) from p where stage_kind = 'lost'),
                'days_to_admit', (select round(avg(extract(epoch from admitted_at - created_at) / 86400)::numeric, 1) from adm),
                'calls', (select count(*) from c),
                'connected', (select count(*) from c where outcome = 'connected'),
                'talk_sec', coalesce((select sum(duration_sec) from c where outcome = 'connected'), 0),
                'avg_call', coalesce((select round(avg(duration_sec)) from c where outcome = 'connected'), 0),
                'days', days),
            'pipeline', coalesce((select jsonb_agg(jsonb_build_object('stage_id', s.id, 'name', s.name, 'name_bn', s.name_bn,
                    'kind', s.kind, 'color', s.color,
                    'all', (select count(*) from v where v.stage_id = s.id),
                    'period', (select count(*) from p where p.stage_id = s.id)) order by s.sort_order)
                from public.pipeline_stages s where s.institution_id = inst and (s.is_active
                    or exists (select 1 from v where v.stage_id = s.id))), '[]'),
            'visits', jsonb_build_object(
                'visited', (select count(*) from vis where visited),
                'missed', (select count(*) from vis where missed and not visited),
                'planned', (select count(*) from vis where planned and not visited and not missed),
                'visited_admitted', (select count(*) from vis where visited and admitted_at is not null),
                'not_visited', (select count(*) from p where not exists (select 1 from vis where vis.id = p.id and vis.visited)),
                'not_visited_admitted', (select count(*) from p where admitted_at is not null
                    and not exists (select 1 from vis where vis.id = p.id and vis.visited))),
            'sources', coalesce((select jsonb_agg(jsonb_build_object('name', coalesce(src.name, 'No source'), 'name_bn', src.name_bn,
                    'leads', n, 'admitted', a) order by n desc)
                from (select source_id, count(*) as n, count(*) filter (where admitted_at is not null and cancelled_at is null) as a
                      from p group by source_id) g
                left join public.lead_sources src on src.id = g.source_id), '[]'),
            'campaigns', coalesce((select jsonb_agg(jsonb_build_object('name', cm.name, 'leads', n, 'admitted', a) order by n desc)
                from (select campaign_id, count(*) as n, count(*) filter (where admitted_at is not null and cancelled_at is null) as a
                      from p where campaign_id is not null group by campaign_id) g
                join public.campaigns cm on cm.id = g.campaign_id), '[]'),
            'team', case when team then coalesce((select jsonb_agg(jsonb_build_object('user_id', u.uid,
                    'name', coalesce(pr.full_name, '—'),
                    'given', (select count(*) from p where p.assigned_to = u.uid),
                    'calls', (select count(*) from c where c.user_id = u.uid),
                    'connected', (select count(*) from c where c.user_id = u.uid and c.outcome = 'connected'),
                    'talk_sec', coalesce((select sum(duration_sec) from c where c.user_id = u.uid and c.outcome = 'connected'), 0),
                    'admitted', (select count(*) from adm where adm.assigned_to = u.uid),
                    'overdue', (select count(*) from v where v.assigned_to = u.uid and v.stage_kind = 'open'
                        and v.next_follow_up_at < now())) order by pr.full_name)
                from (select assigned_to as uid from v where assigned_to is not null
                      union select user_id from c) u
                left join public.profiles pr on pr.id = u.uid), '[]') end,
            'added_by', coalesce((select jsonb_agg(jsonb_build_object('name', coalesce(pr.full_name, 'Web form'), 'leads', n,
                    'imported', i) order by n desc)
                from (select created_by, count(*) as n, count(*) filter (where import_batch_id is not null) as i
                      from p group by created_by) g
                left join public.profiles pr on pr.id = g.created_by), '[]'),
            'lost_reasons', coalesce((select jsonb_agg(jsonb_build_object('name', coalesce(r.name, 'No reason'), 'name_bn', r.name_bn,
                    'count', n) order by n desc)
                from (select lost_reason_id, count(*) as n from v where stage_kind = 'lost' and lost_at >= t0 and lost_at < t1
                      group by lost_reason_id) g
                left join public.lost_reasons r on r.id = g.lost_reason_id), '[]'),
            'lost_from', coalesce((select jsonb_agg(jsonb_build_object('name', coalesce(fs.name, '—'), 'name_bn', fs.name_bn,
                    'count', n) order by n desc)
                from (select h.from_stage_id, count(*) as n
                      from public.lead_stage_history h
                      join public.pipeline_stages ts on ts.id = h.to_stage_id and ts.kind = 'lost'
                      where h.institution_id = inst and h.changed_at >= t0 and h.changed_at < t1
                        and exists (select 1 from v where v.id = h.lead_id)
                      group by h.from_stage_id) g
                left join public.pipeline_stages fs on fs.id = g.from_stage_id), '[]'))
    );
end
$$;

-- Best time to call (§4.2 5.3 card 11): answer rate by weekday × hour, from calls made in the app.
create or replace function public.call_heatmap(p_from date, p_to date, p_user uuid default null)
returns jsonb
language plpgsql
stable
security invoker
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if not public.can_see_reports() then
        raise exception 'Reports are not open to you. Ask an admin (Settings → Reports).' using errcode = '42501';
    end if;
    if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 366 then
        raise exception 'Choose dates up to a year apart.' using errcode = '22023';
    end if;
    tz := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    return coalesce((
        select jsonb_agg(jsonb_build_object('dow', dow, 'hour', hr, 'calls', n, 'connected', ok) order by dow, hr)
        from (
            select extract(dow from called_at at time zone tz)::int as dow, extract(hour from called_at at time zone tz)::int as hr,
                count(*) as n, count(*) filter (where outcome = 'connected') as ok
            from public.call_logs
            where institution_id = inst and channel = 'phone' and outcome <> 'message' and direction = 'outgoing'
              and called_at >= p_from::timestamp at time zone tz and called_at < (p_to + 1)::timestamp at time zone tz
              and (p_user is null or user_id = p_user)
            group by 1, 2
        ) g), '[]');
end
$$;

-- Reports → Overview (§4.2 5.5, mockup review 2): day by day for the period, with totals for the
-- period and the equal period before. Fees only for people who may see money.
create or replace function public.dashboard_trend(p_from date, p_to date, p_user uuid default null)
returns jsonb
language plpgsql
stable
security invoker
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text;
    len integer;
    b0 date;
    money boolean := public.has_permission('settings.manage') or public.has_permission('payments.manage');
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if not public.can_see_reports() then
        raise exception 'Reports are not open to you. Ask an admin (Settings → Reports).' using errcode = '42501';
    end if;
    if p_from is null or p_to is null or p_to < p_from or p_to - p_from >= 200 then
        raise exception 'Choose up to 200 days.' using errcode = '22023';
    end if;
    tz := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    len := p_to - p_from + 1;
    b0 := p_from - len;
    return (
        with d as (
            select g::date as day from generate_series(b0, p_to, interval '1 day') g
        ), l as (
            select (created_at at time zone tz)::date as day, count(*) as n from public.leads
            where institution_id = inst and deleted_at is null and merged_into is null
              and created_at >= b0::timestamp at time zone tz and created_at < (p_to + 1)::timestamp at time zone tz
              and (p_user is null or assigned_to = p_user)
            group by 1
        ), a as (
            select (admitted_at at time zone tz)::date as day, count(*) as n from public.leads
            where institution_id = inst and deleted_at is null and cancelled_at is null
              and admitted_at >= b0::timestamp at time zone tz and admitted_at < (p_to + 1)::timestamp at time zone tz
              and (p_user is null or assigned_to = p_user)
            group by 1
        ), k as (
            select (called_at at time zone tz)::date as day, count(*) as n, count(*) filter (where outcome = 'connected') as ok
            from public.call_logs
            where institution_id = inst and channel = 'phone' and outcome <> 'message'
              and called_at >= b0::timestamp at time zone tz and called_at < (p_to + 1)::timestamp at time zone tz
              and (p_user is null or user_id = p_user)
            group by 1
        ), f as (
            select (paid_at at time zone tz)::date as day, sum(case when kind = 'refund' then -amount else amount end) as net
            from public.fee_payments
            where money and institution_id = inst and voided_at is null
              and paid_at >= b0::timestamp at time zone tz and paid_at < (p_to + 1)::timestamp at time zone tz
            group by 1
        ), x as (
            select d.day, coalesce(l.n, 0) as leads, coalesce(a.n, 0) as admitted, coalesce(k.n, 0) as calls,
                coalesce(k.ok, 0) as connected, coalesce(f.net, 0) as fees
            from d left join l using (day) left join a using (day) left join k using (day) left join f using (day)
        )
        select jsonb_build_object(
            'money', money,
            'days', coalesce((select jsonb_agg(jsonb_build_object('day', day, 'leads', leads, 'admitted', admitted, 'calls', calls,
                'connected', connected, 'fees', case when money then fees end) order by day) from x where day >= p_from), '[]'),
            'now', (select jsonb_build_object('leads', sum(leads), 'admitted', sum(admitted), 'calls', sum(calls),
                'connected', sum(connected), 'fees', case when money then sum(fees) end) from x where day >= p_from),
            'before', (select jsonb_build_object('leads', coalesce(sum(leads), 0), 'admitted', coalesce(sum(admitted), 0),
                'calls', coalesce(sum(calls), 0), 'connected', coalesce(sum(connected), 0),
                'fees', case when money then coalesce(sum(fees), 0) end) from x where day < p_from))
    );
end
$$;

revoke all on function public.can_see_reports() from public, anon;
revoke all on function public.reports_team_view() from public, anon;
revoke all on function public.reports_cfg() from public, anon;
revoke all on function public.home_summary() from public, anon;
revoke all on function public.lead_report(date, date, uuid, uuid) from public, anon;
revoke all on function public.call_heatmap(date, date, uuid) from public, anon;
revoke all on function public.dashboard_trend(date, date, uuid) from public, anon;
grant execute on function public.can_see_reports() to authenticated;
grant execute on function public.reports_team_view() to authenticated;
grant execute on function public.reports_cfg() to authenticated;
grant execute on function public.home_summary() to authenticated;
grant execute on function public.lead_report(date, date, uuid, uuid) to authenticated;
grant execute on function public.call_heatmap(date, date, uuid) to authenticated;
grant execute on function public.dashboard_trend(date, date, uuid) to authenticated;
