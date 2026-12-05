-- 7-E: the Supervisor's AI parts (§7.3 7.6): the note reader (promises, objections, interest, quality) and
-- the three AI rules built on it, the day and week reports, the coach page, today's tip, "ask the
-- supervisor", monthly admission targets with a forecast, the objection playbook, objection counts, the
-- before/after numbers. AI work goes through one queue (supervisor_ai_jobs) that ai-worker claims, like
-- the lead chance. D208.

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('supervisor_playbook',
     '{"type": "object", "additionalProperties": false, "properties": {
        "items": {"type": "array", "maxItems": 20, "items": {"type": "object", "additionalProperties": false,
            "required": ["kind", "answer"], "properties": {
                "kind": {"type": "string", "enum": ["fee", "family", "distance", "time", "other_college", "job", "doubt", "documents", "other"]},
                "answer": {"type": "string", "maxLength": 1500}}}}}}',
     '{"items": []}',
     'The institution''s answers per objection kind (§7.3 7.6 item 7), shown with the objection counts.',
     'settings.manage');

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

-- One row per note read (or waiting to be read): a call note or a lead note.
create table public.note_insights (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    source text not null check (source in ('call', 'note')),
    -- call_logs.id (uuid) or lead_activity.id (bigint), as text
    source_id text not null,
    lead_id uuid not null references public.leads (id) on delete cascade,
    user_id uuid references auth.users (id) on delete set null,
    note_at timestamptz not null,
    text_hash text not null,
    status text not null default 'pending' check (status in ('pending', 'working', 'done', 'failed')),
    tries integer not null default 0,
    job_id uuid,
    promise_on date,
    promise_text text check (length(promise_text) <= 300),
    objections text[] not null default '{}',
    interest smallint check (interest between -1 and 1),
    quality text check (quality in ('good', 'thin', 'skip')),
    tip text check (length(tip) <= 300),
    read_at timestamptz,
    created_at timestamptz not null default now(),
    unique (institution_id, source, source_id)
);
create index note_insights_todo_idx on public.note_insights (institution_id, status, note_at);
create index note_insights_lead_idx on public.note_insights (lead_id, note_at desc);
create index note_insights_user_idx on public.note_insights (institution_id, user_id, note_at desc);

create table public.supervisor_ai_jobs (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    kind text not null check (kind in ('notes', 'daily', 'weekly', 'coach', 'tip', 'ask')),
    -- reports: who reads it (null = admins); coach: the manager who asked; tip: the person
    reader uuid references auth.users (id) on delete cascade,
    -- coach: the person it is about
    subject uuid references auth.users (id) on delete cascade,
    period date,
    ask_id uuid,
    status text not null default 'pending' check (status in ('pending', 'working', 'done', 'failed')),
    tries integer not null default 0,
    due_at timestamptz not null default now(),
    requested_by uuid references auth.users (id) on delete set null,
    error text check (length(error) <= 500),
    created_at timestamptz not null default now(),
    started_at timestamptz,
    done_at timestamptz
);
create unique index supervisor_ai_jobs_once on public.supervisor_ai_jobs
    (institution_id, kind, period, coalesce(reader, '00000000-0000-0000-0000-000000000000'::uuid),
     coalesce(subject, '00000000-0000-0000-0000-000000000000'::uuid))
    where kind in ('daily', 'weekly', 'coach', 'tip');
create index supervisor_ai_jobs_queue_idx on public.supervisor_ai_jobs (due_at) where status = 'pending';

create table public.supervisor_reports (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    kind text not null check (kind in ('daily', 'weekly', 'coach', 'tip')),
    reader uuid references auth.users (id) on delete cascade,
    subject uuid references auth.users (id) on delete cascade,
    period date not null,
    data jsonb not null default '{}',
    provider text check (provider in ('claude', 'gemini')),
    model text check (length(model) <= 80),
    created_at timestamptz not null default now()
);
create index supervisor_reports_idx on public.supervisor_reports (institution_id, kind, period desc);

create table public.supervisor_asks (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    question text not null check (length(btrim(question)) between 2 and 500),
    status text not null default 'pending' check (status in ('pending', 'working', 'done', 'failed')),
    answer jsonb,
    provider text check (provider in ('claude', 'gemini')),
    model text check (length(model) <= 80),
    error text check (length(error) <= 500),
    created_at timestamptz not null default now(),
    done_at timestamptz
);
create index supervisor_asks_user_idx on public.supervisor_asks (institution_id, user_id, created_at desc);

create table public.supervisor_ai_uses (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    day date not null,
    kind text not null check (kind in ('tip', 'coach', 'ask', 'chat')),
    n integer not null default 0,
    primary key (institution_id, user_id, day, kind)
);

create table public.admission_targets (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    month date not null check (extract(day from month) = 1),
    course_id uuid not null references public.courses (id) on delete cascade,
    target integer not null check (target between 1 and 100000),
    updated_by uuid references auth.users (id) on delete set null,
    updated_at timestamptz not null default now(),
    primary key (institution_id, month, course_id)
);

alter table public.note_insights enable row level security;
alter table public.supervisor_ai_jobs enable row level security;
alter table public.supervisor_reports enable row level security;
alter table public.supervisor_asks enable row level security;
alter table public.supervisor_ai_uses enable row level security;
alter table public.admission_targets enable row level security;
revoke all on public.note_insights, public.supervisor_ai_jobs, public.supervisor_reports, public.supervisor_asks,
    public.supervisor_ai_uses, public.admission_targets from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Settings and readiness
-- ---------------------------------------------------------------------------

-- The AI part of the supervisor setting, with the AI choice (mode, Claude model, effort) clamped too.
create or replace function private.sup_ai_cfg(p_institution_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    raw jsonb := coalesce(private.setting(p_institution_id, 'supervisor') -> 'ai', '{}');
begin
    return (private.supervisor_setting(p_institution_id) -> 'ai') || jsonb_build_object(
        'mode', case when raw ->> 'mode' in ('claude', 'gemini', 'gemini_then_claude', 'compare') then raw ->> 'mode' else 'claude' end,
        'model', case when raw ->> 'model' in ('claude-sonnet-5-5', 'claude-haiku-5-5') then raw ->> 'model' else 'claude-sonnet-5-5' end,
        'effort', case when raw ->> 'effort' in ('low', 'medium', 'high') then raw ->> 'effort' else 'medium' end);
end
$$;

create or replace function private.sup_ai_plan(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select private.ai_feature_plan(p_institution_id,
        case when (private.sup_ai_cfg(p_institution_id) ->> 'mode') = 'compare' then 'claude'
             else private.sup_ai_cfg(p_institution_id) ->> 'mode' end)
$$;

-- The supervisor is on, its AI is on, the AI module is on and an AI is ready; [part] may be a switch
-- (reports, coach, ask, chat).
create or replace function private.sup_ai_ready(p_institution_id uuid, p_part text default null)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select private.sup_on(p_institution_id) and private.module_enabled(p_institution_id, 'ai')
       and coalesce((private.sup_ai_cfg(p_institution_id) ->> 'enabled')::boolean, true)
       and (p_part is null or coalesce((private.sup_ai_cfg(p_institution_id) ->> p_part)::boolean, true))
       and jsonb_array_length(private.sup_ai_plan(p_institution_id) -> 'providers') > 0
$$;

-- The people a viewer may look at: admins everyone, Team Leads their team and themselves, others themselves.
create or replace function private.sup_people(p_institution_id uuid, p_viewer uuid)
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
    select case when private.is_admin_member(p_institution_id, p_viewer)
                  or private.user_has_permission(p_institution_id, p_viewer, 'settings.manage')
                then array(select user_id from public.memberships where institution_id = p_institution_id and status = 'active')
                else array(select user_id from public.memberships where institution_id = p_institution_id and status = 'active'
                           and (user_id = p_viewer or team_lead_id = p_viewer)) end
$$;

create or replace function private.sup_first_name(p_user uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select split_part(private.person_name(p_user), ' ', 1)
$$;

-- Counts one use against today's limit (tip 3, coach 15, ask 20, chat as set); false when over.
create or replace function private.sup_use(p_institution_id uuid, p_kind text, p_limit integer)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    tz text := coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka');
    d date := (now() at time zone tz)::date;
    n integer;
begin
    insert into public.supervisor_ai_uses (institution_id, user_id, day, kind, n) values (p_institution_id, auth.uid(), d, p_kind, 1)
    on conflict (institution_id, user_id, day, kind) do update set n = public.supervisor_ai_uses.n + 1
    returning public.supervisor_ai_uses.n into n;
    return n <= p_limit;
end
$$;

create or replace function private.sup_ai_enqueue(p_institution_id uuid, p_kind text, p_reader uuid, p_subject uuid,
    p_period date, p_by uuid default null, p_ask uuid default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    jid uuid;
begin
    insert into public.supervisor_ai_jobs (institution_id, kind, reader, subject, period, ask_id, requested_by)
    values (p_institution_id, p_kind, p_reader, p_subject, p_period, p_ask, p_by)
    on conflict do nothing
    returning id into jid;
    return jid;
end
$$;

-- ---------------------------------------------------------------------------
-- What the AI is given
-- ---------------------------------------------------------------------------

-- Numbers for a report or a question: the whole of the people's work in [from, to), each person by first
-- name, open findings, objections from notes and chances. Phones and e-mails never appear.
create or replace function private.sup_report_input(p_institution_id uuid, p_people uuid[], p_from timestamptz, p_to timestamptz)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    tz text := coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka');
begin
    return jsonb_build_object(
        'from', to_char(p_from at time zone tz, 'YYYY-MM-DD'), 'to', to_char(p_to at time zone tz, 'YYYY-MM-DD'),
        'team', (select jsonb_build_object(
            'calls', (select count(*) from public.call_logs c where c.institution_id = p_institution_id and c.deleted_at is null
                      and c.called_at >= p_from and c.called_at < p_to and c.user_id = any (p_people)),
            'talks', (select count(*) from public.call_logs c where c.institution_id = p_institution_id and c.deleted_at is null
                      and c.outcome = 'connected' and c.called_at >= p_from and c.called_at < p_to and c.user_id = any (p_people)),
            'new_leads', (select count(*) from public.leads l where l.institution_id = p_institution_id and l.deleted_at is null
                          and l.created_at >= p_from and l.created_at < p_to and l.assigned_to = any (p_people)),
            'admitted', (select count(*) from public.leads l where l.institution_id = p_institution_id and l.cancelled_at is null
                         and l.admitted_at >= p_from and l.admitted_at < p_to
                         and (l.assigned_to = any (p_people) or l.admitted_by = any (p_people))),
            'not_now', (select count(*) from public.leads l where l.institution_id = p_institution_id and l.lost_at >= p_from
                        and l.lost_at < p_to and l.lost_by = any (p_people)),
            'open_leads', (select count(*) from public.leads l where l.institution_id = p_institution_id and private.sup_open_lead(l)
                           and l.assigned_to = any (p_people)),
            'late_follow_ups', (select count(*) from public.follow_ups f join public.leads l on l.id = f.lead_id
                                where f.institution_id = p_institution_id and f.status = 'pending' and f.due_at < now()
                                  and f.due_at > now() - interval '14 days' and l.assigned_to = any (p_people)))),
        'people', (select coalesce(jsonb_agg(p order by p ->> 'name'), '[]') from (
            select jsonb_build_object('name', private.sup_first_name(u),
                'calls', (select count(*) from public.call_logs c where c.institution_id = p_institution_id and c.deleted_at is null
                          and c.called_at >= p_from and c.called_at < p_to and c.user_id = u),
                'talks', (select count(*) from public.call_logs c where c.institution_id = p_institution_id and c.deleted_at is null
                          and c.outcome = 'connected' and c.called_at >= p_from and c.called_at < p_to and c.user_id = u),
                'talk_minutes', (select round(coalesce(sum(c.duration_sec), 0) / 60.0) from public.call_logs c
                                 where c.institution_id = p_institution_id and c.deleted_at is null and c.outcome = 'connected'
                                   and c.called_at >= p_from and c.called_at < p_to and c.user_id = u),
                'admitted', (select count(*) from public.leads l where l.institution_id = p_institution_id and l.cancelled_at is null
                             and l.admitted_at >= p_from and l.admitted_at < p_to and l.assigned_to = u),
                'not_now', (select count(*) from public.leads l where l.institution_id = p_institution_id and l.lost_at >= p_from
                            and l.lost_at < p_to and l.lost_by = u),
                'open_leads', (select count(*) from public.leads l where l.institution_id = p_institution_id
                               and private.sup_open_lead(l) and l.assigned_to = u),
                'late_follow_ups', (select count(*) from public.follow_ups f join public.leads l on l.id = f.lead_id
                                    where f.institution_id = p_institution_id and f.status = 'pending' and f.due_at < now()
                                      and f.due_at > now() - interval '14 days' and l.assigned_to = u),
                'thin_notes', (select count(*) from public.note_insights n where n.institution_id = p_institution_id and n.user_id = u
                               and n.quality = 'thin' and n.note_at >= p_from and n.note_at < p_to),
                'open_findings', (select coalesce(jsonb_object_agg(rule, n), '{}') from (
                                      select f.rule, count(*) as n from public.supervisor_findings f
                                      where f.institution_id = p_institution_id and f.status = 'open' and f.user_id = u
                                      group by f.rule) x)) as p
            from unnest(p_people) u
            where exists (select 1 from public.leads l where l.institution_id = p_institution_id and l.assigned_to = u)
               or exists (select 1 from public.call_logs c where c.institution_id = p_institution_id and c.user_id = u
                          and c.called_at >= p_from)) y),
        'objections', (select coalesce(jsonb_object_agg(k, n), '{}') from (
            select k, count(*) as n from public.note_insights n, unnest(n.objections) k
            where n.institution_id = p_institution_id and n.user_id = any (p_people) and n.note_at >= p_from - interval '30 days'
            group by k order by n desc limit 9) o));
end
$$;

-- ---------------------------------------------------------------------------
-- The note reader
-- ---------------------------------------------------------------------------

-- New call and lead notes of the last two days wait to be read.
create or replace function private.sup_notes_collect(p_institution_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    n integer;
begin
    with ins as (
        insert into public.note_insights (institution_id, source, source_id, lead_id, user_id, note_at, text_hash)
        select p_institution_id, 'call', c.id::text, c.lead_id, c.user_id, c.called_at, md5(lower(btrim(c.notes)))
        from public.call_logs c
        where c.institution_id = p_institution_id and c.deleted_at is null and length(btrim(coalesce(c.notes, ''))) >= 3
          and c.called_at > now() - interval '2 days'
        union all
        select p_institution_id, 'note', a.id::text, a.lead_id, a.user_id, a.created_at,
               md5(lower(btrim(coalesce(a.details ->> 'text', a.details ->> 'note'))))
        from public.lead_activity a
        where a.institution_id = p_institution_id and a.action in ('note', 'note_added') and a.created_at > now() - interval '2 days'
          and length(btrim(coalesce(a.details ->> 'text', a.details ->> 'note', ''))) >= 3
        on conflict (institution_id, source, source_id) do nothing
        returning 1)
    select count(*) into n from ins;
    return n;
end
$$;

-- How many notes may still be read today.
create or replace function private.sup_notes_left(p_institution_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select greatest((private.sup_ai_cfg(p_institution_id) ->> 'notes_daily')::int - (
        select count(*) from public.note_insights n where n.institution_id = p_institution_id and n.status in ('working', 'done')
          and n.read_at >= ((now() at time zone coalesce((select time_zone from public.institutions where id = p_institution_id),
                                                          'Asia/Dhaka'))::date::timestamp
                            at time zone coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka')))::int, 0)
$$;

-- One person's next notes (up to 20 and today's limit), masked; a note copied to many leads is read once.
create or replace function private.sup_notes_todo(p_institution_id uuid, p_job uuid, p_limit integer default 20)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    tz text := coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka');
    who uuid;
    lim integer := least(coalesce(p_limit, 20), private.sup_notes_left(p_institution_id));
    out_ jsonb;
begin
    if lim <= 0 then
        return null;
    end if;
    select n.user_id into who from public.note_insights n
    where n.institution_id = p_institution_id and n.status = 'pending' order by n.note_at limit 1;
    if not found then
        return null;
    end if;
    with pick as (
        select distinct on (n.text_hash) n.id, n.text_hash
        from public.note_insights n
        where n.institution_id = p_institution_id and n.status = 'pending' and n.user_id is not distinct from who
        order by n.text_hash, n.note_at
        limit lim
    ), mark as (
        update public.note_insights n set status = 'working', job_id = p_job, tries = n.tries + 1, read_at = now()
        from pick where n.institution_id = p_institution_id and n.status = 'pending' and n.text_hash = pick.text_hash
          and n.user_id is not distinct from who
        returning n.id, n.text_hash, n.source, n.source_id, n.note_at, n.lead_id
    )
    select jsonb_agg(jsonb_build_object('ref', 'n' || r.rn, 'at', to_char(r.note_at at time zone tz, 'YYYY-MM-DD HH24:MI'),
                                        'kind', r.source, 'text', r.txt) order by r.rn)
    into out_
    from (select m.text_hash, min(m.note_at) as note_at, min(m.source) as source,
                 row_number() over (order by min(m.note_at)) as rn,
                 left(public.ai_mask(case when (array_agg(m.source order by m.note_at))[1] = 'call'
                     then (select c.notes from public.call_logs c where c.id::text = (array_agg(m.source_id order by m.note_at))[1])
                     else (select coalesce(a.details ->> 'text', a.details ->> 'note') from public.lead_activity a
                           where a.id::text = (array_agg(m.source_id order by m.note_at))[1]) end), 1000) as txt
          from mark m group by m.text_hash) r;
    -- refs → hashes, for the answer
    return jsonb_build_object('user', private.sup_first_name(who), 'today', to_char(now() at time zone tz, 'YYYY-MM-DD'),
        'weekday', to_char(now() at time zone tz, 'FMDay'), 'notes', coalesce(out_, '[]'),
        'refs', (select jsonb_object_agg('n' || rn, text_hash) from (
                     select text_hash, row_number() over (order by min(note_at)) as rn
                     from public.note_insights where job_id = p_job and status = 'working' group by text_hash) x));
end
$$;

-- ---------------------------------------------------------------------------
-- The AI rules: a promise with nothing planned, falling interest, thin notes
-- ---------------------------------------------------------------------------

create or replace function private.sup_ai_candidates(p_institution_id uuid)
returns table (rule text, key text, user_id uuid, lead_id uuid, lead_ids uuid[], info jsonb, day date)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    r jsonb := private.supervisor_setting(p_institution_id) -> 'rules';
    tz text := coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka');
    today date := (now() at time zone tz)::date;
    week_start date := today - ((extract(isodow from today)::int + 1) % 7);
begin
    -- 🤝 "will come Friday": the day came (or is today) and nothing is planned or done for it
    if (r #>> '{promise,on}')::boolean then
        return query
        select distinct on (n.lead_id) 'promise', 'promise:' || n.lead_id || ':' || n.promise_on, l.assigned_to, l.id, array[l.id],
               jsonb_build_object('name', l.name, 'on', n.promise_on, 'text', n.promise_text), null::date
        from public.note_insights n join public.leads l on l.id = n.lead_id
        where n.institution_id = p_institution_id and n.status = 'done' and n.promise_on is not null
          and n.note_at > now() - make_interval(days => (r #>> '{promise,days}')::int)
          and n.promise_on between today - 3 and today
          and private.sup_open_lead(l) and l.assigned_to is not null
          and not exists (select 1 from public.follow_ups f where f.lead_id = l.id and f.status in ('pending', 'done')
                          and (f.due_at at time zone tz)::date >= n.promise_on - 1)
          and not exists (select 1 from public.lead_visits v where v.lead_id = l.id and v.status in ('planned', 'done')
                          and (coalesce(v.visited_at, v.planned_at) at time zone tz)::date >= n.promise_on - 1)
          and not exists (select 1 from public.call_logs c where c.lead_id = l.id and c.deleted_at is null and c.outcome = 'connected'
                          and (c.called_at at time zone tz)::date >= n.promise_on)
        order by n.lead_id, n.note_at desc;
    end if;
    -- 📉 the last two read notes of a lead show falling interest
    if (r #>> '{interest_down,on}')::boolean then
        return query
        with last2 as (
            select n.lead_id, n.interest, row_number() over (partition by n.lead_id order by n.note_at desc) as rn
            from public.note_insights n
            where n.institution_id = p_institution_id and n.status = 'done' and n.interest is not null
              and n.note_at > now() - interval '30 days'
        ), down as (
            select a.lead_id from last2 a join last2 b on b.lead_id = a.lead_id and b.rn = 2
            where a.rn = 1 and a.interest < b.interest
        )
        select 'interest_down', 'interest_down:' || l.assigned_to, l.assigned_to, null::uuid, (array_agg(l.id))[1:50],
               jsonb_build_object('count', count(*)), null::date
        from down d join public.leads l on l.id = d.lead_id
        where private.sup_open_lead(l) and l.assigned_to is not null
        group by l.assigned_to
        having count(*) >= (r #>> '{interest_down,leads}')::int;
    end if;
    -- ✏️ many very short notes this week (and at least half of all)
    if (r #>> '{thin_notes,on}')::boolean then
        return query
        select 'thin_notes', 'thin_notes:' || n.user_id || ':' || week_start, n.user_id, null::uuid, (array_agg(distinct n.lead_id))[1:50],
               jsonb_build_object('count', count(*) filter (where n.quality = 'thin'), 'total', count(*)), null::date
        from public.note_insights n
        where n.institution_id = p_institution_id and n.status = 'done' and n.user_id is not null
          and n.note_at >= (week_start::timestamp at time zone tz)
        group by n.user_id
        having count(*) filter (where n.quality = 'thin') >= (r #>> '{thin_notes,notes}')::int
           and count(*) filter (where n.quality = 'thin') * 2 >= count(*);
    end if;
end
$$;

-- supervisor_run as in 7-D, with the AI rules on hourly runs while the AI part is on.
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
    ai_on boolean := private.module_enabled(p_institution_id, 'ai') and coalesce((cfg #>> '{ai,enabled}')::boolean, true);
    looked text[];
    n_new integer;
    n_fixed integer;
    cands jsonb;
begin
    select array_agg(k) into looked from jsonb_each(defs) d(k, v)
    where (p_heavy or not (v ->> 'heavy')::boolean) and (not coalesce((v ->> 'ai')::boolean, false) or ai_on);

    -- the candidates as one value (no temp table, so the linter can follow it)
    select coalesce(jsonb_agg(to_jsonb(x)), '[]') into cands from (
        select * from private.sup_candidates(p_institution_id, p_heavy)
        union all
        select * from private.sup_ai_candidates(p_institution_id) where p_heavy and ai_on) x;

    update public.supervisor_findings set status = 'open', snooze_until = null, updated_at = now()
    where institution_id = p_institution_id and status = 'snoozed' and snooze_until <= now();

    update public.supervisor_findings f set user_id = c.user_id, lead_id = c.lead_id, lead_ids = coalesce(c.lead_ids, '{}'),
        info = c.info, updated_at = now()
    from jsonb_to_recordset(cands) as c(rule text, key text, user_id uuid, lead_id uuid, lead_ids uuid[], info jsonb, day date)
    where f.institution_id = p_institution_id and f.key = c.key and f.status in ('open', 'snoozed')
      and (f.user_id is distinct from c.user_id or f.info <> c.info or f.lead_ids <> coalesce(c.lead_ids, '{}'));

    with gone as (
        update public.supervisor_findings f set status = 'fixed', closed_at = now(), updated_at = now()
        where f.institution_id = p_institution_id and f.status in ('open', 'snoozed') and f.rule = any (looked)
          and not exists (select 1 from jsonb_to_recordset(cands) as c(rule text, key text, user_id uuid, lead_id uuid, lead_ids uuid[], info jsonb, day date) where c.key = f.key)
        returning 1)
    select count(*) into n_fixed from gone;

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

    update public.supervisor_findings set status = 'expired', closed_at = now(), updated_at = now()
    where institution_id = p_institution_id and status in ('open', 'snoozed')
      and ((day is not null and day < today) or created_at < now() - interval '30 days');
    update public.supervisor_findings set status = 'expired', closed_at = now(), updated_at = now()
    where institution_id = p_institution_id and status in ('open', 'snoozed')
      and (not coalesce((cfg #>> array['rules', rule, 'on'])::boolean, true)
           or (not ai_on and coalesce((defs #>> array[rule, 'ai'])::boolean, false)));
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
-- The tick: rules, brief, day-end (7-D) plus the AI reports and the note reader
-- ---------------------------------------------------------------------------

create or replace function private.sup_ai_tick(p_institution_id uuid, p_working boolean, p_hour integer, p_cfg jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    tz text := coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka');
    today date := (now() at time zone tz)::date;
    tl uuid;
begin
    if not private.sup_ai_ready(p_institution_id) then
        return;
    end if;
    -- 📊 the day report (working days) and the week report (on its day), from the end of the day
    if (p_cfg #>> '{ai,reports}')::boolean and p_hour >= (p_cfg ->> 'end_hour')::int then
        if p_working then
            perform private.sup_ai_enqueue(p_institution_id, 'daily', null, null, today);
            for tl in select distinct m.team_lead_id from public.memberships m
                      where m.institution_id = p_institution_id and m.status = 'active' and m.team_lead_id is not null
                        and not private.is_admin_member(p_institution_id, m.team_lead_id) loop
                perform private.sup_ai_enqueue(p_institution_id, 'daily', tl, null, today);
            end loop;
        end if;
        if extract(dow from today)::int = (p_cfg #>> '{ai,weekly_day}')::int then
            perform private.sup_ai_enqueue(p_institution_id, 'weekly', null, null, today);
        end if;
    end if;
    -- 📝 the note reader, in working hours, one batch at a time, within today's limit
    if p_working and p_hour >= (p_cfg ->> 'start_hour')::int and p_hour <= (p_cfg ->> 'end_hour')::int then
        perform private.sup_notes_collect(p_institution_id);
        if private.sup_notes_left(p_institution_id) > 0
           and exists (select 1 from public.note_insights where institution_id = p_institution_id and status = 'pending')
           and not exists (select 1 from public.supervisor_ai_jobs where institution_id = p_institution_id and kind = 'notes'
                           and status in ('pending', 'working')) then
            perform private.sup_ai_enqueue(p_institution_id, 'notes', null, null, today);
        end if;
    end if;
    -- tidy: reports and asks kept 90 days, finished jobs 7 days
    delete from public.supervisor_reports where institution_id = p_institution_id and created_at < now() - interval '90 days';
    delete from public.supervisor_asks where institution_id = p_institution_id and created_at < now() - interval '90 days';
    delete from public.supervisor_ai_jobs where institution_id = p_institution_id and status in ('done', 'failed')
        and created_at < now() - interval '7 days';
    delete from public.note_insights where institution_id = p_institution_id and note_at < now() - interval '120 days';
end
$$;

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
            perform private.sup_ai_tick(inst, working, hr, cfg);
            n := n + 1;
        exception when others then
            raise warning 'supervisor_tick %: %', inst, sqlerrm;
        end;
    end loop;
    if exists (select 1 from public.supervisor_ai_jobs where status = 'pending' and due_at <= now()) then
        perform private.ai_kick(false);
    end if;
    return n;
end
$$;

-- ---------------------------------------------------------------------------
-- The app
-- ---------------------------------------------------------------------------

-- 📊 the latest day and week reports I may read, and my tip for today.
create or replace function public.supervisor_reports_latest()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_require();
    me uuid := auth.uid();
    admin boolean := public.sup_is_admin();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
begin
    return jsonb_build_object(
        'ready', private.sup_ai_ready(inst, 'reports'),
        'daily', (select jsonb_build_object('period', r.period, 'data', r.data, 'created_at', r.created_at) from public.supervisor_reports r
                  where r.institution_id = inst and r.kind = 'daily' and public.sup_is_manager()
                    and ((admin and r.reader is null) or (not admin and r.reader = me))
                  order by r.period desc, r.created_at desc limit 1),
        'weekly', (select jsonb_build_object('period', r.period, 'data', r.data, 'created_at', r.created_at) from public.supervisor_reports r
                   where r.institution_id = inst and r.kind = 'weekly' and admin and r.reader is null
                   order by r.period desc, r.created_at desc limit 1),
        'tip', (select jsonb_build_object('period', r.period, 'data', r.data) from public.supervisor_reports r
                where r.institution_id = inst and r.kind = 'tip' and r.reader = me and r.period = (now() at time zone tz)::date
                order by r.created_at desc limit 1));
end
$$;

-- 💡 today's tip for me: made once a day (3 asks a day at most).
create or replace function public.supervisor_tip()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_require();
    me uuid := auth.uid();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    today date := (now() at time zone tz)::date;
    r public.supervisor_reports;
    j public.supervisor_ai_jobs;
begin
    select * into r from public.supervisor_reports where institution_id = inst and kind = 'tip' and reader = me and period = today
    order by created_at desc limit 1;
    if found then
        return jsonb_build_object('status', 'done', 'data', r.data);
    end if;
    if not private.sup_ai_ready(inst) then
        return jsonb_build_object('status', 'off');
    end if;
    select * into j from public.supervisor_ai_jobs where institution_id = inst and kind = 'tip' and reader = me and period = today;
    if found and j.status <> 'failed' then
        return jsonb_build_object('status', j.status);
    end if;
    if not private.sup_use(inst, 'tip', 3) then
        return jsonb_build_object('status', 'limit');
    end if;
    delete from public.supervisor_ai_jobs where institution_id = inst and kind = 'tip' and reader = me and period = today;
    perform private.sup_ai_enqueue(inst, 'tip', me, null, today, me);
    perform private.ai_kick(true);
    return jsonb_build_object('status', 'pending');
end
$$;

-- 🧑‍🏫 a coach page about a person I look after (not myself): once a day per person, 15 a day.
create or replace function public.supervisor_coach(p_user uuid, p_make boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_require();
    me uuid := auth.uid();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    today date := (now() at time zone tz)::date;
    r public.supervisor_reports;
    j public.supervisor_ai_jobs;
begin
    if p_user = me or not public.sup_is_manager() or not public.sup_can_see(p_user) then
        raise exception 'You can talk only about people you look after.' using errcode = '42501';
    end if;
    select * into r from public.supervisor_reports where institution_id = inst and kind = 'coach' and subject = p_user and period = today
    order by created_at desc limit 1;
    if found then
        return jsonb_build_object('status', 'done', 'data', r.data, 'name', private.person_name(p_user));
    end if;
    select * into j from public.supervisor_ai_jobs where institution_id = inst and kind = 'coach' and subject = p_user and period = today
    order by created_at desc limit 1;
    if found and j.status <> 'failed' then
        return jsonb_build_object('status', j.status, 'name', private.person_name(p_user));
    end if;
    if not coalesce(p_make, false) then
        return jsonb_build_object('status', case when found then 'failed' else 'none' end, 'name', private.person_name(p_user),
                                  'ready', private.sup_ai_ready(inst, 'coach'));
    end if;
    if not private.sup_ai_ready(inst, 'coach') then
        raise exception 'The AI coach is off or no AI is set up.' using errcode = '22023';
    end if;
    if not private.sup_use(inst, 'coach', 15) then
        raise exception 'That is all the coach pages for today.' using errcode = '54000';
    end if;
    delete from public.supervisor_ai_jobs where institution_id = inst and kind = 'coach' and subject = p_user and period = today;
    perform private.sup_ai_enqueue(inst, 'coach', me, p_user, today, me);
    perform private.ai_kick(true);
    return jsonb_build_object('status', 'pending', 'name', private.person_name(p_user));
end
$$;

-- 💬 a question to the supervisor, answered from the numbers I may see (20 a day).
create or replace function public.supervisor_ask(p_question text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_require();
    aid uuid;
begin
    if not private.sup_ai_ready(inst, 'ask') then
        raise exception 'Questions to the supervisor are off or no AI is set up.' using errcode = '22023';
    end if;
    if length(btrim(coalesce(p_question, ''))) < 2 then
        raise exception 'Write a question.' using errcode = '22023';
    end if;
    if not private.sup_use(inst, 'ask', 20) then
        raise exception 'That is all the questions for today.' using errcode = '54000';
    end if;
    insert into public.supervisor_asks (institution_id, user_id, question) values (inst, auth.uid(), left(btrim(p_question), 500))
    returning id into aid;
    perform private.sup_ai_enqueue(inst, 'ask', auth.uid(), null, null, auth.uid(), aid);
    perform private.ai_kick(true);
    return aid;
end
$$;

create or replace function public.supervisor_asks_list(p_limit integer default 20)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_require();
begin
    return jsonb_build_object('ready', private.sup_ai_ready(inst, 'ask'),
        'asks', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'question', a.question, 'status', a.status, 'answer', a.answer,
                                                              'provider', a.provider, 'error', a.error, 'created_at', a.created_at)
                                           order by a.created_at desc), '[]')
                 from (select * from public.supervisor_asks where institution_id = inst and user_id = auth.uid()
                       order by created_at desc limit least(greatest(coalesce(p_limit, 20), 1), 50)) a));
end
$$;

-- 🎯 monthly admission targets per course.
create or replace function public.supervisor_targets(p_month date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_require();
    m date := date_trunc('month', coalesce(p_month, now()::date))::date;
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
$$;

create or replace function public.supervisor_targets_set(p_month date, p_items jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_require();
    m date := date_trunc('month', p_month)::date;
    e jsonb;
begin
    if not public.sup_is_admin() then
        raise exception 'Only admins set the targets.' using errcode = '42501';
    end if;
    if m is null or jsonb_typeof(p_items) <> 'array' then
        raise exception 'Bad targets.' using errcode = '22023';
    end if;
    for e in select * from jsonb_array_elements(p_items) loop
        continue when not exists (select 1 from public.courses where id = (e ->> 'course_id')::uuid and institution_id = inst);
        if coalesce((e ->> 'target')::int, 0) <= 0 then
            delete from public.admission_targets where institution_id = inst and month = m and course_id = (e ->> 'course_id')::uuid;
        else
            insert into public.admission_targets (institution_id, month, course_id, target, updated_by)
            values (inst, m, (e ->> 'course_id')::uuid, least((e ->> 'target')::int, 100000), auth.uid())
            on conflict (institution_id, month, course_id) do update set target = excluded.target, updated_by = auth.uid(), updated_at = now();
        end if;
    end loop;
    perform private.audit(inst, 'supervisor.targets', 'admission_targets', null, null, jsonb_build_object('month', m));
end
$$;

-- Per course: target, admitted so far, pace, needed per day, open pipeline and the expected end of month.
create or replace function public.supervisor_forecast(p_month date default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_require();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    today date := (now() at time zone tz)::date;
    m date := date_trunc('month', coalesce(p_month, today))::date;
    m_end date := (m + interval '1 month')::date;
    from_ts timestamptz := m::timestamp at time zone tz;
    to_ts timestamptz := m_end::timestamp at time zone tz;
    days_total integer := m_end - m;
    days_gone integer := greatest(least(today, m_end - 1) - m + 1, 0);
    days_left integer := greatest(m_end - greatest(today, m), 0);
begin
    if not public.sup_is_manager() then
        raise exception 'Only Team Leads and admins see the forecast.' using errcode = '42501';
    end if;
    return jsonb_build_object('month', m, 'days_total', days_total, 'days_gone', days_gone, 'days_left', days_left,
        'courses', (select coalesce(jsonb_agg(x order by x ->> 'name'), '[]') from (
            select jsonb_build_object('course_id', c.id, 'name', c.name, 'target', t.target, 'admitted', a.n,
                'pace', case when days_gone > 0 then round(a.n::numeric / days_gone, 2) end,
                'needed_per_day', case when t.target is not null and days_left > 0 then round(greatest(t.target - a.n, 0)::numeric / days_left, 2) end,
                'pipeline', p.n,
                'expected', case when days_gone > 0 and m <= today then round(a.n + a.n::numeric / days_gone * days_left) else a.n end) as x
            from public.courses c
            left join public.admission_targets t on t.institution_id = inst and t.month = m and t.course_id = c.id
            cross join lateral (select count(*)::int as n from public.leads l where l.institution_id = inst and l.cancelled_at is null
                                and l.admitted_at >= from_ts and l.admitted_at < to_ts
                                and coalesce(l.admitted_course_id, l.pipeline_course_id) = c.id) a
            cross join lateral (select count(*)::int as n from public.leads l where l.institution_id = inst and private.sup_open_lead(l)
                                and (l.pipeline_course_id = c.id or c.id = any (l.course_ids))) p
            where c.institution_id = inst and coalesce(c.is_active, true) and (t.target is not null or a.n > 0)) y));
end
$$;

-- 📚 objection kinds in the leads I may see (from read notes and lead chances), with the playbook answers.
create or replace function public.supervisor_objections(p_days integer default 30)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_require();
    people uuid[] := private.sup_people(inst, auth.uid());
    since timestamptz := now() - make_interval(days => least(greatest(coalesce(p_days, 30), 1), 180));
    book jsonb := coalesce(private.setting(inst, 'supervisor_playbook') -> 'items', '[]');
begin
    return jsonb_build_object('can_edit', public.sup_is_admin(),
        'kinds', (select coalesce(jsonb_agg(jsonb_build_object('kind', k, 'count', n,
                                  'answer', (select b ->> 'answer' from jsonb_array_elements(book) b where b ->> 'kind' = k limit 1))
                                  order by n desc), '[]')
                  from (select k, count(*)::int as n from (
                            select unnest(ni.objections) as k from public.note_insights ni join public.leads l on l.id = ni.lead_id
                            where ni.institution_id = inst and ni.note_at >= since and l.assigned_to = any (people)
                            union all
                            select o ->> 'kind' from public.lead_chances ch join public.leads l on l.id = ch.lead_id,
                                 jsonb_array_elements(ch.objections) o
                            where ch.institution_id = inst and ch.done_at >= since and l.assigned_to = any (people)) z
                        where k is not null group by k) y),
        'playbook', book);
end
$$;

-- Before and after the supervisor: the 30 days before its first run against the last 30 days.
create or replace function public.supervisor_impact()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_require();
    started timestamptz := (select min(created_at) from public.supervisor_findings where institution_id = inst);
    people uuid[] := private.sup_people(inst, auth.uid());
begin
    if not public.sup_is_manager() then
        raise exception 'Only Team Leads and admins see this.' using errcode = '42501';
    end if;
    if started is null or started > now() - interval '7 days' then
        return jsonb_build_object('ready', false, 'started', started);
    end if;
    return jsonb_build_object('ready', true, 'started', started,
        'before', private.sup_period_numbers(inst, people, started - interval '30 days', started),
        'after', private.sup_period_numbers(inst, people, greatest(started, now() - interval '30 days'), now()));
end
$$;

create or replace function private.sup_period_numbers(p_institution_id uuid, p_people uuid[], p_from timestamptz, p_to timestamptz)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'days', greatest(extract(epoch from p_to - p_from) / 86400, 1)::int,
        'calls_per_day', round((select count(*) from public.call_logs c where c.institution_id = p_institution_id and c.deleted_at is null
                                and c.called_at >= p_from and c.called_at < p_to and c.user_id = any (p_people))
                               / greatest(extract(epoch from p_to - p_from) / 86400, 1)::numeric, 1),
        'follow_ups_late_pct', (select case when count(*) > 0 then round(100.0 * count(*) filter (
                                    where f.status = 'pending' or f.completed_at > f.due_at + interval '2 hours') / count(*)) end
                                from public.follow_ups f join public.leads l on l.id = f.lead_id
                                where f.institution_id = p_institution_id and f.due_at >= p_from and f.due_at < least(p_to, now())
                                  and l.assigned_to = any (p_people)),
        'first_call_hours', (select round((percentile_cont(0.5) within group (order by extract(epoch from fc.at - l.created_at) / 3600))::numeric, 1)
                             from public.leads l
                             cross join lateral (select min(c.called_at) as at from public.call_logs c where c.lead_id = l.id
                                                 and c.deleted_at is null) fc
                             where l.institution_id = p_institution_id and l.created_at >= p_from and l.created_at < p_to
                               and l.assigned_to = any (p_people) and fc.at is not null),
        'admitted', (select count(*) from public.leads l where l.institution_id = p_institution_id and l.cancelled_at is null
                     and l.admitted_at >= p_from and l.admitted_at < p_to and l.assigned_to = any (p_people)))
$$;

-- ---------------------------------------------------------------------------
-- Worker (service role)
-- ---------------------------------------------------------------------------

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
        or exists (select 1 from public.admission_credits c where c.status = 'pending' and c.due_at <= now()
                   and private.ai_credit_ready(c.institution_id)
                   and (c.queue_kind = 'redo' or (private.ai_credit_plan(c.institution_id) ->> 'budget_ok')::boolean
                        or (private.ai_credit_plan(c.institution_id) ->> 'free')::boolean))
        or exists (select 1 from public.supervisor_ai_jobs j where j.status = 'pending' and j.due_at <= now()
                   and private.sup_ai_ready(j.institution_id))
$$;

-- Up to [limit] jobs with what each needs. Over the budget only Gemini is used, except for questions people
-- are waiting on (tip, coach, ask).
create or replace function public.sup_ai_claim(p_limit integer default 3)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    j record;
    out_ jsonb := '[]';
    n integer := 0;
    cfg jsonb;
    plan jsonb;
    keys jsonb;
    inp jsonb;
    tz text;
    today date;
    people uuid[];
    ak public.supervisor_asks;
begin
    update public.supervisor_ai_jobs set status = case when tries >= 3 then 'failed' else 'pending' end,
        error = case when tries >= 3 then 'The AI did not answer in time.' else error end, due_at = now()
    where status = 'working' and started_at < now() - interval '10 minutes';
    update public.note_insights n set status = case when n.tries >= 3 then 'failed' else 'pending' end, job_id = null
    where n.status = 'working' and not exists (select 1 from public.supervisor_ai_jobs sj where sj.id = n.job_id and sj.status = 'working');
    update public.supervisor_asks a set status = 'failed', error = coalesce(a.error, 'The AI could not answer.')
    where a.status in ('pending', 'working')
      and exists (select 1 from public.supervisor_ai_jobs sj where sj.ask_id = a.id and sj.status = 'failed');

    for j in
        select * from public.supervisor_ai_jobs
        where status = 'pending' and due_at <= now()
        order by array_position(array['ask', 'tip', 'coach', 'daily', 'weekly', 'notes'], kind), due_at
        limit 100
        for update skip locked
    loop
        exit when n >= least(greatest(coalesce(p_limit, 3), 1), 10);
        continue when not private.sup_ai_ready(j.institution_id);
        cfg := private.sup_ai_cfg(j.institution_id);
        plan := private.sup_ai_plan(j.institution_id);
        if not (plan ->> 'budget_ok')::boolean and j.kind not in ('ask', 'tip', 'coach') then
            plan := jsonb_set(plan, '{providers}', coalesce((select jsonb_agg(p) from jsonb_array_elements_text(plan -> 'providers') p
                                                            where p <> 'claude'), '[]'));
            continue when jsonb_array_length(plan -> 'providers') = 0;
        end if;
        tz := coalesce((select time_zone from public.institutions where id = j.institution_id), 'Asia/Dhaka');
        today := (now() at time zone tz)::date;
        inp := case j.kind
            when 'notes' then private.sup_notes_todo(j.institution_id, j.id, 20)
            when 'daily' then private.sup_report_input(j.institution_id,
                case when j.reader is null then private.sup_people(j.institution_id, null) || array(
                         select user_id from public.memberships where institution_id = j.institution_id and status = 'active')
                     else private.sup_people(j.institution_id, j.reader) end,
                (j.period::timestamp at time zone tz), ((j.period + 1)::timestamp at time zone tz))
            when 'weekly' then private.sup_report_input(j.institution_id,
                array(select user_id from public.memberships where institution_id = j.institution_id and status = 'active'),
                ((j.period - 6)::timestamp at time zone tz), ((j.period + 1)::timestamp at time zone tz))
            when 'coach' then private.sup_report_input(j.institution_id, array[j.subject],
                now() - interval '14 days', now()) || jsonb_build_object('person', private.sup_first_name(j.subject),
                'team', private.sup_report_input(j.institution_id, private.sup_people(j.institution_id, j.reader),
                                                 now() - interval '14 days', now()) -> 'team')
            when 'tip' then private.sup_report_input(j.institution_id, array[j.reader], now() - interval '7 days', now())
                || jsonb_build_object('today_tasks', jsonb_array_length(coalesce((
                       select jsonb_agg(1) from public.supervisor_findings f where f.institution_id = j.institution_id
                         and f.user_id = j.reader and f.status = 'open'), '[]')))
            else null end;
        if j.kind = 'ask' then
            select * into ak from public.supervisor_asks where id = j.ask_id;
            people := private.sup_people(j.institution_id, ak.user_id);
            inp := jsonb_build_object('question', public.ai_mask(ak.question), 'asker', private.sup_first_name(ak.user_id),
                'numbers', private.sup_report_input(j.institution_id, people, now() - interval '30 days', now()));
            update public.supervisor_asks set status = 'working' where id = j.ask_id;
        end if;
        if inp is null then
            update public.supervisor_ai_jobs set status = 'done', done_at = now(), error = 'Nothing to read.' where id = j.id;
            continue;
        end if;
        select coalesce(jsonb_object_agg(s.provider, k.api_key), '{}') into keys
        from public.ai_provider_status s join private.ai_keys k on k.status_id = s.id
        where s.institution_id = j.institution_id and plan -> 'providers' ? s.provider;
        update public.supervisor_ai_jobs set status = 'working', started_at = now(), tries = tries + 1 where id = j.id;
        out_ := out_ || jsonb_build_array(jsonb_build_object(
            'id', j.id, 'institution_id', j.institution_id, 'kind', j.kind, 'period', j.period,
            'mode', plan ->> 'mode', 'providers', plan -> 'providers', 'keys', keys,
            'model', cfg ->> 'model', 'effort', cfg ->> 'effort', 'gemini_model', private.ai_gemini_model(j.institution_id),
            'input', inp - 'refs', 'refs', inp -> 'refs'));
        n := n + 1;
    end loop;
    return out_;
end
$$;

-- One answer. notes: [{ref, promise_date, promise_text, objections, interest, quality, tip}]; the others are
-- kept as they are (reports, coach, tip) or become the question's answer.
create or replace function public.sup_ai_save(p_job_id uuid, p_provider text, p_answer jsonb, p_model text, p_refs jsonb default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    j public.supervisor_ai_jobs;
    tz text;
    e jsonb;
    h text;
    d date;
    allowed text[] := array['fee', 'family', 'distance', 'time', 'other_college', 'job', 'doubt', 'documents', 'other'];
begin
    select * into j from public.supervisor_ai_jobs where id = p_job_id for update;
    if not found or jsonb_typeof(p_answer) <> 'object' then
        raise exception 'Bad answer.' using errcode = '22023';
    end if;
    tz := coalesce((select time_zone from public.institutions where id = j.institution_id), 'Asia/Dhaka');
    if j.kind = 'notes' then
        for e in select * from jsonb_array_elements(coalesce(p_answer -> 'notes', '[]')) loop
            h := p_refs ->> (e ->> 'ref');
            continue when h is null;
            begin
                d := nullif(e ->> 'promise_date', '')::date;
            exception when others then
                d := null;
            end;
            update public.note_insights n set status = 'done', job_id = null,
                promise_on = case when d is not null and d >= (n.note_at at time zone tz)::date
                                       and d <= (n.note_at at time zone tz)::date + 60 then d end,
                promise_text = case when d is not null then left(nullif(e ->> 'promise_text', ''), 300) end,
                objections = array(select distinct o from jsonb_array_elements_text(coalesce(e -> 'objections', '[]')) o where o = any (allowed)),
                interest = case when (e ->> 'interest') in ('-1', '0', '1') then (e ->> 'interest')::smallint end,
                quality = case when e ->> 'quality' in ('good', 'thin', 'skip') then e ->> 'quality' end,
                tip = left(nullif(e ->> 'tip', ''), 300)
            where n.job_id = j.id and n.status = 'working' and n.text_hash = h;
        end loop;
        -- notes the answer left out go back to wait (or fail after 3 tries)
        update public.note_insights set status = case when tries >= 3 then 'failed' else 'pending' end, job_id = null
        where job_id = j.id and status = 'working';
    elsif j.kind = 'ask' then
        update public.supervisor_asks set status = 'done', answer = p_answer, provider = p_provider, model = p_model, done_at = now()
        where id = j.ask_id;
    else
        insert into public.supervisor_reports (institution_id, kind, reader, subject, period, data, provider, model)
        values (j.institution_id, j.kind, j.reader, j.subject, coalesce(j.period, (now() at time zone tz)::date), p_answer, p_provider, p_model);
        if j.kind in ('daily', 'weekly') then
            perform private.notify_i18n(j.institution_id, r.u, 'supervisor',
                jsonb_build_object('en', jsonb_build_object('title', case j.kind when 'daily' then '📊 Today''s AI report' else '📊 This week''s AI report' end,
                                                            'body', left(coalesce(p_answer ->> 'headline', ''), 200)),
                                   'bn', jsonb_build_object('title', case j.kind when 'daily' then '📊 আজকের AI রিপোর্ট' else '📊 এই সপ্তাহের AI রিপোর্ট' end,
                                                            'body', left(coalesce(p_answer ->> 'headline', ''), 200))),
                jsonb_build_object('route', '/supervisor', 'tab', 'reports'), 'sup:report:' || j.kind || ':' || j.period, false)
            from (select case when j.reader is not null then j.reader end as u
                  union
                  select m.user_id from public.memberships m
                  where j.reader is null and m.institution_id = j.institution_id and m.status = 'active'
                    and private.is_admin_member(j.institution_id, m.user_id)) r
            where r.u is not null;
        end if;
    end if;
    update public.supervisor_ai_jobs set status = 'done', done_at = now(), error = null where id = j.id;
end
$$;

create or replace function public.sup_ai_fail(p_job_id uuid, p_error text, p_retry boolean default true)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    j public.supervisor_ai_jobs;
begin
    update public.supervisor_ai_jobs set
        status = case when coalesce(p_retry, true) and tries < 3 then 'pending' else 'failed' end,
        due_at = case when coalesce(p_retry, true) and tries < 3 then now() + interval '5 minutes' else due_at end,
        error = left(p_error, 500)
    where id = p_job_id returning * into j;
    update public.note_insights set status = case when tries >= 3 then 'failed' else 'pending' end, job_id = null
    where job_id = p_job_id and status = 'working';
    if j.status = 'failed' and j.ask_id is not null then
        update public.supervisor_asks set status = 'failed', error = left(p_error, 500) where id = j.ask_id;
    end if;
end
$$;

create or replace function public.sup_ai_release(p_job_id uuid, p_error text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.supervisor_ai_jobs set status = 'pending', tries = greatest(tries - 1, 0), due_at = now() + interval '2 minutes',
        error = coalesce(left(p_error, 500), error)
    where id = p_job_id and status = 'working';
    update public.note_insights set status = 'pending', tries = greatest(tries - 1, 0), job_id = null
    where job_id = p_job_id and status = 'working';
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.supervisor_reports_latest(), public.supervisor_tip(), public.supervisor_coach(uuid, boolean),
    public.supervisor_ask(text), public.supervisor_asks_list(integer), public.supervisor_targets(date),
    public.supervisor_targets_set(date, jsonb), public.supervisor_forecast(date), public.supervisor_objections(integer),
    public.supervisor_impact(), public.sup_ai_claim(integer), public.sup_ai_save(uuid, text, jsonb, text, jsonb),
    public.sup_ai_fail(uuid, text, boolean), public.sup_ai_release(uuid, text)
    from public, anon;
grant execute on function public.supervisor_reports_latest(), public.supervisor_tip(), public.supervisor_coach(uuid, boolean),
    public.supervisor_ask(text), public.supervisor_asks_list(integer), public.supervisor_targets(date),
    public.supervisor_targets_set(date, jsonb), public.supervisor_forecast(date), public.supervisor_objections(integer),
    public.supervisor_impact()
    to authenticated;
revoke execute on function public.sup_ai_claim(integer), public.sup_ai_save(uuid, text, jsonb, text, jsonb),
    public.sup_ai_fail(uuid, text, boolean), public.sup_ai_release(uuid, text)
    from authenticated;
grant execute on function public.sup_ai_claim(integer), public.sup_ai_save(uuid, text, jsonb, text, jsonb),
    public.sup_ai_fail(uuid, text, boolean), public.sup_ai_release(uuid, text)
    to service_role;
revoke execute on function private.sup_ai_cfg(uuid), private.sup_ai_plan(uuid), private.sup_ai_ready(uuid, text),
    private.sup_people(uuid, uuid), private.sup_first_name(uuid), private.sup_use(uuid, text, integer),
    private.sup_ai_enqueue(uuid, text, uuid, uuid, date, uuid, uuid), private.sup_report_input(uuid, uuid[], timestamptz, timestamptz),
    private.sup_notes_collect(uuid), private.sup_notes_left(uuid), private.sup_notes_todo(uuid, uuid, integer),
    private.sup_ai_candidates(uuid), private.supervisor_run(uuid, boolean), private.sup_ai_tick(uuid, boolean, integer, jsonb),
    private.supervisor_tick(), private.sup_period_numbers(uuid, uuid[], timestamptz, timestamptz), private.ai_has_work()
    from public, anon, authenticated;
