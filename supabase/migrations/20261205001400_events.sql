-- 6-D: fair / event mode (spec §6.5, decisions D203). Events with staff, courses and cost; fast
-- capture at the stall (a known number gets "Met at <event>" instead of a second lead); QR
-- self-registration at /e/<code>; assignment after the event (keep with the capturer, share among
-- the event staff at close, or leave for a manager); the event report with cost per lead and per
-- admission. The "Events and fair mode" module must be on.
-- Not built yet (D203): offline capture queue, follow-up automation recipes, the Home card,
-- morning notices, printable QR poster, comparison across events.

insert into public.permissions (key, group_key, label_en, label_bn, owner_only, platform_only) values
    ('events.manage', 'leads', 'Create, edit and close events', 'ইভেন্ট তৈরি, সম্পাদনা ও বন্ধ করা', false, false),
    ('events.capture', 'leads', 'Capture leads at events they staff', 'নিজের ইভেন্টে লিড সংগ্রহ', false, false),
    ('events.report', 'leads', 'See event reports', 'ইভেন্ট রিপোর্ট দেখা', false, false)
on conflict (key) do nothing;

update public.roles set permissions = permissions
    || array(select p from unnest(array['events.manage', 'events.capture', 'events.report']) p where not (p = any (permissions)))
where key = 'admin' or (key = 'team_leader' and is_system);
update public.roles set permissions = permissions
    || array(select p from unnest(array['events.capture']) p where not (p = any (permissions)))
where key in ('counsellor', 'caller');

create or replace function private.roles_events_default()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    add text[] := case
        when new.key = 'admin' or (new.key = 'team_leader' and new.is_system) then array['events.manage', 'events.capture', 'events.report']
        when new.key in ('counsellor', 'caller') then array['events.capture']
        else '{}'::text[] end;
begin
    new.permissions := new.permissions || array(select p from unnest(add) p where not (p = any (new.permissions)));
    return new;
end
$$;
create trigger roles_events_default before insert on public.roles
    for each row execute function private.roles_events_default();

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.events (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 80),
    start_at timestamptz not null,
    end_at timestamptz not null check (end_at >= start_at),
    venue text check (length(venue) <= 120),
    map_link text check (length(map_link) <= 500),
    source_id uuid references public.lead_sources (id) on delete set null,
    campaign_id uuid references public.campaigns (id) on delete set null,
    academic_year_id uuid references public.academic_years (id) on delete set null,
    course_ids uuid[] not null default '{}',
    capture_fields text[] not null default '{course,area,education}'
        check (capture_fields <@ array['course', 'area', 'education', 'guardian_phone', 'note', 'rating']),
    qr_enabled boolean not null default true,
    code text not null unique check (code ~ '^[A-HJ-KM-NP-Z2-9]{8}$'),
    assign_mode text not null default 'capturer' check (assign_mode in ('capturer', 'share', 'manager')),
    cost numeric(12, 2) not null default 0 check (cost >= 0),
    cost_items jsonb not null default '[]',
    status text not null default 'open' check (status in ('open', 'closed')),
    closed_at timestamptz,
    notes text check (length(notes) <= 1000),
    created_by uuid references auth.users (id) on delete set null default auth.uid(),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);
create index events_inst_idx on public.events (institution_id, start_at desc);
alter table public.events enable row level security;

create table public.event_staff (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    event_id uuid not null references public.events (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    primary key (event_id, user_id)
);
create index event_staff_user_idx on public.event_staff (institution_id, user_id);
alter table public.event_staff enable row level security;

alter table public.leads add column event_id uuid references public.events (id) on delete set null;
create index leads_event_idx on public.leads (event_id) where event_id is not null;

-- every meeting: the lead's first event and every later one
create table public.lead_events (
    id bigint generated always as identity primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    event_id uuid not null references public.events (id) on delete cascade,
    channel text not null check (channel in ('staff', 'qr')),
    is_new boolean not null,
    rating text check (rating in ('hot', 'warm', 'cold')),
    captured_by uuid references auth.users (id) on delete set null,
    captured_at timestamptz not null default now()
);
create index lead_events_event_idx on public.lead_events (event_id, captured_at desc);
create index lead_events_lead_idx on public.lead_events (lead_id);
create index lead_events_phone_guard_idx on public.lead_events (institution_id, event_id, captured_at desc);
alter table public.lead_events enable row level security;

create or replace function private.events_can(p_what text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(public.is_active_member()
        and private.module_enabled(public.current_institution_id(), 'events')
        and (public.has_permission('settings.manage') or public.has_permission('events.' || p_what)
             or (p_what in ('capture', 'report') and public.has_permission('events.manage'))), false)
$$;

-- managers see every event; capture people see the events they staff
create or replace function private.event_visible(p_event uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select private.events_can('manage') or private.events_can('report')
        or (private.events_can('capture') and exists (select 1 from public.event_staff s where s.event_id = p_event and s.user_id = auth.uid()))
$$;

create policy events_select on public.events for select to authenticated
    using (institution_id = (select public.current_institution_id()) and private.event_visible(id));
create policy event_staff_select on public.event_staff for select to authenticated
    using (institution_id = (select public.current_institution_id()) and private.event_visible(event_id));
create policy lead_events_select on public.lead_events for select to authenticated
    using (institution_id = (select public.current_institution_id()) and private.event_visible(event_id));

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

create or replace function private.event_code_new()
returns text
language plpgsql
volatile
set search_path = ''
as $$
declare
    abc constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
    b bytea;
    v text;
begin
    loop
        b := extensions.gen_random_bytes(8);
        v := '';
        for i in 0 .. 7 loop
            v := v || substr(abc, (get_byte(b, i) % 31) + 1, 1);
        end loop;
        exit when not exists (select 1 from public.events where code = v);
    end loop;
    return v;
end
$$;

-- "Live" from an hour before the start until 24 hours after the end, while not closed.
create or replace function private.event_live(e public.events)
returns boolean
language sql
stable
set search_path = ''
as $$
    select e.status = 'open' and now() between e.start_at - interval '1 hour' and e.end_at + interval '24 hours'
$$;

create or replace function private.event_source(p_institution_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    v uuid;
begin
    select id into v from public.lead_sources where institution_id = p_institution_id and key = 'education_fair';
    if v is null then
        insert into public.lead_sources (institution_id, key, name, name_bn, sort_order)
        values (p_institution_id, 'education_fair', 'Education fair', 'শিক্ষা মেলা', 75)
        on conflict do nothing returning id into v;
        v := coalesce(v, (select id from public.lead_sources where institution_id = p_institution_id and key = 'education_fair'));
    end if;
    return v;
end
$$;

-- A known number (phone, other phones) in this institution, or null.
create or replace function private.event_known_lead(p_institution_id uuid, p_phone text)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
    select id from public.leads
    where institution_id = p_institution_id and deleted_at is null and merged_into is null
      and (phone = p_phone or alt_phone = p_phone or p_phone = any (extra_phones))
    order by created_at limit 1
$$;

-- Record a meeting, making the lead when the number is new. Returns {lead_id, is_new}.
create or replace function private.event_record(e public.events, p jsonb, p_channel text, p_by uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_phone text := public.bd_mobile(p ->> 'phone');
    v_name text := left(btrim(coalesce(p ->> 'name', '')), 120);
    known uuid := private.event_known_lead(e.institution_id, v_phone);
    v_id uuid;
    v_course uuid;
    v_rating text := case when p ->> 'rating' in ('hot', 'warm', 'cold') then p ->> 'rating' end;
    v_note text;
begin
    v_course := (select c.id from public.courses c where c.institution_id = e.institution_id and c.is_active
                 and c.id::text = p ->> 'course_id' and (cardinality(e.course_ids) = 0 or c.id = any (e.course_ids)));
    v_note := nullif(concat_ws(E'\n', nullif(btrim(coalesce(p ->> 'note', '')), ''),
        case when nullif(p ->> 'education', '') is not null then 'Education: ' || (p ->> 'education') end), '');
    if known is not null then
        insert into public.lead_events (institution_id, lead_id, event_id, channel, is_new, rating, captured_by)
        values (e.institution_id, known, e.id, p_channel, false, v_rating, p_by);
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (e.institution_id, known, p_by, 'event_met_again', jsonb_build_object('event_id', e.id, 'event', e.name,
            'channel', p_channel, 'note', left(v_note, 500)));
        return jsonb_build_object('lead_id', known, 'is_new', false);
    end if;
    perform set_config('app.lead_system_write', 'on', true);
    v_id := private.lead_insert(e.institution_id, jsonb_strip_nulls(jsonb_build_object(
        'name', coalesce(nullif(v_name, ''), 'Caller ' || left(v_phone, 3) || '…' || right(v_phone, 3)),
        'phone', v_phone,
        'guardian_phone', public.bd_mobile(p ->> 'guardian_phone'),
        'area', left(nullif(btrim(coalesce(p ->> 'area', '')), ''), 120),
        'notes', left(v_note, 5000),
        'rating', v_rating,
        'source_id', coalesce(e.source_id, private.event_source(e.institution_id)),
        'campaign_id', e.campaign_id,
        'assigned_to', case when e.assign_mode = 'capturer' then p_by end,
        'assignment_method', case when e.assign_mode = 'capturer' and p_by is not null then 'system' end,
        'created_by', p_by)));
    update public.leads set event_id = e.id, academic_year_id = coalesce(e.academic_year_id, academic_year_id) where id = v_id;
    if v_course is not null then
        perform private.lead_set_courses(e.institution_id, v_id, array[v_course], false);
    end if;
    perform set_config('app.lead_system_write', 'off', true);
    insert into public.lead_events (institution_id, lead_id, event_id, channel, is_new, rating, captured_by)
    values (e.institution_id, v_id, e.id, p_channel, true, v_rating, p_by);
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (e.institution_id, v_id, p_by, 'event_captured', jsonb_build_object('event_id', e.id, 'event', e.name, 'channel', p_channel));
    return jsonb_build_object('lead_id', v_id, 'is_new', true);
end
$$;

-- ---------------------------------------------------------------------------
-- Staff RPCs
-- ---------------------------------------------------------------------------

create or replace function public.events_access()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('manage', private.events_can('manage'), 'capture', private.events_can('capture'),
        'report', private.events_can('report'))
$$;

-- p_tab: upcoming | live | past | all
create or replace function public.events_list(p_tab text default 'all')
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not (private.events_can('manage') or private.events_can('report') or private.events_can('capture')) then
        raise exception 'You cannot see events.' using errcode = '42501';
    end if;
    return (
        select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'name', e.name, 'start_at', e.start_at, 'end_at', e.end_at,
                    'venue', e.venue, 'live', private.event_live(e), 'status', e.status,
                    'state', case when e.status = 'closed' then 'closed' when now() > e.end_at then 'ended'
                                  when private.event_live(e) and now() >= e.start_at then 'live' else 'planned' end,
                    'leads', (select count(*) from public.lead_events x where x.event_id = e.id),
                    'admitted', (select count(distinct x.lead_id) from public.lead_events x join public.leads l on l.id = x.lead_id
                                 where x.event_id = e.id and l.admitted_at is not null and l.cancelled_at is null),
                    'mine', exists (select 1 from public.event_staff s where s.event_id = e.id and s.user_id = auth.uid()))
                order by case when p_tab = 'past' then null else e.start_at end, e.start_at desc), '[]')
        from public.events e
        where e.institution_id = inst and private.event_visible(e.id)
          and case p_tab
                when 'upcoming' then e.status = 'open' and e.start_at - interval '1 hour' > now()
                when 'live' then private.event_live(e)
                when 'past' then e.status = 'closed' or e.end_at < now()
                else true end);
end
$$;

create or replace function public.event_get(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    e public.events;
begin
    select * into e from public.events where id = p_id and institution_id = public.current_institution_id();
    if e.id is null or not private.event_visible(e.id) then
        raise exception 'This event is not available.' using errcode = 'P0002';
    end if;
    return to_jsonb(e) - 'institution_id' || jsonb_build_object(
        'live', private.event_live(e),
        'staff', (select coalesce(jsonb_agg(jsonb_build_object('id', s.user_id, 'name', p.full_name) order by p.full_name), '[]')
                  from public.event_staff s left join public.profiles p on p.id = s.user_id where s.event_id = e.id),
        'captured', (select count(*) from public.lead_events x where x.event_id = e.id),
        'mine', (select count(*) from public.lead_events x where x.event_id = e.id and x.captured_by = auth.uid()),
        'pool', (select count(*) from public.leads l where l.event_id = e.id and l.assigned_to is null and l.deleted_at is null),
        'can_manage', public.can_write() and private.events_can('manage'),
        'can_capture', public.can_write() and private.event_live(e) and (private.events_can('manage') or (private.events_can('capture')
            and exists (select 1 from public.event_staff s where s.event_id = e.id and s.user_id = auth.uid()))));
end
$$;

-- p: {name, start_at, end_at, venue, map_link, source_id, campaign_id, academic_year_id, course_ids[], capture_fields[],
--     qr_enabled, assign_mode, cost, cost_items[{label, amount}], notes, staff[]}
create or replace function public.event_save(p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_id uuid := p_id;
    v_name text := btrim(coalesce(p ->> 'name', ''));
    v_start timestamptz := (p ->> 'start_at')::timestamptz;
    v_end timestamptz := (p ->> 'end_at')::timestamptz;
    v_staff uuid[] := array(select distinct x::uuid from jsonb_array_elements_text(coalesce(p -> 'staff', '[]')) x);
    v_courses uuid[] := array(select distinct x::uuid from jsonb_array_elements_text(coalesce(p -> 'course_ids', '[]')) x);
begin
    if not public.can_write() or not private.events_can('manage') then
        raise exception 'Only people who manage events can change them.' using errcode = '42501';
    end if;
    if length(v_name) not between 1 and 80 then
        raise exception 'Give the event a name (up to 80 letters).' using errcode = '22023';
    end if;
    if v_start is null or v_end is null or v_end < v_start then
        raise exception 'The end must be after the start.' using errcode = '22023';
    end if;
    if exists (select 1 from public.events where institution_id = inst and lower(name) = lower(v_name)
               and extract(year from start_at) = extract(year from v_start) and id is distinct from p_id) then
        raise exception 'There is already an event with this name this year.' using errcode = '23505';
    end if;
    if cardinality(v_staff) = 0 then
        v_staff := array[auth.uid()];
    end if;
    if exists (select 1 from unnest(v_staff) u where not exists (
            select 1 from public.memberships m where m.institution_id = inst and m.user_id = u and m.status = 'active')) then
        raise exception 'Choose staff from this institution.' using errcode = '22023';
    end if;
    if exists (select 1 from unnest(v_courses) c where not exists (select 1 from public.courses x where x.id = c and x.institution_id = inst)) then
        raise exception 'Unknown course.' using errcode = '22023';
    end if;
    if jsonb_typeof(coalesce(p -> 'cost_items', '[]')) <> 'array' or jsonb_array_length(coalesce(p -> 'cost_items', '[]')) > 20 then
        raise exception 'Up to 20 cost lines.' using errcode = '22023';
    end if;
    if v_id is null then
        insert into public.events (institution_id, name, start_at, end_at, code)
        values (inst, v_name, v_start, v_end, private.event_code_new())
        returning id into v_id;
    elsif not exists (select 1 from public.events where id = v_id and institution_id = inst) then
        raise exception 'This event no longer exists.' using errcode = 'P0002';
    end if;
    update public.events set
        name = v_name, start_at = v_start, end_at = v_end,
        venue = nullif(btrim(coalesce(p ->> 'venue', '')), ''),
        map_link = nullif(btrim(coalesce(p ->> 'map_link', '')), ''),
        source_id = coalesce((select id from public.lead_sources where institution_id = inst and id::text = p ->> 'source_id'),
                             private.event_source(inst)),
        campaign_id = (select id from public.campaigns where institution_id = inst and id::text = p ->> 'campaign_id'),
        academic_year_id = (select id from public.academic_years where institution_id = inst and id::text = p ->> 'academic_year_id'),
        course_ids = v_courses,
        capture_fields = coalesce(array(select jsonb_array_elements_text(p -> 'capture_fields')), capture_fields),
        qr_enabled = coalesce((p ->> 'qr_enabled')::boolean, true),
        assign_mode = coalesce(p ->> 'assign_mode', 'capturer'),
        cost = coalesce((p ->> 'cost')::numeric, (select coalesce(sum((i ->> 'amount')::numeric), 0)
                                                  from jsonb_array_elements(coalesce(p -> 'cost_items', '[]')) i)),
        cost_items = coalesce(p -> 'cost_items', '[]'),
        notes = nullif(btrim(coalesce(p ->> 'notes', '')), ''),
        updated_at = now()
    where id = v_id;
    delete from public.event_staff where event_id = v_id and not (user_id = any (v_staff));
    insert into public.event_staff (institution_id, event_id, user_id)
    select inst, v_id, u from unnest(v_staff) u on conflict do nothing;
    return v_id;
end
$$;

create or replace function public.event_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not public.can_write() or not private.events_can('manage') then
        raise exception 'Only people who manage events can delete them.' using errcode = '42501';
    end if;
    if exists (select 1 from public.lead_events where event_id = p_id) then
        raise exception 'This event has leads; close it instead.' using errcode = '22023';
    end if;
    delete from public.events where id = p_id and institution_id = public.current_institution_id();
end
$$;

-- Fast capture (§6.5.3 C). p: {phone, name, course_id, area, education, guardian_phone, note, rating, again}.
-- The same number captured at this event in the last 5 minutes is refused unless "again".
create or replace function public.event_capture(p_event uuid, p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    e public.events;
    v_phone text := public.bd_mobile(p ->> 'phone');
    recent record;
    out jsonb;
begin
    select * into e from public.events where id = p_event and institution_id = public.current_institution_id();
    if e.id is null or not public.can_write() or not (private.events_can('manage') or (private.events_can('capture')
        and exists (select 1 from public.event_staff s where s.event_id = e.id and s.user_id = auth.uid()))) then
        raise exception 'You are not on the staff of this event.' using errcode = '42501';
    end if;
    if not private.event_live(e) then
        raise exception 'Capture is closed for this event.' using errcode = '22023';
    end if;
    if v_phone is null then
        raise exception 'Enter a valid mobile number (01XXXXXXXXX).' using errcode = '22023';
    end if;
    if not coalesce((p ->> 'again')::boolean, false) then
        select x.captured_at, pr.full_name into recent
        from public.lead_events x join public.leads l on l.id = x.lead_id left join public.profiles pr on pr.id = x.captured_by
        where x.event_id = e.id and x.captured_at > now() - interval '5 minutes'
          and (l.phone = v_phone or l.alt_phone = v_phone or v_phone = any (l.extra_phones))
        order by x.captured_at desc limit 1;
        if recent.captured_at is not null then
            return jsonb_build_object('ok', false, 'recent', jsonb_build_object('by', recent.full_name, 'at', recent.captured_at));
        end if;
    end if;
    out := private.event_record(e, p, 'staff', auth.uid());
    return out || jsonb_build_object('ok', true,
        'name', (select l.name from public.leads l where l.id = (out ->> 'lead_id')::uuid),
        'visible', (select public.can_edit_lead(l.institution_id, l.assigned_to) or l.assigned_to = auth.uid()
                    from public.leads l where l.id = (out ->> 'lead_id')::uuid));
end
$$;

-- Who has the number already, as much as the caller may know (§6.5.3 "Duplicate hint").
create or replace function public.event_phone_hint(p_phone text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v uuid;
    l public.leads;
begin
    if not (private.events_can('capture') or private.events_can('manage')) then
        raise exception 'You cannot capture at events.' using errcode = '42501';
    end if;
    v := private.event_known_lead(inst, public.bd_mobile(p_phone));
    if v is null then
        return jsonb_build_object('known', false);
    end if;
    select * into l from public.leads where id = v;
    if public.can_edit_lead(inst, l.assigned_to) or l.assigned_to = auth.uid() then
        return jsonb_build_object('known', true, 'visible', true, 'id', l.id, 'name', l.name,
            'stage', (select coalesce(s.name, '') from public.pipeline_stages s where s.id = l.stage_id),
            'with', (select p.full_name from public.profiles p where p.id = l.assigned_to));
    end if;
    return jsonb_build_object('known', true, 'visible', false);
end
$$;

-- Leads of the event (newest first, 50 a page).
create or replace function public.event_leads(p_event uuid, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not private.event_visible(p_event) then
        raise exception 'This event is not available.' using errcode = 'P0002';
    end if;
    return (
        select coalesce(jsonb_agg(r.o order by r.at desc), '[]') from (
            select x.captured_at as at, jsonb_build_object('lead_id', l.id, 'name', l.name, 'channel', x.channel, 'is_new', x.is_new,
                'rating', x.rating, 'at', x.captured_at, 'by', pr.full_name,
                'assigned', ap.full_name, 'admitted', l.admitted_at is not null and l.cancelled_at is null) as o
            from public.lead_events x join public.leads l on l.id = x.lead_id
            left join public.profiles pr on pr.id = x.captured_by left join public.profiles ap on ap.id = l.assigned_to
            where x.event_id = p_event and x.institution_id = public.current_institution_id() and l.deleted_at is null
            order by x.captured_at desc offset greatest(p_offset, 0) limit 50) r);
end
$$;

-- Share the unassigned new leads of the event among its staff, in turn (preview or do it).
create or replace function private.event_share(e public.events, p_do boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    staff uuid[] := array(select s.user_id from public.event_staff s join public.memberships m
                          on m.user_id = s.user_id and m.institution_id = s.institution_id and m.status = 'active'
                          where s.event_id = e.id order by s.user_id);
    plan jsonb;
begin
    if cardinality(staff) = 0 then
        return '[]';
    end if;
    with pool as (
        select l.id, row_number() over (order by l.created_at, l.id) - 1 as n
        from public.leads l where l.event_id = e.id and l.assigned_to is null and l.deleted_at is null and l.merged_into is null
    ), pick as (
        select id, staff[(n % cardinality(staff)) + 1] as u from pool
    ), done as (
        update public.leads l set assigned_to = pick.u, assignment_method = 'system'
        from pick where p_do and l.id = pick.id
        returning l.id
    )
    select coalesce(jsonb_agg(jsonb_build_object('user_id', g.u, 'name', p.full_name, 'leads', g.n) order by g.n desc), '[]')
    into plan
    from (select u, count(*) as n from pick group by u) g left join public.profiles p on p.id = g.u
    where (select count(*) from done) >= 0;
    return plan;
end
$$;

-- Close: capture stops; with "share among the staff" the pool is shared (p_preview: only the plan).
create or replace function public.event_close(p_event uuid, p_preview boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    e public.events;
    plan jsonb := '[]';
    r record;
begin
    select * into e from public.events where id = p_event and institution_id = public.current_institution_id();
    if e.id is null or not public.can_write() or not private.events_can('manage') then
        raise exception 'Only people who manage events can close them.' using errcode = '42501';
    end if;
    if e.assign_mode = 'share' then
        if not p_preview then
            perform set_config('app.lead_system_write', 'on', true);
        end if;
        plan := private.event_share(e, not p_preview);
        perform set_config('app.lead_system_write', 'off', true);
    end if;
    if p_preview then
        return jsonb_build_object('plan', plan);
    end if;
    update public.events set status = 'closed', closed_at = now(), updated_at = now() where id = e.id;
    for r in select (x ->> 'user_id')::uuid as u, (x ->> 'leads')::int as n from jsonb_array_elements(plan) x loop
        perform private.notify_i18n(e.institution_id, r.u, 'auto_assigned', jsonb_build_object(
            'en', jsonb_build_object('title', '🎪 You got ' || r.n || ' leads from ' || e.name, 'body', ''),
            'bn', jsonb_build_object('title', '🎪 ' || e.name || ' থেকে আপনি ' || r.n || 'টি লিড পেয়েছেন', 'body', '')),
            jsonb_build_object('route', '/leads'), 'event_assign:' || e.id);
    end loop;
    return jsonb_build_object('plan', plan, 'closed', true);
end
$$;

-- The event report (§6.5.6): leads by channel, staff, course, hour and rating; the funnel as of
-- today for new leads, met-again leads apart; cost per lead and per admission.
create or replace function public.event_report(p_event uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    e public.events;
    total integer;
    admitted integer;
    v_cost numeric;
begin
    select * into e from public.events where id = p_event and institution_id = public.current_institution_id();
    if e.id is null or not (private.events_can('report') or private.events_can('manage')) then
        raise exception 'You cannot see this event''s report.' using errcode = '42501';
    end if;
    select count(*) into total from public.lead_events where event_id = e.id;
    select count(distinct x.lead_id) into admitted from public.lead_events x join public.leads l on l.id = x.lead_id
    where x.event_id = e.id and x.is_new and l.admitted_at is not null and l.cancelled_at is null and l.deleted_at is null;
    v_cost := coalesce((select c.cost from public.campaigns c where c.id = e.campaign_id and c.cost > 0), e.cost);
    return jsonb_build_object(
        'total', total,
        'new', (select count(*) from public.lead_events where event_id = e.id and is_new),
        'met_again', (select count(*) from public.lead_events where event_id = e.id and not is_new),
        'qr', (select count(*) from public.lead_events where event_id = e.id and channel = 'qr'),
        'by_staff', (select coalesce(jsonb_agg(jsonb_build_object('name', coalesce(p.full_name, 'QR'), 'n', g.n) order by g.n desc), '[]')
                     from (select captured_by, count(*) as n from public.lead_events where event_id = e.id group by captured_by) g
                     left join public.profiles p on p.id = g.captured_by),
        'by_course', (select coalesce(jsonb_agg(jsonb_build_object('name', coalesce(c.name, '—'), 'name_bn', c.name_bn, 'n', g.n) order by g.n desc), '[]')
                      from (select l.pipeline_course_id as course, count(*) as n from public.lead_events x join public.leads l on l.id = x.lead_id
                            where x.event_id = e.id and x.is_new group by 1) g left join public.courses c on c.id = g.course),
        'by_hour', (select coalesce(jsonb_agg(jsonb_build_object('hour', g.h, 'n', g.n) order by g.h), '[]')
                    from (select extract(hour from captured_at at time zone 'Asia/Dhaka')::int as h, count(*) as n
                          from public.lead_events where event_id = e.id group by 1) g),
        'by_rating', (select coalesce(jsonb_object_agg(coalesce(rating, 'none'), n), '{}')
                      from (select rating, count(*) as n from public.lead_events where event_id = e.id group by rating) g),
        'funnel', (select jsonb_build_object(
                        'contacted', count(*) filter (where exists (select 1 from public.call_logs k where k.lead_id = l.id)),
                        'admitted', count(*) filter (where l.admitted_at is not null and l.cancelled_at is null),
                        'not_now', count(*) filter (where l.lost_at is not null))
                   from public.lead_events x join public.leads l on l.id = x.lead_id
                   where x.event_id = e.id and x.is_new and l.deleted_at is null),
        'met_again_admitted', (select count(distinct x.lead_id) from public.lead_events x join public.leads l on l.id = x.lead_id
                               where x.event_id = e.id and not x.is_new and l.admitted_at > x.captured_at and l.cancelled_at is null),
        'cost', v_cost,
        'cost_per_lead', case when total > 0 then round(v_cost / total, 2) end,
        'cost_per_admission', case when admitted > 0 then round(v_cost / admitted, 2) end);
end
$$;

-- ---------------------------------------------------------------------------
-- Public: QR self-registration (/e/<code>)
-- ---------------------------------------------------------------------------

create or replace function public.public_event_info(p_code text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    e public.events;
    brand jsonb;
begin
    select * into e from public.events where code = upper(btrim(coalesce(p_code, '')));
    if e.id is null or not e.qr_enabled or not private.event_live(e) or not private.module_enabled(e.institution_id, 'events')
       or not exists (select 1 from public.institutions where id = e.institution_id and status in ('trial', 'active', 'past_due', 'grace')) then
        return jsonb_build_object('open', false);
    end if;
    brand := coalesce(private.setting(e.institution_id, 'branding'), '{}');
    return jsonb_strip_nulls(jsonb_build_object(
        'open', true,
        'event', e.name,
        'institution', (select name from public.institutions where id = e.institution_id),
        'short_name', nullif(brand ->> 'short_name', ''),
        'fields', to_jsonb(array(select f from unnest(e.capture_fields) f where f in ('course', 'area', 'education') limit 3)),
        'courses', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'name_bn', c.name_bn) order by c.sort_order, c.name), '[]')
                    from public.courses c where c.institution_id = e.institution_id and c.is_active
                      and (cardinality(e.course_ids) = 0 or c.id = any (e.course_ids)))));
end
$$;

-- Rate guard: ≤ 200 per event per 10 minutes, one number ≤ 3 per hour. A known number gets the
-- same thanks and only a timeline line on its lead.
create or replace function public.public_event_register(p_code text, p jsonb, p_honeypot text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    e public.events;
    v_phone text := public.bd_mobile(p ->> 'phone');
    ok constant jsonb := jsonb_build_object('ok', true);
begin
    select * into e from public.events where code = upper(btrim(coalesce(p_code, '')));
    if e.id is null or not e.qr_enabled or not private.event_live(e) or not private.module_enabled(e.institution_id, 'events') then
        return jsonb_build_object('ok', false, 'error', 'closed');
    end if;
    if jsonb_typeof(p) <> 'object' or pg_column_size(p) > 8192 or v_phone is null
       or length(btrim(coalesce(p ->> 'name', ''))) not between 1 and 80 then
        return jsonb_build_object('ok', false, 'error', 'invalid');
    end if;
    if (select count(*) from public.public_form_hits where institution_id = e.institution_id and form_key = 'event:' || e.id
        and at > now() - interval '10 minutes') >= 200 then
        return jsonb_build_object('ok', false, 'error', 'busy');
    end if;
    insert into public.public_form_hits (institution_id, form_key) values (e.institution_id, 'event:' || e.id);
    if (select count(*) from public.lead_events x join public.leads l on l.id = x.lead_id
        where x.event_id = e.id and x.channel = 'qr' and l.phone = v_phone and x.captured_at > now() - interval '1 hour') >= 3 then
        return jsonb_build_object('ok', false, 'error', 'too_many');
    end if;
    if coalesce(p_honeypot, '') <> '' or private.is_blocked(e.institution_id, 'phone', v_phone) then
        return ok;
    end if;
    perform private.event_record(e, p - 'rating' - 'guardian_phone', 'qr', null);
    return ok;
end
$$;

-- ---------------------------------------------------------------------------
-- Cron: close events 2 hours after the end (sharing the pool when set)
-- ---------------------------------------------------------------------------

create or replace function private.event_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    e public.events;
    n integer := 0;
begin
    for e in select * from public.events where status = 'open' and end_at + interval '2 hours' < now() loop
        if e.assign_mode = 'share' then
            perform set_config('app.lead_system_write', 'on', true);
            perform private.event_share(e, true);
            perform set_config('app.lead_system_write', 'off', true);
        end if;
        update public.events set status = 'closed', closed_at = now(), updated_at = now() where id = e.id;
        n := n + 1;
    end loop;
    return n;
end
$$;

do $$
begin
    if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
        create extension if not exists pg_cron;
        perform cron.schedule('event-tick', '*/15 * * * *', 'select private.event_tick()');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke all on function private.roles_events_default(), private.event_code_new(), private.event_live(public.events),
    private.event_source(uuid), private.event_known_lead(uuid, text), private.event_record(public.events, jsonb, text, uuid),
    private.event_share(public.events, boolean), private.event_tick() from public, anon, authenticated;
revoke all on function private.events_can(text), private.event_visible(uuid) from public, anon;
grant execute on function private.events_can(text), private.event_visible(uuid) to authenticated;
revoke all on function public.events_access(), public.events_list(text), public.event_get(uuid), public.event_save(uuid, jsonb),
    public.event_delete(uuid), public.event_capture(uuid, jsonb), public.event_phone_hint(text), public.event_leads(uuid, integer),
    public.event_close(uuid, boolean), public.event_report(uuid) from public, anon;
grant execute on function public.events_access(), public.events_list(text), public.event_get(uuid), public.event_save(uuid, jsonb),
    public.event_delete(uuid), public.event_capture(uuid, jsonb), public.event_phone_hint(text), public.event_leads(uuid, integer),
    public.event_close(uuid, boolean), public.event_report(uuid) to authenticated;
revoke all on function public.public_event_info(text), public.public_event_register(text, jsonb, text) from public;
grant execute on function public.public_event_info(text), public.public_event_register(text, jsonb, text) to anon, authenticated;
