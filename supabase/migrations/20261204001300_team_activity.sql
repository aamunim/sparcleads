-- 4-A: Team activity (§4.1): app time counted on the phone, the team list, "Moved to Not Now",
-- leads added and the person page. D162–D164.

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('activity',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"},
        "team_leads": {"type": "boolean"},
        "idle_minutes": {"enum": [5, 10, 15, 30]},
        "alert_minutes": {"enum": [30, 60, 120]},
        "keep_days": {"enum": [30, 90, 180]}}}',
     '{"enabled": true, "team_leads": true, "idle_minutes": 10, "alert_minutes": 60, "keep_days": 90}',
     'Team activity: counting app time and who sees it (§4.1).', 'settings.manage');

create or replace function private.activity_cfg(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(private.setting(p_institution_id, 'activity'), '{}')
$$;

-- Whether the caller may see this person's activity: themselves; admins (settings.manage) and leads.view_all;
-- Team Leads (leads.view_team) their team while "Team Leads see their team" is on.
create or replace function public.can_see_activity(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(p_user = auth.uid()
        or public.has_permission('settings.manage')
        or public.has_permission('leads.view_all')
        or (public.has_permission('leads.view_team')
            and coalesce((private.activity_cfg(public.current_institution_id()) ->> 'team_leads')::boolean, true)
            and private.in_my_team(public.current_institution_id(), p_user)), false)
$$;

-- Whether the caller sees anyone but themselves (the Team activity screen).
create or replace function private.sees_team()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.has_permission('settings.manage') or public.has_permission('leads.view_all')
        or (public.has_permission('leads.view_team')
            and coalesce((private.activity_cfg(public.current_institution_id()) ->> 'team_leads')::boolean, true))
$$;

-- ---------------------------------------------------------------------------
-- App sessions (§4.1 4.2)
-- ---------------------------------------------------------------------------

create table public.app_sessions (
    -- made on the phone, so a resent report updates the same row
    id uuid primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    device_key text check (length(device_key) <= 200),
    device_label text check (length(device_label) <= 120),
    app_version text check (length(app_version) <= 40),
    started_at timestamptz not null,
    last_seen_at timestamptz not null,
    active_sec integer not null default 0 check (active_sec >= 0),
    ended boolean not null default false
);
create index app_sessions_user_idx on public.app_sessions (institution_id, user_id, started_at desc);

alter table public.app_sessions enable row level security;
create policy app_sessions_select on public.app_sessions for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and public.can_see_activity(user_id));
revoke all on public.app_sessions from anon, authenticated;
grant select on public.app_sessions to authenticated;

-- The phone reports a session at its start, every 5 minutes and at its stop.
create or replace function public.report_app_time(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    uid uuid := auth.uid();
    cfg jsonb;
    v_id uuid := (p ->> 'id')::uuid;
    v_start timestamptz := (p ->> 'started_at')::timestamptz;
    v_seen timestamptz := least((p ->> 'last_seen_at')::timestamptz, now() + interval '5 minutes');
    v_active integer;
begin
    if inst is null or uid is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    cfg := private.activity_cfg(inst);
    if not coalesce((cfg ->> 'enabled')::boolean, true) then
        return jsonb_build_object('counted', false, 'idle_minutes', coalesce((cfg ->> 'idle_minutes')::int, 10));
    end if;
    if v_id is null or v_start is null or v_seen is null or v_seen < v_start or v_start < now() - interval '7 days' then
        raise exception 'Check the session times.' using errcode = '22023';
    end if;
    v_active := least(greatest(coalesce((p ->> 'active_sec')::int, 0), 0), (extract(epoch from v_seen - v_start))::int + 60);
    insert into public.app_sessions (id, institution_id, user_id, device_key, device_label, app_version, started_at, last_seen_at,
        active_sec, ended)
    values (v_id, inst, uid, left(p ->> 'device_key', 200), left(p ->> 'device_label', 120), left(p ->> 'app_version', 40),
        v_start, v_seen, v_active, coalesce((p ->> 'ended')::boolean, false))
    on conflict (id) do update set last_seen_at = greatest(app_sessions.last_seen_at, excluded.last_seen_at),
        active_sec = greatest(app_sessions.active_sec, excluded.active_sec), ended = app_sessions.ended or excluded.ended,
        app_version = coalesce(excluded.app_version, app_sessions.app_version)
    where app_sessions.user_id = uid and app_sessions.institution_id = inst;
    delete from public.app_sessions
    where institution_id = inst and user_id = uid
      and started_at < now() - make_interval(days => coalesce((cfg ->> 'keep_days')::int, 90));
    return jsonb_build_object('counted', true, 'idle_minutes', coalesce((cfg ->> 'idle_minutes')::int, 10));
end
$$;

-- ---------------------------------------------------------------------------
-- Period helpers: Dhaka (the institution's) days
-- ---------------------------------------------------------------------------

create or replace function private.inst_tz(p_institution_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka')
$$;

create or replace function private.check_period(p_from date, p_to date)
returns void
language plpgsql
immutable
set search_path = ''
as $$
begin
    if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 366 then
        raise exception 'Choose dates up to a year apart.' using errcode = '22023';
    end if;
end
$$;

-- One person's numbers for [t0, t1).
create or replace function private.person_numbers(p_institution_id uuid, p_user uuid, t0 timestamptz, t1 timestamptz)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    with c as (
        select * from public.call_logs
        where institution_id = p_institution_id and user_id = p_user and called_at >= t0 and called_at < t1 and deleted_at is null
    ), a as (
        select * from public.lead_activity
        where institution_id = p_institution_id and user_id = p_user and created_at >= t0 and created_at < t1
    ), s as (
        select * from public.app_sessions
        where institution_id = p_institution_id and user_id = p_user and started_at >= t0 and started_at < t1
    )
    select jsonb_build_object(
        'app_sec', coalesce((select sum(active_sec) from s), 0),
        'sessions', (select count(*) from s),
        'calls', (select count(*) from c where channel = 'phone' and outcome <> 'message'),
        'connected', (select count(*) from c where channel = 'phone' and outcome = 'connected'),
        'talk_sec', coalesce((select sum(duration_sec) from c where channel = 'phone' and outcome = 'connected'), 0),
        'wa_calls', (select count(*) from c where channel = 'whatsapp' and outcome <> 'message'),
        'wa_connected', (select count(*) from c where channel = 'whatsapp' and outcome = 'connected'),
        'wa_messages', (select count(*) from c where outcome = 'message'),
        'actions', (select count(*) from a),
        'admitted', (select count(*) from a where action = 'admitted'),
        'not_now', (select count(*) from public.lead_stage_history h join public.pipeline_stages st on st.id = h.to_stage_id
            where h.institution_id = p_institution_id and h.changed_by = p_user and h.changed_at >= t0 and h.changed_at < t1
              and st.kind = 'lost'),
        'leads_added', (select count(*) from public.leads l where l.institution_id = p_institution_id and l.created_by = p_user
            and l.created_at >= t0 and l.created_at < t1 and l.deleted_at is null),
        'leads_imported', (select count(*) from public.leads l where l.institution_id = p_institution_id and l.created_by = p_user
            and l.created_at >= t0 and l.created_at < t1 and l.deleted_at is null and l.import_batch_id is not null),
        'first_at', (select min(x) from (select min(created_at) x from a union all select min(called_at) from c) z),
        'last_at', (select max(x) from (select max(created_at) x from a union all select max(called_at) from c) z))
$$;

-- Minutes with no work now, in office hours of a working day; null outside them.
create or replace function private.idle_now(p_institution_id uuid, p_user uuid)
returns integer
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    tz text := private.inst_tz(p_institution_id);
    cal jsonb := coalesce(private.setting(p_institution_id, 'office_calendar'), '{}');
    local_now timestamp := now() at time zone tz;
    opens timestamptz;
    closes timestamptz;
    last_work timestamptz;
begin
    if not private.is_working_day(p_institution_id, local_now::date) then
        return null;
    end if;
    opens := (local_now::date + coalesce(cal ->> 'opens', '09:00')::time) at time zone tz;
    closes := (local_now::date + coalesce(cal ->> 'closes', '18:00')::time) at time zone tz;
    if now() < opens or now() >= closes then
        return null;
    end if;
    select greatest(
        (select max(created_at) from public.lead_activity where institution_id = p_institution_id and user_id = p_user and created_at >= opens),
        (select max(called_at) from public.call_logs where institution_id = p_institution_id and user_id = p_user and called_at >= opens))
    into last_work;
    return (extract(epoch from now() - greatest(coalesce(last_work, opens), opens)) / 60)::int;
end
$$;

-- ---------------------------------------------------------------------------
-- The Team activity screen (§4.1 4.3)
-- ---------------------------------------------------------------------------

create or replace function public.team_activity(p_from date, p_to date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text;
    cfg jsonb;
    t0 timestamptz;
    t1 timestamptz;
    today boolean;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if not private.sees_team() then
        raise exception 'Only admins and Team Leads can see team activity. (Settings → Team activity)' using errcode = '42501';
    end if;
    perform private.check_period(p_from, p_to);
    tz := private.inst_tz(inst);
    cfg := private.activity_cfg(inst);
    t0 := p_from::timestamp at time zone tz;
    t1 := (p_to + 1)::timestamp at time zone tz;
    today := p_from = p_to and p_from = (now() at time zone tz)::date;
    return jsonb_build_object(
        'counting', coalesce((cfg ->> 'enabled')::boolean, true),
        'alert_minutes', coalesce((cfg ->> 'alert_minutes')::int, 60),
        'people', coalesce((
            select jsonb_agg(x.row order by x.name)
            from (
                select coalesce(pr.full_name, '—') as name,
                    jsonb_build_object('user_id', m.user_id, 'name', coalesce(pr.full_name, '—'), 'role', r.name_en, 'role_bn', r.name_bn,
                        'last_seen', (select max(last_seen_at) from public.app_sessions z where z.institution_id = inst and z.user_id = m.user_id),
                        'online', exists (select 1 from public.app_sessions z where z.institution_id = inst and z.user_id = m.user_id
                                          and z.last_seen_at > now() - interval '6 minutes' and not z.ended),
                        'idle_minutes', case when today then private.idle_now(inst, m.user_id) end)
                        || private.person_numbers(inst, m.user_id, t0, t1) as row
                from public.memberships m
                left join public.profiles pr on pr.id = m.user_id
                left join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
                where m.institution_id = inst and m.status = 'active' and public.can_see_activity(m.user_id)
            ) x), '[]'));
end
$$;

-- "Moved to Not Now" (§4.1 4.4): moves into a Not Now stage by people and on leads the caller may see.
create or replace function public.team_lost(p_from date, p_to date, p_limit integer default 300)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text;
    t0 timestamptz;
    t1 timestamptz;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    perform private.check_period(p_from, p_to);
    tz := private.inst_tz(inst);
    t0 := p_from::timestamp at time zone tz;
    t1 := (p_to + 1)::timestamp at time zone tz;
    return (
        with moves as (
            select h.id, h.changed_by, h.changed_at, h.note, l.id as lead_id, l.name as lead, ls.kind <> 'lost' as reopened,
                rs.name as reason, rs.name_bn as reason_bn
            from public.lead_stage_history h
            join public.pipeline_stages st on st.id = h.to_stage_id and st.kind = 'lost'
            join public.leads l on l.id = h.lead_id
            join public.pipeline_stages ls on ls.id = l.stage_id
            left join public.lost_reasons rs on rs.id = l.lost_reason_id
            where h.institution_id = inst and h.changed_at >= t0 and h.changed_at < t1 and h.changed_by is not null
              and public.can_see_activity(h.changed_by)
              and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
        )
        select jsonb_build_object('total', (select count(*) from moves),
            'shown', least((select count(*) from moves), greatest(coalesce(p_limit, 300), 1)),
            'rows', coalesce((select jsonb_agg(jsonb_build_object('user_id', x.changed_by, 'name', coalesce(pr.full_name, '—'),
                    'lead_id', x.lead_id, 'lead', x.lead, 'at', x.changed_at, 'note', x.note, 'reason', x.reason, 'reason_bn', x.reason_bn,
                    'reopened', x.reopened) order by x.changed_at desc)
                from (select * from moves order by changed_at desc limit greatest(coalesce(p_limit, 300), 1)) x
                left join public.profiles pr on pr.id = x.changed_by), '[]'))
    );
end
$$;

-- Leads added (§4.1 4.5) per person the caller may see; deleted leads are not counted.
create or replace function public.leads_added(p_from date, p_to date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    perform private.check_period(p_from, p_to);
    tz := private.inst_tz(inst);
    return coalesce((
        select jsonb_agg(jsonb_build_object('user_id', g.created_by, 'name', coalesce(pr.full_name, '—'), 'total', g.total,
                'imported', g.imported) order by g.total desc)
        from (select l.created_by, count(*) as total, count(*) filter (where l.import_batch_id is not null) as imported
              from public.leads l
              where l.institution_id = inst and l.deleted_at is null and l.created_by is not null
                and l.created_at >= p_from::timestamp at time zone tz and l.created_at < (p_to + 1)::timestamp at time zone tz
                and public.can_see_activity(l.created_by)
              group by l.created_by) g
        left join public.profiles pr on pr.id = g.created_by), '[]');
end
$$;

-- ---------------------------------------------------------------------------
-- The person page (§4.1 4.6)
-- ---------------------------------------------------------------------------

create or replace function public.user_activity_detail(p_user uuid, p_from date, p_to date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text;
    t0 timestamptz;
    t1 timestamptz;
    days integer;
    single boolean;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if not public.can_see_activity(p_user)
       or not exists (select 1 from public.memberships where institution_id = inst and user_id = p_user) then
        raise exception 'Only admins and Team Leads can see team activity. (Settings → Team activity)' using errcode = '42501';
    end if;
    perform private.check_period(p_from, p_to);
    tz := private.inst_tz(inst);
    t0 := p_from::timestamp at time zone tz;
    t1 := (p_to + 1)::timestamp at time zone tz;
    days := p_to - p_from + 1;
    single := p_from = p_to;
    return (
        with c as (
            select * from public.call_logs
            where institution_id = inst and user_id = p_user and called_at >= t0 and called_at < t1 and deleted_at is null
        ), ph as (select * from c where channel = 'phone' and outcome <> 'message'),
        wa as (select * from c where channel = 'whatsapp'),
        a as (
            select * from public.lead_activity where institution_id = inst and user_id = p_user and created_at >= t0 and created_at < t1
        ), f as (
            select * from public.follow_ups
            where institution_id = inst and created_by = p_user and due_at >= t0 and due_at < t1 and status <> 'rescheduled'
        ), work as (
            select created_at as at from a union all select called_at from c
        )
        select jsonb_build_object(
            'user_id', p_user,
            'name', (select full_name from public.profiles where id = p_user),
            'role', (select r.name_en from public.memberships m join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
                     where m.institution_id = inst and m.user_id = p_user),
            'role_bn', (select r.name_bn from public.memberships m join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
                        where m.institution_id = inst and m.user_id = p_user),
            'last_seen', (select max(last_seen_at) from public.app_sessions where institution_id = inst and user_id = p_user),
            'now', private.person_numbers(inst, p_user, t0, t1),
            'before', private.person_numbers(inst, p_user, t0 - make_interval(days => days), t0),
            'hours', coalesce((select jsonb_agg(jsonb_build_object('hour', hr,
                    'calls', (select count(*) from c where extract(hour from called_at at time zone tz) = hr),
                    'changes', (select count(*) from a where extract(hour from created_at at time zone tz) = hr),
                    'app_min', coalesce((select sum(active_sec) / 60 from public.app_sessions s where s.institution_id = inst and s.user_id = p_user
                        and s.started_at >= t0 and s.started_at < t1 and extract(hour from s.started_at at time zone tz) = hr), 0)) order by hr)
                from generate_series(0, 23) hr), '[]'),
            -- quiet gaps: 60+ minutes with no work between 9 AM and 7 PM, for one day only
            'gaps', case when single then coalesce((
                with b as (
                    select at from work where (at at time zone tz)::time between time '09:00' and time '19:00'
                    union all select (p_from + time '09:00') at time zone tz
                    union all select least((p_from + time '19:00') at time zone tz, now())
                ), o as (select at, lead(at) over (order by at) as nx from b)
                select jsonb_agg(jsonb_build_object('from', at, 'to', nx, 'minutes', (extract(epoch from nx - at) / 60)::int) order by at)
                from o where nx is not null and nx - at >= interval '60 minutes'), '[]') end,
            'calls', jsonb_build_object(
                'outgoing', (select count(*) from ph where direction = 'outgoing'),
                'incoming', (select count(*) from ph where direction = 'incoming'),
                'missed', (select count(*) from ph where direction in ('missed', 'rejected') or outcome = 'missed'),
                'answered', (select count(*) from ph where outcome = 'connected'),
                'avg_talk', coalesce((select avg(duration_sec)::int from ph where outcome = 'connected'), 0),
                'longest', coalesce((select max(duration_sec) from ph), 0),
                'with_note', (select count(*) from ph where coalesce(btrim(notes), '') <> ''),
                'no_answer', (select count(*) from ph where outcome in ('no_answer', 'busy')),
                'short', (select count(*) from ph where outcome = 'connected' and coalesce(duration_sec, 0) < 10)),
            'whatsapp', jsonb_build_object(
                'calls', (select count(*) from wa where outcome <> 'message'),
                'answered', (select count(*) from wa where outcome = 'connected'),
                'talk_sec', coalesce((select sum(duration_sec) from wa where outcome = 'connected'), 0),
                'missed', (select count(*) from wa where outcome <> 'message' and (direction in ('missed', 'rejected') or outcome = 'missed')),
                'sent', (select count(*) from c where outcome = 'message' and direction = 'outgoing'),
                'received', (select count(*) from c where outcome = 'message' and direction = 'incoming'),
                'templates', (select count(*) from c where template_id is not null)),
            'follow_ups', jsonb_build_object(
                'due', (select count(*) from f where due_at <= now()),
                'on_time', (select count(*) from f where status = 'done' and completed_at <= due_at + interval '30 minutes'),
                'late', (select count(*) from f where status = 'done' and completed_at > due_at + interval '30 minutes'),
                'not_done', (select count(*) from f where status in ('pending', 'cancelled') and due_at <= now()),
                'avg_late_min', coalesce((select avg(extract(epoch from completed_at - due_at) / 60)::int from f
                    where status = 'done' and completed_at > due_at + interval '30 minutes'), 0),
                'overdue_now', (select count(*) from public.follow_ups x join public.leads l on l.id = x.lead_id
                    where x.institution_id = inst and x.status = 'pending' and x.due_at < now() and l.assigned_to = p_user
                      and l.deleted_at is null)),
            'leads', jsonb_build_object(
                'open_now', (select count(*) from public.leads l join public.pipeline_stages st on st.id = l.stage_id
                    where l.institution_id = inst and l.assigned_to = p_user and l.deleted_at is null and l.merged_into is null
                      and l.banked_at is null and st.kind = 'open'),
                'by_stage', coalesce((select jsonb_agg(jsonb_build_object('stage', st.name, 'stage_bn', st.name_bn, 'count', n)
                        order by st.sort_order)
                    from (select l.stage_id, count(*) n from public.leads l where l.institution_id = inst and l.assigned_to = p_user
                          and l.deleted_at is null and l.merged_into is null and l.banked_at is null group by l.stage_id) g
                    join public.pipeline_stages st on st.id = g.stage_id and st.kind = 'open'), '[]'),
                'not_now_reasons', coalesce((select jsonb_agg(jsonb_build_object('reason', coalesce(rs.name, '—'), 'reason_bn', rs.name_bn,
                        'count', n) order by n desc)
                    from (select l.lost_reason_id, count(*) n from public.leads l where l.institution_id = inst and l.lost_by = p_user
                          and l.lost_at >= t0 and l.lost_at < t1 and l.deleted_at is null group by l.lost_reason_id) g
                    left join public.lost_reasons rs on rs.id = g.lost_reason_id), '[]')),
            'days', coalesce((select jsonb_agg(jsonb_build_object('day', d::date,
                    'app_sec', coalesce((select sum(active_sec) from public.app_sessions s where s.institution_id = inst and s.user_id = p_user
                        and s.started_at >= d::timestamp at time zone tz and s.started_at < (d + interval '1 day')::timestamp at time zone tz), 0),
                    'actions', (select count(*) from public.lead_activity x where x.institution_id = inst and x.user_id = p_user
                        and x.created_at >= d::timestamp at time zone tz and x.created_at < (d + interval '1 day')::timestamp at time zone tz),
                    'calls', (select count(*) from public.call_logs x where x.institution_id = inst and x.user_id = p_user and x.deleted_at is null
                        and x.channel = 'phone' and x.outcome <> 'message'
                        and x.called_at >= d::timestamp at time zone tz and x.called_at < (d + interval '1 day')::timestamp at time zone tz),
                    'whatsapp', (select count(*) from public.call_logs x where x.institution_id = inst and x.user_id = p_user and x.deleted_at is null
                        and x.channel = 'whatsapp'
                        and x.called_at >= d::timestamp at time zone tz and x.called_at < (d + interval '1 day')::timestamp at time zone tz))
                    order by d desc)
                from generate_series(p_to - 13, p_to, interval '1 day') d), '[]'),
            'sessions', coalesce((select jsonb_agg(jsonb_build_object('device', s.device_label, 'version', s.app_version,
                    'started_at', s.started_at, 'last_seen_at', s.last_seen_at, 'active_sec', s.active_sec, 'ended', s.ended)
                    order by s.started_at desc)
                from (select * from public.app_sessions where institution_id = inst and user_id = p_user and started_at >= t0 and started_at < t1
                      order by started_at desc limit 100) s), '[]'))
    );
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.can_see_activity(uuid), public.report_app_time(jsonb), public.team_activity(date, date),
    public.team_lost(date, date, integer), public.leads_added(date, date), public.user_activity_detail(uuid, date, date)
    from public, anon;
grant execute on function public.can_see_activity(uuid), public.report_app_time(jsonb), public.team_activity(date, date),
    public.team_lost(date, date, integer), public.leads_added(date, date), public.user_activity_detail(uuid, date, date)
    to authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
