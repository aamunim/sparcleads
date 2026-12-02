-- 2-F: hand over (Give to) with tasks (§2.16). Everyone may give a lead they can see to an active
-- member; with tasks, a note or "urgent" it becomes a tracked hand over: the receiver sees it,
-- says "Got it", ticks the tasks, and the giver is told. Reminders for due tasks run every minute.
-- Decisions D94–D98.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.lead_handovers (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    batch_id uuid not null,
    lead_id uuid not null references public.leads (id) on delete cascade,
    from_user uuid references auth.users (id) on delete set null,
    to_user uuid not null references auth.users (id) on delete cascade,
    note text check (note is null or length(note) <= 500),
    urgent boolean not null default false,
    status text not null default 'open' check (status in ('open', 'done', 'cancelled')),
    cancel_reason text check (cancel_reason in ('cancelled', 'handed_on', 'reassigned', 'deactivated')),
    cancelled_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    seen_at timestamptz,
    acknowledged_at timestamptz,
    done_at timestamptz,
    cancelled_at timestamptz
);
create index lead_handovers_to_idx on public.lead_handovers (institution_id, to_user, status, created_at desc);
create index lead_handovers_from_idx on public.lead_handovers (institution_id, from_user, status, created_at desc);
create index lead_handovers_lead_idx on public.lead_handovers (lead_id, created_at desc);

create table public.lead_handover_tasks (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    handover_id uuid not null references public.lead_handovers (id) on delete cascade,
    position integer not null check (position between 1 and 10),
    title text not null check (length(title) between 1 and 200),
    due_at timestamptz,
    done_at timestamptz,
    done_by uuid references auth.users (id) on delete set null,
    reminded_at timestamptz,
    unique (institution_id, handover_id, position)
);
create index lead_handover_tasks_due_idx on public.lead_handover_tasks (due_at) where done_at is null and reminded_at is null;

-- Read access: the giver, the receiver and admins (leads.edit_all). Writes only through the functions.
alter table public.lead_handovers enable row level security;
create policy lead_handovers_select on public.lead_handovers for select to authenticated
    using (institution_id = (select public.current_institution_id())
           and (from_user = (select auth.uid()) or to_user = (select auth.uid()) or (select public.has_permission('leads.edit_all'))));
alter table public.lead_handover_tasks enable row level security;
create policy lead_handover_tasks_select on public.lead_handover_tasks for select to authenticated
    using (institution_id = (select public.current_institution_id())
           and exists (select 1 from public.lead_handovers h where h.id = handover_id));
revoke all on public.lead_handovers, public.lead_handover_tasks from anon, authenticated;
grant select on public.lead_handovers, public.lead_handover_tasks to authenticated;

-- ---------------------------------------------------------------------------
-- Quick task chips (§2.16.5)
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('handover_tasks',
     '{"type": "object", "additionalProperties": false, "properties": {
        "templates": {"type": "array", "maxItems": 20, "items": {"type": "string", "minLength": 1, "maxLength": 200}}}}',
     '{"templates": ["আজ কল করবে", "ফি-এর তথ্য WhatsApp-এ পাঠাবে", "ক্যাম্পাস ভিজিট বুক করবে", "কাগজ সংগ্রহ করবে"]}',
     'Quick task chips in the hand-over sheet (§2.16).', 'settings.manage');

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

-- Does another member have a permission (same rule as has_permission, for p_user)?
create or replace function private.user_has_permission(p_institution_id uuid, p_user uuid, p_perm text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((
        select r.permissions && private.permission_and_wider(p_perm) or '*' = any (r.permissions)
        from public.memberships m
        join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
        where m.institution_id = p_institution_id and m.user_id = p_user and m.status = 'active'), false)
$$;

-- Could p_user see a lead with these courses once it is theirs? (course access, §2.16 review)
create or replace function private.user_sees_courses(p_institution_id uuid, p_user uuid, p_course_ids uuid[])
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((
        select case when jsonb_typeof(m.scope -> 'course_ids') <> 'array' or m.scope -> 'course_ids' is null then true
                    when cardinality(coalesce(p_course_ids, '{}')) = 0 then private.user_has_permission(p_institution_id, p_user, 'settings.manage')
                    else p_course_ids && array(select jsonb_array_elements_text(m.scope -> 'course_ids'))::uuid[] end
        from public.memberships m where m.institution_id = p_institution_id and m.user_id = p_user and m.status = 'active'), false)
$$;

create or replace function private.person_name(p_user uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((select nullif(btrim(full_name), '') from public.profiles where id = p_user),
                    (select split_part(email, '@', 1) from auth.users where id = p_user), '?')
$$;

create or replace function private.handover_when(p_institution_id uuid, p_at timestamptz)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select to_char(p_at at time zone coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka'),
                   'FMDD Mon, FMHH12:MI AM')
$$;

-- ---------------------------------------------------------------------------
-- The people picker (§2.16.1)
-- ---------------------------------------------------------------------------

create or replace function public.handover_people()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return coalesce((
        select jsonb_agg(jsonb_build_object(
                   'user_id', m.user_id,
                   'name', private.person_name(m.user_id),
                   'whatsapp', p.whatsapp_number,
                   'role_key', m.role_key,
                   'is_me', m.user_id = auth.uid(),
                   'open_leads', (select count(*) from public.leads l join public.pipeline_stages s on s.id = l.stage_id
                                  where l.institution_id = inst and l.assigned_to = m.user_id and l.deleted_at is null
                                    and l.merged_into is null and s.kind = 'open'),
                   'course_ids', case when jsonb_typeof(m.scope -> 'course_ids') = 'array' then m.scope -> 'course_ids' end)
               order by lower(private.person_name(m.user_id)))
        from public.memberships m left join public.profiles p on p.id = m.user_id
        where m.institution_id = inst and m.status = 'active'), '[]');
end
$$;

-- ---------------------------------------------------------------------------
-- hand_over_leads (§2.16.2)
-- ---------------------------------------------------------------------------

create or replace function public.hand_over_leads(
    p_lead_ids uuid[], p_to uuid, p_note text default null, p_tasks jsonb default '[]', p_urgent boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    me uuid := auth.uid();
    note text := left(nullif(btrim(coalesce(p_note, '')), ''), 500);
    tasks jsonb := '[]';
    t jsonb;
    t_title text;
    t_due timestamptz;
    extras boolean;
    batch uuid := gen_random_uuid();
    l public.leads;
    lid uuid;
    hid uuid;
    done_ids uuid[] := '{}';
    ho_ids uuid[] := '{}';
    skipped jsonb := '[]';
    giver text := private.person_name(auth.uid());
    to_name text := private.person_name(p_to);
    n_tasks integer;
    lines text := '';
    first_lead public.leads;
    texts jsonb;
begin
    if not public.is_active_member() or not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if not coalesce((private.assignment_policy(inst) ->> 'enabled')::boolean, true) then
        raise exception 'Lead assignment is turned off in Settings.' using errcode = '42501';
    end if;
    if p_to is null or not exists (select 1 from public.memberships m where m.institution_id = inst and m.user_id = p_to
                                   and m.status = 'active') then
        raise exception 'You cannot give leads to this person.' using errcode = '42501';
    end if;
    if cardinality(coalesce(p_lead_ids, '{}')) = 0 then
        raise exception 'Choose at least one lead.' using errcode = '22023';
    end if;
    if cardinality(p_lead_ids) > 500 then
        raise exception 'At most 500 leads at a time.' using errcode = '22023';
    end if;
    -- tidy the tasks: trimmed titles, empty ones dropped, order kept, at most 10, due times ahead
    if jsonb_typeof(coalesce(p_tasks, '[]')) <> 'array' then
        raise exception 'Tasks must be a list.' using errcode = '22023';
    end if;
    for t in select value from jsonb_array_elements(coalesce(p_tasks, '[]')) loop
        t_title := left(btrim(coalesce(case when jsonb_typeof(t) = 'string' then t #>> '{}' else t ->> 'title' end, '')), 200);
        continue when t_title = '';
        t_due := case when jsonb_typeof(t) = 'object' then nullif(t ->> 'due_at', '')::timestamptz end;
        if t_due is not null and t_due < now() - interval '1 minute' then
            raise exception 'Pick a time later than now.' using errcode = '22023';
        end if;
        tasks := tasks || jsonb_build_array(jsonb_build_object('title', t_title, 'due_at', t_due));
    end loop;
    n_tasks := jsonb_array_length(tasks);
    if n_tasks > 10 then
        raise exception 'At most 10 tasks.' using errcode = '22023';
    end if;
    extras := n_tasks > 0 or note is not null or coalesce(p_urgent, false);

    perform set_config('app.handover', 'on', true);
    perform set_config('app.lead_reassign_bypass', 'on', true);
    perform set_config('app.handover_note', coalesce(note, ''), true);
    perform set_config('app.handover_quiet', case when extras then 'on' else 'off' end, true);
    foreach lid in array (select array_agg(distinct x) from unnest(p_lead_ids) x) loop
        select * into l from public.leads where id = lid and institution_id = inst for update;
        if l.id is null or l.deleted_at is not null or l.merged_into is not null
           or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
            skipped := skipped || jsonb_build_array(jsonb_build_object('lead_id', lid, 'reason', 'not_found'));
            continue;
        end if;
        if l.assigned_to = p_to then
            skipped := skipped || jsonb_build_array(jsonb_build_object('lead_id', lid, 'name', l.name, 'reason', 'already_theirs'));
            continue;
        end if;
        if not private.user_sees_courses(inst, p_to, l.course_ids) then
            skipped := skipped || jsonb_build_array(jsonb_build_object('lead_id', lid, 'name', l.name, 'reason', 'courses',
                'message', to_name || ' cannot see leads of these courses.'));
            continue;
        end if;
        update public.lead_handovers set status = 'cancelled', cancel_reason = 'handed_on', cancelled_at = now(), cancelled_by = me
        where lead_id = lid and status = 'open';
        update public.leads set assigned_to = p_to, assignment_method = 'manual' where id = lid;
        done_ids := done_ids || lid;
        if first_lead.id is null then
            first_lead := l;
        end if;
        if extras then
            insert into public.lead_handovers (institution_id, batch_id, lead_id, from_user, to_user, note, urgent)
            values (inst, batch, lid, me, p_to, note, coalesce(p_urgent, false))
            returning id into hid;
            insert into public.lead_handover_tasks (institution_id, handover_id, position, title, due_at)
            select inst, hid, o.n, o.v ->> 'title', (o.v ->> 'due_at')::timestamptz
            from jsonb_array_elements(tasks) with ordinality o(v, n);
            insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
            values (inst, lid, me, 'handover_created', jsonb_build_object('handover_id', hid, 'to', p_to, 'tasks', n_tasks,
                'urgent', coalesce(p_urgent, false), 'titles', (select coalesce(jsonb_agg(v ->> 'title'), '[]') from jsonb_array_elements(tasks) v)));
            ho_ids := ho_ids || hid;
        end if;
    end loop;
    perform set_config('app.handover_quiet', 'off', true);
    perform set_config('app.handover_note', '', true);
    perform set_config('app.lead_reassign_bypass', 'off', true);
    perform set_config('app.handover', 'off', true);

    -- one notice to the receiver for the whole call (the plain "gave you a lead" one is sent by the timeline trigger)
    if extras and cardinality(done_ids) > 0 and p_to is distinct from me then
        select coalesce(string_agg(E'\n• ' || (v ->> 'title') || coalesce(' (' || private.handover_when(inst, (v ->> 'due_at')::timestamptz) || ')', ''),
                                   '' order by n), '')
        into lines from jsonb_array_elements(tasks) with ordinality o(v, n) where n <= 3;
        if n_tasks > 3 then
            lines := lines || E'\n+' || (n_tasks - 3);
        end if;
        if cardinality(done_ids) = 1 then
            texts := jsonb_build_object(
                'en', jsonb_build_object('title', case when p_urgent then '🚨 ' else '👥 ' end || giver || ' gave you a lead'
                                                  || case when n_tasks > 0 then ' · ' || n_tasks || case when n_tasks = 1 then ' task' else ' tasks' end else '' end,
                                         'body', first_lead.name || coalesce(' · ' || first_lead.phone, '') || lines || coalesce(E'\n' || note, '')),
                'bn', jsonb_build_object('title', case when p_urgent then '🚨 ' else '👥 ' end || giver || ' আপনাকে একটি লিড দিয়েছেন'
                                                  || case when n_tasks > 0 then ' · ' || n_tasks || 'টি কাজ' else '' end,
                                         'body', first_lead.name || coalesce(' · ' || first_lead.phone, '') || lines || coalesce(E'\n' || note, '')));
            perform private.notify_i18n(inst, p_to, 'assigned', texts,
                jsonb_build_object('lead_id', done_ids[1], 'handover_id', ho_ids[1]), 'ho:' || ho_ids[1], coalesce(p_urgent, false));
        else
            texts := jsonb_build_object(
                'en', jsonb_build_object('title', case when p_urgent then '🚨 ' else '👥 ' end || giver || ' gave you ' || cardinality(done_ids) || ' leads'
                                                  || case when n_tasks > 0 then ' · ' || n_tasks || case when n_tasks = 1 then ' task' else ' tasks' end || ' each' else '' end,
                                         'body', 'Tap to see them.' || coalesce(E'\n' || note, '')),
                'bn', jsonb_build_object('title', case when p_urgent then '🚨 ' else '👥 ' end || giver || ' আপনাকে ' || cardinality(done_ids) || 'টি লিড দিয়েছেন'
                                                  || case when n_tasks > 0 then ' · প্রতিটিতে ' || n_tasks || 'টি কাজ' else '' end,
                                         'body', 'দেখতে চাপুন।' || coalesce(E'\n' || note, '')));
            perform private.notify_i18n(inst, p_to, 'assigned', texts,
                jsonb_build_object('lead_ids', to_jsonb(done_ids), 'handover_ids', to_jsonb(ho_ids)), 'ho-batch:' || batch, coalesce(p_urgent, false));
        end if;
    end if;
    return jsonb_build_object('done', cardinality(done_ids), 'done_ids', to_jsonb(done_ids), 'skipped', skipped,
                              'handover_ids', to_jsonb(ho_ids), 'batch_id', case when extras then batch end);
end
$$;

-- ---------------------------------------------------------------------------
-- Receiver and giver actions (§2.16.5)
-- ---------------------------------------------------------------------------

-- The hand over, if the current person may see it (giver, receiver or admin).
create or replace function private.handover_get(p_id uuid, p_lock boolean default false)
returns public.lead_handovers
language plpgsql
security definer
set search_path = ''
as $$
declare
    h public.lead_handovers;
begin
    if not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if p_lock then
        select * into h from public.lead_handovers where id = p_id and institution_id = public.current_institution_id() for update;
    else
        select * into h from public.lead_handovers where id = p_id and institution_id = public.current_institution_id();
    end if;
    if h.id is null or not (h.from_user = auth.uid() or h.to_user = auth.uid() or public.has_permission('leads.edit_all')) then
        raise exception 'It may have been removed, or it is not yours to see.' using errcode = 'P0002';
    end if;
    return h;
end
$$;

create or replace function public.handover_seen(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    h public.lead_handovers := private.handover_get(p_id, true);
begin
    if h.to_user = auth.uid() and h.seen_at is null then
        update public.lead_handovers set seen_at = now() where id = h.id;
    end if;
end
$$;

create or replace function public.handover_ack(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    h public.lead_handovers := private.handover_get(p_id, true);
    n integer;
    lead_name text;
    who text := private.person_name(auth.uid());
begin
    if h.to_user is distinct from auth.uid() then
        raise exception 'This hand over is not for you.' using errcode = '42501';
    end if;
    if h.status = 'cancelled' then
        raise exception 'This hand over was cancelled.' using errcode = '55000';
    end if;
    if h.acknowledged_at is null then
        select count(*) into n from public.lead_handover_tasks where handover_id = h.id;
        update public.lead_handovers
        set acknowledged_at = now(), seen_at = coalesce(seen_at, now()),
            status = case when n = 0 then 'done' else status end,
            done_at = case when n = 0 then now() else done_at end
        where id = h.id;
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (h.institution_id, h.lead_id, auth.uid(), 'handover_ack', jsonb_build_object('handover_id', h.id));
        select name into lead_name from public.leads where id = h.lead_id;
        if h.from_user is not null and h.from_user <> auth.uid() then
            perform private.notify_i18n(h.institution_id, h.from_user, 'handover',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '✅ ' || who || ' got it', 'body', lead_name || case when n > 0 then ' · ' || n || case when n = 1 then ' task' else ' tasks' end else '' end),
                    'bn', jsonb_build_object('title', '✅ ' || who || ' বুঝেছেন', 'body', lead_name || case when n > 0 then ' · ' || n || 'টি কাজ' else '' end)),
                jsonb_build_object('lead_id', h.lead_id, 'handover_id', h.id), 'ho-ack:' || h.id, false);
        end if;
    end if;
    return (select jsonb_build_object('status', status, 'acknowledged_at', acknowledged_at) from public.lead_handovers where id = h.id);
end
$$;

create or replace function public.handover_task_toggle(p_task_id uuid, p_done boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    tk public.lead_handover_tasks;
    h public.lead_handovers;
    n_done integer;
    n_all integer;
    new_status text;
    who text := private.person_name(auth.uid());
    lead_name text;
begin
    select * into tk from public.lead_handover_tasks where id = p_task_id and institution_id = public.current_institution_id();
    if tk.id is null then
        raise exception 'It may have been removed, or it is not yours to see.' using errcode = 'P0002';
    end if;
    h := private.handover_get(tk.handover_id, true);
    if h.to_user is distinct from auth.uid() and not public.has_permission('leads.edit_all') then
        raise exception 'Only the person it was given to can tick these tasks.' using errcode = '42501';
    end if;
    if h.status = 'cancelled' then
        raise exception 'This hand over was cancelled.' using errcode = '55000';
    end if;
    if coalesce(p_done, false) and tk.done_at is null then
        update public.lead_handover_tasks set done_at = now(), done_by = auth.uid() where id = tk.id;
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (h.institution_id, h.lead_id, auth.uid(), 'handover_task_done', jsonb_build_object('handover_id', h.id, 'title', tk.title));
    elsif not coalesce(p_done, false) and tk.done_at is not null then
        update public.lead_handover_tasks set done_at = null, done_by = null where id = tk.id;
    end if;
    select count(*) filter (where done_at is not null), count(*) into n_done, n_all
    from public.lead_handover_tasks where handover_id = h.id;
    new_status := case when n_done = n_all then 'done' else 'open' end;
    if new_status <> h.status then
        update public.lead_handovers
        set status = new_status, done_at = case when new_status = 'done' then now() end,
            seen_at = coalesce(seen_at, case when to_user = auth.uid() then now() end)
        where id = h.id;
        if new_status = 'done' and h.from_user is not null and h.from_user <> auth.uid() then
            select name into lead_name from public.leads where id = h.lead_id;
            perform private.notify_i18n(h.institution_id, h.from_user, 'handover',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '🎉 ' || who || ' finished all ' || n_all || case when n_all = 1 then ' task' else ' tasks' end, 'body', lead_name),
                    'bn', jsonb_build_object('title', '🎉 ' || who || ' সব ' || n_all || 'টি কাজ শেষ করেছেন', 'body', lead_name)),
                jsonb_build_object('lead_id', h.lead_id, 'handover_id', h.id), 'ho-done:' || h.id, false);
        end if;
    end if;
    return jsonb_build_object('done', n_done, 'total', n_all, 'status', new_status);
end
$$;

create or replace function public.handover_cancel(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    h public.lead_handovers := private.handover_get(p_id, true);
    who text := private.person_name(auth.uid());
    lead_name text;
begin
    if h.from_user is distinct from auth.uid() and not public.has_permission('leads.edit_all') then
        raise exception 'Only the person who gave it, or an admin, can cancel it.' using errcode = '42501';
    end if;
    if h.status <> 'open' then
        raise exception 'It is not open any more.' using errcode = '55000';
    end if;
    update public.lead_handovers set status = 'cancelled', cancel_reason = 'cancelled', cancelled_at = now(), cancelled_by = auth.uid()
    where id = h.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (h.institution_id, h.lead_id, auth.uid(), 'handover_cancelled', jsonb_build_object('handover_id', h.id));
    if h.to_user <> auth.uid() then
        select name into lead_name from public.leads where id = h.lead_id;
        perform private.notify_i18n(h.institution_id, h.to_user, 'handover',
            jsonb_build_object(
                'en', jsonb_build_object('title', '✖ ' || who || ' cancelled the tasks', 'body', lead_name),
                'bn', jsonb_build_object('title', '✖ ' || who || ' কাজগুলো বাতিল করেছেন', 'body', lead_name)),
            jsonb_build_object('lead_id', h.lead_id, 'handover_id', h.id), 'ho-cancel:' || h.id, false);
    end if;
end
$$;

-- One row of a list, or the whole big screen.
create or replace function private.handover_json(h public.lead_handovers, p_full boolean)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'id', h.id, 'batch_id', h.batch_id, 'lead_id', h.lead_id,
        'lead_name', l.name, 'lead_phone', l.phone, 'lead_whatsapp', coalesce(l.whatsapp_number, l.phone),
        'lead_open', l.deleted_at is null and l.merged_into is null,
        'from_user', h.from_user, 'from_name', case when h.from_user is not null then private.person_name(h.from_user) end,
        'to_user', h.to_user, 'to_name', private.person_name(h.to_user),
        'note', h.note, 'urgent', h.urgent, 'status', h.status, 'cancel_reason', h.cancel_reason,
        'created_at', h.created_at, 'seen_at', h.seen_at, 'acknowledged_at', h.acknowledged_at,
        'done_at', h.done_at, 'cancelled_at', h.cancelled_at,
        'tasks_total', (select count(*) from public.lead_handover_tasks t where t.handover_id = h.id),
        'tasks_done', (select count(*) from public.lead_handover_tasks t where t.handover_id = h.id and t.done_at is not null),
        'tasks_late', (select count(*) from public.lead_handover_tasks t where t.handover_id = h.id and t.done_at is null and t.due_at < now()),
        'next_title', (select t.title from public.lead_handover_tasks t where t.handover_id = h.id and t.done_at is null order by t.position limit 1),
        'next_due', (select t.due_at from public.lead_handover_tasks t where t.handover_id = h.id and t.done_at is null order by t.position limit 1),
        'is_receiver', h.to_user = auth.uid(),
        'is_giver', h.from_user = auth.uid(),
        'can_tick', h.status <> 'cancelled' and (h.to_user = auth.uid() or public.has_permission('leads.edit_all')),
        'can_cancel', h.status = 'open' and (h.from_user = auth.uid() or public.has_permission('leads.edit_all')))
        || case when p_full then jsonb_build_object('tasks', coalesce((
               select jsonb_agg(jsonb_build_object('id', t.id, 'position', t.position, 'title', t.title, 'due_at', t.due_at,
                                                   'done_at', t.done_at) order by t.position)
               from public.lead_handover_tasks t where t.handover_id = h.id), '[]')) else '{}' end
    from public.leads l where l.id = h.lead_id
$$;

create or replace function public.handover_detail(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    return private.handover_json(private.handover_get(p_id), true);
end
$$;

-- Lists: role to_me / by_me / any (the lead page), status open / done / all (§2.16.4).
create or replace function public.my_handovers(p_role text default 'to_me', p_status text default 'open', p_lead uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    me uuid := auth.uid();
begin
    if not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if p_role not in ('to_me', 'by_me', 'any') or p_status not in ('open', 'done', 'all') then
        raise exception 'Unknown filter.' using errcode = '22023';
    end if;
    return coalesce((
        select jsonb_agg(private.handover_json(h, false) order by h.urgent and h.status = 'open' desc, h.created_at desc)
        from (select * from public.lead_handovers h
              where h.institution_id = inst
                and (p_lead is null or h.lead_id = p_lead)
                and case p_role when 'to_me' then h.to_user = me
                                when 'by_me' then h.from_user = me
                                else (h.to_user = me or h.from_user = me or public.has_permission('leads.edit_all')) end
                and case p_status when 'open' then h.status = 'open'
                                  when 'done' then h.status = 'done'
                                  else true end
                and exists (select 1 from public.leads l where l.id = h.lead_id and l.deleted_at is null)
              order by h.created_at desc limit 200) h), '[]');
end
$$;

-- ---------------------------------------------------------------------------
-- Reminders for due tasks: one push per person, batch, task title and due time (§2.16.5)
-- ---------------------------------------------------------------------------

create or replace function private.handover_reminders_tick()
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
        with due as (
            update public.lead_handover_tasks t set reminded_at = now()
            from public.lead_handovers h, public.leads l, public.institutions i
            where h.id = t.handover_id and l.id = h.lead_id and i.id = h.institution_id
              and t.done_at is null and t.reminded_at is null
              and t.due_at <= now() and t.due_at > now() - interval '1 day'
              and h.status = 'open' and l.deleted_at is null and l.merged_into is null
              and i.status in ('trial', 'active', 'past_due', 'grace')
            returning t.institution_id, h.batch_id, h.to_user, t.title, t.due_at, h.urgent, h.id as handover_id, l.name
        )
        select institution_id, batch_id, to_user, title, due_at, bool_or(urgent) as urgent,
               array_agg(handover_id order by name) as ids, array_agg(name order by name) as names
        from due group by institution_id, batch_id, to_user, title, due_at
    loop
        if cardinality(r.ids) = 1 then
            perform private.notify_i18n(r.institution_id, r.to_user, 'handover',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '⏰ ' || r.title, 'body', r.names[1] || ' · due ' || private.handover_when(r.institution_id, r.due_at)),
                    'bn', jsonb_build_object('title', '⏰ ' || r.title, 'body', r.names[1] || ' · সময় ' || private.handover_when(r.institution_id, r.due_at))),
                jsonb_build_object('handover_id', r.ids[1]), 'ho-rem:' || r.ids[1] || ':' || md5(r.title || r.due_at::text), r.urgent);
        else
            perform private.notify_i18n(r.institution_id, r.to_user, 'handover',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '⏰ ' || cardinality(r.ids) || ' leads: ' || r.title,
                                             'body', 'Due ' || private.handover_when(r.institution_id, r.due_at) || ' · ' || r.names[1]
                                                     || ' and ' || (cardinality(r.ids) - 1) || ' others'),
                    'bn', jsonb_build_object('title', '⏰ ' || cardinality(r.ids) || 'টি লিড: ' || r.title,
                                             'body', 'সময় ' || private.handover_when(r.institution_id, r.due_at) || ' · ' || r.names[1]
                                                     || ' ও আরও ' || (cardinality(r.ids) - 1) || 'টি')),
                jsonb_build_object('handover_ids', to_jsonb(r.ids)), 'ho-rem:' || r.batch_id || ':' || md5(r.title || r.due_at::text), r.urgent);
        end if;
        n := n + 1;
    end loop;
    return n;
end
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('handover-reminders', '* * * * *', 'select private.handover_reminders_tick()');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- The lead given to someone else another way, or the receiver switched off
-- ---------------------------------------------------------------------------

create or replace function private.handovers_on_reassign()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    nid uuid;
    v_dedupe text;
begin
    if current_setting('app.handover', true) = 'on' then
        return new;
    end if;
    update public.lead_handovers set status = 'cancelled', cancel_reason = 'reassigned', cancelled_at = now(), cancelled_by = auth.uid()
    where lead_id = new.id and status = 'open' and to_user is not distinct from old.assigned_to;
    if found and old.assigned_to is not null then
        -- told once per change: later leads in the same transaction add to the first notice
        v_dedupe := 'ho-reassigned:' || txid_current() || ':' || old.assigned_to;
        nid := private.notify_i18n(new.institution_id, old.assigned_to, 'handover',
            jsonb_build_object(
                'en', jsonb_build_object('title', '↪ A lead with your tasks was given to someone else', 'body', new.name),
                'bn', jsonb_build_object('title', '↪ আপনার কাজের একটি লিড অন্য কাউকে দেওয়া হয়েছে', 'body', new.name)),
            jsonb_build_object('lead_id', new.id), v_dedupe, false);
        if nid is null then
            update public.notifications set body = left(body || ', ' || new.name, 400), data = '{"open": "handovers"}'
            where institution_id = new.institution_id and user_id = old.assigned_to and dedupe = v_dedupe;
        end if;
    end if;
    return new;
end
$$;
create trigger leads_7_handovers_on_reassign after update of assigned_to on public.leads
    for each row when (old.assigned_to is distinct from new.assigned_to)
    execute function private.handovers_on_reassign();

create or replace function private.handovers_on_deactivate()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    g record;
    who text := private.person_name(new.user_id);
begin
    for g in
        with c as (
            update public.lead_handovers set status = 'cancelled', cancel_reason = 'deactivated', cancelled_at = now(), cancelled_by = auth.uid()
            where institution_id = new.institution_id and to_user = new.user_id and status = 'open'
            returning from_user)
        select from_user, count(*) as n from c where from_user is not null and from_user <> new.user_id group by from_user
    loop
        perform private.notify_i18n(new.institution_id, g.from_user, 'handover',
            jsonb_build_object(
                'en', jsonb_build_object('title', '✖ ' || who || ' was deactivated; their tasks were cancelled', 'body', g.n || ' hand over(s)'),
                'bn', jsonb_build_object('title', '✖ ' || who || '-কে বন্ধ করা হয়েছে; তাঁর কাজগুলো বাতিল হয়েছে', 'body', g.n || 'টি হ্যান্ড ওভার')),
            '{"open": "handovers"}', 'ho-deact:' || txid_current() || ':' || new.user_id, false);
    end loop;
    return new;
end
$$;
create trigger memberships_handovers_on_deactivate after update of status on public.memberships
    for each row when (new.status = 'deactivated' and old.status is distinct from 'deactivated')
    execute function private.handovers_on_deactivate();

-- The timeline line of a hand over keeps its note, and the hand over sends its own notice.
create or replace function private.leads_log_activity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    who uuid := auth.uid();
    changed jsonb := '{}';
    k text;
begin
    if tg_op = 'INSERT' then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.id, who, 'created',
            jsonb_build_object('source_id', new.source_id, 'stage_id', new.stage_id, 'assigned_to', new.assigned_to,
                               'method', new.assignment_method));
        if new.assigned_to is not null and new.assigned_to is distinct from who then
            perform private.notify_i18n(new.institution_id, new.assigned_to, 'auto_assigned',
                jsonb_build_object('en', jsonb_build_object('title', '👥 A new lead for you', 'body', new.name || coalesce(' · ' || new.phone, '')),
                                   'bn', jsonb_build_object('title', '👥 আপনার জন্য নতুন লিড', 'body', new.name || coalesce(' · ' || new.phone, ''))),
                jsonb_build_object('lead_id', new.id), 'assigned:' || new.id, false);
        end if;
        return new;
    end if;
    if new.stage_id is distinct from old.stage_id then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.id, who, 'stage', jsonb_build_object('from', old.stage_id, 'to', new.stage_id));
    end if;
    if new.rating is distinct from old.rating then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.id, who, 'rating', jsonb_build_object('from', old.rating, 'to', new.rating));
    end if;
    if new.assigned_to is distinct from old.assigned_to then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.id, who, 'assigned', jsonb_build_object('from', old.assigned_to, 'to', new.assigned_to)
            || coalesce(jsonb_build_object('note', nullif(current_setting('app.handover_note', true), '')), '{}'));
        -- a hand over with tasks, a note or "urgent" sends its own notice (§2.16.2)
        if new.assigned_to is not null and new.assigned_to is distinct from who
           and coalesce(current_setting('app.handover_quiet', true), '') <> 'on' then
            perform private.notify_i18n(new.institution_id, new.assigned_to, 'assigned',
                jsonb_build_object('en', jsonb_build_object('title', '👥 ' || coalesce((select full_name from public.profiles where id = who), 'Someone')
                                       || ' gave you a lead', 'body', new.name || coalesce(' · ' || new.phone, '')),
                                   'bn', jsonb_build_object('title', '👥 ' || coalesce((select full_name from public.profiles where id = who), 'একজন')
                                       || ' আপনাকে একটি লিড দিয়েছেন', 'body', new.name || coalesce(' · ' || new.phone, ''))),
                jsonb_build_object('lead_id', new.id), 'assigned:' || new.id || ':' || new.version, false);
        end if;
    end if;
    if new.deleted_at is distinct from old.deleted_at then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.id, who, case when new.deleted_at is null then 'restored' else 'deleted' end, '{}');
    end if;
    foreach k in array array['name', 'phone', 'alt_phone', 'extra_phones', 'whatsapp_number', 'whatsapp_username', 'email', 'area',
                             'workplace', 'guardian_name', 'guardian_phone', 'guardian_relation', 'source_id', 'campaign_id',
                             'lead_type_id', 'referred_by', 'preferred_language', 'custom'] loop
        if to_jsonb(new) -> k is distinct from to_jsonb(old) -> k then
            changed := changed || jsonb_build_object(k, jsonb_build_object('from', to_jsonb(old) -> k, 'to', to_jsonb(new) -> k));
        end if;
    end loop;
    if changed <> '{}' then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.id, who, 'fields', changed);
    end if;
    return new;
end
$$;

-- ---------------------------------------------------------------------------
-- Access
-- ---------------------------------------------------------------------------

revoke execute on function public.handover_people(), public.hand_over_leads(uuid[], uuid, text, jsonb, boolean),
    public.handover_seen(uuid), public.handover_ack(uuid), public.handover_task_toggle(uuid, boolean),
    public.handover_cancel(uuid), public.handover_detail(uuid), public.my_handovers(text, text, uuid) from public, anon;
grant execute on function public.handover_people(), public.hand_over_leads(uuid[], uuid, text, jsonb, boolean),
    public.handover_seen(uuid), public.handover_ack(uuid), public.handover_task_toggle(uuid, boolean),
    public.handover_cancel(uuid), public.handover_detail(uuid), public.my_handovers(text, text, uuid) to authenticated;
revoke execute on function private.user_has_permission(uuid, uuid, text), private.user_sees_courses(uuid, uuid, uuid[]),
    private.person_name(uuid), private.handover_when(uuid, timestamptz), private.handover_get(uuid, boolean),
    private.handover_json(public.lead_handovers, boolean), private.handover_reminders_tick(),
    private.handovers_on_reassign(), private.handovers_on_deactivate() from public, anon, authenticated;
