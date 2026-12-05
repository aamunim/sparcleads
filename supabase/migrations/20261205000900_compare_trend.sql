-- 4-G4: what the comparative report's charts need (§4.8.5 visualisations): one activity per day (or per week when a
-- period is longer than 62 days) for each person, in Period A and Period B aligned by bucket index, the total per
-- bucket, and the phone calls of these people by weekday × hour in Period A. Bars, pies and the person × day heatmap
-- are drawn from it in the app; the Report Builder draws its charts from builder_report. D195.

create or replace function public.compare_trend(p jsonb, p_metric text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text;
    known jsonb := private.compare_metrics();
    flt jsonb;
    a0 date;
    a1 date;
    b0 date;
    b1 date;
    step integer;
    res jsonb;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if not public.can_compare() then
        raise exception 'You may not compare people. (Settings → Roles → Compare people and periods)' using errcode = '42501';
    end if;
    if p_metric is null or not known ? p_metric then
        raise exception 'Pick an activity.' using errcode = '22023';
    end if;
    if coalesce((known -> p_metric ->> 'money')::boolean, false) and not public.compare_money() then
        raise exception 'You may not see money in reports.' using errcode = '42501';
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
    step := case when greatest(a1 - a0, b1 - b0) + 1 <= 62 then 1 else 7 end;
    tz := private.inst_tz(inst);
    flt := private.report_filters(inst, p -> 'filters');

    with ppl as (
        select x.user_id, min(x.ord) as o from private.compare_sel(inst, p) x
        where public.compare_can(x.user_id) group by x.user_id
    ), top as (
        select * from ppl order by o limit 20
    ), bk as (
        select 'a' as w, i, a0 + i * step as d0, least(a0 + i * step + step - 1, a1) as d1 from generate_series(0, (a1 - a0) / step) i
        union all
        select 'b', i, b0 + i * step, least(b0 + i * step + step - 1, b1) from generate_series(0, (b1 - b0) / step) i
    ), raw as (
        select t.user_id, t.o, bk.w, bk.i,
            private.compare_numbers_f(inst, t.user_id, bk.d0::timestamp at time zone tz, (bk.d1 + 1)::timestamp at time zone tz, tz, flt) as n
        from top t cross join bk
    ), tot as (
        select r.w, r.i, (select jsonb_object_agg(e.key, e.total) from (select k.key, sum(k.value::numeric) as total
                from raw r2, jsonb_each_text(r2.n) k where r2.w = r.w and r2.i = r.i group by k.key) e) as n
        from raw r group by r.w, r.i
    ), hrs as (
        select extract(isodow from c.called_at at time zone tz)::int as dow, extract(hour from c.called_at at time zone tz)::int as hour,
            count(*) as n
        from public.call_logs c join public.leads l on l.id = c.lead_id
        where c.institution_id = inst and c.user_id in (select user_id from top) and c.deleted_at is null
          and c.channel = 'phone' and c.outcome <> 'message'
          and c.called_at >= a0::timestamp at time zone tz and c.called_at < (a1 + 1)::timestamp at time zone tz
          and private.lead_matches(l, flt)
        group by 1, 2
    )
    select jsonb_build_object(
        'metric', p_metric,
        'lower', coalesce((known -> p_metric ->> 'lower')::boolean, false),
        'step', step,
        'a', jsonb_build_object('from', a0, 'to', a1,
            'buckets', (select jsonb_agg(d0 order by i) from bk where w = 'a')),
        'b', jsonb_build_object('from', b0, 'to', b1,
            'buckets', (select jsonb_agg(d0 order by i) from bk where w = 'b')),
        'people', coalesce((select jsonb_agg(jsonb_build_object('user_id', t.user_id, 'name', coalesce(pr.full_name, '—'),
                'a', (select jsonb_agg(private.compare_pick(r.n, array[p_metric]) -> p_metric order by r.i) from raw r
                      where r.user_id = t.user_id and r.w = 'a'),
                'b', (select jsonb_agg(private.compare_pick(r.n, array[p_metric]) -> p_metric order by r.i) from raw r
                      where r.user_id = t.user_id and r.w = 'b')) order by t.o)
            from top t left join public.profiles pr on pr.id = t.user_id), '[]'),
        'total', jsonb_build_object(
            'a', (select jsonb_agg(private.compare_pick(coalesce(n, '{}'), array[p_metric]) -> p_metric order by i) from tot where w = 'a'),
            'b', (select jsonb_agg(private.compare_pick(coalesce(n, '{}'), array[p_metric]) -> p_metric order by i) from tot where w = 'b')),
        'hours', coalesce((select jsonb_agg(jsonb_build_object('dow', dow, 'hour', hour, 'n', n) order by dow, hour) from hrs), '[]'),
        'more', (select count(*) from ppl) > 20)
    into res;
    return res;
end
$$;

revoke all on function public.compare_trend(jsonb, text) from public, anon;
grant execute on function public.compare_trend(jsonb, text) to authenticated;
