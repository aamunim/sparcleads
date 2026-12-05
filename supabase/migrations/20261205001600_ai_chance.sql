-- 7-B: AI lead chance (§7.1 6.4, §7.2): for each open lead, the chance of admission (0–100, hot ≥ 60, warm ≥ 30,
-- cold), with why, doubts, objections, next steps, what to say, the best time to call and when to call next.
-- Queued by "Check now", automatically after a call or note, by the daily run and by admin groups; worked by
-- the `ai-worker` Edge Function through the plan of 7-A (D204). D205.

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('ai_chance',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"},
        "mode": {"type": "string", "enum": ["claude", "gemini", "gemini_then_claude", "compare"]},
        "model": {"type": "string", "enum": ["claude-sonnet-5-5", "claude-haiku-5-5"]},
        "effort": {"type": "string", "enum": ["low", "medium", "high"]},
        "auto": {"type": "boolean"},
        "window_days": {"type": "integer", "enum": [60, 90, 180, 365]},
        "daily_auto_limit": {"type": "integer", "enum": [50, 100, 300, 500, 1000]},
        "daily_run": {"type": "object", "additionalProperties": false, "properties": {
            "on": {"type": "boolean"},
            "hour": {"type": "integer", "enum": [6, 7, 8, 9, 10, 12, 14, 17, 20]},
            "changed": {"type": "boolean"},
            "never": {"type": "boolean"},
            "older": {"type": "boolean"},
            "older_days": {"type": "integer", "enum": [7, 15, 30]}}},
        "view": {"type": "object", "additionalProperties": false, "properties": {
            "all": {"type": "boolean"},
            "roles": {"type": "array", "items": {"type": "string", "pattern": "^[a-z][a-z0-9_]{1,39}$"}, "maxItems": 50},
            "people": {"type": "array", "items": {"type": "string", "format": "uuid"}, "maxItems": 200}}},
        "guidance": {"type": "string", "maxLength": 2000}}}',
     '{"enabled": true, "mode": "claude", "model": "claude-sonnet-5-5", "effort": "medium", "auto": true, "window_days": 180,
       "daily_auto_limit": 100, "daily_run": {"on": true, "hour": 7, "changed": true, "never": false, "older": false, "older_days": 15},
       "view": {"all": true, "roles": [], "people": []}, "guidance": ""}',
     'AI chance of admission (§7.1 6.4): on/off, which AI, Claude model and effort, automatic looks, the daily run, the daily limit, who sees it and what the AI should know about the college.',
     'settings.manage');

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

-- One row per lead: the queue state and the answer that counts (Claude's in compare mode).
create table public.lead_chances (
    lead_id uuid primary key references public.leads (id) on delete cascade,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    -- pending (waits for due_at) → working → done | failed; idle = nothing queued
    status text not null default 'pending' check (status in ('idle', 'pending', 'working', 'done', 'failed')),
    due_at timestamptz,
    -- the queued request: check (a person asked), group_now, group (admin groups) or auto
    queue_kind text check (queue_kind in ('check', 'group_now', 'group', 'auto')),
    requested_by uuid references auth.users (id) on delete set null,
    stale boolean not null default false,
    tries integer not null default 0,
    last_kind text check (last_kind in ('check', 'group_now', 'group', 'auto')),
    chance integer check (chance between 0 and 100),
    level text check (level in ('hot', 'warm', 'cold')),
    level_rank integer generated always as (case level when 'hot' then 3 when 'warm' then 2 when 'cold' then 1 else 0 end) stored,
    prev_chance integer check (prev_chance between 0 and 100),
    summary text check (length(summary) <= 2000),
    good jsonb not null default '[]',
    risks jsonb not null default '[]',
    objections jsonb not null default '[]',
    actions jsonb not null default '[]',
    script jsonb not null default '[]',
    best_time text check (length(best_time) <= 200),
    next_call_days integer check (next_call_days between 0 and 60),
    next_call_why text check (length(next_call_why) <= 500),
    model text check (length(model) <= 80),
    provider text check (provider in ('claude', 'gemini')),
    side_note text check (length(side_note) <= 300),
    started_at timestamptz,
    done_at timestamptz,
    error text check (length(error) <= 500),
    updated_at timestamptz not null default now()
);
create index lead_chances_queue_idx on public.lead_chances (due_at) where status = 'pending';
create index lead_chances_inst_idx on public.lead_chances (institution_id, level_rank desc, chance desc);
create index lead_chances_done_idx on public.lead_chances (institution_id, done_at desc);

-- Every provider's last answer, so compare mode can show both (§7.2).
create table public.lead_chance_answers (
    lead_id uuid not null references public.leads (id) on delete cascade,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    provider text not null check (provider in ('claude', 'gemini')),
    chance integer not null check (chance between 0 and 100),
    level text not null check (level in ('hot', 'warm', 'cold')),
    answer jsonb not null default '{}',
    model text check (length(model) <= 80),
    done_at timestamptz not null default now(),
    primary key (lead_id, provider)
);
create index lead_chance_answers_inst_idx on public.lead_chance_answers (institution_id);

-- "Check now" and "many leads" asks, for the per-person hourly limits.
create table public.ai_chance_requests (
    id bigint generated always as identity primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    leads integer not null default 1,
    many boolean not null default false,
    created_at timestamptz not null default now()
);
create index ai_chance_requests_user_idx on public.ai_chance_requests (user_id, created_at desc);

-- The last daily run per institution.
create table public.ai_chance_runs (
    institution_id uuid primary key references public.institutions (id) on delete cascade,
    last_daily date,
    last_daily_at timestamptz,
    last_daily_queued integer not null default 0
);

alter table public.lead_chances enable row level security;
alter table public.lead_chance_answers enable row level security;
alter table public.ai_chance_requests enable row level security;
alter table public.ai_chance_runs enable row level security;
revoke all on public.lead_chances, public.lead_chance_answers, public.ai_chance_requests, public.ai_chance_runs from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Settings and who may see
-- ---------------------------------------------------------------------------

create or replace function private.ai_chance_cfg(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(private.setting(p_institution_id, 'ai_chance'), '{}')
$$;

-- The chance is shown when the AI module is on and this person is in "who sees the chance" (admins always).
create or replace function public.ai_chance_can_view()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(public.is_active_member() and private.module_enabled(public.current_institution_id(), 'ai')
        and (public.has_permission('settings.manage')
             or coalesce((v ->> 'all')::boolean, true)
             or coalesce(v -> 'roles' ? public.current_role_key(), false)
             or coalesce(v -> 'people' ? auth.uid()::text, false)), false)
    from (select private.ai_chance_cfg(public.current_institution_id()) -> 'view' as v) x
$$;

create policy lead_chances_select on public.lead_chances for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.ai_chance_can_view())
           and exists (select 1 from public.leads l where l.id = lead_id));
create policy lead_chance_answers_select on public.lead_chance_answers for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.ai_chance_can_view())
           and exists (select 1 from public.leads l where l.id = lead_id));
grant select on public.lead_chances, public.lead_chance_answers to authenticated;

-- The plan for the chance feature (7-A ai_feature_plan with the chance mode).
create or replace function private.ai_chance_plan(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select private.ai_feature_plan(p_institution_id, coalesce(private.ai_chance_cfg(p_institution_id) ->> 'mode', 'claude'))
$$;

-- Ready: the module is on, the chance is switched on and at least one AI of its mode can answer.
create or replace function private.ai_chance_ready(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select private.module_enabled(p_institution_id, 'ai')
       and coalesce((private.ai_chance_cfg(p_institution_id) ->> 'enabled')::boolean, true)
       and jsonb_array_length(private.ai_chance_plan(p_institution_id) -> 'providers') > 0
$$;

create or replace function private.ai_chance_level(p_chance integer)
returns text
language sql
immutable
set search_path = ''
as $$
    select case when p_chance >= 60 then 'hot' when p_chance >= 30 then 'warm' else 'cold' end
$$;

-- Something new about the lead since a time: a call or message, a note, a visit, a stage move or a hand-over.
create or replace function private.ai_chance_changed(p_lead_id uuid, p_since timestamptz)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select p_since is null
        or exists (select 1 from public.call_logs c where c.lead_id = p_lead_id and c.deleted_at is null and c.created_at > p_since)
        or exists (select 1 from public.lead_activity a where a.lead_id = p_lead_id and a.created_at > p_since
                   and a.action in ('note', 'note_added', 'note_edited', 'visit_done', 'visit_planned', 'visit_missed', 'stage',
                                    'stage_changed', 'reopened', 'assigned', 'handover', 'fee_payment', 'paper_received'))
$$;

-- The next daily-run hour (institution time), as an instant: today's when still ahead, else tomorrow's.
create or replace function private.ai_chance_next_run(p_institution_id uuid)
returns timestamptz
language sql
stable
security definer
set search_path = ''
as $$
    select case when t > now() then t else t + interval '1 day' end
    from (select ((now() at time zone i.time_zone)::date + make_interval(hours => coalesce((private.ai_chance_cfg(i.id) #>> '{daily_run,hour}')::int, 7)))
                 at time zone i.time_zone as t
          from public.institutions i where i.id = p_institution_id) x
$$;

-- Puts a lead in the queue (or moves its turn earlier). A lead being worked on is marked stale and looked at
-- again afterwards. Kinds rank check > group_now > group > auto.
create or replace function private.ai_chance_enqueue(p_institution_id uuid, p_lead_id uuid, p_kind text, p_due timestamptz,
    p_by uuid default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    rank_new integer := array_position(array['auto', 'group', 'group_now', 'check'], p_kind);
begin
    insert into public.lead_chances (lead_id, institution_id, status, due_at, queue_kind, requested_by, tries)
    values (p_lead_id, p_institution_id, 'pending', p_due, p_kind, p_by, 0)
    on conflict (lead_id) do update set
        status = case when public.lead_chances.status = 'working' then 'working' else 'pending' end,
        stale = public.lead_chances.status = 'working' or public.lead_chances.stale,
        due_at = case when public.lead_chances.status = 'pending' then least(public.lead_chances.due_at, excluded.due_at)
                      else excluded.due_at end,
        queue_kind = case when public.lead_chances.status in ('pending', 'working')
                               and coalesce(array_position(array['auto', 'group', 'group_now', 'check'], public.lead_chances.queue_kind), 0) > rank_new
                          then public.lead_chances.queue_kind else excluded.queue_kind end,
        requested_by = coalesce(excluded.requested_by, public.lead_chances.requested_by),
        tries = case when public.lead_chances.status = 'working' then public.lead_chances.tries else 0 end,
        error = null,
        updated_at = now();
end
$$;

-- ---------------------------------------------------------------------------
-- Automatic looks (after a call or a note) and closing
-- ---------------------------------------------------------------------------

create or replace function private.ai_chance_auto(p_institution_id uuid, p_lead_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    cfg jsonb;
    done timestamptz;
    tz text;
begin
    if not private.module_enabled(p_institution_id, 'ai') then
        return;
    end if;
    cfg := private.ai_chance_cfg(p_institution_id);
    if not coalesce((cfg ->> 'enabled')::boolean, true) or not coalesce((cfg ->> 'auto')::boolean, true) then
        return;
    end if;
    if not exists (select 1 from public.leads l where l.id = p_lead_id and l.closed_at is null and l.deleted_at is null
                   and l.merged_into is null and l.banked_at is null) then
        return;
    end if;
    select c.done_at into done from public.lead_chances c where c.lead_id = p_lead_id;
    select time_zone into tz from public.institutions where id = p_institution_id;
    -- a burst of calls and notes becomes one look in 3 minutes; a lead already looked at today waits for the daily hour
    perform private.ai_chance_enqueue(p_institution_id, p_lead_id, 'auto',
        case when done is not null and (done at time zone tz)::date = (now() at time zone tz)::date
             then private.ai_chance_next_run(p_institution_id) else now() + interval '3 minutes' end);
end
$$;

create or replace function private.ai_chance_on_calls()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.deleted_at is null then
        perform private.ai_chance_auto(new.institution_id, new.lead_id);
    end if;
    return null;
end
$$;

create or replace function private.ai_chance_on_activity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.action in ('note', 'note_added', 'visit_done') then
        perform private.ai_chance_auto(new.institution_id, new.lead_id);
    end if;
    return null;
end
$$;

-- A closed lead (admitted or lost) leaves the queue; its last answer is kept to measure accuracy.
create or replace function private.ai_chance_on_close()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.closed_at is not null or new.deleted_at is not null or new.merged_into is not null or new.banked_at is not null then
        delete from public.lead_chances where lead_id = new.id and chance is null and status in ('pending', 'failed');
        update public.lead_chances set status = 'done', queue_kind = null, stale = false, due_at = null
        where lead_id = new.id and status = 'pending';
    end if;
    return null;
end
$$;

create trigger call_logs_ai_chance after insert on public.call_logs
    for each row execute function private.ai_chance_on_calls();
create trigger lead_activity_ai_chance after insert on public.lead_activity
    for each row execute function private.ai_chance_on_activity();
-- (not "update of": closed_at is set by a before trigger when the stage moves)
create trigger leads_ai_chance_close after update on public.leads
    for each row when ((new.closed_at is not null and old.closed_at is null) or (new.deleted_at is not null and old.deleted_at is null)
                       or (new.merged_into is not null and old.merged_into is null) or (new.banked_at is not null and old.banked_at is null))
    execute function private.ai_chance_on_close();

-- ---------------------------------------------------------------------------
-- What the AI is given (people as codes, phones and e-mails masked)
-- ---------------------------------------------------------------------------

create or replace function private.ai_chance_input(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    l public.leads;
    tz text;
    win integer;
    since timestamptz;
    ev_json jsonb;
    people jsonb;
    hours jsonb;
    similar_ jsonb;
begin
    select * into l from public.leads where id = p_lead_id;
    if not found then
        return null;
    end if;
    select time_zone into tz from public.institutions where id = l.institution_id;
    win := coalesce((private.ai_chance_cfg(l.institution_id) ->> 'window_days')::int, 180);
    since := now() - make_interval(days => win);

    -- every event in the window (the newest 80, given oldest first), people as codes P1, P2… in order of first appearance
    with ev0 as (
        select c.called_at as at, c.user_id as who, null::uuid as to_user,
               case when c.channel = 'whatsapp' then 'whatsapp' when c.channel = 'sms' then 'sms' else 'call' end as kind,
               jsonb_strip_nulls(jsonb_build_object('direction', c.direction, 'result', c.outcome,
                   'minutes', case when c.duration_sec > 0 then round(c.duration_sec / 60.0, 1) end,
                   'note', nullif(left(public.ai_mask(c.notes), 600), ''))) as detail
        from public.call_logs c where c.lead_id = p_lead_id and c.deleted_at is null and c.called_at >= since
        union all
        select a.created_at, a.user_id, null::uuid,
               case when a.action in ('note', 'note_added') then 'note' when a.action in ('stage', 'stage_changed') then 'stage'
                    else a.action end,
               jsonb_strip_nulls(jsonb_build_object(
                   'text', nullif(left(public.ai_mask(coalesce(a.details ->> 'text', a.details ->> 'note')), 600), ''),
                   'to', (select coalesce(s.name, s.key) from public.pipeline_stages s
                          where s.id::text = coalesce(a.details ->> 'to_stage_id', a.details ->> 'stage_id')),
                   'reason', nullif(left(public.ai_mask(a.details ->> 'reason'), 200), '')))
        from public.lead_activity a
        where a.lead_id = p_lead_id and a.created_at >= since
          and a.action in ('note', 'note_added', 'stage', 'stage_changed', 'visit_done', 'visit_planned', 'visit_missed',
                           'reopened', 'created', 're_enquiry', 'fee_payment', 'paper_received')
        union all
        select h.created_at, h.from_user, h.to_user, 'handover',
               jsonb_strip_nulls(jsonb_build_object('note', nullif(left(public.ai_mask(h.note), 300), '')))
        from public.lead_handovers h where h.lead_id = p_lead_id and h.created_at >= since
    ), ev as (
        select * from ev0 order by at desc limit 80
    ), u as (
        select who, min(at) as first from (
            select who, at from ev where who is not null
            union all select to_user, at from ev where to_user is not null
            union all select l.assigned_to, now() where l.assigned_to is not null) x
        group by who
    ), codes as (
        select who, 'P' || row_number() over (order by first, who) as code from u
    )
    select (select coalesce(jsonb_object_agg(who::text, code), '{}') from codes),
           (select coalesce(jsonb_agg(jsonb_build_object('at', to_char(ev.at at time zone tz, 'YYYY-MM-DD HH24:MI'),
                                                         'by', cw.code, 'kind', ev.kind)
                                      || ev.detail
                                      || case when ev.to_user is not null then jsonb_build_object('to', ct.code) else '{}' end
                                      order by ev.at), '[]')
            from ev left join codes cw on cw.who = ev.who left join codes ct on ct.who = ev.to_user)
    into people, ev_json;

    -- the local hours at which this lead answered calls
    select coalesce(jsonb_agg(h order by h), '[]') into hours from (
        select distinct extract(hour from c.called_at at time zone tz)::int as h
        from public.call_logs c where c.lead_id = p_lead_id and c.deleted_at is null and c.outcome = 'connected') x;

    -- how often similar leads (same course) closed in the last year were admitted
    select jsonb_build_object('closed', count(*), 'admitted', count(*) filter (where s.kind = 'won')) into similar_
    from public.leads o join public.pipeline_stages s on s.id = o.stage_id
    where o.institution_id = l.institution_id and o.closed_at >= now() - interval '1 year' and o.deleted_at is null
      and o.id <> l.id and (l.pipeline_course_id is null or o.pipeline_course_id = l.pipeline_course_id);

    return jsonb_strip_nulls(jsonb_build_object(
        'today', to_char(now() at time zone tz, 'YYYY-MM-DD HH24:MI (Dy)'),
        'lead', jsonb_strip_nulls(jsonb_build_object(
            'added', to_char(l.created_at at time zone tz, 'YYYY-MM-DD'),
            'stage', (select coalesce(s.name, s.key) from public.pipeline_stages s where s.id = l.stage_id),
            'courses', (select jsonb_agg(c.name) from public.courses c where c.id = any (l.course_ids)),
            'source', (select s.name from public.lead_sources s where s.id = l.source_id),
            'rating', l.rating,
            'area', nullif(public.ai_mask(l.area), ''),
            'owner', people ->> l.assigned_to::text,
            'call_attempts', l.call_attempts,
            'last_talk', to_char(l.last_contacted_at at time zone tz, 'YYYY-MM-DD HH24:MI'),
            'next_call', to_char(l.next_follow_up_at at time zone tz, 'YYYY-MM-DD HH24:MI'),
            'next_call_missed', l.next_follow_up_at < now(),
            'notes', nullif(left(public.ai_mask(l.notes), 1500), ''))),
        'events', ev_json,
        'answered_hours', hours,
        'similar_leads', similar_,
        'window_days', win));
end
$$;

-- ---------------------------------------------------------------------------
-- The app: one lead
-- ---------------------------------------------------------------------------

create or replace function private.ai_chance_json(p_lead_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'status', coalesce(c.status, 'idle'),
        'queued', c.status in ('pending', 'working'),
        'chance', c.chance, 'level', c.level, 'prev_chance', c.prev_chance,
        'summary', c.summary, 'good', coalesce(c.good, '[]'), 'risks', coalesce(c.risks, '[]'),
        'objections', coalesce(c.objections, '[]'), 'actions', coalesce(c.actions, '[]'), 'script', coalesce(c.script, '[]'),
        'best_time', c.best_time, 'next_call_days', c.next_call_days, 'next_call_why', c.next_call_why,
        'provider', c.provider, 'model', c.model, 'done_at', c.done_at, 'error', c.error,
        'side_note', case when public.has_permission('settings.manage') then c.side_note end,
        'today_same', c.done_at is not null
            and (c.done_at at time zone i.time_zone)::date = (now() at time zone i.time_zone)::date
            and not private.ai_chance_changed(p_lead_id, c.done_at),
        'answers', coalesce((select jsonb_agg(jsonb_build_object('provider', a.provider, 'chance', a.chance, 'level', a.level,
                                     'model', a.model, 'done_at', a.done_at) || a.answer order by a.provider)
                             from public.lead_chance_answers a where a.lead_id = p_lead_id), '[]'),
        'ready', private.ai_chance_ready(l.institution_id))
    from public.leads l
    join public.institutions i on i.id = l.institution_id
    left join public.lead_chances c on c.lead_id = l.id
    where l.id = p_lead_id
$$;

create or replace function private.ai_chance_lead(p_lead_id uuid)
returns public.leads
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    l public.leads;
begin
    if not public.ai_chance_can_view() then
        raise exception 'You cannot see the AI chance.' using errcode = '42501';
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = public.current_institution_id();
    if not found or not public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at,
                                            l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return l;
end
$$;

create or replace function public.ai_chance_get(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    perform private.ai_chance_lead(p_lead_id);
    return private.ai_chance_json(p_lead_id);
end
$$;

-- 🔄 Check now: at once, at most 40 an hour per person. Without p_force a lead already looked at today with
-- nothing new is not asked again (the app warns first).
create or replace function public.ai_chance_request(p_lead_id uuid, p_force boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.ai_chance_lead(p_lead_id);
    j jsonb;
begin
    if not private.ai_chance_ready(l.institution_id) then
        raise exception 'The AI chance is not set up. An admin can set it up in Settings → AI.' using errcode = '22023';
    end if;
    if l.closed_at is not null then
        raise exception 'This lead is closed.' using errcode = '22023';
    end if;
    j := private.ai_chance_json(p_lead_id);
    if not coalesce(p_force, false) and (j ->> 'today_same')::boolean then
        return j || jsonb_build_object('asked', false);
    end if;
    if (select coalesce(sum(r.leads), 0) from public.ai_chance_requests r
        where r.user_id = auth.uid() and not r.many and r.created_at > now() - interval '1 hour') >= 40 then
        raise exception 'You asked for 40 checks in the last hour. Try again later.' using errcode = '54000';
    end if;
    insert into public.ai_chance_requests (institution_id, user_id) values (l.institution_id, auth.uid());
    perform private.ai_chance_enqueue(l.institution_id, p_lead_id, 'check', now(), auth.uid());
    perform private.ai_kick(true);
    return private.ai_chance_json(p_lead_id) || jsonb_build_object('asked', true);
end
$$;

-- 🔮 AI on marked leads: at most 50 at a time and 100 an hour per person; leads looked at today with nothing
-- new are skipped unless p_force.
create or replace function public.ai_chance_request_many(p_lead_ids uuid[], p_force boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    used integer;
    queued integer := 0;
    same integer := 0;
    closed integer := 0;
    l public.leads;
    tz text;
begin
    if not public.ai_chance_can_view() then
        raise exception 'You cannot see the AI chance.' using errcode = '42501';
    end if;
    if not private.ai_chance_ready(inst) then
        raise exception 'The AI chance is not set up. An admin can set it up in Settings → AI.' using errcode = '22023';
    end if;
    if coalesce(cardinality(p_lead_ids), 0) = 0 then
        return jsonb_build_object('queued', 0, 'same_today', 0, 'closed', 0);
    end if;
    if cardinality(p_lead_ids) > 50 then
        raise exception 'Pick at most 50 leads at a time.' using errcode = '22023';
    end if;
    select coalesce(sum(r.leads), 0) into used from public.ai_chance_requests r
    where r.user_id = auth.uid() and r.many and r.created_at > now() - interval '1 hour';
    select time_zone into tz from public.institutions where id = inst;
    for l in select * from public.leads where id = any (p_lead_ids) and institution_id = inst loop
        continue when not public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at,
                                              l.merged_into, l.banked_at);
        if l.closed_at is not null or l.deleted_at is not null then
            closed := closed + 1;
            continue;
        end if;
        if not coalesce(p_force, false) and exists (
            select 1 from public.lead_chances c where c.lead_id = l.id and c.done_at is not null
              and (c.done_at at time zone tz)::date = (now() at time zone tz)::date
              and not private.ai_chance_changed(l.id, c.done_at)) then
            same := same + 1;
            continue;
        end if;
        if used + queued >= 100 then
            raise exception 'You can ask the AI about 100 leads an hour. Try again later.' using errcode = '54000';
        end if;
        perform private.ai_chance_enqueue(inst, l.id, 'check', now(), auth.uid());
        queued := queued + 1;
    end loop;
    if queued > 0 then
        insert into public.ai_chance_requests (institution_id, user_id, leads, many) values (inst, auth.uid(), queued, true);
        perform private.ai_kick(true);
    end if;
    return jsonb_build_object('queued', queued, 'same_today', same, 'closed', closed);
end
$$;

-- Home "Call these first": my open leads with a good chance, not talked to today, no next call later than today.
create or replace function public.ai_chance_today(p_limit integer default 5)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(jsonb_agg(y.x order by y.rank_ desc, y.chance desc, y.last_ nulls first), '[]') from (
        select jsonb_build_object('lead_id', l.id, 'name', l.name, 'phone', l.phone, 'whatsapp_number', l.whatsapp_number,
                   'chance', c.chance, 'level', c.level, 'action', coalesce(c.actions -> 0 ->> 'action', c.actions ->> 0),
                   'best_time', c.best_time) as x,
               c.level_rank as rank_, c.chance, l.last_contacted_at as last_
        from public.lead_chances c
        join public.leads l on l.id = c.lead_id
        join public.institutions i on i.id = l.institution_id
        where public.ai_chance_can_view()
          and c.institution_id = public.current_institution_id() and l.assigned_to = auth.uid()
          and l.closed_at is null and l.deleted_at is null and l.merged_into is null and l.banked_at is null
          and c.chance >= 30
          and (l.last_contacted_at is null or (l.last_contacted_at at time zone i.time_zone)::date < (now() at time zone i.time_zone)::date)
          and (l.next_follow_up_at is null or (l.next_follow_up_at at time zone i.time_zone)::date <= (now() at time zone i.time_zone)::date)
        order by c.level_rank desc, c.chance desc, l.last_contacted_at nulls first
        limit least(greatest(coalesce(p_limit, 5), 1), 50)) y
$$;

-- ---------------------------------------------------------------------------
-- Admins (Settings → AI → Chance of admission)
-- ---------------------------------------------------------------------------

create or replace function private.ai_chance_avg_cost(p_institution_id uuid)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
    select case when (private.ai_chance_plan(p_institution_id) ->> 'free')::boolean then 0
                else coalesce((select round(sum(u.cost_usd) / nullif(sum(u.runs), 0), 4) from public.ai_usage_daily u
                               where u.institution_id = p_institution_id and u.feature = 'chance' and u.provider = 'claude'
                                 and u.day >= current_date - 60), 0.03) end
$$;

-- The leads a group would take: never looked at, changed since the last look, older than N days, or today's again.
create or replace function private.ai_chance_group(p_institution_id uuid, p_kind text, p_older_days integer)
returns table (lead_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
    select l.id
    from public.leads l
    join public.institutions i on i.id = l.institution_id
    left join public.lead_chances c on c.lead_id = l.id
    where l.institution_id = p_institution_id and l.closed_at is null and l.deleted_at is null and l.merged_into is null
      and l.banked_at is null and coalesce(c.status, 'idle') not in ('pending', 'working')
      and case p_kind
            when 'never' then c.done_at is null
            when 'changed' then c.done_at is not null and private.ai_chance_changed(l.id, c.done_at)
            when 'older' then c.done_at < now() - make_interval(days => greatest(coalesce(p_older_days, 15), 1))
            when 'today' then c.done_at is not null
                 and (c.done_at at time zone i.time_zone)::date = (now() at time zone i.time_zone)::date
            else false end
$$;

create or replace function public.ai_chance_counts()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.ai_admin();
    cfg jsonb := private.ai_chance_cfg(inst);
    older integer := coalesce((cfg #>> '{daily_run,older_days}')::int, 15);
    tz text := (select time_zone from public.institutions where id = inst);
    today date := (now() at time zone tz)::date;
begin
    return jsonb_build_object(
        'ready', private.ai_chance_ready(inst),
        'plan', private.ai_chance_plan(inst),
        'open', (select count(*) from public.leads l where l.institution_id = inst and l.closed_at is null and l.deleted_at is null
                 and l.merged_into is null and l.banked_at is null),
        'never', (select count(*) from private.ai_chance_group(inst, 'never', null)),
        'changed', (select count(*) from private.ai_chance_group(inst, 'changed', null)),
        'older', (select count(*) from private.ai_chance_group(inst, 'older', older)),
        'today', (select count(*) from private.ai_chance_group(inst, 'today', null)),
        'older_days', older,
        'waiting', (select count(*) from public.lead_chances where institution_id = inst and status = 'pending'),
        'working', (select count(*) from public.lead_chances where institution_id = inst and status = 'working'),
        'done', (select count(*) from public.lead_chances where institution_id = inst and chance is not null),
        'failed', (select count(*) from public.lead_chances where institution_id = inst and status = 'failed'),
        'done_today', (select count(*) from public.lead_chances where institution_id = inst and (done_at at time zone tz)::date = today),
        'auto_today', (select count(*) from public.lead_chances where institution_id = inst and (done_at at time zone tz)::date = today
                       and last_kind in ('auto', 'group')),
        'last_error', (select error from public.lead_chances where institution_id = inst and error is not null
                       order by updated_at desc limit 1),
        'avg_cost', private.ai_chance_avg_cost(inst),
        'month', (select jsonb_build_object('runs', coalesce(sum(u.runs), 0), 'cost', round(coalesce(sum(u.cost_usd), 0), 4))
                  from public.ai_usage_daily u where u.institution_id = inst and u.feature = 'chance'
                    and u.day >= date_trunc('month', today)::date),
        'month_spent', round(private.ai_month_spent(inst), 4),
        'budget_ok', private.ai_budget_ok(inst),
        'last_daily_at', (select last_daily_at from public.ai_chance_runs where institution_id = inst),
        'last_daily_queued', (select last_daily_queued from public.ai_chance_runs where institution_id = inst),
        -- accuracy: of the closed leads that had a chance, how many of each level were admitted
        'accuracy', (select coalesce(jsonb_object_agg(level, jsonb_build_object('admitted', admitted, 'lost', lost)), '{}') from (
                        select c.level, count(*) filter (where s.kind = 'won') as admitted, count(*) filter (where s.kind <> 'won') as lost
                        from public.lead_chances c join public.leads l on l.id = c.lead_id
                        join public.pipeline_stages s on s.id = l.stage_id
                        where c.institution_id = inst and l.closed_at is not null and c.level is not null
                        group by c.level) a));
end
$$;

-- Admin groups: never | changed | older | today. "now" ignores the daily limit; otherwise it runs within it.
create or replace function public.ai_chance_queue(p_kind text, p_older_days integer default null, p_now boolean default false)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.ai_admin();
    n integer := 0;
    lid uuid;
begin
    if p_kind not in ('never', 'changed', 'older', 'today') then
        raise exception 'Unknown group.' using errcode = '22023';
    end if;
    if not private.ai_chance_ready(inst) then
        raise exception 'The AI chance is not set up yet.' using errcode = '22023';
    end if;
    for lid in select g.lead_id from private.ai_chance_group(inst, p_kind,
                   coalesce(p_older_days, (private.ai_chance_cfg(inst) #>> '{daily_run,older_days}')::int, 15)) g limit 5000 loop
        perform private.ai_chance_enqueue(inst, lid, case when p_now then 'group_now' else 'group' end, now(), auth.uid());
        n := n + 1;
    end loop;
    perform private.audit(inst, 'ai.chance_queue', 'lead_chances', p_kind, null,
                          jsonb_build_object('kind', p_kind, 'now', p_now, 'count', n));
    if n > 0 then
        perform private.ai_kick(true);
    end if;
    return n;
end
$$;

-- ⏹ Stop: empties the queue. Old answers stay.
create or replace function public.ai_chance_stop()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.ai_admin();
    n integer;
begin
    delete from public.lead_chances where institution_id = inst and status = 'pending' and chance is null;
    get diagnostics n = row_count;
    update public.lead_chances set status = 'done', queue_kind = null, due_at = null, stale = false
    where institution_id = inst and status = 'pending';
    return n;
end
$$;

-- ---------------------------------------------------------------------------
-- Daily run (cron hourly at :03; acts at the institution's hour)
-- ---------------------------------------------------------------------------

create or replace function private.ai_chance_daily()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    r record;
    cfg jsonb;
    n integer;
    total integer := 0;
    lid uuid;
begin
    for r in select i.id, i.time_zone from public.institutions i
             where private.module_enabled(i.id, 'ai') loop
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
    end loop;
    if total > 0 then
        perform private.ai_kick(true);
    end if;
    return total;
end
$$;

do $$
begin
    if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
        create extension if not exists pg_cron;
        perform cron.schedule('ai-chance-daily', '3 * * * *', 'select private.ai_chance_daily()');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Worker (service role)
-- ---------------------------------------------------------------------------

-- Something due for the worker: key tests (7-A) or chance looks that may run now.
create or replace function private.ai_has_work()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from public.ai_provider_status where test_state = 'pending')
        or exists (select 1 from public.lead_chances c where c.status = 'pending' and c.due_at <= now()
                   and private.ai_chance_ready(c.institution_id)
                   and (c.queue_kind in ('check', 'group_now') or (private.ai_chance_plan(c.institution_id) ->> 'budget_ok')::boolean
                        or (private.ai_chance_plan(c.institution_id) ->> 'free')::boolean))
$$;

-- May this queued look run now? Checks always; groups and automatic looks need budget (unless free), and
-- automatic and plain group looks stay within today's limit.
create or replace function private.ai_chance_may_run(p_institution_id uuid, p_kind text)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    plan jsonb := private.ai_chance_plan(p_institution_id);
    tz text;
    lim integer;
    done_today integer;
begin
    if jsonb_array_length(plan -> 'providers') = 0 then
        return false;
    end if;
    if p_kind = 'check' then
        return true;
    end if;
    if not (plan ->> 'budget_ok')::boolean and not (plan ->> 'free')::boolean then
        return false;
    end if;
    if p_kind = 'group_now' then
        return true;
    end if;
    select time_zone into tz from public.institutions where id = p_institution_id;
    lim := coalesce((private.ai_chance_cfg(p_institution_id) ->> 'daily_auto_limit')::int, 100);
    select count(*) into done_today from public.lead_chances
    where institution_id = p_institution_id and status in ('done', 'working') and last_kind in ('auto', 'group')
      and (coalesce(started_at, done_at) at time zone tz)::date = (now() at time zone tz)::date;
    return done_today < lim;
end
$$;

-- Claims up to p_limit looks (check first, then admin groups, then automatic ones) and hands over what the
-- worker needs: the plan, the model, the guidance, the input and the keys of the AIs in the plan.
create or replace function public.ai_chance_claim(p_limit integer default 3)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    r record;
    out_ jsonb := '[]';
    n integer := 0;
    cfg jsonb;
    plan jsonb;
    keys jsonb;
begin
    -- give back looks stuck in "working" for 10 minutes; after 3 tries they give up
    update public.lead_chances set status = case when tries >= 3 then 'failed' else 'pending' end,
        error = case when tries >= 3 then 'The AI did not answer in time.' else error end, due_at = now()
    where status = 'working' and started_at < now() - interval '10 minutes';
    for r in
        select c.lead_id, c.institution_id, c.queue_kind from public.lead_chances c
        join public.leads l on l.id = c.lead_id
        where c.status = 'pending' and c.due_at <= now() and l.closed_at is null and l.deleted_at is null
        order by array_position(array['check', 'group_now', 'group', 'auto'], c.queue_kind), c.due_at
        limit 200
        for update of c skip locked
    loop
        exit when n >= least(greatest(coalesce(p_limit, 3), 1), 10);
        continue when not private.ai_chance_ready(r.institution_id) or not private.ai_chance_may_run(r.institution_id, r.queue_kind);
        cfg := private.ai_chance_cfg(r.institution_id);
        plan := private.ai_chance_plan(r.institution_id);
        -- Claude is left out of an automatic or group look when the budget is used up
        if not (plan ->> 'budget_ok')::boolean and r.queue_kind <> 'check' then
            plan := jsonb_set(plan, '{providers}', coalesce((select jsonb_agg(p) from jsonb_array_elements_text(plan -> 'providers') p
                                                            where p <> 'claude'), '[]'));
            continue when jsonb_array_length(plan -> 'providers') = 0;
        end if;
        select coalesce(jsonb_object_agg(s.provider, k.api_key), '{}') into keys
        from public.ai_provider_status s join private.ai_keys k on k.status_id = s.id
        where s.institution_id = r.institution_id and plan -> 'providers' ? s.provider;
        update public.lead_chances set status = 'working', started_at = now(), tries = tries + 1, stale = false,
            last_kind = queue_kind, updated_at = now()
        where lead_id = r.lead_id;
        out_ := out_ || jsonb_build_array(jsonb_build_object(
            'institution_id', r.institution_id, 'lead_id', r.lead_id, 'kind', r.queue_kind,
            'mode', plan ->> 'mode', 'providers', plan -> 'providers', 'keys', keys,
            'model', coalesce(cfg ->> 'model', 'claude-sonnet-5-5'), 'effort', coalesce(cfg ->> 'effort', 'medium'),
            'gemini_model', private.ai_gemini_model(r.institution_id),
            'guidance', public.ai_mask(left(coalesce(cfg ->> 'guidance', ''), 2000)),
            'input', private.ai_chance_input(r.lead_id)));
        n := n + 1;
    end loop;
    return out_;
end
$$;

-- One AI's answer. p_counts: this is the answer that counts (Claude's in compare mode, else the first that came).
create or replace function public.ai_chance_save(p_lead_id uuid, p_provider text, p_answer jsonb, p_model text,
    p_counts boolean default true, p_side_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_chance integer := least(greatest(round((p_answer ->> 'chance')::numeric)::int, 0), 100);
    v_level text := private.ai_chance_level(v_chance);
    inst uuid := (select institution_id from public.leads where id = p_lead_id);
    clean jsonb;
begin
    if inst is null or v_chance is null then
        raise exception 'Bad answer.' using errcode = '22023';
    end if;
    clean := jsonb_build_object(
        'summary', left(p_answer ->> 'summary', 2000),
        'good', coalesce(p_answer -> 'good', '[]'), 'risks', coalesce(p_answer -> 'risks', '[]'),
        'objections', coalesce(p_answer -> 'objections', '[]'), 'actions', coalesce(p_answer -> 'actions', '[]'),
        'script', coalesce(p_answer -> 'script', '[]'),
        'best_time', left(p_answer ->> 'best_time', 200),
        'next_call_days', least(greatest((p_answer ->> 'next_call_days')::int, 0), 60),
        'next_call_why', left(p_answer ->> 'next_call_why', 500));
    insert into public.lead_chance_answers (lead_id, institution_id, provider, chance, level, answer, model, done_at)
    values (p_lead_id, inst, p_provider, v_chance, v_level, clean, p_model, now())
    on conflict (lead_id, provider) do update set chance = excluded.chance, level = excluded.level, answer = excluded.answer,
        model = excluded.model, done_at = now();
    if coalesce(p_counts, true) then
        update public.lead_chances set
            prev_chance = case when chance is not null then chance else prev_chance end,
            chance = v_chance, level = v_level,
            summary = clean ->> 'summary', good = clean -> 'good', risks = clean -> 'risks', objections = clean -> 'objections',
            actions = clean -> 'actions', script = clean -> 'script', best_time = clean ->> 'best_time',
            next_call_days = (clean ->> 'next_call_days')::int, next_call_why = clean ->> 'next_call_why',
            model = p_model, provider = p_provider, side_note = left(p_side_note, 300),
            -- something new came while working: look again in 3 minutes
            status = case when stale then 'pending' else 'done' end,
            due_at = case when stale then now() + interval '3 minutes' else null end,
            queue_kind = case when stale then 'auto' else null end,
            stale = false, tries = 0, error = null, done_at = now(), updated_at = now()
        where lead_id = p_lead_id;
    end if;
end
$$;

-- A failed look: tried again in 5 minutes, up to 3 tries.
create or replace function public.ai_chance_fail(p_lead_id uuid, p_error text, p_retry boolean default true)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.lead_chances set
        status = case when coalesce(p_retry, true) and tries < 3 then 'pending' else 'failed' end,
        due_at = case when coalesce(p_retry, true) and tries < 3 then now() + interval '5 minutes' else null end,
        error = left(p_error, 500), updated_at = now()
    where lead_id = p_lead_id;
end
$$;

-- Given back without counting a try (the AI was busy, resting or its key was refused).
create or replace function public.ai_chance_release(p_lead_id uuid, p_error text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.lead_chances set status = 'pending', tries = greatest(tries - 1, 0), due_at = now() + interval '2 minutes',
        error = coalesce(left(p_error, 500), error), updated_at = now()
    where lead_id = p_lead_id and status = 'working';
end
$$;

-- ---------------------------------------------------------------------------
-- The leads list: the 🔮 chip, AI sorts and the "AI Hot" chip (replaces 2-A2's version)
-- ---------------------------------------------------------------------------

create or replace function public.leads_list(p jsonb default '{}')
returns jsonb
language plpgsql
stable
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    q text := public.search_clean(p ->> 'q');
    digits text;
    w text := 'l.institution_id = $2';
    ord text;
    lim integer := least(greatest(coalesce((p ->> 'limit')::int, 30), 1), 100);
    off integer := greatest(coalesce((p ->> 'offset')::int, 0), 0);
    closed text := coalesce(p ->> 'closed', 'auto');
    rows jsonb;
    total integer;
    today date := (now() at time zone tz)::date;
begin
    if not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    w := w || ' and l.deleted_at is null and l.merged_into is null and l.banked_at is null';
    -- search: text fields, and numbers from 3 digits up; closed leads always included
    if q is not null then
        digits := regexp_replace(regexp_replace(q, '[^0-9]', '', 'g'), '^(00)?880', '0');
        w := w || ' and (l.name ilike ''%%'' || $3 || ''%%'' or l.guardian_name ilike ''%%'' || $3 || ''%%''
            or l.email ilike ''%%'' || $3 || ''%%'' or l.area ilike ''%%'' || $3 || ''%%''
            or l.whatsapp_username ilike ''%%'' || ltrim($3, ''@'') || ''%%''';
        if length(digits) >= 3 then
            w := w || ' or l.phone like ''%%'' || $4 || ''%%'' or l.alt_phone like ''%%'' || $4 || ''%%''
                or l.extra_phones_text like ''%%'' || $4 || ''%%'' or l.guardian_phone like ''%%'' || $4 || ''%%''
                or replace(l.whatsapp_number, ''+'', '''') like ''%%'' || ltrim($4, ''0'') || ''%%''';
        end if;
        if coalesce((p ->> 'notes_too')::boolean, false) and length(q) >= 2 then
            w := w || ' or l.notes ilike ''%%'' || $3 || ''%%''';
        end if;
        w := w || ')';
    end if;
    -- closed leads are hidden unless searching, filtering by stage, or asked for
    if closed = 'only' then
        w := w || ' and l.closed_at is not null';
    elsif closed = 'auto' and q is null and p -> 'stage_ids' is null and p -> 'ids' is null then
        w := w || ' and l.closed_at is null';
    end if;
    if jsonb_typeof(p -> 'stage_ids') = 'array' then
        w := w || ' and l.stage_id in (select (jsonb_array_elements_text($1 -> ''stage_ids''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'source_ids') = 'array' then
        w := w || ' and l.source_id in (select (jsonb_array_elements_text($1 -> ''source_ids''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'campaign_ids') = 'array' then
        w := w || ' and l.campaign_id in (select (jsonb_array_elements_text($1 -> ''campaign_ids''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'lead_type_ids') = 'array' then
        w := w || ' and l.lead_type_id in (select (jsonb_array_elements_text($1 -> ''lead_type_ids''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'course_ids') = 'array' then
        w := w || ' and l.course_ids && array(select (jsonb_array_elements_text($1 -> ''course_ids''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'ids') = 'array' then
        w := w || ' and l.id in (select (jsonb_array_elements_text($1 -> ''ids''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'tag_ids') = 'array' then
        w := w || ' and exists (select 1 from public.lead_tags t where t.lead_id = l.id
            and t.tag_id in (select (jsonb_array_elements_text($1 -> ''tag_ids''))::uuid))';
    end if;
    if jsonb_typeof(p -> 'created_by') = 'array' then
        w := w || ' and l.created_by in (select (jsonb_array_elements_text($1 -> ''created_by''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'assigned_to') = 'array' then
        w := w || ' and (l.assigned_to in (select (x)::uuid from jsonb_array_elements_text($1 -> ''assigned_to'') x where x <> ''none'')
            or ($1 -> ''assigned_to'' ? ''none'' and l.assigned_to is null))';
    end if;
    if jsonb_typeof(p -> 'ratings') = 'array' then
        w := w || ' and (l.rating in (select jsonb_array_elements_text($1 -> ''ratings'')) or ($1 -> ''ratings'' ? ''none'' and l.rating is null))';
    end if;
    -- 🔮 AI levels (hot / warm / cold); the chance rows are only readable to people who may see the chance
    if jsonb_typeof(p -> 'ai_levels') = 'array' then
        w := w || ' and ch.level in (select jsonb_array_elements_text($1 -> ''ai_levels''))';
    end if;
    -- dates are local days of the institution, both ends counted
    if jsonb_typeof(p -> 'next_call') = 'string' then
        w := w || case p ->> 'next_call'
            when 'overdue' then ' and l.next_follow_up_at < now()'
            when 'today' then ' and (l.next_follow_up_at at time zone $5)::date = $6'
            when 'tomorrow' then ' and (l.next_follow_up_at at time zone $5)::date = $6 + 1'
            when 'week' then ' and (l.next_follow_up_at at time zone $5)::date between $6 and $6 + 7'
            when 'not_set' then ' and l.next_follow_up_at is null'
            else '' end;
    elsif jsonb_typeof(p -> 'next_call') = 'object' then
        w := w || ' and (l.next_follow_up_at at time zone $5)::date between ($1 #>> ''{next_call,from}'')::date and ($1 #>> ''{next_call,to}'')::date';
    end if;
    if jsonb_typeof(p -> 'added') = 'string' then
        w := w || case p ->> 'added'
            when 'today' then ' and (l.created_at at time zone $5)::date = $6'
            when '7d' then ' and (l.created_at at time zone $5)::date >= $6 - 6'
            when '30d' then ' and (l.created_at at time zone $5)::date >= $6 - 29'
            when 'month' then ' and date_trunc(''month'', l.created_at at time zone $5) = date_trunc(''month'', $6::timestamp)'
            else '' end;
    elsif jsonb_typeof(p -> 'added') = 'object' then
        w := w || ' and (l.created_at at time zone $5)::date between ($1 #>> ''{added,from}'')::date and ($1 #>> ''{added,to}'')::date';
    end if;
    if jsonb_typeof(p -> 'last_contacted') = 'string' then
        w := w || case p ->> 'last_contacted'
            when 'never' then ' and l.last_contacted_at is null'
            when 'today' then ' and (l.last_contacted_at at time zone $5)::date = $6'
            when '7d' then ' and (l.last_contacted_at at time zone $5)::date >= $6 - 6'
            when 'no_7d' then ' and (l.last_contacted_at is null or (l.last_contacted_at at time zone $5)::date < $6 - 6)'
            when 'no_30d' then ' and (l.last_contacted_at is null or (l.last_contacted_at at time zone $5)::date < $6 - 29)'
            else '' end;
    elsif jsonb_typeof(p -> 'last_contacted') = 'object' then
        w := w || ' and (l.last_contacted_at at time zone $5)::date between ($1 #>> ''{last_contacted,from}'')::date and ($1 #>> ''{last_contacted,to}'')::date';
    end if;
    w := w || case p ->> 'contact_by'
        when 'has_phone' then ' and l.phone is not null'
        when 'wa_only' then ' and l.phone is null'
        when 'wa_number' then ' and l.whatsapp_number is not null'
        when 'wa_username' then ' and l.whatsapp_username is not null'
        else '' end;
    if coalesce((p ->> 'starred')::boolean, false) then
        w := w || ' and exists (select 1 from public.lead_stars s where s.lead_id = l.id and s.user_id = auth.uid())';
    end if;
    -- every sort ends with id, so pages are stable
    ord := case p ->> 'sort'
        when 'newest' then 'l.created_at desc, l.id'
        when 'oldest' then 'l.created_at, l.id'
        when 'name' then 'lower(l.name), l.created_at desc, l.id'
        when 'not_contacted_longest' then 'l.last_contacted_at nulls first, l.created_at, l.id'
        when 'recently_contacted' then 'l.last_contacted_at desc nulls last, l.id'
        when 'score' then 'l.score desc nulls last, l.next_follow_up_at nulls last, l.id'
        when 'ai_chance' then 'ch.chance desc nulls last, l.next_follow_up_at nulls last, l.id'
        when 'ai_call_first' then 'ch.level_rank desc nulls last, l.last_contacted_at nulls first, l.id'
        when 'ai_rising' then '(ch.chance - ch.prev_chance) desc nulls last, ch.chance desc nulls last, l.id'
        when 'ai_falling' then '(ch.chance - ch.prev_chance) nulls last, ch.chance nulls last, l.id'
        when 'ai_lowest' then 'ch.chance nulls last, l.id'
        else 'l.next_follow_up_at nulls last, l.created_at desc, l.id' end;
    if coalesce((p ->> 'recent')::boolean, false) then
        w := w || ' and v.viewed_at is not null';
        ord := 'v.viewed_at desc, l.id';
    end if;

    execute format($q$
        select coalesce(jsonb_agg(r order by n), '[]'), max(total)::int from (
            select row_number() over (order by %2$s) as n, count(*) over () as total,
                jsonb_build_object('id', l.id, 'name', l.name, 'phone', l.phone, 'whatsapp_number', l.whatsapp_number,
                    'whatsapp_username', l.whatsapp_username, 'stage_id', l.stage_id, 'rating', l.rating, 'score', l.score,
                    'assigned_to', l.assigned_to, 'source_id', l.source_id, 'course_ids', l.course_ids,
                    'next_follow_up_at', l.next_follow_up_at, 'last_contacted_at', l.last_contacted_at,
                    'created_at', l.created_at, 'closed_at', l.closed_at, 'version', l.version,
                    'ai_chance', ch.chance, 'ai_level', ch.level,
                    'starred', exists (select 1 from public.lead_stars s where s.lead_id = l.id and s.user_id = auth.uid()),
                    'match', case when $3 is null then null
                        when l.name ilike '%%' || $3 || '%%' then 'name'
                        when length($4) >= 3 and (l.phone like '%%' || $4 || '%%') then 'phone'
                        when length($4) >= 3 and (l.alt_phone like '%%' || $4 || '%%' or l.extra_phones_text like '%%' || $4 || '%%')
                            then 'other_phone'
                        when l.guardian_name ilike '%%' || $3 || '%%' or l.guardian_phone like '%%' || $4 || '%%' then 'guardian'
                        when l.whatsapp_username ilike '%%' || ltrim($3, '@') || '%%' or l.whatsapp_number like '%%' || $4 || '%%'
                            then 'whatsapp'
                        when l.email ilike '%%' || $3 || '%%' then 'email'
                        when l.area ilike '%%' || $3 || '%%' then 'area'
                        else 'notes' end) as r
            from public.leads l
            left join public.lead_views v on v.lead_id = l.id and v.user_id = auth.uid()
            left join public.lead_chances ch on ch.lead_id = l.id and ch.chance is not null
            where %1$s
            order by %2$s
            offset %3$s limit %4$s) x
        $q$, w, ord, off, lim)
        using p, inst, q, coalesce(digits, ''), tz, today
        into rows, total;
    return jsonb_build_object('rows', rows, 'total', coalesce(total, 0), 'offset', off, 'limit', lim);
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.ai_chance_can_view(), public.ai_chance_get(uuid), public.ai_chance_request(uuid, boolean),
    public.ai_chance_request_many(uuid[], boolean), public.ai_chance_today(integer), public.ai_chance_counts(),
    public.ai_chance_queue(text, integer, boolean), public.ai_chance_stop(),
    public.ai_chance_claim(integer), public.ai_chance_save(uuid, text, jsonb, text, boolean, text),
    public.ai_chance_fail(uuid, text, boolean), public.ai_chance_release(uuid, text)
    from public, anon;
grant execute on function public.ai_chance_can_view(), public.ai_chance_get(uuid), public.ai_chance_request(uuid, boolean),
    public.ai_chance_request_many(uuid[], boolean), public.ai_chance_today(integer), public.ai_chance_counts(),
    public.ai_chance_queue(text, integer, boolean), public.ai_chance_stop()
    to authenticated;
revoke execute on function public.ai_chance_claim(integer), public.ai_chance_save(uuid, text, jsonb, text, boolean, text),
    public.ai_chance_fail(uuid, text, boolean), public.ai_chance_release(uuid, text)
    from authenticated;
grant execute on function public.ai_chance_claim(integer), public.ai_chance_save(uuid, text, jsonb, text, boolean, text),
    public.ai_chance_fail(uuid, text, boolean), public.ai_chance_release(uuid, text)
    to service_role;
revoke execute on function private.ai_chance_cfg(uuid), private.ai_chance_plan(uuid), private.ai_chance_ready(uuid),
    private.ai_chance_level(integer), private.ai_chance_changed(uuid, timestamptz), private.ai_chance_next_run(uuid),
    private.ai_chance_enqueue(uuid, uuid, text, timestamptz, uuid), private.ai_chance_auto(uuid, uuid),
    private.ai_chance_on_calls(), private.ai_chance_on_activity(), private.ai_chance_on_close(),
    private.ai_chance_input(uuid), private.ai_chance_json(uuid), private.ai_chance_lead(uuid),
    private.ai_chance_avg_cost(uuid), private.ai_chance_group(uuid, text, integer), private.ai_chance_daily(),
    private.ai_chance_may_run(uuid, text), private.ai_has_work()
    from public, anon, authenticated;
