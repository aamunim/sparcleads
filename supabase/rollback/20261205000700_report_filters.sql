-- Rollback for 20261205000700_report_filters.sql
create or replace function public.compare_report(p jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text;
    money boolean := public.compare_money();
    a0 date;
    a1 date;
    b0 date;
    b1 date;
    ta0 timestamptz;
    ta1 timestamptz;
    tb0 timestamptz;
    tb1 timestamptz;
    known jsonb := private.compare_metrics();
    metrics text[];
    lower_ones text[];
    asked integer;
    n integer;
    res jsonb;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if not public.can_compare() then
        raise exception 'You may not compare people. (Settings → Roles → Compare people and periods)' using errcode = '42501';
    end if;
    begin
        a0 := (p -> 'a' ->> 'from')::date;
        a1 := (p -> 'a' ->> 'to')::date;
        b0 := (p -> 'b' ->> 'from')::date;
        b1 := (p -> 'b' ->> 'to')::date;
    exception when others then
        raise exception 'Choose both periods.' using errcode = '22023';
    end;
    perform private.check_period(a0, a1);
    perform private.check_period(b0, b1);
    select array_agg(m order by o) into metrics
    from (select distinct on (m) m, o from jsonb_array_elements_text(coalesce(p -> 'metrics', '[]')) with ordinality x(m, o)
          where known ? m and (money or not coalesce((known -> m ->> 'money')::boolean, false)) order by m, o) z;
    if metrics is null then
        raise exception 'Pick at least one activity.' using errcode = '22023';
    end if;
    if array_length(metrics, 1) > 20 then
        raise exception 'Pick up to 20 activities.' using errcode = '22023';
    end if;
    lower_ones := array(select k from jsonb_each(known) e(k, v) where coalesce((v ->> 'lower')::boolean, false));
    tz := private.inst_tz(inst);
    ta0 := a0::timestamp at time zone tz;
    ta1 := (a1 + 1)::timestamp at time zone tz;
    tb0 := b0::timestamp at time zone tz;
    tb1 := (b1 + 1)::timestamp at time zone tz;

    select count(distinct x.user_id), count(distinct x.user_id) filter (where public.compare_can(x.user_id))
    into asked, n from private.compare_sel(inst, p) x;
    if n = 0 then
        raise exception 'Pick at least one person you may see.' using errcode = '22023';
    end if;
    if n > 200 then
        raise exception 'Up to 200 people in one report.' using errcode = '22023';
    end if;

    with sel as (
        select x.* from private.compare_sel(inst, p) x where public.compare_can(x.user_id)
    ), wins as (
        select distinct user_id, vf, vt from sel
        union
        select distinct user_id, null::timestamptz, null::timestamptz from sel
    ), nums as (
        select u.user_id, u.vf, u.vt,
            case when greatest(ta0, coalesce(u.vf, ta0)) < least(ta1, coalesce(u.vt, ta1))
                then private.compare_numbers(inst, u.user_id, greatest(ta0, coalesce(u.vf, ta0)), least(ta1, coalesce(u.vt, ta1)), tz)
                else '{}' end as a,
            case when greatest(tb0, coalesce(u.vf, tb0)) < least(tb1, coalesce(u.vt, tb1))
                then private.compare_numbers(inst, u.user_id, greatest(tb0, coalesce(u.vf, tb0)), least(tb1, coalesce(u.vt, tb1)), tz)
                else '{}' end as b
        from wins u
    ), sums as (
        select s.rid, min(s.kind) as kind, min(coalesce(s.gname, pr.full_name, '—')) as name, min(s.ord) as ord,
            count(distinct s.user_id)::int as members, min(s.user_id::text) filter (where s.kind = 'person') as user_id,
            (select jsonb_object_agg(e.key, e.total) from (select k.key, sum(k.value::numeric) as total
                from sel s2 join nums n2 on n2.user_id = s2.user_id and n2.vf is not distinct from s2.vf
                    and n2.vt is not distinct from s2.vt, jsonb_each_text(n2.a) k
                where s2.rid = s.rid group by k.key) e) as sa,
            (select jsonb_object_agg(e.key, e.total) from (select k.key, sum(k.value::numeric) as total
                from sel s2 join nums n2 on n2.user_id = s2.user_id and n2.vf is not distinct from s2.vf
                    and n2.vt is not distinct from s2.vt, jsonb_each_text(n2.b) k
                where s2.rid = s.rid group by k.key) e) as sb
        from sel s left join public.profiles pr on pr.id = s.user_id
        group by s.rid
    ), rows as (
        select rid, kind, name, ord, members, user_id, private.compare_pick(sa, metrics) as a, private.compare_pick(sb, metrics) as b
        from sums
    ), ranks as (
        select r.rid, m,
            rank() over (partition by m order by (case when m = any (lower_ones) then -1 else 1 end) * (r.a ->> m)::numeric desc nulls last) as ra,
            rank() over (partition by m order by (case when m = any (lower_ones) then -1 else 1 end) * (r.b ->> m)::numeric desc nulls last) as rb
        from rows r, unnest(metrics) m
        where r.kind = 'person'
    ), overall as (
        select rid, rank() over (order by avg(ra)) as oa, rank() over (order by avg(rb)) as ob
        from ranks group by rid
    ), total as (
        select (select jsonb_object_agg(e.key, e.total) from (select k.key, sum(k.value::numeric) as total
                    from nums, jsonb_each_text(nums.a) k where nums.vf is null and nums.vt is null group by k.key) e) as sa,
               (select jsonb_object_agg(e.key, e.total) from (select k.key, sum(k.value::numeric) as total
                    from nums, jsonb_each_text(nums.b) k where nums.vf is null and nums.vt is null group by k.key) e) as sb
    ), moved as (
        select r.name, (r.a ->> metrics[1])::numeric as va, (r.b ->> metrics[1])::numeric as vb
        from rows r where r.kind = 'person' and coalesce((r.b ->> metrics[1])::numeric, 0) <> 0 and (r.a ->> metrics[1]) is not null
    )
    select jsonb_build_object(
        'metrics', to_jsonb(metrics),
        'lower', to_jsonb(array(select m from unnest(metrics) m where m = any (lower_ones))),
        'money', money,
        'a', jsonb_build_object('from', a0, 'to', a1, 'days', a1 - a0 + 1, 'work_days', private.working_days(inst, a0, a1)),
        'b', jsonb_build_object('from', b0, 'to', b1, 'days', b1 - b0 + 1, 'work_days', private.working_days(inst, b0, b1)),
        'people_count', n,
        'hidden', asked - n,
        'rows', coalesce((select jsonb_agg(jsonb_build_object('id', r.rid, 'kind', r.kind, 'name', r.name, 'user_id', r.user_id,
                    'members', r.members, 'a', r.a, 'b', r.b,
                    'avg_a', case when r.kind = 'group' then private.compare_avg(r.a, r.members) end,
                    'avg_b', case when r.kind = 'group' then private.compare_avg(r.b, r.members) end,
                    'rank_a', (select jsonb_object_agg(k.m, k.ra) from ranks k where k.rid = r.rid),
                    'rank_b', (select jsonb_object_agg(k.m, k.rb) from ranks k where k.rid = r.rid),
                    'overall_a', (select o.oa from overall o where o.rid = r.rid),
                    'overall_b', (select o.ob from overall o where o.rid = r.rid)) order by r.ord) from rows r), '[]'),
        'total', jsonb_build_object('a', (select private.compare_pick(sa, metrics) from total),
                                    'b', (select private.compare_pick(sb, metrics) from total)),
        'up', coalesce((select jsonb_agg(x) from (select jsonb_build_object('name', name, 'pct', round((va - vb) * 100 / abs(vb))) as x
                from moved where va > vb order by (va - vb) / abs(vb) desc, name limit 3) z), '[]'),
        'down', coalesce((select jsonb_agg(x) from (select jsonb_build_object('name', name, 'pct', round((va - vb) * 100 / abs(vb))) as x
                from moved where va < vb order by (va - vb) / abs(vb), name limit 3) z), '[]'))
    into res;
    return res;
end
$$;

drop function if exists public.compare_drilldown(uuid, text, date, date, integer, jsonb);
create or replace function public.compare_drilldown(p_user uuid, p_metric text, p_from date, p_to date, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := private.inst_tz(public.current_institution_id());
    t0 timestamptz;
    t1 timestamptz;
    lim integer := 100;
    res jsonb;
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
        where public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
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
$$;
revoke all on function public.compare_drilldown(uuid, text, date, date, integer) from public, anon;
grant execute on function public.compare_drilldown(uuid, text, date, date, integer) to authenticated;
drop function if exists private.compare_numbers_f(uuid, uuid, timestamptz, timestamptz, text, jsonb),
    private.lead_matches(public.leads, jsonb), private.report_filters(uuid, jsonb);
