-- 7-D: the Supervisor (§7.3 7.1–7.5, 7.9–7.10): every 15 minutes server rules look at the team's work and
-- write findings about what needs attention (nothing is changed automatically), today's call list for each
-- person, the Home card, the morning brief and the day-end summary. The AI parts (note reader, reports,
-- coach, ask, chat) come in 7-E/F. D207.

-- ---------------------------------------------------------------------------
-- Settings: one value, every field clamped when read, so a bad save can never stop the supervisor
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('supervisor',
     '{"type": "object", "properties": {
        "enabled": {"type": "boolean"},
        "start_hour": {"type": "integer", "minimum": 0, "maximum": 23},
        "end_hour": {"type": "integer", "minimum": 0, "maximum": 23},
        "off_days": {"type": "array", "items": {"type": "integer", "minimum": 0, "maximum": 6}, "maxItems": 7},
        "brief": {"type": "boolean"},
        "day_end": {"type": "boolean"},
        "day_end_team_lead": {"type": "boolean"},
        "day_end_admins": {"type": "boolean"},
        "golden_score": {"type": "integer", "minimum": 0, "maximum": 100},
        "ai": {"type": "object"},
        "rules": {"type": "object"}}}',
     '{"enabled": true, "start_hour": 9, "end_hour": 21, "off_days": [], "brief": true, "day_end": true,
       "day_end_team_lead": true, "day_end_admins": true, "golden_score": 60,
       "ai": {"enabled": true, "notes_daily": 200, "reports": true, "weekly_day": 6, "coach": true, "ask": true, "chat": true,
              "chat_daily": 50},
       "rules": {}}',
     'Supervisor (§7.3 7.2): working hours, off days, brief and day-end, golden score, AI parts and each rule with its numbers.',
     'settings.manage');

-- The rules: audience (own: the person, their Team Lead and admins; managers: Team Lead and admins; admins),
-- severity, whether they run hourly (heavy), and each number with its default and range.
create or replace function private.sup_rule_defs()
returns jsonb
language sql
immutable
set search_path = ''
as $$
    select '{
      "new_lead":      {"aud": "own",      "sev": "urgent",  "heavy": false, "n": {"minutes": [60, 10, 600]}},
      "followup_late": {"aud": "own",      "sev": "urgent",  "heavy": false, "n": {"hours": [2, 1, 48]}},
      "hot_idle":      {"aud": "own",      "sev": "today",   "heavy": true,  "n": {"days": [3, 1, 30]}},
      "stuck":         {"aud": "own",      "sev": "improve", "heavy": true,  "n": {"days": [14, 3, 90]}},
      "no_note":       {"aud": "own",      "sev": "improve", "heavy": false, "n": {"calls": [3, 1, 50]}},
      "promise":       {"aud": "own",      "sev": "today",   "heavy": true,  "ai": true, "n": {"days": [14, 3, 30]}},
      "interest_down": {"aud": "own",      "sev": "improve", "heavy": true,  "ai": true, "n": {"leads": [2, 1, 50]}},
      "thin_notes":    {"aud": "own",      "sev": "improve", "heavy": true,  "ai": true, "n": {"notes": [5, 2, 100]}},
      "fee_due":       {"aud": "own",      "sev": "today",   "heavy": true,  "n": {"days": [30, 7, 180]}},
      "no_calls":      {"aud": "managers", "sev": "urgent",  "heavy": true,  "n": {"hour": [12, 9, 20]}},
      "short_calls":   {"aud": "managers", "sev": "today",   "heavy": true,  "n": {"seconds": [10, 3, 60], "calls": [5, 2, 50]}},
      "not_now_high":  {"aud": "managers", "sev": "today",   "heavy": true,  "n": {"count": [5, 2, 100]}},
      "workload":      {"aud": "managers", "sev": "improve", "heavy": true,  "n": {"ratio": [1.8, 1.2, 5], "min": [30, 5, 1000]}},
      "unassigned":    {"aud": "admins",   "sev": "urgent",  "heavy": false, "n": {"hours": [2, 1, 72]}},
      "discount_wait": {"aud": "admins",   "sev": "today",   "heavy": true,  "n": {"days": [2, 1, 30]}},
      "bank_return":   {"aud": "admins",   "sev": "improve", "heavy": true,  "n": {"days": [60, 14, 365]}},
      "bank_pull":     {"aud": "admins",   "sev": "improve", "heavy": true,  "n": {"leads": [15, 1, 200]}}
    }'::jsonb
$$;

create or replace function private.sup_clamp(p_v jsonb, p_def numeric, p_lo numeric, p_hi numeric)
returns numeric
language plpgsql
immutable
set search_path = ''
as $$
declare
    v numeric;
begin
    begin
        v := (p_v #>> '{}')::numeric;
    exception when others then
        v := null;
    end;
    return least(greatest(coalesce(v, p_def), p_lo), p_hi);
end
$$;

create or replace function private.sup_bool(p_v jsonb, p_def boolean)
returns boolean
language sql
immutable
set search_path = ''
as $$
    select case when jsonb_typeof(p_v) = 'boolean' then (p_v #>> '{}')::boolean else p_def end
$$;

-- The setting with every field present and in range.
create or replace function private.supervisor_setting(p_institution_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    s jsonb := coalesce(private.setting(p_institution_id, 'supervisor'), '{}');
    ai jsonb := case when jsonb_typeof(s -> 'ai') = 'object' then s -> 'ai' else '{}' end;
    st integer := private.sup_clamp(s -> 'start_hour', 9, 0, 22)::int;
    en integer;
    rules jsonb := '{}';
    r record;
    n record;
    given jsonb;
    nums jsonb;
begin
    en := private.sup_clamp(s -> 'end_hour', 21, 1, 23)::int;
    if en <= st then
        en := st + 1;
    end if;
    for r in select key, value from jsonb_each(private.sup_rule_defs()) loop
        given := case when jsonb_typeof(s #> array['rules', r.key]) = 'object' then s #> array['rules', r.key] else '{}' end;
        nums := '{}';
        for n in select key, value from jsonb_each(r.value -> 'n') loop
            nums := nums || jsonb_build_object(n.key, private.sup_clamp(given -> n.key, (n.value ->> 0)::numeric,
                (n.value ->> 1)::numeric, (n.value ->> 2)::numeric));
        end loop;
        rules := rules || jsonb_build_object(r.key, jsonb_build_object('on', private.sup_bool(given -> 'on', true)) || nums);
    end loop;
    return jsonb_build_object(
        'enabled', private.sup_bool(s -> 'enabled', true),
        'start_hour', st, 'end_hour', en,
        'off_days', coalesce((select jsonb_agg(distinct d::int order by d::int) from jsonb_array_elements_text(
                                  case when jsonb_typeof(s -> 'off_days') = 'array' then s -> 'off_days' else '[]' end) d
                              where d ~ '^[0-6]$'), '[]'),
        'brief', private.sup_bool(s -> 'brief', true),
        'day_end', private.sup_bool(s -> 'day_end', true),
        'day_end_team_lead', private.sup_bool(s -> 'day_end_team_lead', true),
        'day_end_admins', private.sup_bool(s -> 'day_end_admins', true),
        'golden_score', private.sup_clamp(s -> 'golden_score', 60, 0, 100)::int,
        'ai', jsonb_build_object(
            'enabled', private.sup_bool(ai -> 'enabled', true),
            'notes_daily', private.sup_clamp(ai -> 'notes_daily', 200, 0, 2000)::int,
            'reports', private.sup_bool(ai -> 'reports', true),
            'weekly_day', private.sup_clamp(ai -> 'weekly_day', 6, 0, 6)::int,
            'coach', private.sup_bool(ai -> 'coach', true),
            'ask', private.sup_bool(ai -> 'ask', true),
            'chat', private.sup_bool(ai -> 'chat', true),
            'chat_daily', private.sup_clamp(ai -> 'chat_daily', 50, 1, 500)::int),
        'rules', rules);
end
$$;

create or replace function public.supervisor_setting()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when public.is_active_member() then private.supervisor_setting(public.current_institution_id()) end
$$;

create or replace function private.sup_on(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select private.module_enabled(p_institution_id, 'supervisor')
       and (private.supervisor_setting(p_institution_id) ->> 'enabled')::boolean
$$;

-- ---------------------------------------------------------------------------
-- Who sees what
-- ---------------------------------------------------------------------------

create or replace function public.sup_is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.is_active_member() and (private.is_admin_member(public.current_institution_id(), auth.uid())
        or public.has_permission('settings.manage'))
$$;

-- Admins, and Team Leads (someone has them as Team Lead).
create or replace function public.sup_is_manager()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.sup_is_admin() or exists (select 1 from public.memberships m
        where m.institution_id = public.current_institution_id() and m.team_lead_id = auth.uid() and m.status = 'active')
$$;

-- May I see this person's work? Myself, my team (Team Lead) or anyone (admin).
create or replace function public.sup_can_see(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.is_active_member() and (p_user = auth.uid() or public.sup_is_admin()
        or private.in_my_team(public.current_institution_id(), p_user))
$$;

-- ---------------------------------------------------------------------------
-- Findings
-- ---------------------------------------------------------------------------

create table public.supervisor_findings (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    rule text not null check (rule ~ '^[a-z_]{2,30}$'),
    key text not null check (length(key) <= 200),
    -- null = the whole team
    user_id uuid references auth.users (id) on delete cascade,
    lead_id uuid references public.leads (id) on delete cascade,
    lead_ids uuid[] not null default '{}',
    severity text not null check (severity in ('urgent', 'today', 'improve')),
    audience text not null check (audience in ('own', 'managers', 'admins')),
    -- the numbers the app turns into words (name, count, hours…)
    info jsonb not null default '{}',
    -- a finding about one day ends with the day
    day date,
    status text not null default 'open' check (status in ('open', 'snoozed', 'done', 'wrong', 'fixed', 'expired')),
    snooze_until timestamptz,
    marked_by uuid references auth.users (id) on delete set null,
    marked_at timestamptz,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    closed_at timestamptz
);
create unique index supervisor_findings_open_key on public.supervisor_findings (institution_id, key)
    where status in ('open', 'snoozed');
create index supervisor_findings_user_idx on public.supervisor_findings (institution_id, user_id, status);
create index supervisor_findings_closed_idx on public.supervisor_findings (closed_at) where closed_at is not null;

alter table public.supervisor_findings enable row level security;
revoke all on public.supervisor_findings from anon, authenticated;
create policy supervisor_findings_select on public.supervisor_findings for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (
        (select public.sup_is_admin())
        or (audience = 'own' and user_id = (select auth.uid()))
        or (audience in ('own', 'managers') and user_id <> (select auth.uid()) and public.sup_can_see(user_id))));
grant select on public.supervisor_findings to authenticated;

-- One row per institution: when the rules, brief and day-end last ran.
create table public.supervisor_runs (
    institution_id uuid primary key references public.institutions (id) on delete cascade,
    last_run timestamptz,
    last_heavy timestamptz,
    brief_day date,
    day_end_day date,
    last_new integer not null default 0,
    last_fixed integer not null default 0
);
alter table public.supervisor_runs enable row level security;
revoke all on public.supervisor_runs from anon, authenticated;

-- ---------------------------------------------------------------------------
-- The rules: what should be open right now
-- ---------------------------------------------------------------------------

create or replace function private.sup_open_lead(l public.leads)
returns boolean
language sql
immutable
set search_path = ''
as $$
    select l.deleted_at is null and l.closed_at is null and l.lost_at is null and l.admitted_at is null
       and l.merged_into is null and l.banked_at is null
$$;

create or replace function private.sup_candidates(p_institution_id uuid, p_heavy boolean)
returns table (rule text, key text, user_id uuid, lead_id uuid, lead_ids uuid[], info jsonb, day date)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    cfg jsonb := private.supervisor_setting(p_institution_id);
    r jsonb := cfg -> 'rules';
    tz text := coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka');
    today date := (now() at time zone tz)::date;
    day_start timestamptz := (today::timestamp at time zone tz);
    hour_now integer := extract(hour from now() at time zone tz)::int;
    working boolean := private.is_working_day(p_institution_id, today)
        and not ((cfg -> 'off_days') @> to_jsonb(extract(dow from today)::int));
begin
    -- 🆕 new lead not called (the first 20 a person)
    if (r #>> '{new_lead,on}')::boolean then
        return query
        select 'new_lead', 'new_lead:' || x.id, x.assigned_to, x.id, array[x.id], jsonb_build_object('name', x.name, 'since', x.created_at), null::date
        from (select l.id, l.assigned_to, l.name, l.created_at,
                     row_number() over (partition by l.assigned_to order by l.created_at) as rn
              from public.leads l
              where l.institution_id = p_institution_id and private.sup_open_lead(l) and l.assigned_to is not null
                and coalesce(l.call_attempts, 0) = 0 and l.last_contacted_at is null
                and l.created_at < now() - make_interval(mins => (r #>> '{new_lead,minutes}')::int)
                and l.created_at > now() - interval '3 days') x
        where x.rn <= 20;
    end if;
    -- ⏰ follow-up late
    if (r #>> '{followup_late,on}')::boolean then
        return query
        select 'followup_late', 'followup_late:' || f.id, l.assigned_to, l.id, array[l.id],
               jsonb_build_object('name', l.name, 'due_at', f.due_at), null::date
        from public.follow_ups f join public.leads l on l.id = f.lead_id
        where f.institution_id = p_institution_id and f.status = 'pending' and l.assigned_to is not null and private.sup_open_lead(l)
          and f.due_at < now() - make_interval(hours => (r #>> '{followup_late,hours}')::int)
          and f.due_at > now() - interval '7 days';
    end if;
    -- 📝 talked calls today without a note
    if (r #>> '{no_note,on}')::boolean then
        return query
        select 'no_note', 'no_note:' || x.user_id || ':' || today, x.user_id, null::uuid, x.ids,
               jsonb_build_object('count', x.n), today
        from (select c.user_id, count(*)::int as n, (array_agg(distinct c.lead_id))[1:50] as ids
              from public.call_logs c
              where c.institution_id = p_institution_id and c.deleted_at is null and c.outcome = 'connected'
                and c.called_at >= day_start and coalesce(btrim(c.notes), '') = ''
                and not exists (select 1 from public.lead_activity a where a.lead_id = c.lead_id and a.user_id = c.user_id
                                and a.action in ('note', 'note_added') and a.created_at >= day_start)
              group by c.user_id) x
        where x.n >= (r #>> '{no_note,calls}')::int;
    end if;
    -- 👤 lead with nobody
    if (r #>> '{unassigned,on}')::boolean then
        return query
        select 'unassigned', 'unassigned', null::uuid, null::uuid, (array_agg(l.id order by l.created_at))[1:50],
               jsonb_build_object('count', count(*), 'hours', (r #>> '{unassigned,hours}')::int), null::date
        from public.leads l
        where l.institution_id = p_institution_id and private.sup_open_lead(l) and l.assigned_to is null
          and l.created_at < now() - make_interval(hours => (r #>> '{unassigned,hours}')::int)
        having count(*) > 0;
    end if;

    if not p_heavy then
        return;
    end if;

    -- 🎯 high score / hot / AI-hot lead quiet, nothing planned (best 10 a person)
    if (r #>> '{hot_idle,on}')::boolean then
        return query
        select 'hot_idle', 'hot_idle:' || x.id, x.assigned_to, x.id, array[x.id],
               jsonb_build_object('name', x.name, 'score', x.score, 'days', x.quiet_days), null::date
        from (select l.id, l.assigned_to, l.name, l.score,
                     (today - (coalesce(l.last_contacted_at, l.created_at) at time zone tz)::date) as quiet_days,
                     row_number() over (partition by l.assigned_to order by coalesce(ch.chance, l.score, 0) desc, l.id) as rn
              from public.leads l
              left join public.lead_chances ch on ch.lead_id = l.id
              where l.institution_id = p_institution_id and private.sup_open_lead(l) and l.assigned_to is not null
                and (coalesce(l.score, 0) >= (cfg ->> 'golden_score')::int or l.rating = 'hot' or ch.level = 'hot')
                and coalesce(l.last_contacted_at, l.created_at) < now() - make_interval(days => (r #>> '{hot_idle,days}')::int)
                and not exists (select 1 from public.follow_ups f where f.lead_id = l.id and f.status = 'pending' and f.due_at > now())
                and not exists (select 1 from public.lead_visits v where v.lead_id = l.id and v.status = 'planned'
                                and coalesce(v.planned_at, now()) >= now() - interval '1 day')) x
        where x.rn <= 10;
    end if;
    -- 🧊 leads stuck in a stage (5 or more a person)
    if (r #>> '{stuck,on}')::boolean then
        return query
        select 'stuck', 'stuck:' || x.assigned_to, x.assigned_to, null::uuid, (array_agg(x.id order by x.since))[1:50],
               jsonb_build_object('count', count(*), 'days', (r #>> '{stuck,days}')::int), null::date
        from (select l.id, l.assigned_to,
                     coalesce((select max(h.changed_at) from public.lead_stage_history h where h.lead_id = l.id), l.created_at) as since
              from public.leads l
              where l.institution_id = p_institution_id and private.sup_open_lead(l) and l.assigned_to is not null) x
        where x.since < now() - make_interval(days => (r #>> '{stuck,days}')::int)
        group by x.assigned_to
        having count(*) >= 5;
    end if;
    -- 💰 admitted, fee due, no payment for N days
    if (r #>> '{fee_due,on}')::boolean then
        return query
        select 'fee_due', 'fee_due:' || l.id, l.assigned_to, l.id, array[l.id],
               jsonb_build_object('name', l.name, 'due', l.fee_due), null::date
        from public.leads l
        where l.institution_id = p_institution_id and l.deleted_at is null and l.admitted_at is not null and l.cancelled_at is null
          and l.assigned_to is not null and coalesce(l.fee_due, 0) > 0
          and l.admitted_at < now() - make_interval(days => (r #>> '{fee_due,days}')::int)
          and not exists (select 1 from public.fee_payments p where p.lead_id = l.id and p.voided_at is null
                          and p.paid_at > now() - make_interval(days => (r #>> '{fee_due,days}')::int));
    end if;
    -- 📵 no calls yet today (working day, from the set hour)
    if (r #>> '{no_calls,on}')::boolean and working and hour_now >= (r #>> '{no_calls,hour}')::int then
        return query
        select 'no_calls', 'no_calls:' || m.user_id || ':' || today, m.user_id, null::uuid, '{}'::uuid[],
               jsonb_build_object('hour', (r #>> '{no_calls,hour}')::int), today
        from public.memberships m
        where m.institution_id = p_institution_id and m.status = 'active'
          and exists (select 1 from public.leads l where l.institution_id = p_institution_id and l.assigned_to = m.user_id
                      and private.sup_open_lead(l))
          and not exists (select 1 from public.call_logs c where c.institution_id = p_institution_id and c.user_id = m.user_id
                          and c.called_at >= day_start);
    end if;
    -- ⏱️ many very short "talked" calls today
    if (r #>> '{short_calls,on}')::boolean then
        return query
        select 'short_calls', 'short_calls:' || c.user_id || ':' || today, c.user_id, null::uuid,
               (array_agg(distinct c.lead_id))[1:50],
               jsonb_build_object('count', count(*), 'seconds', (r #>> '{short_calls,seconds}')::int), today
        from public.call_logs c
        where c.institution_id = p_institution_id and c.deleted_at is null and c.outcome = 'connected' and c.called_at >= day_start
          and coalesce(c.duration_sec, 0) < (r #>> '{short_calls,seconds}')::int
        group by c.user_id
        having count(*) >= (r #>> '{short_calls,calls}')::int;
    end if;
    -- 🚫 many Not Now this week, twice the team average
    if (r #>> '{not_now_high,on}')::boolean then
        return query
        with nn as (
            select l.lost_by as u, count(*)::int as n, (array_agg(l.id))[1:50] as ids
            from public.leads l
            where l.institution_id = p_institution_id and l.lost_at > now() - interval '7 days' and l.lost_by is not null
              and l.deleted_at is null
            group by l.lost_by
        ), avg_ as (select avg(n) as a from nn)
        select 'not_now_high', 'not_now_high:' || nn.u, nn.u, null::uuid, nn.ids,
               jsonb_build_object('count', nn.n, 'team_avg', round((select a from avg_), 1)), null::date
        from nn
        where nn.n >= (r #>> '{not_now_high,count}')::int and nn.n >= 2 * (select a from avg_) and (select count(*) from nn) > 1;
    end if;
    -- ⚖️ far more open leads than the team median
    if (r #>> '{workload,on}')::boolean then
        return query
        with w as (
            select l.assigned_to as u, count(*)::int as n
            from public.leads l
            where l.institution_id = p_institution_id and private.sup_open_lead(l) and l.assigned_to is not null
            group by l.assigned_to
        ), med as (select percentile_cont(0.5) within group (order by n) as m from w)
        select 'workload', 'workload:' || w.u, w.u, null::uuid, '{}'::uuid[],
               jsonb_build_object('count', w.n, 'median', round((select m from med)::numeric, 0)), null::date
        from w
        where (select count(*) from w) > 1 and w.n >= (r #>> '{workload,min}')::numeric
          and w.n >= (r #>> '{workload,ratio}')::numeric * (select m from med);
    end if;
    -- 💸 discount request unanswered
    if (r #>> '{discount_wait,on}')::boolean then
        return query
        select 'discount_wait', 'discount_wait', null::uuid, null::uuid, (array_agg(distinct d.lead_id))[1:50],
               jsonb_build_object('count', count(*), 'days', (r #>> '{discount_wait,days}')::int), null::date
        from public.fee_discounts d
        where d.institution_id = p_institution_id and d.status = 'pending'
          and d.requested_at < now() - make_interval(days => (r #>> '{discount_wait,days}')::int)
        having count(*) > 0;
    end if;
    -- 🏦 no progress for long (10 or more): suggest the Lead Bank
    if (r #>> '{bank_return,on}')::boolean then
        return query
        select 'bank_return', 'bank_return:' || l.assigned_to, l.assigned_to, null::uuid, (array_agg(l.id order by l.created_at))[1:50],
               jsonb_build_object('count', count(*), 'days', (r #>> '{bank_return,days}')::int), null::date
        from public.leads l
        where l.institution_id = p_institution_id and private.sup_open_lead(l) and l.assigned_to is not null
          and coalesce(l.last_contacted_at, l.created_at) < now() - make_interval(days => (r #>> '{bank_return,days}')::int)
        group by l.assigned_to
        having count(*) >= 10;
    end if;
    -- 📥 someone runs low while the bank has new numbers
    if (r #>> '{bank_pull,on}')::boolean
       and exists (select 1 from public.lead_bank b where b.institution_id = p_institution_id and b.status = 'new' and not b.do_not_call) then
        return query
        select 'bank_pull', 'bank_pull:' || m.user_id, m.user_id, null::uuid, '{}'::uuid[],
               jsonb_build_object('count', (select count(*) from public.leads l where l.institution_id = p_institution_id
                                            and l.assigned_to = m.user_id and private.sup_open_lead(l)),
                                  'bank', (select count(*) from public.lead_bank b where b.institution_id = p_institution_id
                                           and b.status = 'new' and not b.do_not_call)), null::date
        from public.memberships m
        where m.institution_id = p_institution_id and m.status = 'active'
          and exists (select 1 from public.leads l where l.institution_id = p_institution_id and l.assigned_to = m.user_id
                      and l.created_at > now() - interval '90 days')
          and (select count(*) from public.leads l where l.institution_id = p_institution_id and l.assigned_to = m.user_id
               and private.sup_open_lead(l)) < (r #>> '{bank_pull,leads}')::int;
    end if;
end
$$;

-- Raise, refresh and close findings. Light runs (every 15 minutes) look only at the light rules; findings of
-- rules not looked at are left as they are.
create or replace function private.supervisor_run(p_institution_id uuid, p_heavy boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    defs jsonb := private.sup_rule_defs();
    cfg jsonb := private.supervisor_setting(p_institution_id);
    tz text := coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka');
    today date := (now() at time zone tz)::date;
    looked text[];
    n_new integer;
    n_fixed integer;
    cands jsonb;
begin
    select array_agg(k) into looked from jsonb_each(defs) d(k, v)
    where (p_heavy or not (v ->> 'heavy')::boolean) and not coalesce((v ->> 'ai')::boolean, false);

    -- the candidates as one value (no temp table, so the linter can follow it)
    select coalesce(jsonb_agg(to_jsonb(x)), '[]') into cands from private.sup_candidates(p_institution_id, p_heavy) x;

    -- snoozed whose time came → open
    update public.supervisor_findings set status = 'open', snooze_until = null, updated_at = now()
    where institution_id = p_institution_id and status = 'snoozed' and snooze_until <= now();

    -- refresh what is still there (a lead handed to someone else takes its finding along)
    update public.supervisor_findings f set user_id = c.user_id, lead_id = c.lead_id, lead_ids = coalesce(c.lead_ids, '{}'),
        info = c.info, updated_at = now()
    from jsonb_to_recordset(cands) as c(rule text, key text, user_id uuid, lead_id uuid, lead_ids uuid[], info jsonb, day date)
    where f.institution_id = p_institution_id and f.key = c.key and f.status in ('open', 'snoozed')
      and (f.user_id is distinct from c.user_id or f.info <> c.info or f.lead_ids <> coalesce(c.lead_ids, '{}'));

    -- gone by itself
    with gone as (
        update public.supervisor_findings f set status = 'fixed', closed_at = now(), updated_at = now()
        where f.institution_id = p_institution_id and f.status in ('open', 'snoozed') and f.rule = any (looked)
          and not exists (select 1 from jsonb_to_recordset(cands) as c(rule text, key text, user_id uuid, lead_id uuid, lead_ids uuid[], info jsonb, day date) where c.key = f.key)
        returning 1)
    select count(*) into n_fixed from gone;

    -- new ones (not marked done today, not marked wrong in the last 30 days)
    with ins as (
        insert into public.supervisor_findings (institution_id, rule, key, user_id, lead_id, lead_ids, severity, audience, info, day)
        select p_institution_id, c.rule, c.key, c.user_id, c.lead_id, coalesce(c.lead_ids, '{}'), defs #>> array[c.rule, 'sev'],
               defs #>> array[c.rule, 'aud'], c.info, c.day
        from jsonb_to_recordset(cands) as c(rule text, key text, user_id uuid, lead_id uuid, lead_ids uuid[], info jsonb, day date)
        where not exists (select 1 from public.supervisor_findings f where f.institution_id = p_institution_id and f.key = c.key
                          and (f.status in ('open', 'snoozed')
                               or (f.status = 'done' and (f.marked_at at time zone tz)::date = today)
                               or (f.status = 'wrong' and f.marked_at > now() - interval '30 days')))
        on conflict do nothing
        returning 1)
    select count(*) into n_new from ins;

    -- a day's finding ends with its day; anything open for over 30 days is too old
    update public.supervisor_findings set status = 'expired', closed_at = now(), updated_at = now()
    where institution_id = p_institution_id and status in ('open', 'snoozed')
      and ((day is not null and day < today) or created_at < now() - interval '30 days');
    -- findings of a rule switched off
    update public.supervisor_findings set status = 'expired', closed_at = now(), updated_at = now()
    where institution_id = p_institution_id and status in ('open', 'snoozed')
      and not coalesce((cfg #>> array['rules', rule, 'on'])::boolean, true);
    delete from public.supervisor_findings where institution_id = p_institution_id and closed_at < now() - interval '60 days';

    insert into public.supervisor_runs (institution_id, last_run, last_heavy, last_new, last_fixed)
    values (p_institution_id, now(), case when p_heavy then now() end, n_new, n_fixed)
    on conflict (institution_id) do update set last_run = now(),
        last_heavy = case when p_heavy then now() else public.supervisor_runs.last_heavy end,
        last_new = n_new, last_fixed = n_fixed;
    return jsonb_build_object('new', n_new, 'fixed', n_fixed,
        'open', (select count(*) from public.supervisor_findings where institution_id = p_institution_id and status = 'open'));
end
$$;

-- ---------------------------------------------------------------------------
-- The app
-- ---------------------------------------------------------------------------

create or replace function private.sup_require()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.is_active_member() then
        raise exception 'Not a member.' using errcode = '42501';
    end if;
    if not private.sup_on(inst) then
        raise exception 'The supervisor is off. Turn it on in Settings.' using errcode = '22023';
    end if;
    return inst;
end
$$;

create or replace function private.sup_finding_json(f public.supervisor_findings)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', f.id, 'rule', f.rule, 'severity', f.severity, 'audience', f.audience, 'status', f.status,
        'user_id', f.user_id, 'user_name', case when f.user_id is not null then private.person_name(f.user_id) end,
        'lead_id', f.lead_id, 'lead_count', cardinality(f.lead_ids),
        'leads', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name) order by l.name), '[]')
                  from public.leads l where l.id = any (f.lead_ids[1:50]) and l.deleted_at is null),
        'info', f.info, 'day', f.day, 'snooze_until', f.snooze_until, 'created_at', f.created_at,
        'mine', f.user_id = auth.uid())
$$;

-- Findings I may see. Scope: mine, team (managers: everyone I look after but me) or all; one person; severity.
create or replace function public.supervisor_findings_list(p_scope text default 'mine', p_user uuid default null,
    p_severity text default null, p_snoozed boolean default false)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_require();
    me uuid := auth.uid();
begin
    if p_user is not null and not public.sup_can_see(p_user) then
        raise exception 'You cannot see this person.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(private.sup_finding_json(f)
                order by array_position(array['urgent', 'today', 'improve'], f.severity), f.created_at desc), '[]')
            from (select * from public.supervisor_findings f
                  where f.institution_id = inst
                    and f.status = any (case when coalesce(p_snoozed, false) then array['open', 'snoozed'] else array['open'] end)
                    and (p_severity is null or f.severity = p_severity)
                    and (p_user is null or f.user_id = p_user)
                    and case coalesce(p_scope, 'mine')
                          when 'mine' then f.user_id = me and f.audience = 'own'
                          when 'team' then f.user_id is distinct from me
                          else true end
                    and (public.sup_is_admin()
                         or (f.audience = 'own' and f.user_id = me)
                         or (f.audience in ('own', 'managers') and private.in_my_team(inst, f.user_id)))
                  order by f.created_at desc
                  limit 300) f);
end
$$;

-- done / wrong / snoozed (1–7 days) / open (a snoozed one now). Only admins may mark their own finding
-- wrong; for others it counts as done.
create or replace function public.supervisor_mark(p_ids uuid[], p_status text, p_days integer default 1)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_require();
    me uuid := auth.uid();
    admin boolean := public.sup_is_admin();
    f public.supervisor_findings;
    n integer := 0;
    st text;
begin
    if p_status not in ('done', 'wrong', 'snoozed', 'open') then
        raise exception 'Bad status.' using errcode = '22023';
    end if;
    for f in select * from public.supervisor_findings where id = any (p_ids) and institution_id = inst for update loop
        continue when not (admin or (f.audience = 'own' and f.user_id = me)
                           or (f.audience in ('own', 'managers') and private.in_my_team(inst, f.user_id)));
        st := p_status;
        if st = 'wrong' and not admin then
            st := 'done';
        end if;
        if st = 'open' then
            continue when f.status not in ('snoozed', 'done', 'wrong')
                or exists (select 1 from public.supervisor_findings g where g.institution_id = inst and g.key = f.key
                           and g.id <> f.id and g.status in ('open', 'snoozed'));
            update public.supervisor_findings set status = 'open', snooze_until = null, closed_at = null, marked_by = me,
                marked_at = now(), updated_at = now() where id = f.id;
        elsif st = 'snoozed' then
            continue when f.status not in ('open', 'snoozed');
            update public.supervisor_findings set status = 'snoozed',
                snooze_until = now() + make_interval(days => least(greatest(coalesce(p_days, 1), 1), 7)),
                marked_by = me, marked_at = now(), updated_at = now() where id = f.id;
        else
            continue when f.status not in ('open', 'snoozed');
            update public.supervisor_findings set status = st, snooze_until = null, closed_at = now(), marked_by = me,
                marked_at = now(), updated_at = now() where id = f.id;
        end if;
        n := n + 1;
    end loop;
    return n;
end
$$;

create or replace function public.supervisor_check_now()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_require();
begin
    if not public.sup_is_admin() then
        raise exception 'Only admins can run the supervisor now.' using errcode = '42501';
    end if;
    if not pg_try_advisory_xact_lock(hashtext('supervisor:' || inst::text)) then
        raise exception 'The supervisor is already looking. Try again in a minute.' using errcode = '55P03';
    end if;
    return private.supervisor_run(inst, true);
end
$$;

-- The hour (local) this lead usually answers, from 2 or more talks.
create or replace function private.sup_answer_hour(p_lead_id uuid, p_tz text)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select h from (
        select extract(hour from c.called_at at time zone p_tz)::int as h, count(*) as n, sum(count(*)) over () as total
        from public.call_logs c where c.lead_id = p_lead_id and c.outcome = 'connected' and c.deleted_at is null
        group by 1) x
    where total >= 2 order by n desc, h limit 1
$$;

-- Today's call list for a person (me, or someone I look after), most important first:
-- ⏰ follow-ups due today or late, 🆕 new leads not called, 🏫 visits today, 🎯 high score quiet 2+ days.
create or replace function public.supervisor_tasks(p_user uuid default null, p_limit integer default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_require();
    who uuid := coalesce(p_user, auth.uid());
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    today date := (now() at time zone tz)::date;
    day_end_ timestamptz := ((today + 1)::timestamp at time zone tz);
    day_start timestamptz := (today::timestamp at time zone tz);
    golden integer := (private.supervisor_setting(inst) ->> 'golden_score')::int;
begin
    if not public.sup_can_see(who) then
        raise exception 'You cannot see this person.' using errcode = '42501';
    end if;
    return (with t as (
        select 1 as prio, 'follow_up' as kind, l.id, l.name, f.due_at as at, f.note as why, f.due_at < now() as late, l.course_ids
        from public.follow_ups f join public.leads l on l.id = f.lead_id
        where f.institution_id = inst and f.status = 'pending' and f.due_at < day_end_ and f.due_at > now() - interval '14 days'
          and l.assigned_to = who and private.sup_open_lead(l)
        union all
        select 2, 'new', l.id, l.name, l.created_at, null, false, l.course_ids
        from public.leads l
        where l.institution_id = inst and l.assigned_to = who and private.sup_open_lead(l)
          and coalesce(l.call_attempts, 0) = 0 and l.last_contacted_at is null and l.created_at > now() - interval '14 days'
        union all
        select 3, 'visit', l.id, l.name, v.planned_at, v.note, false, l.course_ids
        from public.lead_visits v join public.leads l on l.id = v.lead_id
        where v.institution_id = inst and v.status = 'planned' and v.planned_at >= day_start and v.planned_at < day_end_
          and l.assigned_to = who and l.deleted_at is null
        union all
        select 4, 'golden', l.id, l.name, l.last_contacted_at, null, false, l.course_ids
        from public.leads l
        left join public.lead_chances ch on ch.lead_id = l.id
        where l.institution_id = inst and l.assigned_to = who and private.sup_open_lead(l)
          and (coalesce(l.score, 0) >= golden or l.rating = 'hot' or ch.level = 'hot')
          and coalesce(l.last_contacted_at, l.created_at) < now() - interval '2 days'
          and not exists (select 1 from public.follow_ups f where f.lead_id = l.id and f.status = 'pending' and f.due_at > now())
    ), one as (
        -- a lead once, at its most important reason
        select distinct on (id) * from t
        where private.user_sees_courses(inst, auth.uid(), course_ids)
        order by id, prio, at
    )
    select coalesce(jsonb_agg(jsonb_build_object('kind', kind, 'lead_id', id, 'name', name, 'at', at, 'why', why, 'late', late,
                                                 'answer_hour', private.sup_answer_hour(id, tz))
                              order by prio, at nulls last), '[]')
    from (select * from one order by prio, at nulls last limit least(greatest(coalesce(p_limit, 50), 1), 200)) x);
end
$$;

create or replace function public.supervisor_home()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    me uuid := auth.uid();
    cfg jsonb;
    mgr boolean;
    admin boolean;
begin
    if not public.is_active_member() or not private.sup_on(inst) then
        return jsonb_build_object('on', false);
    end if;
    cfg := private.supervisor_setting(inst);
    mgr := public.sup_is_manager();
    admin := public.sup_is_admin();
    return jsonb_build_object(
        'on', true, 'manager', mgr, 'admin', admin,
        'mine', (select jsonb_build_object(
                     'urgent', count(*) filter (where severity = 'urgent'),
                     'today', count(*) filter (where severity = 'today'),
                     'improve', count(*) filter (where severity = 'improve'))
                 from public.supervisor_findings
                 where institution_id = inst and status = 'open' and user_id = me and audience = 'own'),
        'team', case when mgr then (select jsonb_build_object(
                     'urgent', count(*) filter (where severity = 'urgent'),
                     'today', count(*) filter (where severity = 'today'),
                     'improve', count(*) filter (where severity = 'improve'))
                 from public.supervisor_findings f
                 where f.institution_id = inst and f.status = 'open' and f.user_id is distinct from me
                   and (admin or (f.audience in ('own', 'managers') and private.in_my_team(inst, f.user_id)))) end,
        'findings', (select coalesce(jsonb_agg(private.sup_finding_json(f)), '[]') from (
                         select * from public.supervisor_findings
                         where institution_id = inst and status = 'open' and user_id = me and audience = 'own'
                         order by array_position(array['urgent', 'today', 'improve'], severity), created_at desc limit 3) f),
        'tasks', (select coalesce(jsonb_agg(e), '[]') from (
                      select e from jsonb_array_elements(public.supervisor_tasks(me, 5)) e) x),
        'ai', jsonb_build_object('on', (cfg #>> '{ai,enabled}')::boolean and private.module_enabled(inst, 'ai'),
                                 'chat', (cfg #>> '{ai,chat}')::boolean, 'ask', (cfg #>> '{ai,ask}')::boolean));
end
$$;

-- Each person I look after (managers): today's calls and talks, late follow-ups, open leads and open findings.
create or replace function public.supervisor_team()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_require();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    day_start timestamptz := (((now() at time zone tz)::date)::timestamp at time zone tz);
    admin boolean := public.sup_is_admin();
begin
    if not public.sup_is_manager() then
        raise exception 'Only Team Leads and admins see the team.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(p order by (p ->> 'findings')::int desc, p ->> 'name'), '[]') from (
        select jsonb_build_object('user_id', m.user_id, 'name', private.person_name(m.user_id), 'me', m.user_id = auth.uid(),
            'calls', (select count(*) from public.call_logs c where c.institution_id = inst and c.user_id = m.user_id
                      and c.deleted_at is null and c.called_at >= day_start),
            'talks', (select count(*) from public.call_logs c where c.institution_id = inst and c.user_id = m.user_id
                      and c.deleted_at is null and c.outcome = 'connected' and c.called_at >= day_start),
            'late', (select count(*) from public.follow_ups f join public.leads l on l.id = f.lead_id
                     where f.institution_id = inst and f.status = 'pending' and f.due_at < now() and f.due_at > now() - interval '14 days'
                       and l.assigned_to = m.user_id and private.sup_open_lead(l)),
            'open_leads', (select count(*) from public.leads l where l.institution_id = inst and l.assigned_to = m.user_id
                           and private.sup_open_lead(l)),
            'findings', (select count(*) from public.supervisor_findings f where f.institution_id = inst and f.status = 'open'
                         and f.user_id = m.user_id and (admin or f.audience <> 'admins'))) as p
        from public.memberships m
        where m.institution_id = inst and m.status = 'active'
          and (admin or m.team_lead_id = auth.uid() or m.user_id = auth.uid())) x);
end
$$;

-- How often each rule was right in the last N days (done vs wrong marks).
create or replace function public.supervisor_rule_stats(p_days integer default 30)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_require();
begin
    if not public.sup_is_admin() then
        raise exception 'Only admins see the rule numbers.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(jsonb_build_object('rule', rule, 'raised', raised, 'done', done, 'wrong', wrong, 'fixed', fixed,
                                                         'right_pct', case when done + wrong > 0 then round(100.0 * done / (done + wrong)) end)
                                      order by raised desc), '[]')
            from (select rule, count(*) as raised, count(*) filter (where status = 'done') as done,
                         count(*) filter (where status = 'wrong') as wrong, count(*) filter (where status = 'fixed') as fixed
                  from public.supervisor_findings
                  where institution_id = inst and created_at > now() - make_interval(days => least(greatest(coalesce(p_days, 30), 1), 60))
                  group by rule) x);
end
$$;

-- ---------------------------------------------------------------------------
-- 🌅 Morning brief and 🌙 day-end summary
-- ---------------------------------------------------------------------------

create or replace function private.supervisor_send_briefs(p_institution_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    tz text := coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka');
    today date := (now() at time zone tz)::date;
    day_end_ timestamptz := ((today + 1)::timestamp at time zone tz);
    day_start timestamptz := (today::timestamp at time zone tz);
    r record;
    sent integer := 0;
    en text;
    bn text;
begin
    for r in
        select m.user_id,
               (select count(*) from public.follow_ups f join public.leads l on l.id = f.lead_id
                where f.institution_id = p_institution_id and f.status = 'pending' and f.due_at < day_end_
                  and f.due_at > now() - interval '14 days' and l.assigned_to = m.user_id and private.sup_open_lead(l))::int as fu,
               (select count(*) from public.leads l where l.institution_id = p_institution_id and l.assigned_to = m.user_id
                and private.sup_open_lead(l) and coalesce(l.call_attempts, 0) = 0 and l.last_contacted_at is null
                and l.created_at > now() - interval '14 days')::int as nw,
               (select count(*) from public.lead_visits v join public.leads l on l.id = v.lead_id
                where v.institution_id = p_institution_id and v.status = 'planned' and v.planned_at >= day_start
                  and v.planned_at < day_end_ and l.assigned_to = m.user_id)::int as vs,
               (select count(*) from public.supervisor_findings f where f.institution_id = p_institution_id and f.status = 'open'
                and f.user_id = m.user_id and f.audience = 'own' and f.severity = 'urgent')::int as urg
        from public.memberships m
        where m.institution_id = p_institution_id and m.status = 'active'
          and exists (select 1 from public.leads l where l.institution_id = p_institution_id and l.assigned_to = m.user_id
                      and private.sup_open_lead(l))
    loop
        continue when r.fu + r.nw + r.vs + r.urg = 0;
        en := concat_ws(' · ', case when r.fu > 0 then r.fu || ' follow-ups' end, case when r.nw > 0 then r.nw || ' new leads' end,
                        case when r.vs > 0 then r.vs || ' visits' end, case when r.urg > 0 then r.urg || ' urgent' end);
        bn := concat_ws(' · ', case when r.fu > 0 then r.fu || 'টি follow-up' end, case when r.nw > 0 then r.nw || 'টি নতুন লিড' end,
                        case when r.vs > 0 then r.vs || 'টি ভিজিট' end, case when r.urg > 0 then r.urg || 'টি জরুরি' end);
        perform private.notify_i18n(p_institution_id, r.user_id, 'supervisor',
            jsonb_build_object('en', jsonb_build_object('title', '🌅 Today''s work', 'body', en),
                               'bn', jsonb_build_object('title', '🌅 আজকের কাজ', 'body', bn)),
            jsonb_build_object('route', '/supervisor', 'tab', 'today'), 'sup:brief:' || today, false);
        sent := sent + 1;
    end loop;
    return sent;
end
$$;

-- Team Leads get their team, admins everyone (an admin who also leads a team gets one message, about everyone).
create or replace function private.supervisor_send_day_end(p_institution_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    cfg jsonb := private.supervisor_setting(p_institution_id);
    tz text := coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka');
    today date := (now() at time zone tz)::date;
    day_start timestamptz := (today::timestamp at time zone tz);
    mgr record;
    s record;
    sent integer := 0;
    en text;
    bn text;
begin
    for mgr in
        select m.user_id, private.is_admin_member(p_institution_id, m.user_id) as admin
        from public.memberships m
        where m.institution_id = p_institution_id and m.status = 'active'
          and ((private.is_admin_member(p_institution_id, m.user_id) and (cfg ->> 'day_end_admins')::boolean)
               or ((cfg ->> 'day_end_team_lead')::boolean and exists (select 1 from public.memberships t
                   where t.institution_id = p_institution_id and t.team_lead_id = m.user_id and t.status = 'active')))
    loop
        with people as (
            select t.user_id from public.memberships t
            where t.institution_id = p_institution_id and t.status = 'active'
              and (mgr.admin or t.team_lead_id = mgr.user_id)
        )
        select (select count(*) from public.call_logs c where c.institution_id = p_institution_id and c.deleted_at is null
                and c.called_at >= day_start and c.user_id in (select user_id from people))::int as calls,
               (select count(*) from public.leads l where l.institution_id = p_institution_id and l.admitted_at >= day_start
                and l.cancelled_at is null and (l.assigned_to in (select user_id from people) or l.admitted_by in (select user_id from people)))::int as admitted,
               (select count(*) from public.follow_ups f join public.leads l on l.id = f.lead_id
                where f.institution_id = p_institution_id and f.status = 'pending' and f.due_at >= day_start and f.due_at < now()
                  and l.assigned_to in (select user_id from people))::int as missed,
               (select string_agg(private.person_name(x.u), ', ' order by private.person_name(x.u)) from (
                    select distinct l.assigned_to as u from public.follow_ups f join public.leads l on l.id = f.lead_id
                    where f.institution_id = p_institution_id and f.status = 'pending' and f.due_at >= day_start and f.due_at < now()
                      and l.assigned_to in (select user_id from people) limit 5) x) as missed_who,
               (select string_agg(private.person_name(p.user_id), ', ' order by private.person_name(p.user_id)) from people p
                where exists (select 1 from public.leads l where l.institution_id = p_institution_id and l.assigned_to = p.user_id
                              and private.sup_open_lead(l))
                  and not exists (select 1 from public.call_logs c where c.institution_id = p_institution_id and c.user_id = p.user_id
                                  and c.called_at >= day_start)) as no_calls
        into s;
        en := s.calls || ' calls · ' || s.admitted || ' admitted · ' || s.missed || ' follow-ups missed'
              || coalesce(' (' || s.missed_who || ')', '') || coalesce('. No calls today: ' || s.no_calls, '');
        bn := s.calls || 'টি কল · ' || s.admitted || 'টি ভর্তি · ' || s.missed || 'টি follow-up মিস'
              || coalesce(' (' || s.missed_who || ')', '') || coalesce('। আজ কোনো কল নেই: ' || s.no_calls, '');
        perform private.notify_i18n(p_institution_id, mgr.user_id, 'supervisor',
            jsonb_build_object('en', jsonb_build_object('title', '🌙 Today''s summary', 'body', left(en, 400)),
                               'bn', jsonb_build_object('title', '🌙 আজকের সারাংশ', 'body', left(bn, 400))),
            jsonb_build_object('route', '/supervisor', 'tab', 'team'), 'sup:dayend:' || today, false);
        sent := sent + 1;
    end loop;
    return sent;
end
$$;

-- ---------------------------------------------------------------------------
-- supervisor-tick (every 15 minutes)
-- ---------------------------------------------------------------------------

create or replace function private.supervisor_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid;
    cfg jsonb;
    run public.supervisor_runs;
    tz text;
    today date;
    hr integer;
    working boolean;
    n integer := 0;
begin
    if not pg_try_advisory_xact_lock(hashtext('supervisor-tick')) then
        return 0;
    end if;
    for inst in
        select i.id from public.institutions i
        where i.status in ('active', 'trial', 'past_due', 'grace') and private.sup_on(i.id)
    loop
        begin
            cfg := private.supervisor_setting(inst);
            select * into run from public.supervisor_runs where institution_id = inst;
            tz := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
            today := (now() at time zone tz)::date;
            hr := extract(hour from now() at time zone tz)::int;
            working := private.is_working_day(inst, today) and not ((cfg -> 'off_days') @> to_jsonb(extract(dow from today)::int));
            perform private.supervisor_run(inst, run.last_heavy is null or run.last_heavy < now() - interval '55 minutes');
            if working and (cfg ->> 'brief')::boolean and hr >= (cfg ->> 'start_hour')::int and hr < (cfg ->> 'end_hour')::int
               and run.brief_day is distinct from today then
                perform private.supervisor_send_briefs(inst);
                update public.supervisor_runs set brief_day = today where institution_id = inst;
            end if;
            if working and (cfg ->> 'day_end')::boolean and hr >= (cfg ->> 'end_hour')::int and run.day_end_day is distinct from today then
                perform private.supervisor_send_day_end(inst);
                update public.supervisor_runs set day_end_day = today where institution_id = inst;
            end if;
            n := n + 1;
        exception when others then
            raise warning 'supervisor_tick %: %', inst, sqlerrm;
        end;
    end loop;
    return n;
end
$$;

do $$
begin
    if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
        create extension if not exists pg_cron;
        perform cron.schedule('supervisor-tick', '*/15 * * * *', 'select private.supervisor_tick()');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.supervisor_setting(), public.sup_is_admin(), public.sup_is_manager(), public.sup_can_see(uuid),
    public.supervisor_findings_list(text, uuid, text, boolean), public.supervisor_mark(uuid[], text, integer),
    public.supervisor_check_now(), public.supervisor_tasks(uuid, integer), public.supervisor_home(), public.supervisor_team(),
    public.supervisor_rule_stats(integer)
    from public, anon;
grant execute on function public.supervisor_setting(), public.sup_is_admin(), public.sup_is_manager(), public.sup_can_see(uuid),
    public.supervisor_findings_list(text, uuid, text, boolean), public.supervisor_mark(uuid[], text, integer),
    public.supervisor_check_now(), public.supervisor_tasks(uuid, integer), public.supervisor_home(), public.supervisor_team(),
    public.supervisor_rule_stats(integer)
    to authenticated;
revoke execute on function private.sup_rule_defs(), private.sup_clamp(jsonb, numeric, numeric, numeric), private.sup_bool(jsonb, boolean),
    private.supervisor_setting(uuid), private.sup_on(uuid), private.sup_open_lead(public.leads), private.sup_candidates(uuid, boolean),
    private.supervisor_run(uuid, boolean), private.sup_require(), private.sup_finding_json(public.supervisor_findings),
    private.sup_answer_hour(uuid, text), private.supervisor_send_briefs(uuid), private.supervisor_send_day_end(uuid),
    private.supervisor_tick()
    from public, anon, authenticated;
