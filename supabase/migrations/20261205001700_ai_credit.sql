-- 7-C: AI admission credit (§7.1 6.3, §7.2): when a lead is admitted, the AI splits the admission between the
-- people who worked on it (whole percents with a reason each, the decisive factor and its confidence). The
-- split is written to admission_shares with method 'ai' (D167), so Admission contribution and Credits use it
-- in place of the worked-out split. Shares set by hand are kept until "work out again". D206.

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('ai_credit',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"},
        "mode": {"type": "string", "enum": ["claude", "gemini", "gemini_then_claude", "compare"]},
        "model": {"type": "string", "enum": ["claude-sonnet-5-5", "claude-haiku-5-5"]},
        "effort": {"type": "string", "enum": ["low", "medium", "high"]},
        "window_days": {"type": "integer", "enum": [60, 90, 180, 365]},
        "view": {"type": "object", "additionalProperties": false, "properties": {
            "all": {"type": "boolean"},
            "roles": {"type": "array", "items": {"type": "string", "pattern": "^[a-z][a-z0-9_]{1,39}$"}, "maxItems": 50},
            "people": {"type": "array", "items": {"type": "string", "format": "uuid"}, "maxItems": 200}}},
        "guidance": {"type": "string", "maxLength": 2000}}}',
     '{"enabled": true, "mode": "claude", "model": "claude-sonnet-5-5", "effort": "medium", "window_days": 180,
       "view": {"all": false, "roles": [], "people": []}, "guidance": ""}',
     'AI admission credit (§7.1 6.3): on/off, which AI, Claude model and effort, how far back to look, who sees the shares and extra rules.',
     'settings.manage');

-- ---------------------------------------------------------------------------
-- Tables (server only; the app reads them through RPCs)
-- ---------------------------------------------------------------------------

create table public.admission_credits (
    lead_id uuid primary key references public.leads (id) on delete cascade,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    status text not null default 'pending' check (status in ('pending', 'working', 'done', 'failed')),
    -- auto (admitted), group (past admissions), redo (an admin asked)
    queue_kind text check (queue_kind in ('auto', 'group', 'redo')),
    due_at timestamptz,
    tries integer not null default 0,
    requested_by uuid references auth.users (id) on delete set null,
    decisive text check (length(decisive) <= 500),
    confidence text check (confidence in ('high', 'medium', 'low')),
    model text check (length(model) <= 80),
    provider text check (provider in ('claude', 'gemini')),
    side_note text check (length(side_note) <= 300),
    started_at timestamptz,
    done_at timestamptz,
    error text check (length(error) <= 500),
    updated_at timestamptz not null default now()
);
create index admission_credits_queue_idx on public.admission_credits (due_at) where status = 'pending';
create index admission_credits_inst_idx on public.admission_credits (institution_id, status);

create table public.admission_credit_answers (
    lead_id uuid not null references public.leads (id) on delete cascade,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    provider text not null check (provider in ('claude', 'gemini')),
    shares jsonb not null default '[]',
    decisive text check (length(decisive) <= 500),
    confidence text check (confidence in ('high', 'medium', 'low')),
    model text check (length(model) <= 80),
    done_at timestamptz not null default now(),
    primary key (lead_id, provider)
);
create index admission_credit_answers_inst_idx on public.admission_credit_answers (institution_id);

alter table public.admission_credits enable row level security;
alter table public.admission_credit_answers enable row level security;
revoke all on public.admission_credits, public.admission_credit_answers from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Settings, who sees, readiness
-- ---------------------------------------------------------------------------

create or replace function private.ai_credit_cfg(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(private.setting(p_institution_id, 'ai_credit'), '{}')
$$;

-- Admins and people who see every lead (D167), and with the AI module on also "who sees the shares".
create or replace function public.can_see_contribution()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(public.is_active_member() and (public.has_permission('settings.manage')
        or public.has_permission('leads.view_all') or public.has_permission('reports.view_all')
        or (private.module_enabled(public.current_institution_id(), 'ai') and (
            coalesce((v ->> 'all')::boolean, false)
            or coalesce(v -> 'roles' ? public.current_role_key(), false)
            or coalesce(v -> 'people' ? auth.uid()::text, false)))), false)
    from (select private.ai_credit_cfg(public.current_institution_id()) -> 'view' as v) x
$$;

create or replace function private.ai_credit_plan(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select private.ai_feature_plan(p_institution_id, coalesce(private.ai_credit_cfg(p_institution_id) ->> 'mode', 'claude'))
$$;

create or replace function private.ai_credit_ready(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select private.module_enabled(p_institution_id, 'ai')
       and coalesce((private.ai_credit_cfg(p_institution_id) ->> 'enabled')::boolean, true)
       and jsonb_array_length(private.ai_credit_plan(p_institution_id) -> 'providers') > 0
$$;

create or replace function private.ai_credit_enqueue(p_institution_id uuid, p_lead_id uuid, p_kind text, p_due timestamptz,
    p_by uuid default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into public.admission_credits (lead_id, institution_id, status, queue_kind, due_at, requested_by)
    values (p_lead_id, p_institution_id, 'pending', p_kind, p_due, p_by)
    on conflict (lead_id) do update set
        status = case when public.admission_credits.status = 'working' then 'working' else 'pending' end,
        queue_kind = case when p_kind = 'redo' or public.admission_credits.queue_kind is null then p_kind
                          else public.admission_credits.queue_kind end,
        due_at = excluded.due_at, requested_by = coalesce(excluded.requested_by, public.admission_credits.requested_by),
        tries = case when public.admission_credits.status = 'working' then public.admission_credits.tries else 0 end,
        error = null, updated_at = now();
end
$$;

-- ---------------------------------------------------------------------------
-- Admitted → queued; cancelled → out of the queue
-- ---------------------------------------------------------------------------

create or replace function private.ai_credit_on_admit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.admitted_at is not null and new.cancelled_at is null and old.admitted_at is null then
        if private.module_enabled(new.institution_id, 'ai')
           and coalesce((private.ai_credit_cfg(new.institution_id) ->> 'enabled')::boolean, true) then
            -- a few minutes, so the paperwork right after the admission is part of the story
            perform private.ai_credit_enqueue(new.institution_id, new.id, 'auto', now() + interval '5 minutes');
        end if;
    elsif (new.cancelled_at is not null and old.cancelled_at is null) or (new.admitted_at is null and old.admitted_at is not null) then
        delete from public.admission_credits where lead_id = new.id and status in ('pending', 'failed');
    end if;
    return null;
end
$$;

create trigger leads_ai_credit after update on public.leads
    for each row when (new.admitted_at is distinct from old.admitted_at or new.cancelled_at is distinct from old.cancelled_at)
    execute function private.ai_credit_on_admit();

-- ---------------------------------------------------------------------------
-- What the AI is given: the lead's story up to a day after the admission, people as codes
-- ---------------------------------------------------------------------------

-- Returns {input, people: {code: user_id}}; the codes map the answer back to people.
create or replace function private.ai_credit_input(p_lead_id uuid)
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
    until_ timestamptz;
    people jsonb;
    ev_json jsonb;
    stats jsonb;
begin
    select * into l from public.leads where id = p_lead_id;
    if not found or l.admitted_at is null then
        return null;
    end if;
    select time_zone into tz from public.institutions where id = l.institution_id;
    win := coalesce((private.ai_credit_cfg(l.institution_id) ->> 'window_days')::int, 180);
    since := l.admitted_at - make_interval(days => win);
    until_ := l.admitted_at + interval '1 day';

    with ev0 as (
        select c.called_at as at, c.user_id as who, null::uuid as to_user,
               case when c.channel = 'whatsapp' then 'whatsapp' when c.channel = 'sms' then 'sms' else 'call' end as kind,
               jsonb_strip_nulls(jsonb_build_object('direction', c.direction, 'result', c.outcome,
                   'minutes', case when c.duration_sec > 0 then round(c.duration_sec / 60.0, 1) end,
                   'note', nullif(left(public.ai_mask(c.notes), 400), ''))) as detail
        from public.call_logs c where c.lead_id = p_lead_id and c.deleted_at is null and c.called_at between since and until_
        union all
        select a.created_at, a.user_id, null::uuid,
               case when a.action in ('note', 'note_added') then 'note' when a.action in ('stage', 'stage_changed') then 'stage'
                    else a.action end,
               jsonb_strip_nulls(jsonb_build_object(
                   'text', nullif(left(public.ai_mask(coalesce(a.details ->> 'text', a.details ->> 'note')), 400), ''),
                   'to', (select coalesce(s.name, s.key) from public.pipeline_stages s
                          where s.id::text = coalesce(a.details ->> 'to_stage_id', a.details ->> 'stage_id'))))
        from public.lead_activity a
        where a.lead_id = p_lead_id and a.created_at between since and until_
          and a.action in ('note', 'note_added', 'stage', 'stage_changed', 'visit_done', 'visit_planned', 'created', 're_enquiry',
                           'admitted', 'reopened')
        union all
        select h.created_at, h.from_user, h.to_user, 'handover',
               jsonb_strip_nulls(jsonb_build_object('note', nullif(left(public.ai_mask(h.note), 300), '')))
        from public.lead_handovers h where h.lead_id = p_lead_id and h.created_at between since and until_
        union all
        select f.paid_at, f.received_by, null::uuid, case when f.kind = 'refund' then 'refund' else 'payment' end,
               jsonb_build_object('amount', f.amount)
        from public.fee_payments f where f.lead_id = p_lead_id and f.voided_at is null and f.paid_at between since and until_
        union all
        select p.received_at, p.received_by, null::uuid, 'paper_received', '{}'::jsonb
        from public.lead_papers p where p.lead_id = p_lead_id and p.status = 'received' and p.received_at between since and until_
    ), ev as (
        select * from ev0 order by at desc limit 120
    ), u as (
        select who, min(at) as first from (
            select who, at from ev where who is not null
            union all select to_user, at from ev where to_user is not null
            union all select l.created_by, l.created_at where l.created_by is not null
            union all select l.admitted_by, l.admitted_at where l.admitted_by is not null
            union all select w.user_id, l.admitted_at from private.contrib_work(p_lead_id) w) x
        group by who
    ), codes as (
        select who, 'P' || row_number() over (order by first, who) as code from u
    )
    select (select coalesce(jsonb_object_agg(code, who), '{}') from codes),
           (select coalesce(jsonb_agg(jsonb_build_object('at', to_char(ev.at at time zone tz, 'YYYY-MM-DD HH24:MI'),
                                                         'by', cw.code, 'kind', ev.kind)
                                      || ev.detail
                                      || case when ev.to_user is not null then jsonb_build_object('to', ct.code) else '{}' end
                                      order by ev.at), '[]')
            from ev left join codes cw on cw.who = ev.who left join codes ct on ct.who = ev.to_user)
    into people, ev_json;

    -- per-person numbers (the same work D167 counts)
    select coalesce(jsonb_agg(jsonb_build_object('person', k.key, 'calls', w.calls, 'talked', w.talked, 'talk_minutes', w.talk_min,
                                                 'notes', w.notes, 'stage_moves', w.moves, 'visits', w.visits,
                                                 'pressed_admitted', w.pressed) order by k.key), '[]')
    into stats
    from private.contrib_work(p_lead_id) w join jsonb_each_text(people) k on k.value::uuid = w.user_id;

    return jsonb_build_object(
        'people', people,
        'input', jsonb_strip_nulls(jsonb_build_object(
            'admitted', to_char(l.admitted_at at time zone tz, 'YYYY-MM-DD HH24:MI'),
            'added', to_char(l.created_at at time zone tz, 'YYYY-MM-DD'),
            'course', (select c.name from public.courses c where c.id = coalesce(l.admitted_course_id, l.pipeline_course_id)),
            'source', (select s.name from public.lead_sources s where s.id = l.source_id),
            'brought_by', (select key from jsonb_each_text(people) where value::uuid = l.created_by),
            'owner', (select key from jsonb_each_text(people) where value::uuid = l.assigned_to),
            'pressed_admitted', (select key from jsonb_each_text(people) where value::uuid = l.admitted_by),
            'people', (select jsonb_agg(key order by key) from jsonb_each_text(people)),
            'per_person', stats,
            'events', ev_json,
            'window_days', win)));
end
$$;

-- ---------------------------------------------------------------------------
-- The app
-- ---------------------------------------------------------------------------

-- The AI part of a student's contribution page.
create or replace function public.ai_credit_get(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.can_see_contribution() then
        raise exception 'You cannot see admission contribution.' using errcode = '42501';
    end if;
    if not exists (select 1 from public.leads where id = p_lead_id and institution_id = inst and admitted_at is not null) then
        raise exception 'This student was not found.' using errcode = 'P0002';
    end if;
    return (select jsonb_build_object(
        'ready', private.ai_credit_ready(inst),
        'can_redo', public.has_permission('settings.manage') and private.ai_credit_ready(inst),
        'status', coalesce(c.status, 'none'),
        'queued', c.status in ('pending', 'working'),
        'decisive', c.decisive, 'confidence', c.confidence, 'provider', c.provider, 'model', c.model,
        'done_at', c.done_at, 'error', c.error,
        'side_note', case when public.has_permission('settings.manage') then c.side_note end,
        'manual', exists (select 1 from public.admission_shares s where s.lead_id = p_lead_id and s.method = 'manual'),
        'answers', coalesce((select jsonb_agg(jsonb_build_object('provider', a.provider, 'decisive', a.decisive,
                                 'confidence', a.confidence, 'model', a.model, 'done_at', a.done_at,
                                 'shares', (select coalesce(jsonb_agg(sh || jsonb_build_object('name', coalesce(p.full_name, '—'))
                                                                      order by (sh ->> 'share')::numeric desc), '[]')
                                            from jsonb_array_elements(a.shares) sh
                                            left join public.profiles p on p.id = (sh ->> 'user_id')::uuid))
                                 order by a.provider)
                             from public.admission_credit_answers a where a.lead_id = p_lead_id), '[]'))
        from (select 1) one left join public.admission_credits c on c.lead_id = p_lead_id);
end
$$;

create or replace function private.ai_credit_admin()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.ai_admin();
begin
    if not private.ai_credit_ready(inst) then
        raise exception 'The AI admission credit is not set up. Set it up in Settings → AI.' using errcode = '22023';
    end if;
    return inst;
end
$$;

-- Work out again (an admin): shares set by hand are dropped and the AI looks now (even over the budget).
create or replace function public.ai_credit_redo(p_lead_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.ai_credit_admin();
begin
    if not exists (select 1 from public.leads where id = p_lead_id and institution_id = inst and admitted_at is not null
                   and cancelled_at is null and deleted_at is null) then
        raise exception 'This student was not found.' using errcode = 'P0002';
    end if;
    delete from public.admission_shares where lead_id = p_lead_id and method = 'manual';
    perform private.ai_credit_enqueue(inst, p_lead_id, 'redo', now(), auth.uid());
    perform private.ai_kick(true);
    return public.ai_credit_get(p_lead_id);
end
$$;

-- Work out every past admission that has no AI or hand-set shares yet (and the failed ones again).
create or replace function public.ai_credit_queue_all()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.ai_credit_admin();
    n integer := 0;
    lid uuid;
begin
    for lid in
        select l.id from public.leads l
        left join public.admission_credits c on c.lead_id = l.id
        where l.institution_id = inst and l.admitted_at is not null and l.cancelled_at is null and l.deleted_at is null
          and (c.lead_id is null or c.status = 'failed')
          and not exists (select 1 from public.admission_shares s where s.lead_id = l.id)
        limit 5000
    loop
        perform private.ai_credit_enqueue(inst, lid, 'group', now(), auth.uid());
        n := n + 1;
    end loop;
    perform private.audit(inst, 'ai.credit_queue_all', 'admission_credits', null, null, jsonb_build_object('count', n));
    if n > 0 then
        perform private.ai_kick(true);
    end if;
    return n;
end
$$;

create or replace function public.ai_credit_overview()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.ai_admin();
    tz text := (select time_zone from public.institutions where id = inst);
begin
    return jsonb_build_object(
        'ready', private.ai_credit_ready(inst),
        'plan', private.ai_credit_plan(inst),
        'pending', (select count(*) from public.admission_credits where institution_id = inst and status in ('pending', 'working')),
        'done', (select count(*) from public.admission_credits where institution_id = inst and status = 'done'),
        'failed', (select count(*) from public.admission_credits where institution_id = inst and status = 'failed'),
        'manual', (select count(distinct lead_id) from public.admission_shares where institution_id = inst and method = 'manual'),
        'not_queued', (select count(*) from public.leads l
                       where l.institution_id = inst and l.admitted_at is not null and l.cancelled_at is null and l.deleted_at is null
                         and not exists (select 1 from public.admission_credits c where c.lead_id = l.id)
                         and not exists (select 1 from public.admission_shares s where s.lead_id = l.id)),
        'last_error', (select error from public.admission_credits where institution_id = inst and error is not null
                       order by updated_at desc limit 1),
        'month', (select jsonb_build_object('runs', coalesce(sum(u.runs), 0), 'cost', round(coalesce(sum(u.cost_usd), 0), 4))
                  from public.ai_usage_daily u where u.institution_id = inst and u.feature = 'credit'
                    and u.day >= date_trunc('month', now() at time zone tz)::date),
        'budget_ok', private.ai_budget_ok(inst));
end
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
$$;

create or replace function public.ai_credit_claim(p_limit integer default 3)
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
    inp jsonb;
begin
    update public.admission_credits set status = case when tries >= 3 then 'failed' else 'pending' end,
        error = case when tries >= 3 then 'The AI did not answer in time.' else error end, due_at = now()
    where status = 'working' and started_at < now() - interval '10 minutes';
    for r in
        select c.lead_id, c.institution_id, c.queue_kind from public.admission_credits c
        join public.leads l on l.id = c.lead_id
        where c.status = 'pending' and c.due_at <= now() and l.admitted_at is not null and l.cancelled_at is null and l.deleted_at is null
        order by array_position(array['redo', 'auto', 'group'], c.queue_kind), c.due_at
        limit 200
        for update of c skip locked
    loop
        exit when n >= least(greatest(coalesce(p_limit, 3), 1), 10);
        continue when not private.ai_credit_ready(r.institution_id);
        cfg := private.ai_credit_cfg(r.institution_id);
        plan := private.ai_credit_plan(r.institution_id);
        if not (plan ->> 'budget_ok')::boolean and r.queue_kind <> 'redo' then
            plan := jsonb_set(plan, '{providers}', coalesce((select jsonb_agg(p) from jsonb_array_elements_text(plan -> 'providers') p
                                                            where p <> 'claude'), '[]'));
            continue when jsonb_array_length(plan -> 'providers') = 0;
        end if;
        inp := private.ai_credit_input(r.lead_id);
        continue when inp is null;
        select coalesce(jsonb_object_agg(s.provider, k.api_key), '{}') into keys
        from public.ai_provider_status s join private.ai_keys k on k.status_id = s.id
        where s.institution_id = r.institution_id and plan -> 'providers' ? s.provider;
        update public.admission_credits set status = 'working', started_at = now(), tries = tries + 1, updated_at = now()
        where lead_id = r.lead_id;
        out_ := out_ || jsonb_build_array(jsonb_build_object(
            'institution_id', r.institution_id, 'lead_id', r.lead_id, 'kind', r.queue_kind,
            'mode', plan ->> 'mode', 'providers', plan -> 'providers', 'keys', keys,
            'model', coalesce(cfg ->> 'model', 'claude-sonnet-5-5'), 'effort', coalesce(cfg ->> 'effort', 'medium'),
            'gemini_model', private.ai_gemini_model(r.institution_id),
            'guidance', public.ai_mask(left(coalesce(cfg ->> 'guidance', ''), 2000)),
            'people', inp -> 'people', 'input', inp -> 'input'));
        n := n + 1;
    end loop;
    return out_;
end
$$;

-- One AI's split: [{user_id, share (whole percent), reason}], only real people of the institution with
-- positive shares adding up to 100. The answer that counts becomes the admission's shares unless an admin
-- set them by hand.
create or replace function public.ai_credit_save(p_lead_id uuid, p_provider text, p_shares jsonb, p_decisive text,
    p_confidence text, p_model text, p_counts boolean default true, p_side_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := (select institution_id from public.leads where id = p_lead_id);
    e jsonb;
    total integer := 0;
    v_conf text := case when p_confidence in ('high', 'medium', 'low') then p_confidence else 'medium' end;
begin
    if inst is null or jsonb_typeof(p_shares) <> 'array' or jsonb_array_length(p_shares) = 0 then
        raise exception 'Bad answer.' using errcode = '22023';
    end if;
    for e in select * from jsonb_array_elements(p_shares) loop
        if coalesce((e ->> 'share')::int, 0) not between 1 and 100 then
            raise exception 'Each share is 1 to 100 percent.' using errcode = '22023';
        end if;
        if not exists (select 1 from public.memberships m where m.institution_id = inst and m.user_id = (e ->> 'user_id')::uuid) then
            raise exception 'Shares go only to people of this institution.' using errcode = '22023';
        end if;
        total := total + (e ->> 'share')::int;
    end loop;
    if total <> 100 then
        raise exception 'The shares must add up to 100%%.' using errcode = '22023';
    end if;
    insert into public.admission_credit_answers (lead_id, institution_id, provider, shares, decisive, confidence, model, done_at)
    values (p_lead_id, inst, p_provider,
            (select jsonb_agg(jsonb_build_object('user_id', x ->> 'user_id', 'share', (x ->> 'share')::int,
                                                 'reason', left(x ->> 'reason', 300))) from jsonb_array_elements(p_shares) x),
            left(p_decisive, 500), v_conf, p_model, now())
    on conflict (lead_id, provider) do update set shares = excluded.shares, decisive = excluded.decisive,
        confidence = excluded.confidence, model = excluded.model, done_at = now();
    if coalesce(p_counts, true) then
        if not exists (select 1 from public.admission_shares where lead_id = p_lead_id and method = 'manual') then
            delete from public.admission_shares where lead_id = p_lead_id;
            insert into public.admission_shares (institution_id, lead_id, user_id, share, reason, method, set_by)
            select inst, p_lead_id, (x ->> 'user_id')::uuid, (x ->> 'share')::numeric / 100, nullif(left(x ->> 'reason', 300), ''), 'ai', null
            from jsonb_array_elements(p_shares) x;
        end if;
        update public.admission_credits set status = 'done', queue_kind = null, due_at = null, tries = 0, error = null,
            decisive = left(p_decisive, 500), confidence = v_conf, model = p_model, provider = p_provider,
            side_note = left(p_side_note, 300), done_at = now(), updated_at = now()
        where lead_id = p_lead_id;
    end if;
end
$$;

create or replace function public.ai_credit_fail(p_lead_id uuid, p_error text, p_retry boolean default true)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.admission_credits set
        status = case when coalesce(p_retry, true) and tries < 3 then 'pending' else 'failed' end,
        due_at = case when coalesce(p_retry, true) and tries < 3 then now() + interval '5 minutes' else null end,
        error = left(p_error, 500), updated_at = now()
    where lead_id = p_lead_id;
end
$$;

create or replace function public.ai_credit_release(p_lead_id uuid, p_error text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.admission_credits set status = 'pending', tries = greatest(tries - 1, 0), due_at = now() + interval '2 minutes',
        error = coalesce(left(p_error, 500), error), updated_at = now()
    where lead_id = p_lead_id and status = 'working';
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.ai_credit_get(uuid), public.ai_credit_redo(uuid), public.ai_credit_queue_all(),
    public.ai_credit_overview(), public.ai_credit_claim(integer),
    public.ai_credit_save(uuid, text, jsonb, text, text, text, boolean, text), public.ai_credit_fail(uuid, text, boolean),
    public.ai_credit_release(uuid, text)
    from public, anon;
grant execute on function public.ai_credit_get(uuid), public.ai_credit_redo(uuid), public.ai_credit_queue_all(),
    public.ai_credit_overview()
    to authenticated;
revoke execute on function public.ai_credit_claim(integer), public.ai_credit_save(uuid, text, jsonb, text, text, text, boolean, text),
    public.ai_credit_fail(uuid, text, boolean), public.ai_credit_release(uuid, text)
    from authenticated;
grant execute on function public.ai_credit_claim(integer), public.ai_credit_save(uuid, text, jsonb, text, text, text, boolean, text),
    public.ai_credit_fail(uuid, text, boolean), public.ai_credit_release(uuid, text)
    to service_role;
revoke execute on function private.ai_credit_cfg(uuid), private.ai_credit_plan(uuid), private.ai_credit_ready(uuid),
    private.ai_credit_enqueue(uuid, uuid, text, timestamptz, uuid), private.ai_credit_on_admit(), private.ai_credit_input(uuid),
    private.ai_credit_admin(), private.ai_has_work()
    from public, anon, authenticated;
