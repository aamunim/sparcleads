-- 4-E/F: the comparative report (§4.8) as the first mode of the Report Builder (§4.7): people and groups,
-- Period A and Period B, chosen activities, ranks, a summary and drill-down; saved reports. D174–D177.

-- ---------------------------------------------------------------------------
-- Permissions (§4.8.4); Owner through '*', Admin by default, Team Leaders compare their team
-- ---------------------------------------------------------------------------

insert into public.permissions (key, group_key, label_en, label_bn, owner_only, platform_only) values
    ('reports.compare', 'reports', 'Compare people and periods', 'মানুষ ও সময় তুলনা', false, false),
    ('reports.compare_all_people', 'reports', 'Compare anyone (not only my team)', 'যে কাউকে তুলনা (শুধু আমার টিম নয়)', false, false),
    ('reports.financial', 'reports', 'Money in reports', 'রিপোর্টে টাকার হিসাব', false, false),
    ('reports.share', 'reports', 'Share saved reports', 'সেভ করা রিপোর্ট শেয়ার', false, false)
on conflict (key) do nothing;

update public.roles set permissions = permissions
    || array(select p from unnest(array['reports.compare', 'reports.compare_all_people', 'reports.financial', 'reports.share']) p
             where not (p = any (permissions)))
where key = 'admin';
update public.roles set permissions = permissions
    || array(select p from unnest(array['reports.compare']) p where not (p = any (permissions)))
where key = 'team_leader' and is_system;

create or replace function private.roles_compare_default()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.key = 'admin' and new.is_system then
        new.permissions := new.permissions
            || array(select p from unnest(array['reports.compare', 'reports.compare_all_people', 'reports.financial', 'reports.share']) p
                     where not (p = any (new.permissions)));
    elsif new.key = 'team_leader' and new.is_system and not ('reports.compare' = any (new.permissions)) then
        new.permissions := new.permissions || array['reports.compare'];
    end if;
    return new;
end
$$;
create trigger roles_compare_default before insert on public.roles
    for each row execute function private.roles_compare_default();

-- ---------------------------------------------------------------------------
-- Who may compare whom
-- ---------------------------------------------------------------------------

create or replace function public.can_compare()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(public.is_active_member()
        and (public.has_permission('settings.manage') or public.has_permission('reports.compare')), false)
$$;

-- Themselves; anyone with "Compare anyone"; else whoever Team activity lets the caller see.
create or replace function public.compare_can(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(public.can_compare() and exists (select 1 from public.memberships m
            where m.institution_id = public.current_institution_id() and m.user_id = p_user and m.status = 'active')
        and (p_user = auth.uid() or public.has_permission('settings.manage')
             or public.has_permission('reports.compare_all_people') or public.can_see_activity(p_user)), false)
$$;

create or replace function public.compare_money()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(public.has_permission('settings.manage') or public.has_permission('reports.financial'), false)
$$;

-- ---------------------------------------------------------------------------
-- The activity numbers (one place; Team activity's person_numbers plus the rest)
-- ---------------------------------------------------------------------------

-- The activities the report knows. "lower" ones are better when smaller; "derived" ones are worked out from sums.
create or replace function private.compare_metrics()
returns jsonb
language sql
immutable
set search_path = ''
as $$
    select '{
        "calls": {}, "connected": {}, "talk_sec": {}, "avg_call_sec": {"derived": true},
        "wa_calls": {}, "wa_messages": {}, "leads_added": {}, "stage_moves": {}, "notes": {},
        "followups_done": {}, "visits_done": {}, "admitted": {}, "not_now": {},
        "fees": {"money": true}, "app_sec": {}, "active_days": {},
        "calls_per_admission": {"derived": true, "lower": true}, "response_min": {"derived": true, "lower": true}}'::jsonb
$$;

-- One person's sums for [t0, t1).
create or replace function private.compare_numbers(p_institution_id uuid, p_user uuid, t0 timestamptz, t1 timestamptz, p_tz text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    with a as (
        select action from public.lead_activity
        where institution_id = p_institution_id and user_id = p_user and created_at >= t0 and created_at < t1
    ), r as (
        select extract(epoch from (select min(c.called_at) from public.call_logs c
                where c.lead_id = l.id and c.deleted_at is null and c.called_at >= l.created_at) - l.created_at) / 60 as mins
        from public.leads l
        where l.institution_id = p_institution_id and l.assigned_to = p_user and l.created_at >= t0 and l.created_at < t1
          and l.deleted_at is null
    )
    select (private.person_numbers(p_institution_id, p_user, t0, t1) - 'first_at' - 'last_at' - 'sessions' - 'actions'
            - 'connected_wa' - 'wa_connected' - 'leads_imported')
        || jsonb_build_object(
            'stage_moves', (select count(*) from a where action = 'stage'),
            'notes', (select count(*) from a where action in ('note', 'note_added')),
            'visits_done', (select count(*) from a where action = 'visit_done'),
            'followups_done', (select count(*) from public.follow_ups f where f.institution_id = p_institution_id
                and f.completed_by = p_user and f.status = 'done' and f.completed_at >= t0 and f.completed_at < t1),
            'fees', coalesce((select sum(case when f.kind = 'refund' then -f.amount else f.amount end) from public.fee_payments f
                where f.institution_id = p_institution_id and f.received_by = p_user and f.voided_at is null
                  and f.paid_at >= t0 and f.paid_at < t1), 0),
            'active_days', (select count(distinct (s.started_at at time zone p_tz)::date) from public.app_sessions s
                where s.institution_id = p_institution_id and s.user_id = p_user and s.started_at >= t0 and s.started_at < t1),
            'resp_sum', coalesce((select round(sum(mins)) from r where mins is not null), 0),
            'resp_n', (select count(*) from r where mins is not null))
$$;

-- Sums plus the worked-out activities, keeping only the chosen ones.
create or replace function private.compare_pick(p_sums jsonb, p_metrics text[])
returns jsonb
language sql
immutable
set search_path = ''
as $$
    with s as (
        select p_sums || jsonb_build_object(
            'avg_call_sec', case when coalesce((p_sums ->> 'connected')::numeric, 0) > 0
                then round((p_sums ->> 'talk_sec')::numeric / (p_sums ->> 'connected')::numeric) end,
            'calls_per_admission', case when coalesce((p_sums ->> 'admitted')::numeric, 0) > 0
                then round((p_sums ->> 'calls')::numeric / (p_sums ->> 'admitted')::numeric, 1) end,
            'response_min', case when coalesce((p_sums ->> 'resp_n')::numeric, 0) > 0
                then round((p_sums ->> 'resp_sum')::numeric / (p_sums ->> 'resp_n')::numeric) end) as v
    )
    select coalesce(jsonb_object_agg(m, s.v -> m), '{}') from s, unnest(p_metrics) m
$$;

create or replace function private.working_days(p_institution_id uuid, p_from date, p_to date)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select count(*)::int from generate_series(p_from, p_to, interval '1 day') d
    where private.is_working_day(p_institution_id, d::date)
$$;

-- The rows asked for: each person, and the members of each group ("everyone", or a Team Leader and their team).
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

-- ---------------------------------------------------------------------------
-- compare_report(config) (§4.8.5): one call for every row, activity and period
-- config: {people: [uuid], groups: [{name, kind: all|leader, leader_id}], a: {from, to}, b: {from, to}, metrics: [key]}
-- ---------------------------------------------------------------------------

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

-- The records behind one person's number (§4.8.2 drill-down), only on leads the caller may see.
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

-- ---------------------------------------------------------------------------
-- Saved reports (§4.7 / §4.8.3): personal, or shared with everyone who may compare
-- ---------------------------------------------------------------------------

create table public.saved_reports (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    owner_id uuid not null references auth.users (id) on delete cascade,
    kind text not null default 'compare' check (kind in ('compare')),
    name text not null check (length(btrim(name)) between 1 and 80),
    config jsonb not null check (jsonb_typeof(config) = 'object' and length(config::text) <= 20000),
    shared boolean not null default false,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);
create index saved_reports_idx on public.saved_reports (institution_id, owner_id);
alter table public.saved_reports enable row level security;
create policy saved_reports_select on public.saved_reports for select to authenticated
    using (institution_id = (select public.current_institution_id())
           and (owner_id = (select auth.uid()) or (shared and (select public.can_compare()))));
revoke all on public.saved_reports from anon, authenticated;
grant select on public.saved_reports to authenticated;

create or replace function public.saved_reports_list()
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
    select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'kind', s.kind, 'config', s.config, 'shared', s.shared,
            'mine', s.owner_id = auth.uid(), 'updated_at', s.updated_at) order by s.owner_id = auth.uid() desc, s.name), '[]')
    from public.saved_reports s
$$;

create or replace function public.saved_report_save(p_id uuid, p_name text, p_config jsonb, p_shared boolean default false)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    rid uuid;
begin
    if not public.can_compare() then
        raise exception 'You may not compare people.' using errcode = '42501';
    end if;
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    if coalesce(p_shared, false) and not (public.has_permission('settings.manage') or public.has_permission('reports.share')) then
        raise exception 'You may not share reports.' using errcode = '42501';
    end if;
    if p_id is null then
        if (select count(*) from public.saved_reports where institution_id = inst and owner_id = auth.uid()) >= 50 then
            raise exception 'Up to 50 saved reports each.' using errcode = '22023';
        end if;
        insert into public.saved_reports (institution_id, owner_id, name, config, shared)
        values (inst, auth.uid(), btrim(p_name), coalesce(p_config, '{}'), coalesce(p_shared, false))
        returning id into rid;
    else
        update public.saved_reports set name = btrim(p_name), config = coalesce(p_config, '{}'), shared = coalesce(p_shared, false),
            updated_at = now()
        where id = p_id and institution_id = inst and owner_id = auth.uid()
        returning id into rid;
        if rid is null then
            raise exception 'Only the person who saved a report can change it.' using errcode = '42501';
        end if;
    end if;
    return rid;
end
$$;

create or replace function public.saved_report_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    delete from public.saved_reports
    where id = p_id and institution_id = public.current_institution_id()
      and (owner_id = auth.uid() or public.current_role_key() = 'owner');
    if not found then
        raise exception 'Only the person who saved a report can delete it.' using errcode = '42501';
    end if;
end
$$;

revoke all on function private.roles_compare_default(), private.compare_metrics(), private.compare_pick(jsonb, text[]),
    private.compare_numbers(uuid, uuid, timestamptz, timestamptz, text), private.working_days(uuid, date, date),
    private.compare_sel(uuid, jsonb)
    from public, anon, authenticated;
revoke all on function public.can_compare(), public.compare_can(uuid), public.compare_money(), public.compare_report(jsonb),
    public.compare_drilldown(uuid, text, date, date, integer), public.saved_reports_list(),
    public.saved_report_save(uuid, text, jsonb, boolean), public.saved_report_delete(uuid) from public, anon;
grant execute on function public.can_compare(), public.compare_can(uuid), public.compare_money(), public.compare_report(jsonb),
    public.compare_drilldown(uuid, text, date, date, integer), public.saved_reports_list(),
    public.saved_report_save(uuid, text, jsonb, boolean), public.saved_report_delete(uuid) to authenticated;
