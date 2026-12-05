-- 4-G1: teams with dated membership (§4.8.1, §4.1 review: Settings → Teams). A person is in at most one team at a
-- time; a team has one Team Leader. Saving a team keeps memberships.team_lead_id in step, so everything that
-- already reads it (Team activity, scopes) keeps working. Comparative reports gain "Team" groups that count a
-- person's work for the team they were in at the time (or the current team), and every group shows a per-person
-- average. D191–D192.

create table public.teams (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 60),
    leader_id uuid not null references auth.users (id),
    branch_id uuid references public.branches (id) on delete set null,
    archived_at timestamptz,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);
create unique index teams_name_key on public.teams (institution_id, lower(name)) where archived_at is null;
alter table public.teams enable row level security;
revoke all on public.teams from anon, authenticated;
grant select on public.teams to authenticated;
create policy teams_select on public.teams for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));

create table public.team_members (
    id bigint generated always as identity primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    team_id uuid not null references public.teams (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    valid_from timestamptz not null default now(),
    valid_to timestamptz,
    check (valid_to is null or valid_to >= valid_from)
);
-- one team at a time
create unique index team_members_open_key on public.team_members (institution_id, user_id) where valid_to is null;
create index team_members_team_idx on public.team_members (team_id);
alter table public.team_members enable row level security;
revoke all on public.team_members from anon, authenticated;
grant select on public.team_members to authenticated;
create policy team_members_select on public.team_members for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));

-- The teams there are today: one per Team Leader who has people under them.
with leads as (
    select m.institution_id, m.team_lead_id as leader_id,
        row_number() over (partition by m.institution_id, lower(coalesce(nullif(btrim(p.full_name), ''), 'Team'))
            order by m.team_lead_id) as n,
        coalesce(nullif(btrim(p.full_name), ''), 'Team') as who
    from (select distinct institution_id, team_lead_id from public.memberships where team_lead_id is not null and status = 'active') m
    left join public.profiles p on p.id = m.team_lead_id
), made as (
    insert into public.teams (institution_id, name, leader_id)
    select institution_id, left(who, 45) || '''s team' || case when n > 1 then ' ' || n else '' end, leader_id from leads
    returning id, institution_id, leader_id
)
insert into public.team_members (institution_id, team_id, user_id)
select m.institution_id, made.id, m.user_id
from made join public.memberships m on m.institution_id = made.institution_id and m.team_lead_id = made.leader_id and m.status = 'active';

-- ---------------------------------------------------------------------------
-- Settings → Teams (users.manage)
-- ---------------------------------------------------------------------------

create or replace function public.teams_list(p_archived boolean default false)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'can_manage', public.has_permission('users.manage') and public.can_write(),
        'people', case when public.has_permission('users.manage') then coalesce((select jsonb_agg(jsonb_build_object('user_id', m.user_id,
                'name', private.person_name(m.user_id), 'can_lead', r.acts_as <> 'caller',
                'team_id', (select tm.team_id from public.team_members tm where tm.institution_id = inst and tm.user_id = m.user_id and tm.valid_to is null))
                order by private.person_name(m.user_id))
            from public.memberships m join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
            where m.institution_id = inst and m.status = 'active'), '[]') end,
        'teams', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'leader_id', t.leader_id,
                'leader_name', private.person_name(t.leader_id), 'branch_id', t.branch_id,
                'branch_name', (select b.name from public.branches b where b.id = t.branch_id),
                'archived', t.archived_at is not null,
                'members', coalesce((select jsonb_agg(jsonb_build_object('user_id', tm.user_id, 'name', private.person_name(tm.user_id),
                        'since', tm.valid_from) order by private.person_name(tm.user_id))
                    from public.team_members tm where tm.team_id = t.id and tm.valid_to is null), '[]'))
                order by t.archived_at is not null, lower(t.name))
            from public.teams t where t.institution_id = inst and (p_archived or t.archived_at is null)), '[]'));
end
$$;

-- p: {name, leader_id, member_ids: [uuid], branch_id}. Members moved here leave their old team (one team at a time).
create or replace function public.team_save(p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    old public.teams;
    v_name text := btrim(coalesce(p ->> 'name', ''));
    v_leader uuid;
    v_branch uuid;
    v_members uuid[];
    rid uuid;
    gone uuid[];
begin
    if inst is null or not public.can_write() or not public.has_permission('users.manage') then
        raise exception 'Only people who manage users can change teams.' using errcode = '42501';
    end if;
    if v_name = '' or length(v_name) > 60 then
        raise exception 'Give the team a name of up to 60 letters.' using errcode = '22023';
    end if;
    begin
        v_leader := nullif(p ->> 'leader_id', '')::uuid;
        v_branch := nullif(p ->> 'branch_id', '')::uuid;
        v_members := coalesce((select array_agg(distinct x::uuid) from jsonb_array_elements_text(coalesce(p -> 'member_ids', '[]')) x), '{}');
    exception when others then
        raise exception 'Something in the team is not valid.' using errcode = '22023';
    end;
    if v_leader is null or not exists (select 1 from public.memberships m join public.roles r on r.institution_id = m.institution_id
            and r.key = m.role_key where m.institution_id = inst and m.user_id = v_leader and m.status = 'active' and r.acts_as <> 'caller') then
        raise exception 'The Team Leader must be an active Team Leader, Manager, Admin or Owner.' using errcode = '22023';
    end if;
    if exists (select 1 from unnest(v_members) u where not exists (select 1 from public.memberships m
            where m.institution_id = inst and m.user_id = u and m.status = 'active')) then
        raise exception 'Pick active members only.' using errcode = '22023';
    end if;
    if cardinality(v_members) > 200 then
        raise exception 'Up to 200 people in a team.' using errcode = '22023';
    end if;
    if v_branch is not null and not exists (select 1 from public.branches b where b.id = v_branch and b.institution_id = inst) then
        raise exception 'Branch not found.' using errcode = 'P0002';
    end if;
    if p_id is not null then
        select * into old from public.teams where id = p_id and institution_id = inst and archived_at is null for update;
        if old.id is null then
            raise exception 'Team not found.' using errcode = 'P0002';
        end if;
    end if;
    begin
        if p_id is null then
            insert into public.teams (institution_id, name, leader_id, branch_id) values (inst, v_name, v_leader, v_branch) returning id into rid;
        else
            update public.teams set name = v_name, leader_id = v_leader, branch_id = v_branch, updated_at = now() where id = p_id returning id into rid;
        end if;
    exception when unique_violation then
        raise exception 'A team with this name already exists.' using errcode = '23505';
    end;
    -- people who leave this team
    select coalesce(array_agg(user_id), '{}') into gone from public.team_members
    where team_id = rid and valid_to is null and not (user_id = any (v_members));
    update public.team_members set valid_to = now() where team_id = rid and valid_to is null and user_id = any (gone);
    -- people who join it leave their old team
    update public.team_members set valid_to = now()
    where institution_id = inst and valid_to is null and team_id <> rid and user_id = any (v_members);
    insert into public.team_members (institution_id, team_id, user_id)
    select inst, rid, u from unnest(v_members) u
    where not exists (select 1 from public.team_members tm where tm.team_id = rid and tm.user_id = u and tm.valid_to is null);
    -- keep memberships.team_lead_id in step
    update public.memberships set team_lead_id = case when user_id = v_leader then null else v_leader end
    where institution_id = inst and user_id = any (v_members) and team_lead_id is distinct from case when user_id = v_leader then null else v_leader end;
    update public.memberships set team_lead_id = null
    where institution_id = inst and user_id = any (gone) and team_lead_id in (v_leader, old.leader_id);
    perform private.audit(inst, case when p_id is null then 'team.created' else 'team.updated' end, 'teams', rid::text,
        case when old.id is not null then jsonb_build_object('name', old.name, 'leader_id', old.leader_id) end,
        jsonb_build_object('name', v_name, 'leader_id', v_leader, 'members', to_jsonb(v_members)));
    return rid;
end
$$;

-- Archive: members leave (history stays), the team is hidden.
create or replace function public.team_archive(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    t public.teams;
begin
    if inst is null or not public.can_write() or not public.has_permission('users.manage') then
        raise exception 'Only people who manage users can change teams.' using errcode = '42501';
    end if;
    select * into t from public.teams where id = p_id and institution_id = inst and archived_at is null for update;
    if t.id is null then
        raise exception 'Team not found.' using errcode = 'P0002';
    end if;
    update public.memberships m set team_lead_id = null
    from public.team_members tm
    where tm.team_id = p_id and tm.valid_to is null and m.institution_id = inst and m.user_id = tm.user_id and m.team_lead_id = t.leader_id;
    update public.team_members set valid_to = now() where team_id = p_id and valid_to is null;
    update public.teams set archived_at = now(), updated_at = now() where id = p_id;
    perform private.audit(inst, 'team.archived', 'teams', p_id::text, jsonb_build_object('name', t.name), null);
end
$$;

-- ---------------------------------------------------------------------------
-- Comparative report: team groups (§4.8.1) with "then" or "current" membership (§4.8.5)
-- ---------------------------------------------------------------------------

drop function private.compare_sel(uuid, jsonb);
-- Rows asked for. vf / vt bound when a member's work counts for the row (null = no bound).
-- Groups: {kind: all} | {kind: leader, leader_id} | {kind: team, team_id}; config team_history: then (default) | current.
create function private.compare_sel(p_institution_id uuid, p jsonb)
returns table (rid text, kind text, gname text, user_id uuid, ord integer, vf timestamptz, vt timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
    select 'p:' || x.u, 'person', null::text, x.u::uuid, x.o::int, null::timestamptz, null::timestamptz
    from jsonb_array_elements_text(coalesce(p -> 'people', '[]')) with ordinality x(u, o)
    where x.u ~ '^[0-9a-fA-F-]{36}$'
    union all
    select 'g:' || g.o, 'group', left(coalesce(nullif(btrim(g.v ->> 'name'), ''), 'Group ' || g.o), 60), m.user_id, 1000 + g.o::int,
        null::timestamptz, null::timestamptz
    from jsonb_array_elements(coalesce(p -> 'groups', '[]')) with ordinality g(v, o)
    join public.memberships m on m.institution_id = p_institution_id and m.status = 'active'
        and (g.v ->> 'kind' = 'all'
             or (g.v ->> 'kind' = 'leader' and (g.v ->> 'leader_id') ~ '^[0-9a-fA-F-]{36}$'
                 and (m.team_lead_id = (g.v ->> 'leader_id')::uuid or m.user_id = (g.v ->> 'leader_id')::uuid)))
    union all
    select 'g:' || g.o, 'group',
        left(coalesce(nullif(btrim(g.v ->> 'name'), ''), (select t.name from public.teams t where t.id = tm.team_id), 'Group ' || g.o), 60),
        tm.user_id, 1000 + g.o::int,
        case when coalesce(p ->> 'team_history', 'then') = 'then' then tm.valid_from end,
        case when coalesce(p ->> 'team_history', 'then') = 'then' then tm.valid_to end
    from jsonb_array_elements(coalesce(p -> 'groups', '[]')) with ordinality g(v, o)
    join public.team_members tm on tm.institution_id = p_institution_id and g.v ->> 'kind' = 'team'
        and (g.v ->> 'team_id') ~ '^[0-9a-fA-F-]{36}$' and tm.team_id = (g.v ->> 'team_id')::uuid
        and (coalesce(p ->> 'team_history', 'then') = 'then' or tm.valid_to is null)
    join public.memberships m on m.institution_id = p_institution_id and m.user_id = tm.user_id and m.status = 'active'
$$;

-- Per-person average of a group's numbers; worked-out activities (rates) stay as they are.
create or replace function private.compare_avg(p_vals jsonb, p_members integer)
returns jsonb
language sql
immutable
set search_path = ''
as $$
    select coalesce(jsonb_object_agg(k.key, case
            when coalesce((private.compare_metrics() -> k.key ->> 'derived')::boolean, false) or k.value = 'null'::jsonb or coalesce(p_members, 0) = 0
                then k.value
            else to_jsonb(round((k.value #>> '{}')::numeric / p_members, 1)) end), '{}')
    from jsonb_each(coalesce(p_vals, '{}')) k
$$;

-- compare_report with team groups and per-person averages (body otherwise as in 20261204001700).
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

revoke all on function private.compare_sel(uuid, jsonb), private.compare_avg(jsonb, integer) from public, anon, authenticated;
revoke all on function public.teams_list(boolean), public.team_save(uuid, jsonb), public.team_archive(uuid) from public, anon;
grant execute on function public.teams_list(boolean), public.team_save(uuid, jsonb), public.team_archive(uuid) to authenticated;
