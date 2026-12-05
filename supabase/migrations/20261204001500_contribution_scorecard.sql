-- 4-C: Admission contribution (§4.3) and the weekly scorecard (§4.4). D167–D169.
-- Shares are worked out from the recorded work on the lead until an admin sets them by hand; the AI
-- split of the AI spec can later write 'ai' rows into admission_shares in place of the worked-out ones.

create table public.admission_shares (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    user_id uuid not null references auth.users (id),
    share numeric(6, 4) not null check (share > 0 and share <= 1),
    reason text check (length(reason) <= 300),
    method text not null default 'manual' check (method in ('manual', 'ai')),
    set_by uuid references auth.users (id),
    set_at timestamptz not null default now(),
    unique (institution_id, lead_id, user_id)
);
create index admission_shares_inst_idx on public.admission_shares (institution_id, user_id);
create index admission_shares_lead_idx on public.admission_shares (lead_id);

-- Admins and people who see every lead (§4.3).
create or replace function public.can_see_contribution()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(public.is_active_member() and (public.has_permission('settings.manage')
        or public.has_permission('leads.view_all') or public.has_permission('reports.view_all')), false)
$$;

-- The work each person did on a lead up to its admission (and the day after, for the paperwork).
-- Points: a call 1, a call that talked 3, talk 1 a minute (10 at most a call), a note 2, a stage
-- move 2, a campus visit done 10, pressing Admitted 20.
create or replace function private.contrib_work(p_lead uuid)
returns table (user_id uuid, points numeric, calls integer, talked integer, talk_min integer, notes integer,
               moves integer, visits integer, pressed boolean)
language sql
stable
security definer
set search_path = ''
as $$
    with l as (
        select id, institution_id, coalesce(admitted_at, now()) + interval '1 day' as until, admitted_by from public.leads where id = p_lead
    ), c as (
        select k.user_id, count(*)::int as calls, count(*) filter (where k.outcome = 'connected')::int as talked,
            coalesce(sum(least(k.duration_sec, 600)) filter (where k.outcome = 'connected'), 0)::int / 60 as talk_min
        from public.call_logs k, l
        where k.lead_id = l.id and k.deleted_at is null and k.outcome <> 'message' and k.called_at < l.until and k.user_id is not null
        group by k.user_id
    ), a as (
        select x.user_id,
            count(*) filter (where x.action in ('note', 'note_added'))::int as notes,
            count(*) filter (where x.action = 'stage')::int as moves,
            count(*) filter (where x.action = 'visit_done')::int as visits
        from public.lead_activity x, l
        where x.lead_id = l.id and x.created_at < l.until and x.user_id is not null
        group by x.user_id
    ), u as (
        select c.user_id from c union select a.user_id from a union select admitted_by from l where admitted_by is not null
    )
    select u.user_id,
        (coalesce(c.calls, 0) + 2 * coalesce(c.talked, 0) + coalesce(c.talk_min, 0) + 2 * coalesce(a.notes, 0)
            + 2 * coalesce(a.moves, 0) + 10 * coalesce(a.visits, 0)
            + case when u.user_id = (select admitted_by from l) then 20 else 0 end)::numeric,
        coalesce(c.calls, 0), coalesce(c.talked, 0), coalesce(c.talk_min, 0), coalesce(a.notes, 0), coalesce(a.moves, 0),
        coalesce(a.visits, 0), u.user_id = (select admitted_by from l)
    from u left join c using (user_id) left join a using (user_id)
$$;

-- The shares of one admission: by hand (or AI) when stored, else worked out from the work.
create or replace function private.contrib_shares(p_lead uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    total numeric;
begin
    if exists (select 1 from public.admission_shares where lead_id = p_lead) then
        return (select jsonb_build_object('method', min(s.method), 'shares', jsonb_agg(jsonb_build_object('user_id', s.user_id,
                'name', coalesce(p.full_name, '—'), 'share', s.share, 'reason', s.reason) order by s.share desc))
            from public.admission_shares s left join public.profiles p on p.id = s.user_id where s.lead_id = p_lead);
    end if;
    select sum(points) into total from private.contrib_work(p_lead);
    if coalesce(total, 0) = 0 then
        return jsonb_build_object('method', 'none', 'shares', '[]'::jsonb);
    end if;
    return (select jsonb_build_object('method', 'auto', 'shares', jsonb_agg(jsonb_build_object('user_id', w.user_id,
            'name', coalesce(p.full_name, '—'), 'share', round(w.points / total, 4),
            'reason', concat_ws(' · ',
                case when w.calls > 0 then w.calls || ' calls' end,
                case when w.talked > 0 then w.talked || ' talked' end,
                case when w.talk_min > 0 then w.talk_min || ' min' end,
                case when w.notes > 0 then w.notes || ' notes' end,
                case when w.moves > 0 then w.moves || ' stage moves' end,
                case when w.visits > 0 then w.visits || ' visits' end,
                case when w.pressed then 'pressed Admitted' end)) order by w.points desc))
        from private.contrib_work(p_lead) w left join public.profiles p on p.id = w.user_id where w.points > 0);
end
$$;

-- Admitted, not cancelled leads of the period, with their shares.
create or replace function private.contrib_rows(p_institution_id uuid, p_from date, p_to date, p_course uuid)
returns table (lead_id uuid, name text, student_ref text, course text, course_bn text, source text, source_bn text,
               admitted_at timestamptz, method text, shares jsonb)
language sql
stable
security definer
set search_path = ''
as $$
    select l.id, l.name, l.student_ref, c.name, c.name_bn, s.name, s.name_bn, l.admitted_at,
        x ->> 'method', x -> 'shares'
    from public.leads l
    left join public.courses c on c.id = l.admitted_course_id
    left join public.lead_sources s on s.id = l.source_id
    cross join lateral (select private.contrib_shares(l.id) as x) z
    where l.institution_id = p_institution_id and l.admitted_at is not null and l.cancelled_at is null and l.deleted_at is null
      and l.admitted_at >= p_from::timestamp at time zone private.inst_tz(p_institution_id)
      and l.admitted_at < (p_to + 1)::timestamp at time zone private.inst_tz(p_institution_id)
      and (p_course is null or l.admitted_course_id = p_course)
$$;

create or replace function private.contrib_check(p_from date, p_to date)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.can_see_contribution() then
        raise exception 'Only admins and people who see every lead can see admission contribution.' using errcode = '42501';
    end if;
    if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 3660 then
        raise exception 'Choose dates up to ten years apart.' using errcode = '22023';
    end if;
    return public.current_institution_id();
end
$$;

-- Index (§4.3 1): numbers, each person's worth, and leaders by source and course.
create or replace function public.contrib_summary(p_from date, p_to date, p_course uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.contrib_check(p_from, p_to);
begin
    return (
        with r as (select * from private.contrib_rows(inst, p_from, p_to, p_course)),
        s as (select r.lead_id, r.source, r.source_bn, r.course, r.course_bn, (e ->> 'user_id')::uuid as user_id, e ->> 'name' as name,
                (e ->> 'share')::numeric as share
              from r cross join lateral jsonb_array_elements(r.shares) e)
        select jsonb_build_object(
            'admissions', (select count(*) from r),
            'worked_out', (select count(*) from r where method = 'auto'),
            'by_hand', (select count(*) from r where method in ('manual', 'ai')),
            'waiting', (select count(*) from r where method = 'none'),
            'people', coalesce((select jsonb_agg(jsonb_build_object('user_id', user_id, 'name', name, 'worth', round(w, 2),
                    'took_part', n) order by w desc)
                from (select user_id, min(name) as name, sum(share) as w, count(*) as n from s group by user_id) g), '[]'),
            'by_source', coalesce((select jsonb_agg(jsonb_build_object('name', coalesce(source, 'No source'), 'name_bn', source_bn,
                    'count', n, 'leader', leader) order by n desc)
                from (select source, min(source_bn) as source_bn, count(*) as n,
                        (select s2.name from s s2 where s2.source is not distinct from r2.source
                         group by s2.name order by sum(s2.share) desc limit 1) as leader
                      from r r2 group by source) g), '[]'),
            'by_course', coalesce((select jsonb_agg(jsonb_build_object('name', coalesce(course, '—'), 'name_bn', course_bn,
                    'count', n, 'leader', leader) order by n desc)
                from (select course, min(course_bn) as course_bn, count(*) as n,
                        (select s2.name from s s2 where s2.course is not distinct from r2.course
                         group by s2.name order by sum(s2.share) desc limit 1) as leader
                      from r r2 group by course) g), '[]'))
    );
end
$$;

-- "Every student" list (§4.3 1), newest first, 500 at most.
create or replace function public.contrib_students(p_from date, p_to date, p_course uuid default null, p_search text default null,
    p_user uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.contrib_check(p_from, p_to);
    q text := nullif(btrim(coalesce(p_search, '')), '');
begin
    return coalesce((
        select jsonb_agg(jsonb_build_object('lead_id', lead_id, 'name', name, 'student_ref', student_ref, 'course', course,
                'course_bn', course_bn, 'admitted_at', admitted_at, 'method', method, 'shares', shares) order by admitted_at desc)
        from (select * from private.contrib_rows(inst, p_from, p_to, p_course) r
              where (q is null or r.name ilike '%' || q || '%' or r.student_ref ilike '%' || q || '%')
                and (p_user is null or exists (select 1 from jsonb_array_elements(r.shares) e where e ->> 'user_id' = p_user::text))
              order by admitted_at desc limit 500) x), '[]');
end
$$;

-- One student (§4.3 2): shares with reasons and each person's numbers, then who did what, when.
create or replace function public.contrib_student(p_lead uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.contrib_check(current_date, current_date);
    l public.leads;
begin
    select * into l from public.leads where id = p_lead and institution_id = inst and admitted_at is not null;
    if not found then
        raise exception 'This student was not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object(
        'lead_id', l.id, 'name', l.name, 'student_ref', l.student_ref, 'admitted_at', l.admitted_at,
        'course', (select name from public.courses where id = l.admitted_course_id),
        'can_set', public.has_permission('settings.manage'),
        'shares', private.contrib_shares(l.id),
        'work', coalesce((select jsonb_agg(jsonb_build_object('user_id', w.user_id, 'name', coalesce(p.full_name, '—'),
                'points', w.points, 'calls', w.calls, 'talked', w.talked, 'talk_min', w.talk_min, 'notes', w.notes,
                'moves', w.moves, 'visits', w.visits, 'pressed', w.pressed) order by w.points desc)
            from private.contrib_work(l.id) w left join public.profiles p on p.id = w.user_id), '[]'),
        'timeline', coalesce((select jsonb_agg(t order by (t ->> 'at') desc) from (
            select jsonb_build_object('at', k.called_at, 'kind', 'call', 'who', coalesce(p.full_name, '—'), 'outcome', k.outcome,
                'sec', k.duration_sec, 'channel', k.channel) as t
            from public.call_logs k left join public.profiles p on p.id = k.user_id
            where k.lead_id = l.id and k.deleted_at is null
            union all
            select jsonb_build_object('at', a.created_at, 'kind', a.action, 'who', coalesce(p.full_name, '—'))
            from public.lead_activity a left join public.profiles p on p.id = a.user_id
            where a.lead_id = l.id and a.action in ('note', 'note_added', 'stage', 'visit_done', 'admitted', 'created')
            order by 1 desc limit 100) z), '[]'));
end
$$;

-- One person (§4.3 3).
create or replace function public.contrib_person(p_user uuid, p_from date, p_to date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.contrib_check(p_from, p_to);
    tz text := private.inst_tz(inst);
begin
    return (
        with r as (
            select r.lead_id, r.name, r.student_ref, r.admitted_at, r.method, (e ->> 'share')::numeric as share,
                (select count(*) from jsonb_array_elements(r.shares)) as people,
                (select count(*) from jsonb_array_elements(r.shares) e2 where (e2 ->> 'share')::numeric > (e ->> 'share')::numeric) + 1 as place
            from private.contrib_rows(inst, p_from, p_to, null) r
            cross join lateral jsonb_array_elements(r.shares) e
            where e ->> 'user_id' = p_user::text
        )
        select jsonb_build_object(
            'user_id', p_user,
            'name', (select full_name from public.profiles where id = p_user),
            'worth', coalesce(round((select sum(share) from r), 2), 0),
            'took_part', (select count(*) from r),
            'biggest', (select count(*) from r where place = 1),
            'avg_share', coalesce(round((select avg(share) from r), 4), 0),
            'months', coalesce((select jsonb_agg(jsonb_build_object('month', m, 'worth', round(w, 2)) order by m)
                from (select to_char(admitted_at at time zone tz, 'YYYY-MM') as m, sum(share) as w from r group by 1) g), '[]'),
            'rows', coalesce((select jsonb_agg(jsonb_build_object('lead_id', lead_id, 'name', name, 'student_ref', student_ref,
                'admitted_at', admitted_at, 'share', share, 'place', place, 'people', people) order by admitted_at desc)
                from (select * from r order by admitted_at desc limit 500) x), '[]'))
    );
end
$$;

-- Set by hand (admins): shares in whole percent that add up to 100. Null or [] goes back to worked out.
create or replace function public.contrib_set_manual(p_lead uuid, p_shares jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    e jsonb;
    total integer := 0;
begin
    if inst is null or not public.is_active_member() or not public.has_permission('settings.manage') then
        raise exception 'Only admins can set the shares by hand.' using errcode = '42501';
    end if;
    if not public.institution_writable() then
        raise exception 'This institution is read-only now.' using errcode = '42501';
    end if;
    if not exists (select 1 from public.leads where id = p_lead and institution_id = inst and admitted_at is not null) then
        raise exception 'This student was not found.' using errcode = 'P0002';
    end if;
    if p_shares is not null and jsonb_typeof(p_shares) <> 'array' then
        raise exception 'Give the shares as a list.' using errcode = '22023';
    end if;
    for e in select * from jsonb_array_elements(coalesce(p_shares, '[]')) loop
        if coalesce((e ->> 'percent')::int, 0) not between 1 and 100 then
            raise exception 'Each share is 1 to 100 percent.' using errcode = '22023';
        end if;
        if not exists (select 1 from public.memberships m where m.institution_id = inst and m.user_id = (e ->> 'user_id')::uuid) then
            raise exception 'Shares go only to people of this institution.' using errcode = '22023';
        end if;
        total := total + (e ->> 'percent')::int;
    end loop;
    if jsonb_array_length(coalesce(p_shares, '[]')) > 0 and total <> 100 then
        raise exception 'The shares must add up to 100%%.' using errcode = '22023';
    end if;
    delete from public.admission_shares where lead_id = p_lead;
    insert into public.admission_shares (institution_id, lead_id, user_id, share, reason, method, set_by)
    select inst, p_lead, (x ->> 'user_id')::uuid, (x ->> 'percent')::numeric / 100, nullif(btrim(x ->> 'reason'), ''), 'manual', auth.uid()
    from jsonb_array_elements(coalesce(p_shares, '[]')) x;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, p_lead, auth.uid(), 'shares_set', jsonb_build_object('shares', coalesce(p_shares, '[]')));
    return private.contrib_shares(p_lead);
end
$$;

-- ---------------------------------------------------------------- weekly scorecard (§4.4)

-- The Saturday that starts the week of a day.
create or replace function private.week_start(p_day date)
returns date
language sql
immutable
set search_path = ''
as $$
    select p_day - ((extract(dow from p_day)::int + 1) % 7)
$$;

-- One person's week: leads received, calls, connected, admissions, money taken on their leads,
-- minutes to the first call on new leads (by anyone), and follow-ups missed / due.
create or replace function private.score_week(p_institution_id uuid, p_user uuid, p_week date)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    with t as (
        select p_week::timestamp at time zone private.inst_tz(p_institution_id) as t0,
               (p_week + 7)::timestamp at time zone private.inst_tz(p_institution_id) as t1
    ), nl as (
        select l.id, l.created_at from public.leads l, t
        where l.institution_id = p_institution_id and l.assigned_to = p_user and l.created_at >= t.t0 and l.created_at < t.t1
          and l.deleted_at is null and l.merged_into is null
    ), c as (
        select k.* from public.call_logs k, t
        where k.institution_id = p_institution_id and k.user_id = p_user and k.called_at >= t.t0 and k.called_at < t.t1
          and k.deleted_at is null and k.channel = 'phone' and k.outcome <> 'message'
    ), f as (
        select x.* from public.follow_ups x, t
        where x.institution_id = p_institution_id and x.created_by = p_user and x.due_at >= t.t0 and x.due_at < t.t1
          and x.due_at < now() and x.status <> 'rescheduled'
    )
    select jsonb_build_object(
        'leads', (select count(*) from nl),
        'calls', (select count(*) from c),
        'connected', (select count(*) from c where outcome = 'connected'),
        'admitted', (select count(*) from public.leads l, t where l.institution_id = p_institution_id and l.assigned_to = p_user
            and l.admitted_at >= t.t0 and l.admitted_at < t.t1 and l.cancelled_at is null and l.deleted_at is null),
        'taken', coalesce((select sum(case when p.kind = 'refund' then -p.amount else p.amount end)
            from public.fee_payments p join public.leads l on l.id = p.lead_id, t
            where p.institution_id = p_institution_id and l.assigned_to = p_user and p.voided_at is null
              and p.paid_at >= t.t0 and p.paid_at < t.t1), 0),
        'first_call_min', (select round(avg(extract(epoch from fc - created_at) / 60))::int from (
            select nl.created_at, (select min(k.called_at) from public.call_logs k where k.lead_id = nl.id and k.deleted_at is null
                and k.outcome <> 'message' and k.direction = 'outgoing') as fc from nl) z where fc is not null),
        'fu_due', (select count(*) from f),
        'fu_missed', (select count(*) from f where status in ('pending', 'cancelled')))
$$;

-- Who the viewer may see in the scorecard: oneself; admins and view_all everyone; a Team Lead their team.
create or replace function private.scorecard_people(p_institution_id uuid, p_viewer uuid)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
    select m.user_id from public.memberships m
    where m.institution_id = p_institution_id and m.status = 'active'
      and (m.user_id = p_viewer
           or private.user_has_permission(p_institution_id, p_viewer, 'settings.manage')
           or private.user_has_permission(p_institution_id, p_viewer, 'leads.view_all')
           or (private.user_has_permission(p_institution_id, p_viewer, 'leads.view_team') and m.team_lead_id = p_viewer))
$$;

create or replace function private.scorecard_for(p_institution_id uuid, p_viewer uuid, p_week date)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    with p as (
        select u as user_id, private.score_week(p_institution_id, u, p_week) as now,
            private.score_week(p_institution_id, u, p_week - 7) as before
        from private.scorecard_people(p_institution_id, p_viewer) u
    ), keep as (
        -- people with nothing in both weeks are left out
        select * from p where (now ->> 'leads')::int + (now ->> 'calls')::int + (now ->> 'admitted')::int + (now ->> 'taken')::numeric
            + (before ->> 'leads')::int + (before ->> 'calls')::int + (before ->> 'admitted')::int + (before ->> 'taken')::numeric <> 0
    )
    select jsonb_build_object(
        'week', p_week, 'week_end', p_week + 6,
        'people', coalesce((select jsonb_agg(jsonb_build_object('user_id', k.user_id, 'name', coalesce(pr.full_name, '—'),
            'now', k.now, 'before', k.before) order by (k.now ->> 'admitted')::int desc, (k.now ->> 'calls')::int desc)
            from keep k left join public.profiles pr on pr.id = k.user_id), '[]'),
        'total', jsonb_build_object(
            'now', jsonb_build_object('leads', coalesce((select sum((now ->> 'leads')::int) from keep), 0),
                'calls', coalesce((select sum((now ->> 'calls')::int) from keep), 0),
                'connected', coalesce((select sum((now ->> 'connected')::int) from keep), 0),
                'admitted', coalesce((select sum((now ->> 'admitted')::int) from keep), 0),
                'taken', coalesce((select sum((now ->> 'taken')::numeric) from keep), 0)),
            'before', jsonb_build_object('leads', coalesce((select sum((before ->> 'leads')::int) from keep), 0),
                'calls', coalesce((select sum((before ->> 'calls')::int) from keep), 0),
                'connected', coalesce((select sum((before ->> 'connected')::int) from keep), 0),
                'admitted', coalesce((select sum((before ->> 'admitted')::int) from keep), 0),
                'taken', coalesce((select sum((before ->> 'taken')::numeric) from keep), 0))))
$$;

-- The scorecard for a week (any day in it; null = last week).
create or replace function public.scorecard(p_day date default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    today date;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    today := (now() at time zone private.inst_tz(inst))::date;
    return private.scorecard_for(inst, auth.uid(), private.week_start(coalesce(p_day, today - 7)))
        || jsonb_build_object('this_week', private.week_start(today));
end
$$;

-- Cron "weekly-scorecard" (hourly at :05): on Saturday at 9 in the institution's time, admins and
-- Team Leads get last week's numbers for the people they see, once a week (Settings → Reports "weekly").
create or replace function private.scorecard_tick()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    i record;
    who uuid;
    s jsonb;
    n jsonb;
    b jsonb;
    wk date;
begin
    for i in select x.id, private.inst_tz(x.id) as tz from public.institutions x where x.status in ('trial', 'active', 'past_due', 'grace') loop
        continue when coalesce((private.setting(i.id, 'reports') ->> 'weekly')::boolean, true) is not true;
        continue when extract(dow from now() at time zone i.tz) <> 6 or extract(hour from now() at time zone i.tz) <> 9;
        wk := private.week_start((now() at time zone i.tz)::date - 7);
        for who in select m.user_id from public.memberships m where m.institution_id = i.id and m.status = 'active'
                and (private.user_has_permission(i.id, m.user_id, 'settings.manage')
                     or private.user_has_permission(i.id, m.user_id, 'leads.view_team')) loop
            s := private.scorecard_for(i.id, who, wk);
            continue when jsonb_array_length(s -> 'people') = 0;
            n := s -> 'total' -> 'now';
            b := s -> 'total' -> 'before';
            perform private.notify_i18n(i.id, who, 'scorecard',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '🏁 Last week''s scorecard',
                        'body', 'Admissions ' || (n ->> 'admitted') || ' (' || to_char((n ->> 'admitted')::int - (b ->> 'admitted')::int, 'S9999') || ')'
                            || ' · taken ৳' || (n ->> 'taken') || ' · calls ' || (n ->> 'calls') || ' · new leads ' || (n ->> 'leads')),
                    'bn', jsonb_build_object('title', '🏁 গত সপ্তাহের স্কোরকার্ড',
                        'body', 'ভর্তি ' || (n ->> 'admitted') || ' (' || to_char((n ->> 'admitted')::int - (b ->> 'admitted')::int, 'S9999') || ')'
                            || ' · জমা ৳' || (n ->> 'taken') || ' · কল ' || (n ->> 'calls') || ' · নতুন লিড ' || (n ->> 'leads'))),
                jsonb_build_object('route', '/scorecard', 'week', wk),
                'scorecard:' || wk);
        end loop;
    end loop;
end
$$;

do $$
begin
    if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
        create extension if not exists pg_cron;
        perform cron.schedule('weekly-scorecard', '5 * * * *', 'select private.scorecard_tick()');
    end if;
end
$$;

alter table public.admission_shares enable row level security;
create policy admission_shares_select on public.admission_shares for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.can_see_contribution()));
revoke all on public.admission_shares from anon, authenticated;
grant select on public.admission_shares to authenticated;

revoke all on function public.can_see_contribution() from public, anon;
revoke all on function public.contrib_summary(date, date, uuid) from public, anon;
revoke all on function public.contrib_students(date, date, uuid, text, uuid) from public, anon;
revoke all on function public.contrib_student(uuid) from public, anon;
revoke all on function public.contrib_person(uuid, date, date) from public, anon;
revoke all on function public.contrib_set_manual(uuid, jsonb) from public, anon;
revoke all on function public.scorecard(date) from public, anon;
grant execute on function public.can_see_contribution() to authenticated;
grant execute on function public.contrib_summary(date, date, uuid) to authenticated;
grant execute on function public.contrib_students(date, date, uuid, text, uuid) to authenticated;
grant execute on function public.contrib_student(uuid) to authenticated;
grant execute on function public.contrib_person(uuid, date, date) to authenticated;
grant execute on function public.contrib_set_manual(uuid, jsonb) to authenticated;
grant execute on function public.scorecard(date) to authenticated;
