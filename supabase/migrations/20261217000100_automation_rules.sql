-- Settings → Rules, second part (D232): automation rules (§2.32). A rule reads WHEN (one event) → ONLY IF
-- (conditions, all must match) → THEN (actions, in order) → LIMITS. Events queue a run; a worker runs it
-- every minute as the system, with loop protection, limits, a run history and auto-pause after 5 failures.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.rules (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 80),
    status text not null default 'draft' check (status in ('draft', 'active', 'paused', 'auto_paused')),
    trigger jsonb not null check (jsonb_typeof(trigger) = 'object'),
    trigger_type text generated always as (trigger ->> 'type') stored,
    conditions jsonb not null default '[]' check (jsonb_typeof(conditions) = 'array'),
    actions jsonb not null default '[]' check (jsonb_typeof(actions) = 'array'),
    limits jsonb not null default '{}' check (jsonb_typeof(limits) = 'object'),
    version integer not null default 1,
    starter_key text check (starter_key ~ '^[a-z_]{2,40}$'),
    rr_index integer not null default 0,
    msg_day date,
    msg_count integer not null default 0,
    fail_streak integer not null default 0,
    last_error text check (length(last_error) <= 300),
    last_run_at timestamptz,
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    updated_by uuid references auth.users (id) on delete set null,
    updated_at timestamptz not null default now()
);
create index rules_active_idx on public.rules (institution_id, trigger_type) where status = 'active';
create index rules_list_idx on public.rules (institution_id, created_at);
create unique index rules_starter_key on public.rules (institution_id, starter_key) where starter_key is not null;
alter table public.rules enable row level security;
revoke all on public.rules from anon, authenticated;

create table public.rule_versions (
    rule_id uuid not null references public.rules (id) on delete cascade,
    version integer not null,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    def jsonb not null,
    saved_by uuid references auth.users (id) on delete set null,
    saved_at timestamptz not null default now(),
    primary key (rule_id, version)
);
alter table public.rule_versions enable row level security;
revoke all on public.rule_versions from anon, authenticated;

-- One row per rule, lead and event instance; the dedupe key makes a twice-fired event run once.
create table public.rule_queue (
    id bigint generated always as identity primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    rule_id uuid not null references public.rules (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    event jsonb not null default '{}',
    depth integer not null default 0,
    dedupe_key text not null check (length(dedupe_key) <= 200),
    status text not null default 'queued' check (status in ('queued', 'done')),
    run_after timestamptz not null default now(),
    created_at timestamptz not null default now(),
    unique (institution_id, rule_id, dedupe_key)
);
create index rule_queue_open_idx on public.rule_queue (run_after) where status = 'queued';
create index rule_queue_done_idx on public.rule_queue (created_at) where status = 'done';
create index rule_queue_lead_idx on public.rule_queue (lead_id);
alter table public.rule_queue enable row level security;
revoke all on public.rule_queue from anon, authenticated;

create table public.rule_runs (
    id bigint generated always as identity primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    rule_id uuid not null references public.rules (id) on delete cascade,
    rule_version integer not null,
    lead_id uuid references public.leads (id) on delete set null,
    status text not null check (status in ('done', 'skipped', 'error')),
    reason text check (reason ~ '^[a-z_]{2,40}$'),
    steps jsonb not null default '[]',
    depth integer not null default 0,
    ran_at timestamptz not null default now()
);
create index rule_runs_rule_idx on public.rule_runs (rule_id, ran_at desc);
create index rule_runs_lead_idx on public.rule_runs (lead_id, ran_at desc);
alter table public.rule_runs enable row level security;
revoke all on public.rule_runs from anon, authenticated;

-- Rule SMS go in one batch per rule per day, so they show in SMS history.
alter table public.sms_batches drop constraint sms_batches_audience_check;
alter table public.sms_batches add constraint sms_batches_audience_check check (audience in ('leads', 'test', 'otp', 'rule'));
alter table public.sms_batches add column rule_id uuid references public.rules (id) on delete set null;
create index sms_batches_rule_idx on public.sms_batches (rule_id, created_at desc) where rule_id is not null;

insert into public.notification_kinds (key, group_key, switchable, sort, title_en, title_bn) values
    ('rule_notify', 'leads', true, 67, 'Automation rule notices', 'অটোমেশন নিয়মের খবর'),
    ('rule_paused', 'system', false, 95, 'An automation rule paused itself', 'অটোমেশন নিয়ম নিজে থেমেছে');

-- ---------------------------------------------------------------------------
-- Checking a rule
-- ---------------------------------------------------------------------------

create or replace function private.rules_can()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(public.is_active_member() and (public.has_permission('config.rules') or public.has_permission('settings.manage')), false)
$$;

create or replace function private.rules_need()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if public.current_institution_id() is null or not private.rules_can() then
        raise exception 'You don''t have permission to change automation rules.' using errcode = '42501';
    end if;
    return public.current_institution_id();
end
$$;

create or replace function private.rule_uuid_ok(p jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
    select jsonb_typeof(p) = 'string' and (p #>> '{}') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
$$;

create or replace function private.rule_uuids(p jsonb)
returns uuid[]
language sql
immutable
set search_path = ''
as $$
    select coalesce(array_agg((e #>> '{}')::uuid), '{}') from jsonb_array_elements(case when jsonb_typeof(p) = 'array' then p else '[]' end) e
    where private.rule_uuid_ok(e)
$$;

create or replace function private.rule_int(p jsonb, p_min integer, p_max integer)
returns integer
language sql
immutable
set search_path = ''
as $$
    select case when jsonb_typeof(p) = 'number' and (p #>> '{}')::numeric = trunc((p #>> '{}')::numeric)
                     and (p #>> '{}')::numeric between p_min and p_max then (p #>> '{}')::integer end
$$;

create or replace function private.rule_clock_ok(p jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
    select jsonb_typeof(p) = 'string' and (p #>> '{}') ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
$$;

-- The permission an author needs for an action (null: none beyond managing rules).
create or replace function private.rule_action_permission(p_type text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case p_type
        when 'assign' then 'leads.assign'
        when 'stage' then 'leads.edit_all'
        when 'tag_add' then 'leads.edit_all'
        when 'tag_remove' then 'leads.edit_all'
        when 'field' then 'leads.edit_all'
        when 'next_call' then 'leads.edit_all' end
$$;

-- Checks the shape and the references of a rule. p_strict (activating) also needs every choice made;
-- a draft may leave a template or a person to pick later. Raises 22023 with a plain sentence.
create or replace function private.rule_check_def(p_institution_id uuid, p jsonb, p_strict boolean)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    t jsonb := p -> 'trigger';
    a jsonb;
    c jsonb;
    ty text;
    perm text;
begin
    if length(btrim(coalesce(p ->> 'name', ''))) not between 1 and 80 then
        raise exception 'Give the rule a name (up to 80 letters).' using errcode = '22023';
    end if;
    if jsonb_typeof(t) is distinct from 'object' or coalesce(t ->> 'type', '') not in ('lead_added', 'stage_changed', 'call_saved', 'no_contact', 'overdue',
            'not_called', 'visit', 'fee_paid', 'admitted', 'admission_cancelled', 'referral') then
        raise exception 'Choose when the rule runs.' using errcode = '22023';
    end if;
    case t ->> 'type'
        when 'lead_added' then
            if t ? 'source_id' and jsonb_typeof(t -> 'source_id') <> 'null' and not exists (select 1 from public.lead_sources s
                    where s.institution_id = p_institution_id and private.rule_uuid_ok(t -> 'source_id') and s.id = (t ->> 'source_id')::uuid) then
                raise exception 'That source is not on the list.' using errcode = '22023';
            end if;
        when 'stage_changed' then
            if t ? 'to' and jsonb_typeof(t -> 'to') <> 'null' and not exists (select 1 from public.pipeline_stages s
                    where s.institution_id = p_institution_id and private.rule_uuid_ok(t -> 'to') and s.id = (t ->> 'to')::uuid) then
                raise exception 'That stage is not on the list.' using errcode = '22023';
            end if;
        when 'call_saved' then
            if t ? 'outcome' and jsonb_typeof(t -> 'outcome') <> 'null' and t ->> 'outcome' not in ('connected', 'no_answer', 'busy',
                    'switched_off', 'wrong_number', 'call_back', 'missed', 'rejected') then
                raise exception 'Choose a call result.' using errcode = '22023';
            end if;
        when 'no_contact' then
            if private.rule_int(t -> 'days', 1, 365) is null then
                raise exception 'Days without contact must be 1 to 365.' using errcode = '22023';
            end if;
        when 'overdue' then
            if private.rule_int(t -> 'hours', 1, 720) is null then
                raise exception 'Hours past the next call must be 1 to 720.' using errcode = '22023';
            end if;
        when 'not_called' then
            if private.rule_int(t -> 'hours', 1, 720) is null then
                raise exception 'Hours without a call must be 1 to 720.' using errcode = '22023';
            end if;
        when 'visit' then
            if coalesce(t ->> 'status', '') not in ('planned', 'visited', 'missed') then
                raise exception 'Choose planned, visited or no-show.' using errcode = '22023';
            end if;
        when 'fee_paid' then
            if t ? 'full' and jsonb_typeof(t -> 'full') not in ('boolean', 'null') then
                raise exception 'Choose any payment or the fee paid in full.' using errcode = '22023';
            end if;
        else null;
    end case;

    if jsonb_typeof(p -> 'conditions') <> 'array' or jsonb_array_length(p -> 'conditions') > 10 then
        raise exception 'Add up to 10 conditions.' using errcode = '22023';
    end if;
    for c in select * from jsonb_array_elements(p -> 'conditions') loop
        ty := c ->> 'type';
        if ty in ('stage', 'course', 'source', 'branch', 'owner') then
            if cardinality(private.rule_uuids(c -> 'ids')) = 0 then
                raise exception 'Pick at least one item for each condition.' using errcode = '22023';
            end if;
        elsif ty = 'rating' then
            if jsonb_typeof(c -> 'values') <> 'array' or jsonb_array_length(c -> 'values') = 0
               or exists (select 1 from jsonb_array_elements_text(c -> 'values') v where v not in ('hot', 'warm', 'cold')) then
                raise exception 'Pick hot, warm or cold.' using errcode = '22023';
            end if;
        elsif ty = 'tag' then
            if not private.rule_uuid_ok(c -> 'id') or not exists (select 1 from public.tags g
                    where g.institution_id = p_institution_id and g.id = (c ->> 'id')::uuid) then
                raise exception 'Pick a tag.' using errcode = '22023';
            end if;
        elsif ty = 'field' then
            if not exists (select 1 from public.custom_field_defs f where f.institution_id = p_institution_id and f.entity = 'lead'
                    and f.archived_at is null and f.key = c ->> 'key')
               or coalesce(c ->> 'op', '') not in ('eq', 'empty', 'not_empty')
               or (c ->> 'op' = 'eq' and length(coalesce(c ->> 'value', '')) not between 1 and 200) then
                raise exception 'Pick a field and what it should be.' using errcode = '22023';
            end if;
        elsif ty = 'time' then
            if not private.rule_clock_ok(c -> 'from') or not private.rule_clock_ok(c -> 'to') then
                raise exception 'Give the time of day as from and to.' using errcode = '22023';
            end if;
        elsif ty = 'day' then
            if jsonb_typeof(c -> 'working') <> 'boolean' then
                raise exception 'Choose working day or holiday.' using errcode = '22023';
            end if;
        else
            raise exception 'Unknown condition.' using errcode = '22023';
        end if;
    end loop;

    if jsonb_typeof(p -> 'actions') <> 'array' or jsonb_array_length(p -> 'actions') > 20 then
        raise exception 'Add up to 20 actions.' using errcode = '22023';
    end if;
    if p_strict and jsonb_array_length(p -> 'actions') = 0 then
        raise exception 'Add at least one action.' using errcode = '22023';
    end if;
    for a in select * from jsonb_array_elements(p -> 'actions') loop
        ty := a ->> 'type';
        if ty not in ('next_call', 'stage', 'assign', 'tag_add', 'tag_remove', 'field', 'sms', 'email', 'notify', 'escalate') then
            raise exception 'Unknown action.' using errcode = '22023';
        end if;
        perm := private.rule_action_permission(ty);
        if perm is not null and auth.uid() is not null and not public.has_permission(perm) then
            raise exception 'You can''t add an action you are not allowed to do yourself.' using errcode = '42501';
        end if;
        if ty = 'next_call' then
            if coalesce(a ->> 'unit', '') not in ('minutes', 'hours', 'days')
               or private.rule_int(a -> 'n', 0, case a ->> 'unit' when 'minutes' then 1440 when 'hours' then 720 else 90 end) is null
               or (a ->> 'unit' = 'days' and not private.rule_clock_ok(a -> 'at'))
               or (a ->> 'unit' <> 'days' and private.rule_int(a -> 'n', 1, 1440) is null)
               or length(coalesce(a ->> 'note', '')) > 200 then
                raise exception 'Set when the next call is.' using errcode = '22023';
            end if;
        elsif ty = 'stage' then
            if not private.rule_uuid_ok(a -> 'stage_id') or not exists (select 1 from public.pipeline_stages s
                    where s.institution_id = p_institution_id and s.id = (a ->> 'stage_id')::uuid and s.kind = 'open') then
                raise exception 'Pick an open stage to move to.' using errcode = '22023';
            end if;
        elsif ty = 'assign' then
            if coalesce(a ->> 'to', '') not in ('user', 'team', 'round_robin') then
                raise exception 'Choose a person, a team or turns in a team.' using errcode = '22023';
            end if;
            if a ->> 'to' = 'user' and (p_strict or a ? 'user_id') and not exists (select 1 from public.memberships m
                    where m.institution_id = p_institution_id and private.rule_uuid_ok(a -> 'user_id')
                      and m.user_id = (a ->> 'user_id')::uuid and m.status = 'active') then
                raise exception 'Pick an active member.' using errcode = '22023';
            end if;
            if a ->> 'to' in ('team', 'round_robin') and (p_strict or a ? 'team_id') and not exists (select 1 from public.teams g
                    where g.institution_id = p_institution_id and private.rule_uuid_ok(a -> 'team_id')
                      and g.id = (a ->> 'team_id')::uuid and g.archived_at is null) then
                raise exception 'Pick a team.' using errcode = '22023';
            end if;
        elsif ty in ('tag_add', 'tag_remove') then
            if not private.rule_uuid_ok(a -> 'tag_id') or not exists (select 1 from public.tags g
                    where g.institution_id = p_institution_id and g.id = (a ->> 'tag_id')::uuid) then
                raise exception 'Pick a tag.' using errcode = '22023';
            end if;
        elsif ty = 'field' then
            if a ->> 'key' = 'rating' then
                if coalesce(a ->> 'value', '') not in ('hot', 'warm', 'cold') then
                    raise exception 'Pick hot, warm or cold.' using errcode = '22023';
                end if;
            elsif not exists (select 1 from public.custom_field_defs f where f.institution_id = p_institution_id and f.entity = 'lead'
                    and f.archived_at is null and f.key = a ->> 'key'
                    and f.type in ('text', 'long_text', 'integer', 'decimal', 'dropdown', 'yes_no', 'date'))
               or length(coalesce(a ->> 'value', '')) > 200 then
                raise exception 'Pick a field and its new value.' using errcode = '22023';
            end if;
        elsif ty in ('sms', 'email') then
            if (p_strict or a ? 'template_id') and not exists (select 1 from public.message_templates m
                    where m.institution_id = p_institution_id and private.rule_uuid_ok(a -> 'template_id')
                      and m.id = (a ->> 'template_id')::uuid and m.is_active and m.is_shared and ty = any (m.channels)) then
                raise exception 'Pick a shared % template.', upper(ty) using errcode = '22023';
            end if;
        elsif ty = 'notify' then
            if coalesce(a ->> 'to', '') not in ('owner', 'team_lead', 'user', 'admins') then
                raise exception 'Choose who hears about it.' using errcode = '22023';
            end if;
            if a ->> 'to' = 'user' and (p_strict or a ? 'user_id') and not exists (select 1 from public.memberships m
                    where m.institution_id = p_institution_id and private.rule_uuid_ok(a -> 'user_id')
                      and m.user_id = (a ->> 'user_id')::uuid and m.status = 'active') then
                raise exception 'Pick an active member.' using errcode = '22023';
            end if;
            if length(coalesce(a ->> 'text', '')) > 200 then
                raise exception 'Keep the notice to 200 letters.' using errcode = '22023';
            end if;
        end if;
    end loop;

    if jsonb_typeof(coalesce(p -> 'limits', '{}')) <> 'object'
       or (p -> 'limits' ? 'once_days' and private.rule_int(p -> 'limits' -> 'once_days', 0, 365) is null)
       or (p -> 'limits' ? 'max_messages' and private.rule_int(p -> 'limits' -> 'max_messages', 1, 500) is null) then
        raise exception 'Once per lead is 0 to 365 days; messages per day are 1 to 500.' using errcode = '22023';
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Events: every source queues one run per matching active rule. Nothing to do → returns at once.
-- ---------------------------------------------------------------------------

create or replace function private.rule_emit(p_institution_id uuid, p_lead uuid, p_type text, p_data jsonb, p_ref text)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    n integer;
begin
    if p_lead is null or not exists (select 1 from public.rules r where r.institution_id = p_institution_id
                                     and r.status = 'active' and r.trigger_type = p_type) then
        return 0;
    end if;
    insert into public.rule_queue (institution_id, rule_id, lead_id, event, depth, dedupe_key)
    select p_institution_id, r.id, p_lead, p_data || jsonb_build_object('type', p_type),
        coalesce(nullif(current_setting('app.rule_depth', true), '')::integer, 0), left(p_type || ':' || p_ref, 200)
    from public.rules r
    where r.institution_id = p_institution_id and r.status = 'active' and r.trigger_type = p_type
      and case p_type
            when 'lead_added' then jsonb_typeof(r.trigger -> 'source_id') is distinct from 'string'
                                   or r.trigger ->> 'source_id' = p_data ->> 'source_id'
            when 'stage_changed' then jsonb_typeof(r.trigger -> 'to') is distinct from 'string' or r.trigger ->> 'to' = p_data ->> 'to'
            when 'call_saved' then jsonb_typeof(r.trigger -> 'outcome') is distinct from 'string'
                                   or r.trigger ->> 'outcome' = p_data ->> 'outcome'
            when 'visit' then r.trigger ->> 'status' = p_data ->> 'status'
            else true end
    on conflict (institution_id, rule_id, dedupe_key) do nothing;
    get diagnostics n = row_count;
    return n;
end
$$;

create or replace function private.rules_on_lead()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.is_demo or new.deleted_at is not null or new.merged_into is not null
       or not exists (select 1 from public.rules r where r.institution_id = new.institution_id and r.status = 'active') then
        return null;
    end if;
    if tg_op = 'INSERT' then
        perform private.rule_emit(new.institution_id, new.id, 'lead_added', jsonb_build_object('source_id', new.source_id), new.id::text);
        return null;
    end if;
    if new.stage_id is distinct from old.stage_id then
        perform private.rule_emit(new.institution_id, new.id, 'stage_changed',
            jsonb_build_object('from', old.stage_id, 'to', new.stage_id), new.id || ':' || new.version);
    end if;
    if old.admitted_at is null and new.admitted_at is not null then
        perform private.rule_emit(new.institution_id, new.id, 'admitted', '{}', new.id || ':' || extract(epoch from new.admitted_at));
    end if;
    if old.cancelled_at is null and new.cancelled_at is not null then
        perform private.rule_emit(new.institution_id, new.id, 'admission_cancelled', '{}', new.id || ':' || extract(epoch from new.cancelled_at));
    end if;
    return null;
end
$$;
create trigger leads_rules_insert after insert on public.leads
    for each row execute function private.rules_on_lead();
create trigger leads_rules_update after update of stage_id, admitted_at, cancelled_at on public.leads
    for each row execute function private.rules_on_lead();

create or replace function private.rules_on_call()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.lead_id is not null and new.deleted_at is null and new.outcome <> 'message' then
        perform private.rule_emit(new.institution_id, new.lead_id, 'call_saved', jsonb_build_object('outcome', new.outcome), new.id::text);
    end if;
    return null;
end
$$;
create trigger call_logs_rules after insert on public.call_logs
    for each row execute function private.rules_on_call();

create or replace function private.rules_on_visit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if tg_op = 'INSERT' or new.status is distinct from old.status then
        if new.status in ('planned', 'visited', 'missed') then
            perform private.rule_emit(new.institution_id, new.lead_id, 'visit', jsonb_build_object('status', new.status),
                new.id || ':' || new.status);
        end if;
    end if;
    return null;
end
$$;
create trigger lead_visits_rules after insert or update of status on public.lead_visits
    for each row execute function private.rules_on_visit();

create or replace function private.rules_on_payment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.kind = 'payment' and new.voided_at is null then
        perform private.rule_emit(new.institution_id, new.lead_id, 'fee_paid', jsonb_build_object('payment_id', new.id), new.id::text);
    end if;
    return null;
end
$$;
create trigger fee_payments_rules after insert on public.fee_payments
    for each row execute function private.rules_on_payment();

create or replace function private.rules_on_referral()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.lead_id is not null and (tg_op = 'INSERT' or old.lead_id is null) then
        perform private.rule_emit(new.institution_id, new.lead_id, 'referral', '{}', new.id::text);
    end if;
    return null;
end
$$;
create trigger referrals_rules after insert or update of lead_id on public.referrals
    for each row execute function private.rules_on_referral();

-- Time-based events, every 15 minutes: no contact for N days (open or Not Now leads), next call
-- overdue by N hours, a new lead not called in N hours. The key holds the time it counts from, so a
-- lead fires again only after someone talks to it or moves the next call.
create or replace function private.rule_scan()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    r public.rules;
    n integer := 0;
    k integer;
begin
    for r in select * from public.rules where status = 'active' and trigger_type in ('no_contact', 'overdue', 'not_called') loop
        if r.trigger_type = 'no_contact' then
            insert into public.rule_queue (institution_id, rule_id, lead_id, event, dedupe_key)
            select r.institution_id, r.id, l.id, jsonb_build_object('type', 'no_contact'),
                'no_contact:' || l.id || ':' || extract(epoch from coalesce(l.last_contacted_at, l.created_at))::bigint
            from public.leads l join public.pipeline_stages s on s.id = l.stage_id
            where l.institution_id = r.institution_id and l.deleted_at is null and l.merged_into is null and l.banked_at is null
              and not l.is_demo and s.kind in ('open', 'lost')
              and coalesce(l.last_contacted_at, l.created_at) < now() - make_interval(days => (r.trigger ->> 'days')::int)
              and (l.next_follow_up_at is null or l.next_follow_up_at <= now())
            order by coalesce(l.last_contacted_at, l.created_at)
            limit 500
            on conflict (institution_id, rule_id, dedupe_key) do nothing;
        elsif r.trigger_type = 'overdue' then
            insert into public.rule_queue (institution_id, rule_id, lead_id, event, dedupe_key)
            select r.institution_id, r.id, l.id, jsonb_build_object('type', 'overdue'),
                'overdue:' || l.id || ':' || extract(epoch from l.next_follow_up_at)::bigint
            from public.leads l join public.pipeline_stages s on s.id = l.stage_id
            where l.institution_id = r.institution_id and l.deleted_at is null and l.merged_into is null and not l.is_demo
              and s.kind in ('open', 'lost') and l.next_follow_up_at is not null
              and l.next_follow_up_at < now() - make_interval(hours => (r.trigger ->> 'hours')::int)
              and l.next_follow_up_at > now() - interval '30 days'
            limit 500
            on conflict (institution_id, rule_id, dedupe_key) do nothing;
        else
            insert into public.rule_queue (institution_id, rule_id, lead_id, event, dedupe_key)
            select r.institution_id, r.id, l.id, jsonb_build_object('type', 'not_called'), 'not_called:' || l.id
            from public.leads l join public.pipeline_stages s on s.id = l.stage_id
            where l.institution_id = r.institution_id and l.deleted_at is null and l.merged_into is null and not l.is_demo
              and s.kind = 'open' and l.last_contacted_at is null
              and l.created_at < now() - make_interval(hours => (r.trigger ->> 'hours')::int)
              and l.created_at > now() - interval '7 days'
            limit 500
            on conflict (institution_id, rule_id, dedupe_key) do nothing;
        end if;
        get diagnostics k = row_count;
        n := n + k;
    end loop;
    return n;
end
$$;

-- ---------------------------------------------------------------------------
-- Conditions and actions
-- ---------------------------------------------------------------------------

-- The first condition that does not match (its type), or null when all match.
create or replace function private.rule_conditions_fail(p_conditions jsonb, l public.leads)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    c jsonb;
    ok boolean;
    local timestamp := now() at time zone private.inst_tz(l.institution_id);
    v text;
begin
    for c in select * from jsonb_array_elements(coalesce(p_conditions, '[]')) loop
        ok := case c ->> 'type'
            when 'stage' then l.stage_id = any (private.rule_uuids(c -> 'ids'))
            when 'rating' then l.rating is not null and c -> 'values' ? l.rating
            when 'course' then l.course_ids && private.rule_uuids(c -> 'ids') or l.pipeline_course_id = any (private.rule_uuids(c -> 'ids'))
                               or l.admitted_course_id = any (private.rule_uuids(c -> 'ids'))
            when 'source' then l.source_id = any (private.rule_uuids(c -> 'ids'))
            when 'branch' then l.branch_id = any (private.rule_uuids(c -> 'ids'))
            when 'owner' then l.assigned_to = any (private.rule_uuids(c -> 'ids'))
            when 'tag' then exists (select 1 from public.lead_tags t where t.lead_id = l.id and t.tag_id = (c ->> 'id')::uuid)
                            = coalesce((c ->> 'has')::boolean, true)
            when 'time' then case when (c ->> 'from')::time <= (c ->> 'to')::time
                                  then local::time between (c ->> 'from')::time and (c ->> 'to')::time
                                  else local::time >= (c ->> 'from')::time or local::time <= (c ->> 'to')::time end
            when 'day' then private.is_working_day(l.institution_id, local::date) = (c ->> 'working')::boolean
            else null end;
        if c ->> 'type' = 'field' then
            v := nullif(btrim(coalesce(l.custom ->> (c ->> 'key'), '')), '');
            ok := case c ->> 'op' when 'empty' then v is null when 'not_empty' then v is not null
                  else lower(v) = lower(btrim(c ->> 'value')) end;
        end if;
        if not coalesce(ok, false) then
            return c ->> 'type';
        end if;
    end loop;
    return null;
end
$$;

-- When a next-call action lands: N minutes or hours from now, or N days from today at a clock time
-- (institution time; a time already past today moves to tomorrow).
create or replace function private.rule_due(p_institution_id uuid, a jsonb)
returns timestamptz
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    tz text := private.inst_tz(p_institution_id);
    due timestamptz;
begin
    if a ->> 'unit' = 'minutes' then
        return now() + make_interval(mins => (a ->> 'n')::int);
    elsif a ->> 'unit' = 'hours' then
        return now() + make_interval(hours => (a ->> 'n')::int);
    end if;
    due := (((now() at time zone tz)::date + (a ->> 'n')::int) + (a ->> 'at')::time) at time zone tz;
    if due <= now() then
        due := due + interval '1 day';
    end if;
    return due;
end
$$;

-- The Team Leader of a lead's owner: the owner's Team Lead, else the leader of the owner's team.
create or replace function private.rule_team_lead(p_institution_id uuid, p_owner uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(
        (select m.team_lead_id from public.memberships m join public.memberships t on t.institution_id = m.institution_id
             and t.user_id = m.team_lead_id and t.status = 'active'
         where m.institution_id = p_institution_id and m.user_id = p_owner and m.team_lead_id <> p_owner),
        (select g.leader_id from public.team_members tm join public.teams g on g.id = tm.team_id and g.archived_at is null
         where tm.institution_id = p_institution_id and tm.user_id = p_owner and tm.valid_to is null and g.leader_id <> p_owner
         limit 1))
$$;

create or replace function private.rule_step(p_type text, p_status text, p_code text, p_text text)
returns jsonb
language sql
immutable
set search_path = ''
as $$
    select jsonb_strip_nulls(jsonb_build_object('type', p_type, 'status', p_status, 'code', p_code, 'text', p_text))
$$;

-- One action on one lead. p_dry: say what would happen, change nothing. Returns a step
-- {type, status: done | skipped | error | would, code, text}; errors are steps, never raised.
create or replace function private.rule_do(r public.rules, p_lead uuid, a jsonb, p_dry boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := r.institution_id;
    l public.leads;
    ty text := a ->> 'type';
    kind text;
    who uuid;
    tm uuid[];
    t public.message_templates;
    pt uuid;
    gate jsonb;
    phone text;
    body text;
    s public.sms_senders;
    prov uuid;
    bid uuid;
    course text;
    stage text;
    texts jsonb;
    lim integer := coalesce((r.limits ->> 'max_messages')::int, 500);
    today date := (now() at time zone private.inst_tz(r.institution_id))::date;
    ok text := case when p_dry then 'would' else 'done' end;
begin
    select * into l from public.leads where id = p_lead;
    select st.kind, st.name into kind, stage from public.pipeline_stages st where st.id = l.stage_id;

    if ty = 'next_call' then
        if kind in ('won', 'cancelled') then
            return private.rule_step(ty, 'skipped', 'closed', null);
        end if;
        if not p_dry then
            perform private.schedule_follow_up(inst, l.id, private.rule_due(inst, a), a ->> 'note', case when kind = 'lost' then 'revive' end, null);
        end if;
        return private.rule_step(ty, ok, null, to_char(private.rule_due(inst, a) at time zone private.inst_tz(inst), 'YYYY-MM-DD HH24:MI'));

    elsif ty = 'stage' then
        if kind <> 'open' then
            return private.rule_step(ty, 'skipped', 'closed', null);
        end if;
        if l.stage_id = (a ->> 'stage_id')::uuid then
            return private.rule_step(ty, 'skipped', 'same', null);
        end if;
        select st.name into stage from public.pipeline_stages st
        where st.id = (a ->> 'stage_id')::uuid and st.institution_id = inst and st.kind = 'open' and st.is_active;
        if stage is null then
            return private.rule_step(ty, 'error', 'stage_gone', null);
        end if;
        if not p_dry then
            update public.leads set stage_id = (a ->> 'stage_id')::uuid where id = l.id;
        end if;
        return private.rule_step(ty, ok, null, stage);

    elsif ty = 'assign' then
        if not coalesce((private.assignment_policy(inst) ->> 'enabled')::boolean, true) then
            return private.rule_step(ty, 'skipped', 'assign_off', null);
        end if;
        if a ->> 'to' = 'user' then
            who := (select m.user_id from public.memberships m where m.institution_id = inst and m.status = 'active'
                    and m.user_id = (a ->> 'user_id')::uuid);
        else
            select array_agg(tmm.user_id order by tmm.user_id) into tm
            from public.team_members tmm join public.memberships m on m.institution_id = tmm.institution_id and m.user_id = tmm.user_id
            join public.teams g on g.id = tmm.team_id
            where tmm.team_id = (a ->> 'team_id')::uuid and tmm.institution_id = inst and tmm.valid_to is null
              and m.status = 'active' and g.archived_at is null;
            if coalesce(cardinality(tm), 0) > 0 then
                if a ->> 'to' = 'round_robin' then
                    who := tm[(r.rr_index % cardinality(tm)) + 1];
                    if not p_dry then
                        update public.rules set rr_index = rr_index + 1 where id = r.id;
                    end if;
                else
                    select u into who from unnest(tm) u
                    order by (select count(*) from public.leads x join public.pipeline_stages xs on xs.id = x.stage_id
                              where x.institution_id = inst and x.assigned_to = u and x.deleted_at is null and xs.kind = 'open'), u
                    limit 1;
                end if;
            end if;
        end if;
        if who is null then
            return private.rule_step(ty, 'error', 'nobody', null);
        end if;
        if l.assigned_to = who then
            return private.rule_step(ty, 'skipped', 'same', private.person_name(who));
        end if;
        if not p_dry then
            update public.leads set assigned_to = who, assignment_method = 'rule' where id = l.id;
        end if;
        return private.rule_step(ty, ok, null, private.person_name(who));

    elsif ty in ('tag_add', 'tag_remove') then
        if not exists (select 1 from public.tags g where g.id = (a ->> 'tag_id')::uuid and g.institution_id = inst) then
            return private.rule_step(ty, 'error', 'tag_gone', null);
        end if;
        if (ty = 'tag_add') = exists (select 1 from public.lead_tags x where x.lead_id = l.id and x.tag_id = (a ->> 'tag_id')::uuid) then
            return private.rule_step(ty, 'skipped', 'same', (select name from public.tags where id = (a ->> 'tag_id')::uuid));
        end if;
        if not p_dry then
            if ty = 'tag_add' then
                insert into public.lead_tags (lead_id, tag_id, institution_id) values (l.id, (a ->> 'tag_id')::uuid, inst)
                on conflict do nothing;
            else
                delete from public.lead_tags where lead_id = l.id and tag_id = (a ->> 'tag_id')::uuid;
            end if;
        end if;
        return private.rule_step(ty, ok, null, (select name from public.tags where id = (a ->> 'tag_id')::uuid));

    elsif ty = 'field' then
        if a ->> 'key' = 'rating' then
            if l.rating is not distinct from a ->> 'value' then
                return private.rule_step(ty, 'skipped', 'same', null);
            end if;
            if not p_dry then
                update public.leads set rating = a ->> 'value' where id = l.id;
            end if;
        else
            if not exists (select 1 from public.custom_field_defs f where f.institution_id = inst and f.entity = 'lead'
                           and f.key = a ->> 'key' and f.archived_at is null) then
                return private.rule_step(ty, 'error', 'field_gone', null);
            end if;
            if l.custom ->> (a ->> 'key') is not distinct from a ->> 'value' then
                return private.rule_step(ty, 'skipped', 'same', null);
            end if;
            if not p_dry then
                update public.leads set custom = custom || jsonb_build_object(a ->> 'key', a -> 'value') where id = l.id;
            end if;
        end if;
        return private.rule_step(ty, ok, null, a ->> 'value');

    elsif ty in ('sms', 'email') then
        select * into t from public.message_templates m
        where m.id = nullif(a ->> 'template_id', '')::uuid and m.institution_id = inst and m.is_active and ty = any (m.channels);
        if t.id is null then
            return private.rule_step(ty, 'error', 'template_gone', null);
        end if;
        if r.msg_day = today and r.msg_count >= lim then
            return private.rule_step(ty, 'skipped', 'day_limit', t.name);
        end if;
        select c.name into course from public.courses c where c.id = coalesce(l.admitted_course_id, l.pipeline_course_id, l.course_ids[1]);
        body := private.sms_fill(t.body, l.name, course, stage, l.student_ref,
            case when l.admitted_at is not null then l.fee_due end, private.person_name(l.assigned_to),
            (select coalesce(p.phone, p.whatsapp_number) from public.profiles p where p.id = l.assigned_to));
        if ty = 'sms' then
            prov := private.sms_ready(inst);
            if prov is null or not coalesce((private.sms_cfg(inst) ->> 'enabled')::boolean, false)
               or not private.module_enabled(inst, 'sms') then
                return private.rule_step(ty, 'error', 'sms_off', t.name);
            end if;
            select * into s from public.sms_senders where institution_id = inst and provider_id = prov and is_active
            order by is_default desc, created_at limit 1;
            if s.id is null then
                return private.rule_step(ty, 'error', 'sms_off', t.name);
            end if;
            phone := coalesce(public.bd_mobile(l.phone), public.bd_mobile(l.alt_phone));
            if phone is null then
                return private.rule_step(ty, 'skipped', 'no_number', t.name);
            end if;
            if p_dry then
                gate := jsonb_build_object('reason', private.sms_gate_peek(inst, phone));
                if gate ->> 'reason' is not null then
                    return private.rule_step(ty, 'skipped', gate ->> 'reason', t.name);
                end if;
                return private.rule_step(ty, ok, null, t.name);
            end if;
            pt := private.contact_point(inst, 'phone', phone, true);
            gate := private.message_reserve(inst, pt, 'sms', private.email_class(t.category), 'automation', r.id::text, 'rule', now());
            if not coalesce((gate ->> 'allow')::boolean, false) then
                return private.rule_step(ty, 'skipped', coalesce(gate ->> 'reason', 'blocked'), t.name);
            end if;
            body := left(body, 1600);
            select b.id into bid from public.sms_batches b
            where b.rule_id = r.id and b.status = 'sending' and b.provider_id = prov and b.sender_ref = s.id
              and b.created_at >= (today::timestamp at time zone private.inst_tz(inst))
            order by b.created_at desc limit 1;
            if bid is null then
                insert into public.sms_batches (institution_id, audience, name, message, sender_ref, sender_text, sender_kind, provider_id, rule_id)
                values (inst, 'rule', left(r.name, 80), left(t.body, 1000), s.id, s.sender_id, s.kind, prov, r.id)
                returning id into bid;
            end if;
            insert into public.sms_messages (institution_id, batch_id, lead_id, name, phone, body, parts, ledger_id, not_before)
            values (inst, bid, l.id, left(l.name, 120), phone, body, public.sms_parts(body), (gate ->> 'ledger_id')::bigint,
                nullif(gate ->> 'not_before', '')::timestamptz);
            update public.sms_batches set total = total + 1 where id = bid;
        else
            prov := private.email_ready(inst);
            if prov is null or not coalesce((private.email_cfg(inst) ->> 'enabled')::boolean, false) then
                return private.rule_step(ty, 'error', 'email_off', t.name);
            end if;
            phone := private.email_norm(l.email);
            if phone is null then
                return private.rule_step(ty, 'skipped', 'no_email', t.name);
            end if;
            if exists (select 1 from public.email_suppressions x where x.institution_id = inst and x.email = phone
                       and (x.until is null or x.until > now())) then
                return private.rule_step(ty, 'skipped', 'bounced', t.name);
            end if;
            pt := private.contact_point(inst, 'email', phone, not p_dry);
            if p_dry then
                gate := case when pt is null then jsonb_build_object('allow', true)
                             else private.can_message(inst, pt, 'email', private.email_class(t.category), now()) end;
                if not coalesce((gate ->> 'allow')::boolean, false) then
                    return private.rule_step(ty, 'skipped', coalesce(gate ->> 'reason', 'blocked'), t.name);
                end if;
                return private.rule_step(ty, ok, null, t.name);
            end if;
            gate := private.message_reserve(inst, pt, 'email', private.email_class(t.category), 'automation', r.id::text, 'rule', now());
            if not coalesce((gate ->> 'allow')::boolean, false) then
                return private.rule_step(ty, 'skipped', coalesce(gate ->> 'reason', 'blocked'), t.name);
            end if;
            insert into public.email_messages (institution_id, lead_id, template_id, provider_id, category, to_email, subject, body,
                ledger_id, not_before)
            values (inst, l.id, t.id, prov, t.category, phone, left(coalesce(nullif(btrim(t.subject), ''), t.name), 150), left(body, 20000),
                (gate ->> 'ledger_id')::bigint, nullif(gate ->> 'not_before', '')::timestamptz);
        end if;
        if not p_dry then
            update public.rules set msg_count = case when msg_day = today then msg_count + 1 else 1 end, msg_day = today where id = r.id;
            update public.message_templates set use_count = use_count + 1, last_used_at = now() where id = t.id;
        end if;
        return private.rule_step(ty, ok, null, t.name);

    elsif ty in ('notify', 'escalate') then
        if ty = 'escalate' or a ->> 'to' = 'team_lead' then
            if l.assigned_to is null then
                return private.rule_step(ty, 'error', 'no_owner', null);
            end if;
            tm := array_remove(array[private.rule_team_lead(inst, l.assigned_to)], null);
            if cardinality(tm) = 0 then
                return private.rule_step(ty, 'error', 'no_team_lead', null);
            end if;
        elsif a ->> 'to' = 'owner' then
            if l.assigned_to is null then
                return private.rule_step(ty, 'error', 'no_owner', null);
            end if;
            tm := array[l.assigned_to];
        elsif a ->> 'to' = 'user' then
            tm := array(select m.user_id from public.memberships m where m.institution_id = inst and m.status = 'active'
                        and m.user_id = (a ->> 'user_id')::uuid);
        else
            tm := array(select m.user_id from public.memberships m where m.institution_id = inst and m.status = 'active'
                        and m.role_key in ('owner', 'admin'));
        end if;
        if coalesce(cardinality(tm), 0) = 0 then
            return private.rule_step(ty, 'error', 'nobody', null);
        end if;
        if not p_dry then
            texts := jsonb_build_object(
                'en', jsonb_build_object('title', '⚙️ ' || case when ty = 'escalate' then 'Needs you: ' else '' end || l.name,
                    'body', coalesce(nullif(btrim(a ->> 'text'), ''), 'Rule "' || r.name || '"')),
                'bn', jsonb_build_object('title', '⚙️ ' || case when ty = 'escalate' then 'আপনাকে দেখতে হবে: ' else '' end || l.name,
                    'body', coalesce(nullif(btrim(a ->> 'text'), ''), 'নিয়ম "' || r.name || '"')));
            perform private.notify_i18n(inst, u, 'rule_notify', texts, jsonb_build_object('lead_id', l.id, 'rule_id', r.id),
                'rule:' || r.id || ':' || l.id || ':' || u || ':' || extract(epoch from now())::bigint, ty = 'escalate')
            from unnest(tm) u;
        end if;
        return private.rule_step(ty, ok, null, (select string_agg(private.person_name(u), ', ') from unnest(tm) u));
    end if;
    return private.rule_step(ty, 'error', 'unknown', null);
exception when others then
    return private.rule_step(ty, 'error', 'failed', left(sqlerrm, 200));
end
$$;

-- ---------------------------------------------------------------------------
-- The worker
-- ---------------------------------------------------------------------------

create or replace function private.rule_auto_pause(r public.rules, p_error text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    u uuid;
begin
    update public.rules set status = 'auto_paused', updated_at = now() where id = r.id;
    perform private.audit(r.institution_id, 'rule.auto_paused', 'rule', r.id::text, null, jsonb_build_object('error', p_error));
    for u in select distinct x from (
                 select r.created_by as x
                 union all
                 select m.user_id from public.memberships m where m.institution_id = r.institution_id and m.status = 'active'
                     and m.role_key in ('owner', 'admin')) y
             where x is not null and exists (select 1 from public.memberships m where m.institution_id = r.institution_id
                                             and m.user_id = x and m.status = 'active') loop
        perform private.notify_i18n(r.institution_id, u, 'rule_paused',
            jsonb_build_object('en', jsonb_build_object('title', '⚙️ Rule "' || r.name || '" was paused after 5 failures in a row',
                                   'body', coalesce(p_error, 'Open the rule to see what went wrong.')),
                               'bn', jsonb_build_object('title', '⚙️ পরপর ৫ বার ভুল হওয়ায় নিয়ম "' || r.name || '" নিজে থেমেছে',
                                   'body', coalesce(p_error, 'কী ভুল হলো দেখতে নিয়মটা খুলুন।'))),
            jsonb_build_object('rule_id', r.id), 'rule_paused:' || r.id || ':' || r.version || ':' || extract(epoch from now())::bigint, false);
    end loop;
end
$$;

-- One queued run: rule still active, loop guard, once-per-lead limit, conditions, then the actions in order.
create or replace function private.rule_run(q public.rule_queue)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    r public.rules;
    l public.leads;
    a jsonb;
    step jsonb;
    steps jsonb := '[]';
    fail text;
    st text;
    once integer;
    err text;
    n_done integer := 0;
    n_err integer := 0;
begin
    select * into r from public.rules where id = q.rule_id for update;
    select * into l from public.leads where id = q.lead_id;
    if r.id is null or r.status <> 'active' or l.id is null or l.deleted_at is not null or l.merged_into is not null then
        return null;
    end if;
    if q.event ->> 'type' = 'fee_paid' and coalesce((r.trigger ->> 'full')::boolean, false)
       and not (l.fee_final is not null and coalesce(l.fee_due, 0) <= 0) then
        return null;
    end if;
    if q.depth >= 3 then
        st := 'chain';
    elsif (select count(*) from public.rule_runs x where x.lead_id = l.id and x.status <> 'skipped'
           and x.ran_at > now() - interval '1 hour') >= 10 then
        st := 'too_often';
    else
        once := coalesce((r.limits ->> 'once_days')::int, 0);
        if once > 0 and exists (select 1 from public.rule_runs x where x.rule_id = r.id and x.lead_id = l.id and x.status = 'done'
                                and x.ran_at > now() - make_interval(days => once)) then
            st := 'once';
        else
            fail := private.rule_conditions_fail(r.conditions, l);
            if fail is not null then
                st := 'condition';
            end if;
        end if;
    end if;
    if st is not null then
        insert into public.rule_runs (institution_id, rule_id, rule_version, lead_id, status, reason, steps, depth)
        values (r.institution_id, r.id, r.version, l.id, 'skipped', st,
            case when fail is not null then jsonb_build_array(jsonb_build_object('type', 'condition', 'code', fail)) else '[]' end, q.depth);
        return 'skipped';
    end if;

    perform set_config('app.rule_depth', (q.depth + 1)::text, true);
    perform set_config('app.lead_system_write', 'on', true);
    for a in select * from jsonb_array_elements(r.actions) loop
        select * into r from public.rules where id = r.id;
        step := private.rule_do(r, l.id, a, false);
        steps := steps || step;
        if step ->> 'status' = 'done' then
            n_done := n_done + 1;
            insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
            values (r.institution_id, l.id, null, 'rule_applied',
                jsonb_build_object('rule_id', r.id, 'rule_name', r.name, 'action', step ->> 'type', 'text', step ->> 'text'));
        elsif step ->> 'status' = 'error' then
            n_err := n_err + 1;
            err := coalesce(err, coalesce(step ->> 'text', step ->> 'code'));
        end if;
    end loop;
    perform set_config('app.rule_depth', '', true);
    perform set_config('app.lead_system_write', '', true);

    st := case when n_err > 0 then 'error' when n_done > 0 then 'done' else 'skipped' end;
    insert into public.rule_runs (institution_id, rule_id, rule_version, lead_id, status, reason, steps, depth)
    values (r.institution_id, r.id, r.version, l.id, st, case when st = 'skipped' then 'nothing' end, steps, q.depth);
    if st = 'error' then
        update public.rules set fail_streak = fail_streak + 1, last_error = left(err, 300), last_run_at = now()
        where id = r.id returning * into r;
        if r.fail_streak >= 5 then
            perform private.rule_auto_pause(r, err);
        end if;
    else
        update public.rules set fail_streak = 0, last_run_at = now() where id = r.id;
    end if;
    return st;
end
$$;

-- Every minute (cron rules-tick). Returns at once when nothing waits. Each run is its own sub-transaction.
create or replace function private.rule_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    q public.rule_queue;
    n integer := 0;
begin
    if not exists (select 1 from public.rule_queue where status = 'queued' and run_after <= now()) then
        return 0;
    end if;
    for q in select * from public.rule_queue where status = 'queued' and run_after <= now()
             order by id limit 300 for update skip locked loop
        begin
            perform private.rule_run(q);
        exception when others then
            perform set_config('app.rule_depth', '', true);
            perform set_config('app.lead_system_write', '', true);
            insert into public.rule_runs (institution_id, rule_id, rule_version, lead_id, status, reason, steps)
            select q.institution_id, q.rule_id, r.version, q.lead_id, 'error', 'failed',
                jsonb_build_array(jsonb_build_object('type', 'run', 'status', 'error', 'text', left(sqlerrm, 200)))
            from public.rules r where r.id = q.rule_id;
        end;
        update public.rule_queue set status = 'done' where id = q.id;
        n := n + 1;
    end loop;
    return n;
end
$$;

-- Daily: done queue rows after 14 days; the history keeps the last 200 runs per rule.
create or replace function private.rule_cleanup()
returns void
language sql
security definer
set search_path = ''
as $$
    delete from public.rule_queue where status = 'done' and created_at < now() - interval '14 days';
    delete from public.rule_runs x using (
        select id from (select id, row_number() over (partition by rule_id order by ran_at desc, id desc) as rn from public.rule_runs) z
        where z.rn > 200) old
    where x.id = old.id;
$$;

-- ---------------------------------------------------------------------------
-- The screens (Settings → Rules → Automation, config.rules)
-- ---------------------------------------------------------------------------

create or replace function private.rule_json(r public.rules)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', r.id, 'name', r.name, 'status', r.status, 'trigger', r.trigger, 'conditions', r.conditions,
        'actions', r.actions, 'limits', r.limits, 'version', r.version, 'starter_key', r.starter_key,
        'fail_streak', r.fail_streak, 'last_error', r.last_error, 'last_run_at', r.last_run_at, 'updated_at', r.updated_at,
        'runs_today', (select count(*) from public.rule_runs x where x.rule_id = r.id and x.status = 'done'
                       and x.ran_at >= ((now() at time zone private.inst_tz(r.institution_id))::date::timestamp at time zone private.inst_tz(r.institution_id))),
        'errors_today', (select count(*) from public.rule_runs x where x.rule_id = r.id and x.status = 'error'
                       and x.ran_at >= ((now() at time zone private.inst_tz(r.institution_id))::date::timestamp at time zone private.inst_tz(r.institution_id))))
$$;

-- Ready-made rules for this institution, off until added and turned on; those already added are left out.
create or replace function private.rule_starters(p_institution_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    lost uuid[] := array(select id from public.pipeline_stages where institution_id = p_institution_id and kind = 'lost' and is_active);
    applied uuid := (select id from public.pipeline_stages where institution_id = p_institution_id and kind = 'open' and is_active
                     and key in ('applied', 'application', 'form_submitted') order by sort_order limit 1);
    welcome uuid := (select id from public.message_templates where institution_id = p_institution_id and is_active and is_shared
                     and 'sms' = any (channels) and category = 'welcome' order by sort_order, created_at limit 1);
    out jsonb := '[]';
begin
    out := out || jsonb_build_object('key', 'welcome_sms', 'name_en', 'Welcome SMS for new leads', 'name_bn', 'নতুন লিডে স্বাগত SMS',
        'trigger', jsonb_build_object('type', 'lead_added'), 'conditions', '[]'::jsonb,
        'actions', jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('type', 'sms', 'template_id', welcome)),
                                     jsonb_build_object('type', 'next_call', 'unit', 'minutes', 'n', 10)),
        'limits', jsonb_build_object('once_days', 0, 'max_messages', 500));
    out := out || jsonb_build_object('key', 'no_show_call', 'name_en', 'Call after a no-show visit', 'name_bn', 'না-আসা ভিজিটের পরে কল',
        'trigger', jsonb_build_object('type', 'visit', 'status', 'missed'),
        'conditions', jsonb_build_array(jsonb_build_object('type', 'rating', 'values', jsonb_build_array('hot', 'warm'))),
        'actions', jsonb_build_array(jsonb_build_object('type', 'next_call', 'unit', 'days', 'n', 1, 'at', '10:00'),
                                     jsonb_build_object('type', 'notify', 'to', 'owner')),
        'limits', jsonb_build_object('once_days', 7));
    out := out || jsonb_build_object('key', 'speed_escalate', 'name_en', 'Team Leader if not called in 4 hours',
        'name_bn', '৪ ঘণ্টায় কল না হলে টিম লিড',
        'trigger', jsonb_build_object('type', 'not_called', 'hours', 4), 'conditions', '[]'::jsonb,
        'actions', jsonb_build_array(jsonb_build_object('type', 'escalate')), 'limits', '{}'::jsonb);
    if cardinality(lost) > 0 then
        out := out || jsonb_build_object('key', 'revive_not_now', 'name_en', 'Reopen Not Now leads after 30 days',
            'name_bn', '৩০ দিন পরে "এখন না" লিড আবার খোলো',
            'trigger', jsonb_build_object('type', 'no_contact', 'days', 30),
            'conditions', jsonb_build_array(jsonb_build_object('type', 'stage', 'ids', to_jsonb(lost))),
            'actions', jsonb_build_array(jsonb_build_object('type', 'next_call', 'unit', 'days', 'n', 0, 'at', '11:00',
                'note', 'Check again after 30 days')),
            'limits', jsonb_build_object('once_days', 30));
    end if;
    out := out || jsonb_build_object('key', 'papers_reminder', 'name_en', 'Papers reminder after admission',
        'name_bn', 'ভর্তির পরে কাগজের রিমাইন্ডার',
        'trigger', jsonb_build_object('type', 'admitted'), 'conditions', '[]'::jsonb,
        'actions', jsonb_build_array(jsonb_build_object('type', 'next_call', 'unit', 'days', 'n', 3, 'at', '11:00',
            'note', 'Have the papers come in?')),
        'limits', '{}'::jsonb);
    if applied is not null then
        out := out || jsonb_build_object('key', 'form_fee_stage', 'name_en', 'Form fee paid → Applied',
            'name_bn', 'ফর্ম ফি দিলে ধাপ "আবেদন করেছে"',
            'trigger', jsonb_build_object('type', 'fee_paid'), 'conditions', '[]'::jsonb,
            'actions', jsonb_build_array(jsonb_build_object('type', 'stage', 'stage_id', applied)), 'limits', '{}'::jsonb);
    end if;
    return coalesce((select jsonb_agg(e) from jsonb_array_elements(out) e
                     where not exists (select 1 from public.rules r where r.institution_id = p_institution_id
                                       and r.starter_key = e ->> 'key')), '[]');
end
$$;

create or replace function public.rules_list()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.rules_need();
    rows jsonb;
begin
    rows := coalesce((select jsonb_agg(private.rule_json(r) order by (r.status = 'auto_paused') desc, (r.status = 'active') desc, r.created_at)
                      from public.rules r where r.institution_id = inst), '[]');
    return jsonb_build_object('rules', rows, 'starters', private.rule_starters(inst),
        'active', (select count(*) from public.rules where institution_id = inst and status = 'active'),
        'auto_paused', (select count(*) from public.rules where institution_id = inst and status = 'auto_paused'),
        'runs_today', coalesce((select sum((e ->> 'runs_today')::int) from jsonb_array_elements(rows) e), 0));
end
$$;

-- Everything the editor's pickers need, in one call.
create or replace function public.rule_options()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.rules_need();
begin
    return jsonb_build_object(
        'stages', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'kind', kind) order by sort_order)
                            from public.pipeline_stages where institution_id = inst and is_active), '[]'),
        'sources', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by sort_order, name)
                             from public.lead_sources where institution_id = inst and is_active), '[]'),
        'courses', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name)
                             from public.courses where institution_id = inst and is_active), '[]'),
        'branches', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name)
                              from public.branches where institution_id = inst and is_active), '[]'),
        'tags', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by sort_order, name)
                          from public.tags where institution_id = inst and is_active), '[]'),
        'members', coalesce((select jsonb_agg(jsonb_build_object('id', m.user_id, 'name', coalesce(private.person_name(m.user_id), '—'))
                                              order by private.person_name(m.user_id))
                             from public.memberships m where m.institution_id = inst and m.status = 'active'), '[]'),
        'teams', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name)
                           from public.teams where institution_id = inst and archived_at is null), '[]'),
        'templates', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'channels', channels) order by sort_order, name)
                               from public.message_templates where institution_id = inst and is_active and is_shared
                                 and channels && array['sms', 'email']), '[]'),
        'fields', coalesce((select jsonb_agg(jsonb_build_object('key', key, 'label_en', label_en, 'label_bn', label_bn, 'type', type,
                                'options', config -> 'options') order by sort)
                            from public.custom_field_defs where institution_id = inst and entity = 'lead' and archived_at is null
                              and type in ('text', 'long_text', 'integer', 'decimal', 'dropdown', 'yes_no', 'date')), '[]'),
        'can', jsonb_build_object('assign', public.has_permission('leads.assign'), 'edit', public.has_permission('leads.edit_all'),
            'sms', private.sms_ready(inst) is not null and coalesce((private.sms_cfg(inst) ->> 'enabled')::boolean, false),
            'email', private.email_ready(inst) is not null and coalesce((private.email_cfg(inst) ->> 'enabled')::boolean, false)));
end
$$;

create or replace function public.rule_get(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.rules_need();
    r public.rules;
begin
    select * into r from public.rules where id = p_id and institution_id = inst;
    if r.id is null then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    return private.rule_json(r) || jsonb_build_object('versions', coalesce((
        select jsonb_agg(jsonb_build_object('version', v.version, 'saved_at', v.saved_at, 'saved_by', private.person_name(v.saved_by))
                         order by v.version desc)
        from (select * from public.rule_versions where rule_id = r.id order by version desc limit 20) v), '[]'));
end
$$;

-- Creates (p_id null) or changes a rule. p: {name, trigger, conditions, actions, limits, status: draft | active,
-- starter_key}. A changed definition is a new version. Activating checks every choice and the 100-rule cap.
create or replace function public.rule_save(p_id uuid, p jsonb, p_version integer default null)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    inst uuid := private.rules_need();
    r public.rules;
    st text := coalesce(p ->> 'status', 'draft');
    def jsonb;
    lim jsonb;
begin
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    if st not in ('draft', 'active', 'paused') then
        raise exception 'Choose draft or on.' using errcode = '22023';
    end if;
    lim := jsonb_strip_nulls(jsonb_build_object('once_days', p -> 'limits' -> 'once_days', 'max_messages', p -> 'limits' -> 'max_messages'));
    def := jsonb_build_object('name', btrim(coalesce(p ->> 'name', '')), 'trigger', p -> 'trigger',
        'conditions', coalesce(p -> 'conditions', '[]'), 'actions', coalesce(p -> 'actions', '[]'), 'limits', lim);
    perform private.rule_check_def(inst, def, st = 'active');
    if st = 'active' and (select count(*) from public.rules where institution_id = inst and status = 'active'
                          and id is distinct from p_id) >= 100 then
        raise exception 'At most 100 rules can be on. Turn one off first.' using errcode = '22023';
    end if;
    if p_id is null then
        if (select count(*) from public.rules where institution_id = inst) >= 300 then
            raise exception 'Too many rules. Delete ones you don''t use.' using errcode = '22023';
        end if;
        insert into public.rules (institution_id, name, status, trigger, conditions, actions, limits, starter_key, created_by, updated_by)
        values (inst, def ->> 'name', st, def -> 'trigger', def -> 'conditions', def -> 'actions', lim,
            nullif(p ->> 'starter_key', ''), auth.uid(), auth.uid())
        returning * into r;
        insert into public.rule_versions (rule_id, version, institution_id, def, saved_by) values (r.id, 1, inst, def, auth.uid());
        perform private.audit(inst, 'rule.create', 'rule', r.id::text, null, def || jsonb_build_object('status', st));
        return private.rule_json(r);
    end if;
    select * into r from public.rules where id = p_id and institution_id = inst for update;
    if r.id is null then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    if p_version is not null and p_version <> r.version then
        raise exception 'Someone else changed this rule. Open it again.' using errcode = '40001';
    end if;
    if def is distinct from jsonb_build_object('name', r.name, 'trigger', r.trigger, 'conditions', r.conditions,
                                               'actions', r.actions, 'limits', r.limits) then
        update public.rules set name = def ->> 'name', trigger = def -> 'trigger', conditions = def -> 'conditions',
            actions = def -> 'actions', limits = lim, version = version + 1
        where id = r.id returning * into r;
        insert into public.rule_versions (rule_id, version, institution_id, def, saved_by) values (r.id, r.version, inst, def, auth.uid());
    end if;
    update public.rules set status = st, updated_by = auth.uid(), updated_at = now(),
        fail_streak = case when st = 'active' then 0 else fail_streak end,
        last_error = case when st = 'active' then null else last_error end
    where id = r.id returning * into r;
    perform private.audit(inst, 'rule.update', 'rule', r.id::text, null, def || jsonb_build_object('status', st, 'version', r.version));
    return private.rule_json(r);
end
$$;

-- The on / off switch. Turning on checks the rule fully and clears the failure count.
create or replace function public.rule_set_status(p_id uuid, p_on boolean)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    inst uuid := private.rules_need();
    r public.rules;
begin
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    select * into r from public.rules where id = p_id and institution_id = inst for update;
    if r.id is null then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    if p_on then
        perform private.rule_check_def(inst, jsonb_build_object('name', r.name, 'trigger', r.trigger, 'conditions', r.conditions,
            'actions', r.actions, 'limits', r.limits), true);
        if r.status <> 'active' and (select count(*) from public.rules where institution_id = inst and status = 'active') >= 100 then
            raise exception 'At most 100 rules can be on. Turn one off first.' using errcode = '22023';
        end if;
        update public.rules set status = 'active', fail_streak = 0, last_error = null, updated_by = auth.uid(), updated_at = now()
        where id = r.id returning * into r;
    else
        update public.rules set status = 'paused', updated_by = auth.uid(), updated_at = now() where id = r.id returning * into r;
        delete from public.rule_queue where rule_id = r.id and status = 'queued';
    end if;
    perform private.audit(inst, case when p_on then 'rule.on' else 'rule.off' end, 'rule', r.id::text, null, null);
    return private.rule_json(r);
end
$$;

create or replace function public.rule_delete(p_id uuid)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    inst uuid := private.rules_need();
    r public.rules;
begin
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    delete from public.rules where id = p_id and institution_id = inst returning * into r;
    if r.id is null then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    perform private.audit(inst, 'rule.delete', 'rule', r.id::text, jsonb_build_object('name', r.name), null);
end
$$;

-- Test on a lead: what this rule (as edited, saved or not) would do to one lead now. Changes nothing.
create or replace function public.rule_test(p jsonb, p_lead uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    inst uuid := private.rules_need();
    l public.leads;
    r public.rules;
    a jsonb;
    steps jsonb := '[]';
    fail text;
    once integer;
begin
    select * into l from public.leads where id = p_lead and institution_id = inst and deleted_at is null and merged_into is null;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    perform private.rule_check_def(inst, jsonb_build_object('name', coalesce(nullif(btrim(p ->> 'name'), ''), 'Test'),
        'trigger', p -> 'trigger', 'conditions', coalesce(p -> 'conditions', '[]'), 'actions', coalesce(p -> 'actions', '[]'),
        'limits', coalesce(p -> 'limits', '{}')), true);
    if nullif(p ->> 'id', '') is not null then
        select * into r from public.rules where id = (p ->> 'id')::uuid and institution_id = inst;
    end if;
    r.id := coalesce(r.id, gen_random_uuid());
    r.institution_id := inst;
    r.name := coalesce(nullif(btrim(p ->> 'name'), ''), 'Test');
    r.trigger := p -> 'trigger';
    r.conditions := coalesce(p -> 'conditions', '[]');
    r.actions := coalesce(p -> 'actions', '[]');
    r.limits := coalesce(p -> 'limits', '{}');
    r.rr_index := coalesce(r.rr_index, 0);
    r.msg_count := coalesce(r.msg_count, 0);
    fail := private.rule_conditions_fail(r.conditions, l);
    once := coalesce((r.limits ->> 'once_days')::int, 0);
    if fail is null and once > 0 and exists (select 1 from public.rule_runs x where x.rule_id = r.id and x.lead_id = l.id
                                            and x.status = 'done' and x.ran_at > now() - make_interval(days => once)) then
        return jsonb_build_object('lead', l.name, 'skipped', 'once', 'steps', '[]');
    end if;
    if fail is not null then
        return jsonb_build_object('lead', l.name, 'skipped', 'condition', 'condition', fail, 'steps', '[]');
    end if;
    for a in select * from jsonb_array_elements(r.actions) loop
        steps := steps || private.rule_do(r, l.id, a, true);
    end loop;
    return jsonb_build_object('lead', l.name, 'steps', steps);
end
$$;

-- Run history: the last 200 runs, filtered by done / skipped / error.
create or replace function public.rule_runs(p_id uuid, p_status text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.rules_need();
    r public.rules;
begin
    select * into r from public.rules where id = p_id and institution_id = inst;
    if r.id is null then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    if p_status is not null and p_status not in ('done', 'skipped', 'error') then
        raise exception 'Choose done, skipped or error.' using errcode = '22023';
    end if;
    return jsonb_build_object('rule', private.rule_json(r), 'runs', coalesce((
        select jsonb_agg(jsonb_build_object('id', x.id, 'lead_id', x.lead_id, 'lead', l.name, 'status', x.status, 'reason', x.reason,
                             'steps', x.steps, 'version', x.rule_version, 'ran_at', x.ran_at) order by x.ran_at desc, x.id desc)
        from (select * from public.rule_runs where rule_id = r.id and (p_status is null or status = p_status)
              order by ran_at desc, id desc limit 200) x
        left join public.leads l on l.id = x.lead_id), '[]'));
end
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('rules-tick', '* * * * *', 'select private.rule_tick()');
        perform cron.schedule('rules-scan', '*/15 * * * *', 'select private.rule_scan()');
        perform cron.schedule('rules-cleanup', '40 3 * * *', 'select private.rule_cleanup()');
    end if;
end
$$;

revoke execute on function private.rules_can(), private.rules_need(), private.rule_uuid_ok(jsonb), private.rule_uuids(jsonb),
    private.rule_int(jsonb, integer, integer), private.rule_clock_ok(jsonb), private.rule_action_permission(text),
    private.rule_check_def(uuid, jsonb, boolean), private.rule_emit(uuid, uuid, text, jsonb, text), private.rules_on_lead(),
    private.rules_on_call(), private.rules_on_visit(), private.rules_on_payment(), private.rules_on_referral(), private.rule_scan(),
    private.rule_conditions_fail(jsonb, public.leads), private.rule_due(uuid, jsonb), private.rule_team_lead(uuid, uuid),
    private.rule_step(text, text, text, text), private.rule_do(public.rules, uuid, jsonb, boolean),
    private.rule_auto_pause(public.rules, text), private.rule_run(public.rule_queue), private.rule_tick(), private.rule_cleanup(),
    private.rule_json(public.rules), private.rule_starters(uuid) from public, anon, authenticated;
revoke execute on function public.rules_list(), public.rule_options(), public.rule_get(uuid), public.rule_save(uuid, jsonb, integer),
    public.rule_set_status(uuid, boolean), public.rule_delete(uuid), public.rule_test(jsonb, uuid), public.rule_runs(uuid, text)
    from public, anon;
grant execute on function public.rules_list(), public.rule_options(), public.rule_get(uuid), public.rule_save(uuid, jsonb, integer),
    public.rule_set_status(uuid, boolean), public.rule_delete(uuid), public.rule_test(jsonb, uuid), public.rule_runs(uuid, text)
    to authenticated;
