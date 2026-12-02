-- 2-C1: the pipeline (§2.7, §2.25) and next calls (§2.42): follow-ups with one pending per lead,
-- stage history, moving between stages with their rules, Not Now with "try again", reopening,
-- the per-course pipeline, the board setting and the next-call reminders. Decisions D68–D72.

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('board',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"}, "closed_columns": {"type": "boolean"},
        "who": {"type": "object", "additionalProperties": false, "properties": {
            "mode": {"enum": ["all", "roles", "users"]},
            "roles": {"type": "array", "items": {"type": "string"}},
            "user_ids": {"type": "array", "items": {"type": "string", "format": "uuid"}}}}}}',
     '{"enabled": true, "closed_columns": true, "who": {"mode": "all", "roles": [], "user_ids": []}}',
     'The pipeline board: on or off, closed columns, who may use it (§2.7).', 'settings.manage'),
    ('follow_up_reminders',
     '{"type": "object", "additionalProperties": false, "properties": {
        "early_minutes": {"type": "integer", "minimum": 0, "maximum": 120},
        "late_minutes": {"type": "integer", "minimum": 0, "maximum": 240}}}',
     '{"early_minutes": 10, "late_minutes": 15}',
     'Next-call reminders: minutes before due, and minutes after due for "late" (§2.42.6).', 'settings.manage');

-- Admins always may; otherwise everyone, some roles or some people (§2.7).
create or replace function public.can_use_board()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.is_active_member() and (
        public.has_permission('settings.manage')
        or (b ->> 'enabled')::boolean is not false and (
            coalesce(b #>> '{who,mode}', 'all') = 'all'
            or (b #>> '{who,mode}' = 'roles' and (b -> 'who' -> 'roles') ? public.current_role_key())
            or (b #>> '{who,mode}' = 'users' and (b -> 'who' -> 'user_ids') ? auth.uid()::text)))
    from (select private.setting(public.current_institution_id(), 'board') as b) x
$$;

-- ---------------------------------------------------------------------------
-- Follow-ups (§2.42)
-- ---------------------------------------------------------------------------

create table public.follow_ups (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    due_at timestamptz not null,
    note text check (length(note) <= 500),
    status text not null default 'pending' check (status in ('pending', 'done', 'rescheduled', 'cancelled')),
    purpose text check (purpose in ('revive', 'stage', 'missed_call', 'unreachable', 'visit')),
    created_by uuid references auth.users (id),
    created_at timestamptz not null default now(),
    completed_at timestamptz,
    completed_by uuid references auth.users (id),
    call_id uuid,
    reminded_at timestamptz,
    late_reminded_at timestamptz
);
create unique index follow_ups_one_pending on public.follow_ups (institution_id, lead_id) where status = 'pending';
create index follow_ups_due_idx on public.follow_ups (institution_id, due_at) where status = 'pending';
create index follow_ups_lead_idx on public.follow_ups (lead_id, created_at desc);

alter table public.follow_ups enable row level security;
create policy follow_ups_select on public.follow_ups for select to authenticated
    using (institution_id = (select public.current_institution_id())
           and exists (select 1 from public.leads l where l.id = lead_id));
revoke all on public.follow_ups from anon, authenticated;
grant select on public.follow_ups to authenticated;

-- The lead's next_follow_up_at mirrors its pending follow-up; the timeline gets set / removed lines.
create or replace function private.follow_ups_after()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform set_config('app.lead_system_write', 'on', true);
    update public.leads set next_follow_up_at = (select f.due_at from public.follow_ups f
                                                 where f.lead_id = new.lead_id and f.status = 'pending')
    where id = new.lead_id;
    perform set_config('app.lead_system_write', 'off', true);
    if tg_op = 'INSERT' and new.status = 'pending' then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.lead_id, new.created_by, 'follow_up_set',
            jsonb_build_object('due_at', new.due_at, 'note', new.note, 'purpose', new.purpose));
    elsif tg_op = 'UPDATE' and old.status = 'pending' and new.status = 'cancelled' then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.lead_id, auth.uid(), 'follow_up_cancelled', jsonb_build_object('due_at', old.due_at));
    end if;
    return new;
end
$$;
create trigger follow_ups_after after insert or update of status, due_at on public.follow_ups
    for each row execute function private.follow_ups_after();

-- Replaces the pending follow-up (old one → rescheduled) under a lock on the lead (§2.42 additions).
create or replace function private.schedule_follow_up(
    p_institution_id uuid, p_lead uuid, p_due timestamptz, p_note text, p_purpose text, p_by uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_id uuid;
begin
    perform 1 from public.leads where id = p_lead for update;
    update public.follow_ups set status = 'rescheduled', completed_at = now(), completed_by = p_by
    where lead_id = p_lead and status = 'pending';
    insert into public.follow_ups (institution_id, lead_id, due_at, note, purpose, created_by)
    values (p_institution_id, p_lead, p_due, nullif(left(btrim(coalesce(p_note, '')), 500), ''), p_purpose, p_by)
    returning id into v_id;
    return v_id;
end
$$;

-- The lead page's "Set / Change next call" (§2.42.4). Anyone who can see the lead may set it.
create or replace function public.schedule_follow_up(p_lead_id uuid, p_due_at timestamptz, p_note text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    kind text;
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst for update;
    if l.id is null or l.deleted_at is not null or not public.can_write()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    select s.kind into kind from public.pipeline_stages s where s.id = l.stage_id;
    if kind in ('won', 'cancelled') then
        raise exception 'This lead is closed. Reopen it first.' using errcode = '55000';
    end if;
    if p_due_at < now() - interval '5 minutes' then
        raise exception 'The next call must be in the future.' using errcode = '22023';
    end if;
    if p_due_at > now() + interval '2 years' then
        raise exception 'Pick a date within 2 years.' using errcode = '22023';
    end if;
    if length(coalesce(p_note, '')) > 500 then
        raise exception 'The note is too long (500 letters at most).' using errcode = '22023';
    end if;
    return private.schedule_follow_up(inst, p_lead_id, p_due_at, p_note, case when kind = 'lost' then 'revive' end, auth.uid());
end
$$;

create or replace function public.cancel_follow_up(p_lead_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.can_write()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    update public.follow_ups set status = 'cancelled', completed_at = now(), completed_by = auth.uid()
    where lead_id = p_lead_id and status = 'pending';
end
$$;

-- Home → Next calls (§2.42.5): pending, due by the end of today (institution time), overdue
-- included; closed leads left out except revive. Mine: my leads, or follow-ups I set on unassigned
-- leads; with assignment off, the ones I set. Missed calls first, then revive, then by time.
create or replace function public.due_follow_ups(p_scope text default 'mine', p_offset integer default 0, p_limit integer default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    end_of_today timestamptz := ((now() at time zone tz)::date + 1)::timestamp at time zone tz;
    assignment_on boolean := coalesce((private.setting(inst, 'assignment') ->> 'enabled')::boolean, true);
begin
    if not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    return (
        with due as (
            select f.*, l.name, l.phone, l.rating, l.stage_id, l.assigned_to
            from public.follow_ups f join public.leads l on l.id = f.lead_id
            where f.institution_id = inst and f.status = 'pending' and f.due_at < end_of_today
              and l.deleted_at is null and l.merged_into is null
              and (l.closed_at is null or f.purpose = 'revive')
              and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
              and (p_scope = 'all' or (assignment_on and (l.assigned_to = auth.uid() or (l.assigned_to is null and f.created_by = auth.uid())))
                   or (not assignment_on and f.created_by = auth.uid()))
        )
        select jsonb_build_object(
            'today', (select count(*) from due where due_at >= now()),
            'late', (select count(*) from due where due_at < now()),
            'rows', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'lead_id', d.lead_id, 'name', d.name, 'phone', d.phone,
                        'rating', d.rating, 'stage_id', d.stage_id, 'due_at', d.due_at, 'note', d.note, 'purpose', d.purpose,
                        'late', d.due_at < now()) order by d.n)
                     from (select due.*, row_number() over (order by (due.purpose = 'missed_call') desc nulls last,
                                                                     (due.purpose = 'revive') desc nulls last, due.due_at) as n
                           from due
                           order by n offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 50)) d), '[]')));
end
$$;

-- Reminders every minute (§2.42.6): "⏰ Call X at 5:00 PM" before due, "⚠ Call X is late" after,
-- each once, to the owner else the person who set it. Quiet hours are applied by notify().
create or replace function private.follow_up_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    r record;
    n integer := 0;
begin
    for r in
        select f.id, f.institution_id, f.lead_id, f.due_at, f.note, f.reminded_at, l.name, l.phone,
               coalesce(l.assigned_to, f.created_by) as who, i.time_zone,
               coalesce((private.setting(f.institution_id, 'follow_up_reminders') ->> 'early_minutes')::int, 10) as early,
               coalesce((private.setting(f.institution_id, 'follow_up_reminders') ->> 'late_minutes')::int, 15) as late
        from public.follow_ups f
        join public.leads l on l.id = f.lead_id
        join public.institutions i on i.id = f.institution_id
        where f.status = 'pending' and f.due_at between now() - interval '1 day' and now() + interval '2 hours'
          and l.deleted_at is null and (f.reminded_at is null or f.late_reminded_at is null)
          and i.status in ('trial', 'active', 'past_due', 'grace')
    loop
        continue when r.who is null;
        if r.reminded_at is null and r.due_at <= now() + make_interval(mins => r.early) and r.due_at > now() - interval '1 minute' then
            perform private.notify_i18n(r.institution_id, r.who, 'follow_up',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '⏰ Call ' || r.name || ' at ' || to_char(r.due_at at time zone r.time_zone, 'FMHH12:MI AM'),
                                             'body', concat_ws(' · ', r.phone, r.note)),
                    'bn', jsonb_build_object('title', '⏰ ' || to_char(r.due_at at time zone r.time_zone, 'FMHH12:MI AM') || '-এ ' || r.name || '-কে কল করুন',
                                             'body', concat_ws(' · ', r.phone, r.note))),
                jsonb_build_object('lead_id', r.lead_id), 'fu:' || r.id, false);
            update public.follow_ups set reminded_at = now() where id = r.id;
            n := n + 1;
        elsif r.due_at <= now() - make_interval(mins => r.late) then
            perform private.notify_i18n(r.institution_id, r.who, 'follow_up',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '⚠ Call ' || r.name || ' is late', 'body', concat_ws(' · ', r.phone, r.note)),
                    'bn', jsonb_build_object('title', '⚠ ' || r.name || '-কে কল করার সময় পেরিয়ে গেছে', 'body', concat_ws(' · ', r.phone, r.note))),
                jsonb_build_object('lead_id', r.lead_id), 'fu-late:' || r.id, false);
            update public.follow_ups set late_reminded_at = now(), reminded_at = coalesce(reminded_at, now()) where id = r.id;
            n := n + 1;
        end if;
    end loop;
    return n;
end
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('follow-up-reminders', '* * * * *', 'select private.follow_up_tick()');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Stage history and the pipeline guard (§2.25 A1.8, A1.9)
-- ---------------------------------------------------------------------------

create table public.lead_stage_history (
    id bigint generated always as identity primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    from_stage_id uuid references public.pipeline_stages (id) on delete set null,
    to_stage_id uuid references public.pipeline_stages (id) on delete set null,
    changed_by uuid references auth.users (id),
    changed_at timestamptz not null default now(),
    note text check (length(note) <= 1000)
);
create index lead_stage_history_lead_idx on public.lead_stage_history (lead_id, changed_at);
create index lead_stage_history_stage_idx on public.lead_stage_history (institution_id, to_stage_id, changed_at);
alter table public.lead_stage_history enable row level security;
create policy lead_stage_history_select on public.lead_stage_history for select to authenticated
    using (institution_id = (select public.current_institution_id())
           and exists (select 1 from public.leads l where l.id = lead_id));
revoke all on public.lead_stage_history from anon, authenticated;
grant select on public.lead_stage_history to authenticated;

-- Every stage change, including closing, reopening and imports; the note comes from the pipeline function.
create or replace function private.leads_stage_history()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if tg_op = 'INSERT' or new.stage_id is distinct from old.stage_id then
        insert into public.lead_stage_history (institution_id, lead_id, from_stage_id, to_stage_id, changed_by, note)
        values (new.institution_id, new.id, case when tg_op = 'UPDATE' then old.stage_id end, new.stage_id, auth.uid(),
            nullif(current_setting('app.stage_note', true), ''));
    end if;
    return new;
end
$$;
create trigger leads_8_stage_history after insert or update of stage_id on public.leads
    for each row execute function private.leads_stage_history();
insert into public.lead_stage_history (institution_id, lead_id, to_stage_id, changed_at)
select institution_id, id, stage_id, created_at from public.leads;

-- Closing columns are written only by the pipeline functions (§2.25 A1.8).
create or replace function private.leads_guard_pipeline()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    old_kind text;
    new_kind text;
begin
    if auth.uid() is null or current_setting('app.pipeline_action', true) = 'on'
       or current_setting('app.lead_system_write', true) = 'on' then
        return new;
    end if;
    if new.lost_reason_id is distinct from old.lost_reason_id or new.lost_at is distinct from old.lost_at
       or new.lost_by is distinct from old.lost_by then
        raise exception 'Use Mark admitted, Not Now or Reopen for this.' using errcode = '42501';
    end if;
    if new.stage_id is distinct from old.stage_id then
        select kind into old_kind from public.pipeline_stages where id = old.stage_id;
        select kind into new_kind from public.pipeline_stages where id = new.stage_id;
        if old_kind <> 'open' then
            raise exception 'This lead is closed. Reopen it first.' using errcode = '55000';
        end if;
        if new_kind <> 'open' then
            raise exception 'Use "Mark admitted" or "Not Now" for this.' using errcode = '42501';
        end if;
    end if;
    return new;
end
$$;
create trigger leads_2_guard_pipeline before update on public.leads
    for each row execute function private.leads_guard_pipeline();

-- ---------------------------------------------------------------------------
-- Moving, Not Now, reopening (§2.25 A1.4–A1.6)
-- ---------------------------------------------------------------------------

-- The first active stage of a kind, in order.
create or replace function private.stage_of_kind(p_institution_id uuid, p_kind text)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
    select id from public.pipeline_stages where institution_id = p_institution_id and kind = p_kind and is_active
    order by sort_order, name limit 1
$$;

-- Locks and checks a lead for a pipeline action; returns it.
create or replace function private.pipeline_lead(p_lead uuid)
returns public.leads
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    if not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    select * into l from public.leads where id = p_lead and institution_id = inst for update;
    if l.id is null or l.deleted_at is not null or l.merged_into is not null
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    if not public.can_edit_lead(inst, l.assigned_to) then
        raise exception 'You can''t change this lead.' using errcode = '42501';
    end if;
    return l;
end
$$;

-- Ten o'clock local, N days from today; when that has passed, an hour from now.
create or replace function private.ten_am_in(p_institution_id uuid, p_days integer)
returns timestamptz
language sql
stable
security definer
set search_path = ''
as $$
    select greatest(
        (((now() at time zone tz)::date + p_days)::timestamp + time '10:00') at time zone tz,
        case when p_days = 0 then now() + interval '1 hour' else now() end)
    from (select coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka') as tz) x
$$;

-- Move a lead to an open stage with that stage's rules; returns {follow_up_at}.
create or replace function public.move_lead_stage(p_lead_id uuid, p_stage_id uuid, p_note text default null, p_due_at timestamptz default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    s public.pipeline_stages;
    cur_kind text;
    due timestamptz;
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
begin
    l := private.pipeline_lead(p_lead_id);
    select kind into cur_kind from public.pipeline_stages where id = l.stage_id;
    if cur_kind <> 'open' then
        raise exception 'This lead is closed. Reopen it first.' using errcode = '55000';
    end if;
    select * into s from public.pipeline_stages where id = p_stage_id and institution_id = inst;
    if s.id is null or not s.is_active or s.kind <> 'open' then
        raise exception 'Please choose a normal stage.' using errcode = '22023';
    end if;
    if s.id = l.stage_id and p_due_at is null then
        return jsonb_build_object('follow_up_at', null);
    end if;
    if s.note_required and s.id <> l.stage_id and length(btrim(coalesce(p_note, ''))) = 0 then
        raise exception 'A note is needed to move to "%".', s.name using errcode = '22023';
    end if;
    if s.ask_date and p_due_at is null then
        raise exception 'Please pick the % for "%".', lower(coalesce(s.date_label, 'date & time')), s.name using errcode = '22023';
    end if;
    if p_due_at is not null and p_due_at < now() - interval '5 minutes' then
        raise exception 'The date & time must be in the future.' using errcode = '22023';
    end if;
    perform set_config('app.stage_note', coalesce(btrim(p_note), ''), true);
    update public.leads set stage_id = s.id where id = l.id;
    perform set_config('app.stage_note', '', true);
    if p_due_at is not null then
        due := p_due_at;
        perform private.schedule_follow_up(inst, l.id, due,
            '📌 ' || s.name || ': ' || to_char(due at time zone tz, 'DD Mon, FMHH12:MI AM') || coalesce(' · ' || nullif(btrim(p_note), ''), ''),
            'stage', auth.uid());
    elsif s.follow_up_days is not null then
        due := private.ten_am_in(inst, s.follow_up_days);
        perform private.schedule_follow_up(inst, l.id, due, coalesce(nullif(btrim(p_note), ''), 'Moved to ' || s.name), 'stage', auth.uid());
    end if;
    return jsonb_build_object('follow_up_at', due);
end
$$;

-- Bulk move: every rule applies per lead; skipped leads are counted (§2.7).
create or replace function public.bulk_move_lead_stage(p_ids uuid[], p_stage_id uuid, p_note text default null, p_due_at timestamptz default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    id uuid;
    done integer := 0;
    skipped integer := 0;
    first_error text;
begin
    foreach id in array coalesce(p_ids, '{}') loop
        begin
            perform public.move_lead_stage(id, p_stage_id, p_note, p_due_at);
            done := done + 1;
        exception when others then
            skipped := skipped + 1;
            first_error := coalesce(first_error, sqlerrm);
        end;
    end loop;
    return jsonb_build_object('done', done, 'skipped', skipped, 'error', case when done = 0 then first_error end);
end
$$;

-- Not Now (§2.25 A1.5): reason, note, an optional "try again" date as a revive follow-up.
create or replace function public.mark_lost(p_lead_id uuid, p_reason_id uuid, p_note text default null, p_revive_at timestamptz default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    kind text;
    reason public.lost_reasons;
    lost_stage uuid := private.stage_of_kind(inst, 'lost');
    who uuid;
begin
    l := private.pipeline_lead(p_lead_id);
    select s.kind into kind from public.pipeline_stages s where s.id = l.stage_id;
    if kind in ('won') then
        raise exception 'This lead is admitted. Use Cancel admission instead.' using errcode = '55000';
    end if;
    if kind = 'lost' then
        raise exception 'This lead is already in Not Now.' using errcode = '55000';
    end if;
    select * into reason from public.lost_reasons where id = p_reason_id and institution_id = inst and is_active;
    if reason.id is null then
        raise exception 'Please choose why the lead is moving to Not Now.' using errcode = '22023';
    end if;
    if lower(reason.name) like 'other%' and length(btrim(coalesce(p_note, ''))) = 0 then
        raise exception 'Please add a note for "%".', reason.name using errcode = '22023';
    end if;
    if p_revive_at is not null and p_revive_at <= now() then
        raise exception 'The "try again" date must be in the future.' using errcode = '22023';
    end if;
    perform set_config('app.pipeline_action', 'on', true);
    perform set_config('app.stage_note', 'Not Now: ' || reason.name || coalesce(' · ' || nullif(btrim(p_note), ''), ''), true);
    update public.leads set stage_id = lost_stage, lost_reason_id = reason.id, lost_at = now(), lost_by = auth.uid(),
        lost_note = nullif(left(btrim(coalesce(p_note, '')), 1000), '')
    where id = l.id;
    perform set_config('app.stage_note', '', true);
    perform set_config('app.pipeline_action', 'off', true);
    update public.follow_ups set status = 'done', completed_at = now(), completed_by = auth.uid()
    where lead_id = l.id and status = 'pending';
    if p_revive_at is not null then
        perform private.schedule_follow_up(inst, l.id, p_revive_at, '♻️ Revive: Not Now (' || reason.name || '). Try again.', 'revive', auth.uid());
    end if;
    -- "✕ <name> moved to Not Now" to admins and the owner's Team Lead (§2.15.3, F.9)
    for who in
        select m.user_id from public.memberships m join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
        where m.institution_id = inst and m.status = 'active' and m.user_id <> auth.uid()
          and (r.acts_as = 'admin' or m.user_id = (select team_lead_id from public.memberships x
                                                    where x.institution_id = inst and x.user_id = l.assigned_to))
    loop
        perform private.notify_i18n(inst, who, 'outcome',
            jsonb_build_object('en', jsonb_build_object('title', '✕ ' || l.name || ' moved to Not Now',
                                    'body', 'By ' || coalesce((select full_name from public.profiles where id = auth.uid()), '—') || ' · ' || reason.name),
                               'bn', jsonb_build_object('title', '✕ ' || l.name || ' এখন না-তে গেছে',
                                    'body', coalesce((select full_name from public.profiles where id = auth.uid()), '—') || ' · ' || reason.name)),
            jsonb_build_object('lead_id', l.id), 'lost:' || l.id || ':' || extract(epoch from now())::bigint, false);
    end loop;
end
$$;

create or replace function public.bulk_mark_lost(p_ids uuid[], p_reason_id uuid, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    id uuid;
    done integer := 0;
    skipped integer := 0;
begin
    if not public.has_permission('leads.edit_team') then
        raise exception 'You can''t move many leads to Not Now at once.' using errcode = '42501';
    end if;
    foreach id in array coalesce(p_ids, '{}') loop
        begin
            perform public.mark_lost(id, p_reason_id, p_note, null);
            done := done + 1;
        exception when others then
            skipped := skipped + 1;
        end;
    end loop;
    return jsonb_build_object('done', done, 'skipped', skipped);
end
$$;

-- Reopen a Not Now or cancelled lead (§2.25 A1.6); admitted leads need Cancel admission (Stage 3).
create or replace function public.reopen_lead(p_lead_id uuid, p_stage_id uuid default null, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    kind text;
    target uuid;
begin
    l := private.pipeline_lead(p_lead_id);
    select s.kind into kind from public.pipeline_stages s where s.id = l.stage_id;
    if kind = 'open' then
        raise exception 'This lead is already open.' using errcode = '55000';
    end if;
    if kind = 'won' then
        raise exception 'This lead is admitted. Use Cancel admission instead.' using errcode = '55000';
    end if;
    if p_stage_id is not null then
        select id into target from public.pipeline_stages
        where id = p_stage_id and institution_id = inst and kind = 'open' and is_active;
        if target is null then
            raise exception 'Please choose a normal stage.' using errcode = '22023';
        end if;
    else
        target := coalesce((select id from public.pipeline_stages where institution_id = inst and key = 'interested' and is_active),
                           private.stage_of_kind(inst, 'open'));
    end if;
    perform set_config('app.pipeline_action', 'on', true);
    perform set_config('app.stage_note', 'Reopened' || coalesce(' · ' || nullif(btrim(p_note), ''), ''), true);
    update public.leads set stage_id = target, lost_reason_id = null, lost_at = null, lost_by = null, lost_note = null,
        call_attempts = 0, unreachable_at = null
    where id = l.id;
    perform set_config('app.stage_note', '', true);
    perform set_config('app.pipeline_action', 'off', true);
    update public.follow_ups set status = 'done', completed_at = now(), completed_by = auth.uid()
    where lead_id = l.id and status = 'pending' and purpose = 'revive';
end
$$;

-- The pipeline follows one of the lead's courses (§2.25 A1.2 "Stages of" chips); the stage must fit.
create or replace function public.set_pipeline_course(p_lead_id uuid, p_course_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    st public.pipeline_stages;
begin
    l := private.pipeline_lead(p_lead_id);
    if not p_course_id = any (l.course_ids) then
        raise exception 'Choose one of the lead''s courses.' using errcode = '22023';
    end if;
    select * into st from public.pipeline_stages where id = l.stage_id;
    perform set_config('app.lead_system_write', 'on', true);
    update public.leads set pipeline_course_id = p_course_id,
        -- a stage the new course does not use falls back to that course's first open stage
        stage_id = case when st.kind = 'open' and st.course_ids is not null and not p_course_id = any (st.course_ids)
                        then coalesce((select id from public.pipeline_stages where institution_id = inst and kind = 'open' and is_active
                                       and (course_ids is null or p_course_id = any (course_ids)) order by sort_order limit 1), stage_id)
                        else stage_id end
    where id = l.id;
    perform set_config('app.lead_system_write', 'off', true);
end
$$;

-- The lead page's pipeline card: stage history (newest 50) and the pending follow-up.
create or replace function public.lead_pipeline(p_lead_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'history', coalesce((select jsonb_agg(jsonb_build_object('from', h.from_stage_id, 'to', h.to_stage_id, 'at', h.changed_at,
                                'note', h.note, 'by', p.full_name) order by h.changed_at desc, h.id desc)
                             from (select * from public.lead_stage_history where lead_id = l.id order by changed_at desc, id desc limit 50) h
                             left join public.profiles p on p.id = h.changed_by), '[]'),
        'follow_up', (select jsonb_build_object('id', f.id, 'due_at', f.due_at, 'note', f.note, 'purpose', f.purpose)
                      from public.follow_ups f where f.lead_id = l.id and f.status = 'pending'),
        'lost', case when l.lost_at is not null then jsonb_build_object('at', l.lost_at, 'note', l.lost_note,
                    'reason', (select name from public.lost_reasons where id = l.lost_reason_id),
                    'by', (select full_name from public.profiles where id = l.lost_by)) end)
    from public.leads l
    where l.id = p_lead_id and l.institution_id = public.current_institution_id() and public.is_active_member()
      and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
$$;

revoke execute on function public.can_use_board(), public.schedule_follow_up(uuid, timestamptz, text), public.cancel_follow_up(uuid),
    public.due_follow_ups(text, integer, integer), public.move_lead_stage(uuid, uuid, text, timestamptz),
    public.bulk_move_lead_stage(uuid[], uuid, text, timestamptz), public.mark_lost(uuid, uuid, text, timestamptz),
    public.bulk_mark_lost(uuid[], uuid, text), public.reopen_lead(uuid, uuid, text), public.set_pipeline_course(uuid, uuid),
    public.lead_pipeline(uuid)
    from public, anon;
grant execute on function public.can_use_board(), public.schedule_follow_up(uuid, timestamptz, text), public.cancel_follow_up(uuid),
    public.due_follow_ups(text, integer, integer), public.move_lead_stage(uuid, uuid, text, timestamptz),
    public.bulk_move_lead_stage(uuid[], uuid, text, timestamptz), public.mark_lost(uuid, uuid, text, timestamptz),
    public.bulk_mark_lost(uuid[], uuid, text), public.reopen_lead(uuid, uuid, text), public.set_pipeline_course(uuid, uuid),
    public.lead_pipeline(uuid)
    to authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
