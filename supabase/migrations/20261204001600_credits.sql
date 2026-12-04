-- 4-D: Credits, leaderboard, levels and badges (§4.5) and their notices (§4.6). D170–D173.
-- Credits are counted from the work already recorded (calls, notes, stage moves, visits, papers,
-- admissions, admission-time money, app time); nothing new is written while people work.

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('credits',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"},
        "points": {"type": "object", "additionalProperties": {"type": "object", "additionalProperties": false,
            "properties": {"p": {"type": "integer", "minimum": -100, "maximum": 1000}, "cap": {"type": "integer", "minimum": 0, "maximum": 100000}}}},
        "winner": {"type": "object", "additionalProperties": false, "properties": {
            "on": {"type": "boolean"}, "dow": {"type": "integer", "minimum": 0, "maximum": 6}, "hour": {"type": "integer", "minimum": 0, "maximum": 23}}},
        "rank_on": {"type": "boolean"},
        "nudge": {"type": "object", "additionalProperties": false, "properties": {
            "on": {"type": "boolean"}, "hour": {"type": "integer", "minimum": 0, "maximum": 23}, "gap": {"type": "integer", "minimum": 1, "maximum": 1000}}},
        "streak_need": {"type": "integer", "minimum": 1, "maximum": 10000},
        "badges": {"type": "boolean"},
        "milestones": {"type": "array", "maxItems": 30, "items": {"type": "object", "additionalProperties": false,
            "required": ["value", "name"], "properties": {
                "value": {"type": "integer", "minimum": 1}, "name": {"type": "string", "minLength": 1, "maxLength": 40},
                "icon": {"type": "string", "maxLength": 8}}}}}}',
     '{"enabled": true}',
     'Credits & leaderboard (§4.5): points for each kind of work, notices, levels and badges.', 'settings.manage');

create table public.credit_adjustments (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    user_id uuid not null references auth.users (id),
    points integer not null check (points between -10000 and 10000 and points <> 0),
    reason text not null check (length(btrim(reason)) between 1 and 200),
    day date not null,
    created_by uuid references auth.users (id),
    created_at timestamptz not null default now()
);
create index credit_adjustments_idx on public.credit_adjustments (institution_id, day);

create table public.credit_winners (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    week_start date not null,
    user_id uuid not null references auth.users (id),
    total integer not null,
    primary key (institution_id, week_start)
);

-- Server-only cache of per-person day totals (§4.5 11.3).
-- lint: platform-table credit_cache
create table public.credit_cache (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    key text not null,
    made_at timestamptz not null default now(),
    data jsonb not null,
    primary key (institution_id, key)
);

create or replace function private.credit_cfg(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(private.setting(p_institution_id, 'credits'), '{}')
$$;

create or replace function private.credits_on(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((private.credit_cfg(p_institution_id) ->> 'enabled')::boolean, true)
$$;

-- The points for each kind of work (§4.5 11.1): defaults, then the institution's changes.
-- "cap" is the most a day (0 = none). Money is per ৳1,000 and app time per 10 minutes.
create or replace function private.credit_rules(p_institution_id uuid)
returns table (kind text, p numeric, cap numeric)
language sql
stable
security definer
set search_path = ''
as $$
    with d (kind, p, cap, sort) as (values
        ('call', 1, 0, 1), ('talked', 3, 0, 2), ('talk_min', 1, 0, 3), ('incoming', 2, 0, 4), ('wa_message', 1, 0, 5),
        ('wa_talked', 2, 0, 6), ('template', 1, 0, 7), ('note', 2, 0, 8), ('next_call_set', 1, 0, 9),
        ('next_call_on_time', 2, 0, 10), ('lead_added', 5, 0, 11), ('lead_imported', 0, 0, 12), ('stage_forward', 3, 0, 13),
        ('visit_planned', 5, 0, 14), ('visit_done', 10, 0, 15), ('paper', 2, 0, 16), ('admitted', 50, 0, 17),
        ('money', 2, 0, 18), ('app_time', 1, 30, 19), ('missed', 0, 0, 20), ('adjust', 1, 0, 21))
    select d.kind,
        coalesce((private.credit_cfg(p_institution_id) -> 'points' -> d.kind ->> 'p')::numeric, d.p),
        coalesce((private.credit_cfg(p_institution_id) -> 'points' -> d.kind ->> 'cap')::numeric, d.cap)
    from d
$$;

-- The levels (all-time credits), lowest first.
create or replace function private.credit_milestones(p_institution_id uuid)
returns table (value integer, name text, icon text)
language sql
stable
security definer
set search_path = ''
as $$
    select (m ->> 'value')::int, m ->> 'name', coalesce(m ->> 'icon', '🏅')
    from jsonb_array_elements(coalesce(private.credit_cfg(p_institution_id) -> 'milestones',
        '[{"value": 100, "name": "Starter", "icon": "🌱"}, {"value": 500, "name": "Bronze", "icon": "🥉"},
          {"value": 1000, "name": "Silver", "icon": "🥈"}, {"value": 2500, "name": "Gold", "icon": "🥇"},
          {"value": 5000, "name": "Platinum", "icon": "💎"}, {"value": 10000, "name": "Diamond", "icon": "💠"},
          {"value": 20000, "name": "Master", "icon": "🏅"}, {"value": 35000, "name": "Grand Master", "icon": "🎖"},
          {"value": 50000, "name": "Champion", "icon": "👑"}, {"value": 100000, "name": "Legend", "icon": "🏆"}]')) m
    order by 1
$$;

-- What each person did, by local day and kind (quantities before points). p_user null = everyone.
create or replace function private.credit_events(p_institution_id uuid, p_from date, p_to date, p_user uuid default null)
returns table (user_id uuid, day date, kind text, qty numeric)
language sql
stable
security definer
set search_path = ''
as $$
    with z as (
        select private.inst_tz(p_institution_id) as tz
    ), t as (
        select tz, p_from::timestamp at time zone tz as t0, (p_to + 1)::timestamp at time zone tz as t1 from z
    ), c as (
        select k.*, (k.called_at at time zone t.tz)::date as d,
            lag(k.called_at) over (partition by k.user_id, k.lead_id order by k.called_at) as prev_at
        from public.call_logs k, t
        where k.institution_id = p_institution_id and k.called_at >= t.t0 and k.called_at < t.t1 and k.deleted_at is null
          and k.user_id is not null and (p_user is null or k.user_id = p_user)
    ), a as (
        select x.user_id, (x.created_at at time zone t.tz)::date as d, x.action
        from public.lead_activity x, t
        where x.institution_id = p_institution_id and x.created_at >= t.t0 and x.created_at < t.t1 and x.user_id is not null
          and x.action in ('note', 'note_added', 'visit_done') and (p_user is null or x.user_id = p_user)
    )
    -- calls: the same lead within 5 minutes counts once
    select user_id, d, 'call', count(*)::numeric from c
        where channel = 'phone' and direction = 'outgoing' and outcome <> 'message'
          and (prev_at is null or called_at - prev_at > interval '5 minutes') group by 1, 2
    union all
    select user_id, d, 'talked', count(*) from c where channel = 'phone' and outcome = 'connected' and duration_sec >= 10 group by 1, 2
    union all
    select user_id, d, 'talk_min', sum(floor(least(duration_sec, 600) / 60.0)) from c
        where channel = 'phone' and outcome = 'connected' group by 1, 2
    union all
    select user_id, d, 'incoming', count(*) from c where channel = 'phone' and direction = 'incoming' and outcome = 'connected' group by 1, 2
    union all
    select user_id, d, 'wa_message', count(*) from c where channel = 'whatsapp' and outcome = 'message' group by 1, 2
    union all
    select user_id, d, 'wa_talked', count(*) from c where channel = 'whatsapp' and outcome = 'connected' group by 1, 2
    union all
    select user_id, d, 'template', count(*) from c where template_id is not null group by 1, 2
    union all
    select user_id, d, 'note', count(*) from a where action in ('note', 'note_added') group by 1, 2
    union all
    select user_id, d, 'visit_done', count(*) from a where action = 'visit_done' group by 1, 2
    union all
    select f.created_by, (f.created_at at time zone t.tz)::date, 'next_call_set', count(*)
        from public.follow_ups f, t
        where f.institution_id = p_institution_id and f.created_at >= t.t0 and f.created_at < t.t1 and f.created_by is not null
          and (p_user is null or f.created_by = p_user) group by 1, 2
    union all
    select f.completed_by, (f.completed_at at time zone t.tz)::date, 'next_call_on_time', count(*)
        from public.follow_ups f, t
        where f.institution_id = p_institution_id and f.status = 'done' and f.completed_at >= t.t0 and f.completed_at < t.t1
          and f.completed_at <= f.due_at + interval '30 minutes' and f.completed_by is not null
          and (p_user is null or f.completed_by = p_user) group by 1, 2
    union all
    select f.created_by, (f.due_at at time zone t.tz)::date, 'missed', count(*)
        from public.follow_ups f, t
        where f.institution_id = p_institution_id and f.status = 'pending' and f.due_at >= t.t0 and f.due_at < t.t1
          and f.due_at < now() - interval '1 day' and f.created_by is not null
          and (p_user is null or f.created_by = p_user) group by 1, 2
    union all
    select l.created_by, (l.created_at at time zone t.tz)::date, case when l.import_batch_id is null then 'lead_added' else 'lead_imported' end,
        count(*)
        from public.leads l, t
        where l.institution_id = p_institution_id and l.created_at >= t.t0 and l.created_at < t.t1 and l.deleted_at is null
          and l.created_by is not null and (p_user is null or l.created_by = p_user) group by 1, 2, 3
    union all
    select h.changed_by, (h.changed_at at time zone t.tz)::date, 'stage_forward', count(*)
        from public.lead_stage_history h
        join public.pipeline_stages fs on fs.id = h.from_stage_id
        join public.pipeline_stages ts on ts.id = h.to_stage_id, t
        where h.institution_id = p_institution_id and h.changed_at >= t.t0 and h.changed_at < t.t1 and h.changed_by is not null
          and ts.kind in ('open', 'won') and ts.sort_order > fs.sort_order and (p_user is null or h.changed_by = p_user) group by 1, 2
    union all
    select v.created_by, (v.created_at at time zone t.tz)::date, 'visit_planned', count(*)
        from public.lead_visits v, t
        where v.institution_id = p_institution_id and v.created_at >= t.t0 and v.created_at < t.t1 and v.created_by is not null
          and (p_user is null or v.created_by = p_user) group by 1, 2
    union all
    select lp.received_by, (lp.received_at at time zone t.tz)::date, 'paper', count(*)
        from public.lead_papers lp, t
        where lp.institution_id = p_institution_id and lp.received_at >= t.t0 and lp.received_at < t.t1 and lp.received_by is not null
          and (p_user is null or lp.received_by = p_user) group by 1, 2
    union all
    -- admissions follow the contribution shares (§4.3)
    select (e ->> 'user_id')::uuid, (l.admitted_at at time zone t.tz)::date, 'admitted', sum((e ->> 'share')::numeric)
        from public.leads l, t, jsonb_array_elements(private.contrib_shares(l.id) -> 'shares') e
        where l.institution_id = p_institution_id and l.admitted_at >= t.t0 and l.admitted_at < t.t1 and l.cancelled_at is null
          and l.deleted_at is null and (p_user is null or e ->> 'user_id' = p_user::text) group by 1, 2
    union all
    -- admission-time money; refunds take back, voided payments do not count
    select p.received_by, (p.paid_at at time zone t.tz)::date, 'money',
        sum(case when p.kind = 'refund' then -p.amount else p.amount end) / 1000
        from public.fee_payments p, t
        where p.institution_id = p_institution_id and p.paid_at >= t.t0 and p.paid_at < t.t1 and p.voided_at is null
          and p.received_by is not null and (p_user is null or p.received_by = p_user) group by 1, 2
    union all
    select s.user_id, (s.started_at at time zone t.tz)::date, 'app_time', floor(sum(s.active_sec) / 600.0)
        from public.app_sessions s, t
        where s.institution_id = p_institution_id and s.started_at >= t.t0 and s.started_at < t.t1
          and (p_user is null or s.user_id = p_user) group by 1, 2
    union all
    select x.user_id, x.day, 'adjust', sum(x.points)
        from public.credit_adjustments x
        where x.institution_id = p_institution_id and x.day between p_from and p_to and (p_user is null or x.user_id = p_user)
        group by 1, 2
$$;

-- Points for each person, day and kind, with the daily caps.
create or replace function private.credit_points(p_institution_id uuid, p_from date, p_to date, p_user uuid default null)
returns table (user_id uuid, day date, kind text, qty numeric, points numeric)
language sql
stable
security definer
set search_path = ''
as $$
    select e.user_id, e.day, e.kind, e.qty,
        case when r.cap > 0 and e.qty * r.p > r.cap then r.cap else e.qty * r.p end
    from private.credit_events(p_institution_id, p_from, p_to, p_user) e
    join private.credit_rules(p_institution_id) r on r.kind = e.kind
    where e.qty <> 0 and r.p <> 0
$$;

-- Day totals per person for a date range, kept 2 minutes when it includes today and 30 minutes
-- otherwise. Any change of the rules or of manual credits makes a new key.
create or replace function private.credit_days(p_institution_id uuid, p_from date, p_to date)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    today date := (now() at time zone private.inst_tz(p_institution_id))::date;
    k text := p_from || ':' || p_to || ':' || md5(private.credit_cfg(p_institution_id)::text || coalesce((select max(created_at)::text
        || count(*) from public.credit_adjustments where institution_id = p_institution_id), ''));
    hit jsonb;
    out jsonb;
begin
    select data into hit from public.credit_cache
    where institution_id = p_institution_id and key = k
      and made_at > now() - case when p_to >= today then interval '2 minutes' else interval '30 minutes' end;
    if hit is not null then
        return hit;
    end if;
    out := coalesce((select jsonb_agg(jsonb_build_object('u', user_id, 'd', day, 't', t))
        from (select user_id, day, round(sum(points)) as t from private.credit_points(p_institution_id, p_from, p_to)
              group by 1, 2) g), '[]');
    insert into public.credit_cache (institution_id, key, made_at, data) values (p_institution_id, k, now(), out)
    on conflict (institution_id, key) do update set made_at = excluded.made_at, data = excluded.data;
    return out;
end
$$;

-- Totals per person for a range (people left out and inactive members are not in it).
create or replace function private.credit_board(p_institution_id uuid, p_from date, p_to date)
returns table (user_id uuid, total integer, rank integer)
language sql
security definer
set search_path = ''
as $$
    with t as (
        select (x ->> 'u')::uuid as user_id, sum((x ->> 't')::numeric)::int as total
        from jsonb_array_elements(private.credit_days(p_institution_id, p_from, p_to)) x group by 1
    )
    select t.user_id, t.total, (rank() over (order by t.total desc))::int
    from t join public.memberships m on m.institution_id = p_institution_id and m.user_id = t.user_id
    where m.status = 'active' and not m.leaderboard_hidden and t.total > 0
$$;

-- Days in a row up to today (or yesterday, while today is not yet enough) with at least streak_need.
create or replace function private.credit_streaks(p_institution_id uuid)
returns table (user_id uuid, streak integer)
language sql
security definer
set search_path = ''
as $$
    with today as (
        select (now() at time zone private.inst_tz(p_institution_id))::date as d
    ), need as (
        select coalesce((private.credit_cfg(p_institution_id) ->> 'streak_need')::int, 50) as n
    ), ok as (
        select (x ->> 'u')::uuid as user_id, (x ->> 'd')::date as day
        from today, need, jsonb_array_elements(private.credit_days(p_institution_id, today.d - 120, today.d)) x
        where (x ->> 't')::numeric >= need.n
    ), runs as (
        -- islands of consecutive days
        select user_id, day, day - (row_number() over (partition by user_id order by day))::int as grp from ok
    ), last as (
        select user_id, max(day) as last_day, count(*)::int as len, grp from runs group by user_id, grp
    )
    select l.user_id, l.len from last l, today
    where l.last_day >= today.d - 1
$$;

create or replace function private.credit_level(p_institution_id uuid, p_total integer)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'level', (select jsonb_build_object('value', value, 'name', name, 'icon', icon) from private.credit_milestones(p_institution_id)
            where value <= p_total order by value desc limit 1),
        'next', (select jsonb_build_object('value', value, 'name', name, 'icon', icon, 'need', value - p_total)
            from private.credit_milestones(p_institution_id) where value > p_total order by value limit 1))
$$;

create or replace function private.credit_start(p_institution_id uuid)
returns date
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((select (created_at at time zone private.inst_tz(p_institution_id))::date from public.institutions
        where id = p_institution_id), current_date - 3650)
$$;

-- The leaderboard (§4.5 11.2) for a date range.
create or replace function public.leaderboard(p_from date, p_to date)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    me uuid := auth.uid();
    owner boolean := public.current_role_key() = 'owner';
    all_time jsonb;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if p_from is null or p_to is null or p_to < p_from then
        raise exception 'Choose the dates again.' using errcode = '22023';
    end if;
    if not private.credits_on(inst) then
        return jsonb_build_object('enabled', false, 'rows', '[]'::jsonb);
    end if;
    p_from := greatest(p_from, private.credit_start(inst));
    return (
        with b as (select * from private.credit_board(inst, p_from, p_to)),
        ever as (select * from private.credit_board(inst, private.credit_start(inst), (now() at time zone private.inst_tz(inst))::date)),
        st as (select * from private.credit_streaks(inst)),
        rows as (
            select b.user_id, coalesce(p.full_name, '—') as name, b.total, b.rank, coalesce(st.streak, 0) as streak,
                private.credit_level(inst, coalesce(e.total, 0)) as lvl
            from b left join public.profiles p on p.id = b.user_id left join st using (user_id) left join ever e using (user_id)
        )
        select jsonb_build_object(
            'enabled', true, 'from', p_from, 'to', p_to, 'owner', owner,
            'rows', coalesce((select jsonb_agg(jsonb_build_object('user_id', user_id, 'name', name, 'total', total, 'rank', rank,
                'streak', streak, 'level', lvl -> 'level') order by rank, name) from rows), '[]'),
            'me', jsonb_build_object(
                'left_out', (select leaderboard_hidden from public.memberships where institution_id = inst and user_id = me),
                'rank', (select rank from rows where user_id = me),
                'total', coalesce((select total from rows where user_id = me), 0),
                'streak', coalesce((select streak from st where user_id = me), 0),
                'ahead', (select jsonb_build_object('name', split_part(r2.name, ' ', 1), 'by', r2.total - r1.total)
                    from rows r1 join rows r2 on r2.rank = (select max(rank) from rows where rank < r1.rank)
                    where r1.user_id = me limit 1),
                'all_time', coalesce((select total from ever where user_id = me), 0))
                || private.credit_level(inst, coalesce((select total from ever where user_id = me), 0)),
            'left_out', case when owner then coalesce((select jsonb_agg(jsonb_build_object('user_id', m.user_id,
                    'name', coalesce(p.full_name, '—')) order by p.full_name)
                from public.memberships m left join public.profiles p on p.id = m.user_id
                where m.institution_id = inst and m.status = 'active' and m.leaderboard_hidden), '[]') end)
    );
end
$$;

-- Badges (§4.5 11.1) earned in the last 365 days by one person.
create or replace function private.credit_badges(p_institution_id uuid, p_user uuid)
returns jsonb
language sql
security definer
set search_path = ''
as $$
    with today as (
        select (now() at time zone private.inst_tz(p_institution_id))::date as d
    ), e as (
        select ev.* from today, private.credit_events(p_institution_id, today.d - 364, today.d, p_user) ev
    ), day_q as (
        select kind, max(q) as best from (select kind, day, sum(qty) as q from e group by 1, 2) x group by 1
    ), week_q as (
        select kind, max(q) as best from (select kind, private.week_start(day), sum(qty) as q from e group by 1, 2) x group by 1
    ), b (key, icon, name, got) as (values
        ('calls_100', '📞', '100 calls in a day', coalesce((select best from day_q where kind = 'call'), 0) >= 100),
        ('talked_50', '🗣', '50 talked in a day', coalesce((select best from day_q where kind = 'talked'), 0) >= 50),
        ('talk_2h', '⏱', '2 hours of talk in a day', coalesce((select best from day_q where kind = 'talk_min'), 0) >= 120),
        ('leads_10', '➕', '10 new leads in a day', coalesce((select best from day_q where kind = 'lead_added'), 0) >= 10),
        ('notes_30', '📝', '30 notes in a day', coalesce((select best from day_q where kind = 'note'), 0) >= 30),
        ('wa_50', '💬', '50 WhatsApp messages in a day', coalesce((select best from day_q where kind = 'wa_message'), 0) >= 50),
        ('admitted_5', '🎓', '5 admitted in a week', coalesce((select best from week_q where kind = 'admitted'), 0) >= 5),
        ('visits_5', '🏫', '5 campus visits in a week', coalesce((select best from week_q where kind = 'visit_done'), 0) >= 5),
        ('winner', '👑', 'Winner of the week', exists (select 1 from public.credit_winners w, today
            where w.institution_id = p_institution_id and w.user_id = p_user and w.week_start > today.d - 365)))
    select coalesce(jsonb_agg(jsonb_build_object('key', key, 'icon', icon, 'name', name)), '[]') from b where got
$$;

-- One person's credits by kind (§4.5 11.2): oneself, or anyone for the Super Admin (owner).
create or replace function public.credit_breakdown(p_user uuid, p_from date, p_to date)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    all_time integer;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if p_user <> auth.uid() and public.current_role_key() <> 'owner' then
        raise exception 'Only the Super Admin sees other people''s breakdown.' using errcode = '42501';
    end if;
    if p_from is null or p_to is null or p_to < p_from then
        raise exception 'Choose the dates again.' using errcode = '22023';
    end if;
    p_from := greatest(p_from, private.credit_start(inst));
    select coalesce(sum((x ->> 't')::numeric), 0)::int into all_time
    from jsonb_array_elements(private.credit_days(inst, private.credit_start(inst), (now() at time zone private.inst_tz(inst))::date)) x
    where x ->> 'u' = p_user::text;
    return (
        with k as (
            select kind, sum(qty) as qty, round(sum(points)) as points from private.credit_points(inst, p_from, p_to, p_user) group by 1
        )
        select jsonb_build_object(
            'user_id', p_user, 'name', (select full_name from public.profiles where id = p_user),
            'total', coalesce((select sum(points) from k), 0),
            'kinds', coalesce((select jsonb_agg(jsonb_build_object('kind', k.kind, 'qty', round(k.qty, 2), 'points', k.points,
                'p', r.p) order by k.points desc) from k join private.credit_rules(inst) r using (kind)), '[]'),
            'all_time', all_time,
            'streak', coalesce((select streak from private.credit_streaks(inst) where user_id = p_user), 0),
            'badges', case when coalesce((private.credit_cfg(inst) ->> 'badges')::boolean, true)
                then private.credit_badges(inst, p_user) else '[]'::jsonb end,
            'adjustments', coalesce((select jsonb_agg(jsonb_build_object('points', a.points, 'reason', a.reason, 'day', a.day,
                'by', p.full_name) order by a.created_at desc)
                from public.credit_adjustments a left join public.profiles p on p.id = a.created_by
                where a.institution_id = inst and a.user_id = p_user and a.day between p_from and p_to), '[]'))
            || private.credit_level(inst, all_time)
    );
end
$$;

-- Home: the streak chip and "My place this week" (§4.5 11.2).
create or replace function public.credit_status()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    me uuid := auth.uid();
    today date;
    wk date;
    r jsonb;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if not private.credits_on(inst) then
        return jsonb_build_object('enabled', false);
    end if;
    today := (now() at time zone private.inst_tz(inst))::date;
    wk := private.week_start(today);
    with b as (select * from private.credit_board(inst, wk, today)),
    y as (select * from private.credit_board(inst, wk, today - 1) where today > wk)
    select jsonb_build_object(
        'enabled', true,
        'rank', (select rank from b where user_id = me),
        'of', (select count(*) from b),
        'total', coalesce((select total from b where user_id = me), 0),
        'moved', (select y.rank - b.rank from b join y using (user_id) where b.user_id = me),
        'streak', coalesce((select streak from private.credit_streaks(inst) where user_id = me), 0))
    into r;
    return r || private.credit_level(inst, coalesce((select total from private.credit_board(inst, private.credit_start(inst), today)
        where user_id = me), 0));
end
$$;

-- "⭐ Give or take credits" (Super Admin), counted on the day given.
create or replace function public.credit_adjust(p_user uuid, p_points integer, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() or public.current_role_key() <> 'owner' then
        raise exception 'Only the Super Admin can give or take credits.' using errcode = '42501';
    end if;
    if not exists (select 1 from public.memberships where institution_id = inst and user_id = p_user) then
        raise exception 'This person is not in this institution.' using errcode = '22023';
    end if;
    if p_points is null or p_points = 0 or abs(p_points) > 10000 then
        raise exception 'Give between 1 and 10,000 credits (or take them).' using errcode = '22023';
    end if;
    if length(btrim(coalesce(p_reason, ''))) = 0 then
        raise exception 'Write why.' using errcode = '22023';
    end if;
    insert into public.credit_adjustments (institution_id, user_id, points, reason, day, created_by)
    values (inst, p_user, p_points, left(btrim(p_reason), 200), (now() at time zone private.inst_tz(inst))::date, auth.uid());
    delete from public.credit_cache where institution_id = inst;
end
$$;

-- "Leave out of the leaderboard" (Super Admin); their credits still count.
create or replace function public.leaderboard_hide(p_user uuid, p_hidden boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() or public.current_role_key() <> 'owner' then
        raise exception 'Only the Super Admin can leave people out of the leaderboard.' using errcode = '42501';
    end if;
    update public.memberships set leaderboard_hidden = coalesce(p_hidden, false) where institution_id = inst and user_id = p_user;
    if not found then
        raise exception 'This person is not in this institution.' using errcode = '22023';
    end if;
end
$$;

-- ---------------------------------------------------------------- notices (§4.6)

-- Every 15 minutes: the winner of the week, "You are now #R" and the nudge.
create or replace function private.credit_tick()
returns void
language plpgsql
security definer
set search_path = ''
as $$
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
    end loop;
end
$$;

-- Hourly at :20: a notice for each new level reached (all-time credits), once per level.
create or replace function private.credit_level_tick()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    i record;
    r record;
    m record;
begin
    for i in select x.id, private.inst_tz(x.id) as tz from public.institutions x where x.status in ('trial', 'active', 'past_due', 'grace') loop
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
    end loop;
end
$$;

do $$
begin
    if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
        create extension if not exists pg_cron;
        perform cron.schedule('credit-tick', '*/15 * * * *', 'select private.credit_tick()');
        perform cron.schedule('credit-level-tick', '20 * * * *', 'select private.credit_level_tick()');
    end if;
end
$$;

alter table public.credit_adjustments enable row level security;
alter table public.credit_winners enable row level security;
alter table public.credit_cache enable row level security;
create policy credit_adjustments_select on public.credit_adjustments for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (user_id = (select auth.uid())
           or (select public.current_role_key()) = 'owner'));
create policy credit_winners_select on public.credit_winners for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
revoke all on public.credit_adjustments from anon, authenticated;
revoke all on public.credit_winners from anon, authenticated;
revoke all on public.credit_cache from anon, authenticated;
grant select on public.credit_adjustments to authenticated;
grant select on public.credit_winners to authenticated;

revoke all on function public.leaderboard(date, date) from public, anon;
revoke all on function public.credit_breakdown(uuid, date, date) from public, anon;
revoke all on function public.credit_status() from public, anon;
revoke all on function public.credit_adjust(uuid, integer, text) from public, anon;
revoke all on function public.leaderboard_hide(uuid, boolean) from public, anon;
grant execute on function public.leaderboard(date, date) to authenticated;
grant execute on function public.credit_breakdown(uuid, date, date) to authenticated;
grant execute on function public.credit_status() to authenticated;
grant execute on function public.credit_adjust(uuid, integer, text) to authenticated;
grant execute on function public.leaderboard_hide(uuid, boolean) to authenticated;
