-- 2-G: campus visits (§2.43): one planned visit per lead, visited / didn't come / walk-in, the
-- lead's visit status, timeline lines, "move to Interested" and the "didn't come" next call, the
-- visits of today, and reminders. Decisions D100–D102.

-- ---------------------------------------------------------------------------
-- Setting
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('campus_visit',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"},
        "visited_moves_to_interested": {"type": "boolean"},
        "missed_follow_up_days": {"type": ["integer", "null"], "enum": [null, 1, 2, 3, 7]}}}',
     '{"enabled": true, "visited_moves_to_interested": true, "missed_follow_up_days": 1}',
     'Campus visits: on or off, Visited moves New / Contacted to Interested, the next call after "didn''t come" (§2.43).',
     'settings.manage');

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

alter table public.leads
    add column visit_status text check (visit_status in ('planned', 'visited', 'missed')),
    add column visit_at timestamptz;
create index leads_visit_idx on public.leads (institution_id, visit_at) where visit_status = 'planned';

create table public.lead_visits (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    status text not null default 'planned' check (status in ('planned', 'visited', 'missed', 'cancelled')),
    planned_at timestamptz,
    visited_at timestamptz,
    note text check (note is null or length(note) <= 500),
    created_by uuid references auth.users (id) on delete set null default auth.uid(),
    updated_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    reminded_at timestamptz
);
create unique index lead_visits_one_planned on public.lead_visits (institution_id, lead_id) where status = 'planned';
create index lead_visits_lead_idx on public.lead_visits (lead_id, created_at desc);
create index lead_visits_planned_idx on public.lead_visits (institution_id, planned_at) where status = 'planned';

alter table public.lead_visits enable row level security;
create policy lead_visits_select on public.lead_visits for select to authenticated
    using (institution_id = (select public.current_institution_id())
           and exists (select 1 from public.leads l where l.id = lead_id));
revoke all on public.lead_visits from anon, authenticated;
grant select on public.lead_visits to authenticated;

-- The lead's visit status: planned (its date), else the latest visited, else the latest missed.
-- Timeline: planned / moved / visited / didn't come / cancelled.
create or replace function private.lead_visits_after()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    st text;
    v_at timestamptz;
    v_action text;
    v_details jsonb;
begin
    select v.status, coalesce(v.planned_at, v.visited_at, v.updated_at) into st, v_at
    from public.lead_visits v
    where v.lead_id = new.lead_id and v.status in ('planned', 'visited', 'missed')
    order by (v.status = 'planned') desc, (v.status = 'visited') desc, coalesce(v.visited_at, v.planned_at, v.updated_at) desc
    limit 1;
    perform set_config('app.lead_system_write', 'on', true);
    update public.leads set visit_status = st, visit_at = case when st is null then null else v_at end
    where id = new.lead_id and (visit_status is distinct from st or visit_at is distinct from v_at);
    perform set_config('app.lead_system_write', 'off', true);

    if tg_op = 'INSERT' then
        v_action := case when new.status = 'visited' then 'visit_done' else 'visit_planned' end;
    elsif new.status is distinct from old.status then
        v_action := case new.status when 'visited' then 'visit_done' when 'missed' then 'visit_missed'
                                  when 'cancelled' then 'visit_cancelled' else 'visit_planned' end;
    elsif new.planned_at is distinct from old.planned_at then
        v_action := 'visit_moved';
    end if;
    if v_action is not null then
        v_details := jsonb_build_object('visit_id', new.id, 'at', coalesce(case when new.status = 'visited' then new.visited_at end, new.planned_at));
        if tg_op = 'INSERT' or new.note is distinct from old.note then
            v_details := v_details || coalesce(jsonb_build_object('note', new.note), '{}');
        end if;
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.lead_id, coalesce(auth.uid(), new.updated_by, new.created_by), v_action, v_details);
    end if;
    return new;
end
$$;
create trigger lead_visits_after after insert or update of status, planned_at, note on public.lead_visits
    for each row execute function private.lead_visits_after();

-- ---------------------------------------------------------------------------
-- RPCs (§2.43.3)
-- ---------------------------------------------------------------------------

-- A lead the current person may plan or mark a visit for: anyone who can see it (as for next calls).
create or replace function private.visit_lead(p_lead uuid)
returns public.leads
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    if not public.is_active_member() or not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    select * into l from public.leads where id = p_lead and institution_id = inst for update;
    if l.id is null or l.deleted_at is not null or l.merged_into is not null
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return l;
end
$$;

create or replace function private.visits_on(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((private.setting(p_institution_id, 'campus_visit') ->> 'enabled')::boolean, true)
$$;

create or replace function public.plan_visit(p_lead_id uuid, p_at timestamptz, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.visit_lead(p_lead_id);
    v_note text := nullif(btrim(coalesce(p_note, '')), '');
    v public.lead_visits;
    v_kind text;
begin
    if not private.visits_on(l.institution_id) then
        raise exception 'Campus visits are switched off (Settings → Campus visit).' using errcode = '55000';
    end if;
    if p_at is null then
        raise exception 'Please pick the visit date & time.' using errcode = '22023';
    end if;
    if p_at < now() - interval '5 minutes' then
        raise exception 'The visit date & time must be in the future.' using errcode = '22023';
    end if;
    if p_at > now() + interval '1 year' then
        raise exception 'Pick a date within a year.' using errcode = '22023';
    end if;
    if length(coalesce(v_note, '')) > 500 then
        raise exception 'The note is too long (500 letters at most).' using errcode = '22023';
    end if;
    select s.kind into v_kind from public.pipeline_stages s where s.id = l.stage_id;
    if v_kind <> 'open' then
        raise exception 'This lead is closed. Reopen it first.' using errcode = '55000';
    end if;
    select * into v from public.lead_visits where lead_id = l.id and status = 'planned' for update;
    if v.id is not null then
        update public.lead_visits set planned_at = p_at, note = coalesce(v_note, v.note), updated_by = auth.uid(), updated_at = now()
        where id = v.id;
        return jsonb_build_object('id', v.id, 'moved', true, 'at', p_at);
    end if;
    insert into public.lead_visits (institution_id, lead_id, status, planned_at, note, created_by, updated_by)
    values (l.institution_id, l.id, 'planned', p_at, v_note, auth.uid(), auth.uid())
    returning * into v;
    return jsonb_build_object('id', v.id, 'moved', false, 'at', p_at);
end
$$;

create or replace function public.finish_visit(p_lead_id uuid, p_result text, p_note text default null, p_visited_at timestamptz default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.visit_lead(p_lead_id);
    inst uuid := l.institution_id;
    cfg jsonb := private.setting(inst, 'campus_visit');
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    v_note text := nullif(btrim(coalesce(p_note, '')), '');
    when_at timestamptz := coalesce(p_visited_at, now());
    v public.lead_visits;
    st public.pipeline_stages;
    target uuid;
    moved_to text;
    days integer;
    due timestamptz;
    fu_at timestamptz;
begin
    if p_result not in ('visited', 'missed') then
        raise exception 'Unknown result.' using errcode = '22023';
    end if;
    if when_at > now() + interval '5 minutes' then
        raise exception 'The visit time cannot be in the future.' using errcode = '22023';
    end if;
    if length(coalesce(v_note, '')) > 500 then
        raise exception 'The note is too long (500 letters at most).' using errcode = '22023';
    end if;
    select * into v from public.lead_visits where lead_id = l.id and status = 'planned' for update;
    if v.id is null then
        if p_result = 'missed' then
            raise exception 'There is no planned visit.' using errcode = '55000';
        end if;
        if not private.visits_on(inst) then
            raise exception 'Campus visits are switched off (Settings → Campus visit).' using errcode = '55000';
        end if;
        -- a walk-in
        insert into public.lead_visits (institution_id, lead_id, status, visited_at, note, created_by, updated_by)
        values (inst, l.id, 'visited', when_at, v_note, auth.uid(), auth.uid())
        returning * into v;
    else
        update public.lead_visits
        set status = p_result, visited_at = case when p_result = 'visited' then when_at end,
            note = coalesce(v_note, v.note), updated_by = auth.uid(), updated_at = now()
        where id = v.id
        returning * into v;
    end if;

    select * into st from public.pipeline_stages where id = l.stage_id;
    if p_result = 'visited' and st.kind = 'open' and st.key in ('new', 'contacted')
       and coalesce((cfg ->> 'visited_moves_to_interested')::boolean, true) then
        select id into target from public.pipeline_stages
        where institution_id = inst and key = 'interested' and is_active and kind = 'open'
          and (course_ids is null or l.pipeline_course_id is null or l.pipeline_course_id = any (course_ids));
        if target is not null then
            perform set_config('app.pipeline_action', 'on', true);
            perform set_config('app.stage_note', '🏫 Visited the campus', true);
            update public.leads set stage_id = target where id = l.id;
            perform set_config('app.stage_note', '', true);
            perform set_config('app.pipeline_action', 'off', true);
            select name into moved_to from public.pipeline_stages where id = target;
        end if;
    end if;

    if p_result = 'missed' and st.kind = 'open' then
        -- the setting's null means "don't set a call"
        days := case when cfg ? 'missed_follow_up_days' then (cfg ->> 'missed_follow_up_days')::integer else 1 end;
        if days is not null then
            due := ((now() at time zone tz)::date + days + time '10:00') at time zone tz;
            if due < now() then
                due := now() + interval '1 hour';
            end if;
            if not exists (select 1 from public.follow_ups where lead_id = l.id and status = 'pending' and due_at <= due) then
                perform private.schedule_follow_up(inst, l.id, due,
                    '🏫 Didn''t come to the campus visit' || coalesce(' · ' || v_note, ''), 'visit', auth.uid());
                fu_at := due;
            end if;
        end if;
    end if;
    return jsonb_build_object('id', v.id, 'moved_to', moved_to, 'follow_up_at', fu_at);
end
$$;

create or replace function public.cancel_visit(p_lead_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.visit_lead(p_lead_id);
begin
    update public.lead_visits set status = 'cancelled', updated_by = auth.uid(), updated_at = now()
    where lead_id = l.id and status = 'planned';
    if not found then
        raise exception 'There is no planned visit.' using errcode = '55000';
    end if;
end
$$;

-- The visit card: on/off, the planned one and earlier ones (newest first) with who.
create or replace function public.lead_visits_of(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object(
        'enabled', private.visits_on(inst),
        'visits', coalesce((
            select jsonb_agg(jsonb_build_object(
                'id', v.id, 'status', v.status, 'planned_at', v.planned_at, 'visited_at', v.visited_at, 'note', v.note,
                'by', (select nullif(btrim(full_name), '') from public.profiles where id = coalesce(v.updated_by, v.created_by)),
                'updated_at', v.updated_at)
                order by (v.status = 'planned') desc, coalesce(v.visited_at, v.planned_at, v.updated_at) desc)
            from public.lead_visits v where v.lead_id = l.id), '[]'));
end
$$;

-- Home "Campus visits": planned up to the end of today (earlier unmarked ones too), visible leads.
create or replace function public.today_visits()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    day_end timestamptz := (((now() at time zone tz)::date + 1)::timestamp) at time zone tz;
begin
    if not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return coalesce((
        select jsonb_agg(jsonb_build_object('lead_id', l.id, 'name', l.name, 'phone', l.phone, 'at', v.planned_at,
                                            'late', v.planned_at < now(), 'note', v.note) order by v.planned_at)
        from public.lead_visits v join public.leads l on l.id = v.lead_id
        where v.institution_id = inst and v.status = 'planned' and v.planned_at < day_end
          and l.deleted_at is null and l.merged_into is null
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)), '[]');
end
$$;

-- ---------------------------------------------------------------------------
-- Reminders (§2.43.6): the 9 am digest per person, and an hour before each visit
-- ---------------------------------------------------------------------------

create or replace function private.visit_reminders_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    r record;
    n integer := 0;
begin
    -- an hour before
    for r in
        update public.lead_visits v set reminded_at = now()
        from public.leads l, public.institutions i
        where l.id = v.lead_id and i.id = v.institution_id and v.status = 'planned' and v.reminded_at is null
          and v.planned_at between now() and now() + interval '1 hour'
          and l.deleted_at is null and i.status in ('trial', 'active', 'past_due', 'grace')
        returning v.id, v.institution_id, v.lead_id, v.planned_at, l.name, coalesce(l.assigned_to, v.created_by) as who, i.time_zone
    loop
        continue when r.who is null;
        perform private.notify_i18n(r.institution_id, r.who, 'visit',
            jsonb_build_object(
                'en', jsonb_build_object('title', '🏫 ' || r.name || ' visits at ' || to_char(r.planned_at at time zone r.time_zone, 'FMHH12:MI AM'), 'body', ''),
                'bn', jsonb_build_object('title', '🏫 ' || r.name || ' ' || to_char(r.planned_at at time zone r.time_zone, 'FMHH12:MI AM') || '-এ ক্যাম্পাসে আসবে', 'body', '')),
            jsonb_build_object('lead_id', r.lead_id), 'visit-1h:' || r.id, false);
        n := n + 1;
    end loop;

    -- from 9 am local: one digest per person per day
    for r in
        select v.institution_id, coalesce(l.assigned_to, v.created_by) as who, (now() at time zone i.time_zone)::date as day,
               count(*) as cnt, min(l.name) as first_name
        from public.lead_visits v
        join public.leads l on l.id = v.lead_id
        join public.institutions i on i.id = v.institution_id
        where v.status = 'planned' and l.deleted_at is null
          and i.status in ('trial', 'active', 'past_due', 'grace')
          and (now() at time zone i.time_zone)::time >= time '09:00'
          and (v.planned_at at time zone i.time_zone)::date = (now() at time zone i.time_zone)::date
          and not exists (select 1 from public.notifications nn where nn.institution_id = v.institution_id
                          and nn.user_id = coalesce(l.assigned_to, v.created_by)
                          and nn.dedupe = 'visit-day:' || (now() at time zone i.time_zone)::date)
        group by v.institution_id, coalesce(l.assigned_to, v.created_by), (now() at time zone i.time_zone)::date
    loop
        continue when r.who is null;
        perform private.notify_i18n(r.institution_id, r.who, 'visit',
            case when r.cnt = 1 then jsonb_build_object(
                'en', jsonb_build_object('title', '🏫 ' || r.first_name || ' visits today', 'body', 'See Home for the times.'),
                'bn', jsonb_build_object('title', '🏫 ' || r.first_name || ' আজ ক্যাম্পাসে আসবে', 'body', 'সময় দেখতে Home দেখুন।'))
            else jsonb_build_object(
                'en', jsonb_build_object('title', '🏫 ' || r.cnt || ' campus visits today', 'body', 'See Home for the times.'),
                'bn', jsonb_build_object('title', '🏫 আজ ' || r.cnt || 'টি ক্যাম্পাস ভিজিট', 'body', 'সময় দেখতে Home দেখুন।')) end,
            '{}', 'visit-day:' || r.day, false);
        n := n + 1;
    end loop;
    return n;
end
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('visit-reminders', '*/5 * * * *', 'select private.visit_reminders_tick()');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Access
-- ---------------------------------------------------------------------------

revoke execute on function public.plan_visit(uuid, timestamptz, text), public.finish_visit(uuid, text, text, timestamptz),
    public.cancel_visit(uuid), public.lead_visits_of(uuid), public.today_visits() from public, anon;
grant execute on function public.plan_visit(uuid, timestamptz, text), public.finish_visit(uuid, text, text, timestamptz),
    public.cancel_visit(uuid), public.lead_visits_of(uuid), public.today_visits() to authenticated;
revoke execute on function private.lead_visits_after(), private.visit_lead(uuid), private.visits_on(uuid),
    private.visit_reminders_tick() from public, anon, authenticated;
