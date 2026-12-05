-- Rollback for 20261205000600_teams.sql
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
    ), nums as (
        select u.user_id, private.compare_numbers(inst, u.user_id, ta0, ta1, tz) as a, private.compare_numbers(inst, u.user_id, tb0, tb1, tz) as b
        from (select distinct user_id from sel) u
    ), sums as (
        select s.rid, min(s.kind) as kind, min(coalesce(s.gname, pr.full_name, '—')) as name, min(s.ord) as ord,
            count(distinct s.user_id)::int as members, min(s.user_id::text) filter (where s.kind = 'person') as user_id,
            (select jsonb_object_agg(e.key, e.total) from (select k.key, sum(k.value::numeric) as total
                from sel s2 join nums n2 using (user_id), jsonb_each_text(n2.a) k
                where s2.rid = s.rid group by k.key) e) as sa,
            (select jsonb_object_agg(e.key, e.total) from (select k.key, sum(k.value::numeric) as total
                from sel s2 join nums n2 using (user_id), jsonb_each_text(n2.b) k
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
                    from nums, jsonb_each_text(nums.a) k group by k.key) e) as sa,
               (select jsonb_object_agg(e.key, e.total) from (select k.key, sum(k.value::numeric) as total
                    from nums, jsonb_each_text(nums.b) k group by k.key) e) as sb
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

drop function if exists private.compare_avg(jsonb, integer);
drop function private.compare_sel(uuid, jsonb);
create or replace function private.compare_sel(p_institution_id uuid, p jsonb)
returns table (rid text, kind text, gname text, user_id uuid, ord integer)
language sql
stable
security definer
set search_path = ''
as $$
    select 'p:' || x.u, 'person', null::text, x.u::uuid, x.o::int
    from jsonb_array_elements_text(coalesce(p -> 'people', '[]')) with ordinality x(u, o)
    where x.u ~ '^[0-9a-fA-F-]{36}$'
    union all
    select 'g:' || g.o, 'group', left(coalesce(nullif(btrim(g.v ->> 'name'), ''), 'Group ' || g.o), 60), m.user_id, 1000 + g.o::int
    from jsonb_array_elements(coalesce(p -> 'groups', '[]')) with ordinality g(v, o)
    join public.memberships m on m.institution_id = p_institution_id and m.status = 'active'
        and (g.v ->> 'kind' = 'all'
             or (g.v ->> 'kind' = 'leader' and (g.v ->> 'leader_id') ~ '^[0-9a-fA-F-]{36}$'
                 and (m.team_lead_id = (g.v ->> 'leader_id')::uuid or m.user_id = (g.v ->> 'leader_id')::uuid)))
$$;
revoke all on function private.compare_sel(uuid, jsonb) from public, anon, authenticated;
drop function if exists public.team_archive(uuid), public.team_save(uuid, jsonb), public.teams_list(boolean);
drop table if exists public.team_members, public.teams;
