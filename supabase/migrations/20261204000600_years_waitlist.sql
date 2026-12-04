-- 3-F1: the admission-year wizards (§3.2 0.10.2–0.10.4) and seats with a waitlist (§3.1 0.9.2 item 1).
-- Batches are the seat unit (one batch = one place in one year); a batch now belongs to a year.
-- Decisions D143–D145.

-- ---------------------------------------------------------------------------
-- Batches belong to a year
-- ---------------------------------------------------------------------------

alter table public.batches add column academic_year_id uuid references public.academic_years (id) on delete set null;
create index batches_year_idx on public.batches (institution_id, academic_year_id);

-- A new batch joins the current year; existing batches (null) are shown in every year until the next
-- year is made from them.
create or replace function private.batches_default_year()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.academic_year_id is null then
        new.academic_year_id := private.current_year(new.institution_id);
    end if;
    return new;
end
$$;
create trigger batches_default_year before insert on public.batches
    for each row execute function private.batches_default_year();

drop function if exists public.admission_batches(uuid);

-- Batches of a course for a lead's year (or every year when the lead has none), with seats taken,
-- held for the waitlist and left.
create or replace function public.admission_batches(p_course_id uuid, p_year_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'start_date', b.start_date,
            'class_time', b.class_time, 'status', b.status, 'seat_capacity', b.seat_capacity,
            'taken', private.batch_taken(b.id), 'held', private.batch_held(b.id, null),
            'waiting', (select count(*) from public.waitlist_entries w where w.batch_id = b.id and w.status = 'waiting'),
            'left', case when b.seat_capacity is null then null
                         else greatest(b.seat_capacity - private.batch_taken(b.id) - private.batch_held(b.id, null), 0) end,
            'sections', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name) order by s.sort_order, s.name)
                                  from public.batch_sections s where s.batch_id = b.id and s.is_active), '[]'))
        order by b.start_date nulls last, b.sort_order, b.name)
        from public.batches b
        where b.course_id = p_course_id and b.institution_id = inst and b.is_active
          and (p_year_id is null or b.academic_year_id is null or b.academic_year_id = p_year_id)), '[]');
end
$$;

-- ---------------------------------------------------------------------------
-- Waitlist (§3.1 0.9.2 item 1, §3.2 0.10.3 step 2)
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('waitlist',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"},
        "offer_hours": {"type": "integer", "minimum": 1, "maximum": 336},
        "auto_offer": {"type": "boolean"}}}',
     '{"enabled": true, "offer_hours": 48, "auto_offer": true}',
     'When a batch is full: the waitlist, and how long a freed seat is held for the first person waiting.', 'settings.manage');

insert into public.notification_kinds (key, group_key, switchable, sort, title_en, title_bn) values
    ('waitlist', 'admission', true, 125, 'Waitlist seats', 'অপেক্ষমাণ তালিকার আসন');

create table public.waitlist_entries (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    course_id uuid not null references public.courses (id) on delete cascade,
    batch_id uuid references public.batches (id) on delete set null,
    academic_year_id uuid references public.academic_years (id) on delete set null,
    -- waiting → offered → admitted, or declined / expired / removed
    status text not null default 'waiting' check (status in ('waiting', 'offered', 'admitted', 'declined', 'expired', 'removed')),
    -- carried over from a closed year: goes before everyone else
    priority boolean not null default false,
    note text check (length(note) <= 500),
    added_by uuid references auth.users (id) on delete set null default auth.uid(),
    added_at timestamptz not null default clock_timestamp(),
    offered_at timestamptz,
    offer_expires_at timestamptz,
    closed_at timestamptz,
    closed_by uuid references auth.users (id) on delete set null,
    close_note text check (length(close_note) <= 300)
);
-- one live entry per lead
create unique index waitlist_entries_live_key on public.waitlist_entries (institution_id, lead_id)
    where status in ('waiting', 'offered');
create index waitlist_entries_batch_idx on public.waitlist_entries (institution_id, batch_id, status, priority desc, added_at);

alter table public.waitlist_entries enable row level security;
create policy waitlist_entries_select on public.waitlist_entries for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)));
revoke all on public.waitlist_entries from anon, authenticated;
grant select on public.waitlist_entries to authenticated;

-- Seats held for offers that have not run out (a lead's own offer does not count against it).
create or replace function private.batch_held(p_batch_id uuid, p_except_lead uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select count(*)::int from public.waitlist_entries
    where batch_id = p_batch_id and status = 'offered' and offer_expires_at > now()
      and lead_id is distinct from p_except_lead
$$;

create or replace function private.waitlist_cfg(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select '{"enabled": true, "offer_hours": 48, "auto_offer": true}'::jsonb || coalesce(private.setting(p_institution_id, 'waitlist'), '{}')
$$;

-- The place in the queue: carried-over entries first, then by when they were added.
create or replace function private.waitlist_position(e public.waitlist_entries)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select case when e.status <> 'waiting' then null else 1 + (
        select count(*)::int from public.waitlist_entries x
        where x.institution_id = e.institution_id and x.status = 'waiting' and x.id <> e.id
          and x.course_id = e.course_id and x.batch_id is not distinct from e.batch_id
          and (x.priority and not e.priority or x.priority = e.priority and (x.added_at, x.id) < (e.added_at, e.id))) end
$$;

-- Tell the person who has the lead (else the admins) about a seat offer.
create or replace function private.waitlist_tell(e public.waitlist_entries, p_en text, p_bn text, p_dedupe text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads;
    who uuid;
begin
    select * into l from public.leads where id = e.lead_id;
    for who in
        select m.user_id from public.memberships m join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
        where m.institution_id = e.institution_id and m.status = 'active'
          and (m.user_id = l.assigned_to or l.assigned_to is null and r.acts_as = 'admin')
    loop
        perform private.notify_i18n(e.institution_id, who, 'waitlist',
            jsonb_build_object('en', jsonb_build_object('title', p_en, 'body', l.name),
                               'bn', jsonb_build_object('title', p_bn, 'body', l.name)),
            jsonb_build_object('lead_id', l.id), p_dedupe, true);
    end loop;
end
$$;

-- When a batch has a free seat, hold it for the first person waiting (§3.1: "offers it to the first
-- person waiting, with a time-limited acceptance"). Returns how many offers were made.
create or replace function private.waitlist_offer_next(p_batch_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    b public.batches;
    cfg jsonb;
    e public.waitlist_entries;
    free integer;
    made integer := 0;
begin
    select * into b from public.batches where id = p_batch_id;
    if b.id is null or b.seat_capacity is null or not b.is_active or b.status = 'closed' then
        return 0;
    end if;
    cfg := private.waitlist_cfg(b.institution_id);
    if not coalesce((cfg ->> 'enabled')::boolean, true) or not coalesce((cfg ->> 'auto_offer')::boolean, true) then
        return 0;
    end if;
    perform pg_advisory_xact_lock(hashtextextended('batch-seat:' || b.id::text, 0));
    free := b.seat_capacity - private.batch_taken(b.id) - private.batch_held(b.id, null);
    while free > 0 loop
        select * into e from public.waitlist_entries w
        where w.batch_id = b.id and w.status = 'waiting'
        order by w.priority desc, w.added_at, w.id
        limit 1 for update skip locked;
        exit when e.id is null;
        update public.waitlist_entries set status = 'offered', offered_at = now(),
            offer_expires_at = now() + make_interval(hours => coalesce((cfg ->> 'offer_hours')::int, 48))
        where id = e.id returning * into e;
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (e.institution_id, e.lead_id, null, 'waitlist_offered', jsonb_build_object('batch_id', b.id, 'batch', b.name,
            'expires_at', e.offer_expires_at));
        perform private.waitlist_tell(e, '🎟 A seat in ' || b.name || ' is held — admit by ' ||
            to_char(e.offer_expires_at at time zone coalesce((select time_zone from public.institutions where id = e.institution_id), 'Asia/Dhaka'), 'DD Mon HH24:MI'),
            '🎟 ' || b.name || '-এ একটি আসন রাখা হয়েছে', 'waitlist-offer:' || e.id);
        made := made + 1;
        free := free - 1;
        e := null;
    end loop;
    return made;
end
$$;

-- Admitting: a full batch refuses everyone except the person a held seat is for; their entry closes
-- as admitted. Runs inside mark_admitted / set_admission_placement (which check the plain count).
create or replace function private.leads_seat_hold()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    b public.batches;
    cfg jsonb;
begin
    if new.admitted_batch_id is not null and new.admitted_batch_id is distinct from old.admitted_batch_id then
        select * into b from public.batches where id = new.admitted_batch_id;
        cfg := coalesce(private.setting(new.institution_id, 'admission'), '{}');
        if b.seat_capacity is not null and not coalesce((cfg ->> 'allow_overbooking')::boolean, false)
           and private.batch_taken(b.id) + private.batch_held(b.id, new.id) >= b.seat_capacity then
            raise exception '% is full: the free seats are held for the waitlist.', b.name using errcode = '55000';
        end if;
    end if;
    if new.admitted_at is not null and old.admitted_at is null then
        update public.waitlist_entries set status = 'admitted', closed_at = now(), closed_by = auth.uid()
        where lead_id = new.id and status in ('waiting', 'offered');
    end if;
    return new;
end
$$;
create trigger leads_2_seat_hold before update of admitted_at, admitted_batch_id on public.leads
    for each row execute function private.leads_seat_hold();

-- A seat freed by a cancel or a move goes to the waitlist.
create or replace function private.leads_seat_freed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if old.admitted_batch_id is not null and new.admitted_batch_id is distinct from old.admitted_batch_id then
        perform private.waitlist_offer_next(old.admitted_batch_id);
    end if;
    return null;
end
$$;
create trigger leads_9_seat_freed after update of admitted_batch_id on public.leads
    for each row execute function private.leads_seat_freed();

-- More seats on a batch offer them too.
create or replace function private.batches_seats_changed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.seat_capacity is distinct from old.seat_capacity or new.status is distinct from old.status then
        perform private.waitlist_offer_next(new.id);
    end if;
    return null;
end
$$;
create trigger batches_seats_changed after update of seat_capacity, status on public.batches
    for each row execute function private.batches_seats_changed();

create or replace function private.waitlist_row(e public.waitlist_entries)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', e.id, 'lead_id', e.lead_id, 'lead', l.name, 'phone', l.phone,
        'course_id', e.course_id, 'course', c.name, 'course_bn', c.name_bn, 'batch_id', e.batch_id, 'batch', b.name,
        'status', e.status, 'priority', e.priority, 'note', e.note, 'position', private.waitlist_position(e),
        'added_at', e.added_at, 'added_by', p.full_name, 'offered_at', e.offered_at, 'offer_expires_at', e.offer_expires_at,
        'assigned_name', a.full_name)
    from public.leads l
    left join public.courses c on c.id = e.course_id
    left join public.batches b on b.id = e.batch_id
    left join public.profiles p on p.id = e.added_by
    left join public.profiles a on a.id = l.assigned_to
    where l.id = e.lead_id
$$;

-- Put a lead on the waitlist of a full batch (or of a course without a batch).
create or replace function public.waitlist_add(p_lead_id uuid, p_course_id uuid, p_batch_id uuid default null, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    b public.batches;
    e public.waitlist_entries;
    kind text;
begin
    if not public.can_mark_admitted() then
        raise exception 'You can''t add to the waitlist.' using errcode = '42501';
    end if;
    if not coalesce((private.waitlist_cfg(inst) ->> 'enabled')::boolean, true) then
        raise exception 'The waitlist is switched off.' using errcode = '55000';
    end if;
    l := private.pipeline_lead(p_lead_id);
    select st.kind into kind from public.pipeline_stages st where st.id = l.stage_id;
    if l.admitted_at is not null or kind = 'won' then
        raise exception 'This lead is already admitted.' using errcode = '55000';
    end if;
    if l.banked_at is not null then
        raise exception 'This lead is in the Lead Bank. Pull it into the leads first.' using errcode = '55000';
    end if;
    if not exists (select 1 from public.courses where id = p_course_id and institution_id = inst and is_active) then
        raise exception 'Please choose a course.' using errcode = '22023';
    end if;
    if p_batch_id is not null then
        select * into b from public.batches where id = p_batch_id and institution_id = inst and course_id = p_course_id and is_active;
        if b.id is null then
            raise exception 'This batch is not part of the course.' using errcode = '22023';
        end if;
    end if;
    if exists (select 1 from public.waitlist_entries where lead_id = l.id and status in ('waiting', 'offered')) then
        raise exception 'This lead is already on the waitlist.' using errcode = '23505';
    end if;
    insert into public.waitlist_entries (institution_id, lead_id, course_id, batch_id, academic_year_id, note)
    values (inst, l.id, p_course_id, b.id, l.academic_year_id, nullif(left(btrim(coalesce(p_note, '')), 500), ''))
    returning * into e;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'waitlist_added', jsonb_build_object('course_id', p_course_id, 'batch_id', b.id,
        'batch', b.name, 'position', private.waitlist_position(e)));
    -- a seat may already be free
    if b.id is not null then
        perform private.waitlist_offer_next(b.id);
        select * into e from public.waitlist_entries where id = e.id;
    end if;
    return private.waitlist_row(e);
end
$$;

-- Take a lead off the waitlist ('removed'), or record that they said no to a held seat ('declined').
create or replace function public.waitlist_close(p_id uuid, p_status text, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    e public.waitlist_entries;
    l public.leads;
begin
    if not public.can_mark_admitted() then
        raise exception 'You can''t change the waitlist.' using errcode = '42501';
    end if;
    if p_status not in ('removed', 'declined') then
        raise exception 'Unknown status.' using errcode = '22023';
    end if;
    select * into e from public.waitlist_entries where id = p_id and institution_id = inst for update;
    if e.id is null or e.status not in ('waiting', 'offered') then
        raise exception 'This entry is no longer on the waitlist.' using errcode = 'P0002';
    end if;
    select * into l from public.leads where id = e.lead_id;
    if not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'This entry is no longer on the waitlist.' using errcode = 'P0002';
    end if;
    update public.waitlist_entries set status = p_status, closed_at = now(), closed_by = auth.uid(),
        close_note = nullif(left(btrim(coalesce(p_note, '')), 300), '')
    where id = e.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, e.lead_id, auth.uid(), 'waitlist_' || p_status, jsonb_build_object('batch_id', e.batch_id, 'note', p_note));
    if e.status = 'offered' and e.batch_id is not null then
        perform private.waitlist_offer_next(e.batch_id);
    end if;
end
$$;

-- The lead's live entry, for its pipeline card.
create or replace function public.lead_waitlist(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    e public.waitlist_entries;
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    select * into e from public.waitlist_entries where lead_id = l.id and status in ('waiting', 'offered');
    return case when e.id is null then null else private.waitlist_row(e) || jsonb_build_object('can_edit', public.can_mark_admitted()) end;
end
$$;

-- The waitlist screen: live entries the person may see, by course and batch, in queue order.
create or replace function public.waitlist_list(p_year_id uuid default null, p_course_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return jsonb_build_object('can_edit', public.can_mark_admitted(),
        'rows', coalesce((select jsonb_agg(private.waitlist_row(e)
                order by c.sort_order, c.name, b.name nulls last, e.status desc, e.priority desc, e.added_at, e.id)
            from public.waitlist_entries e
            join public.leads l on l.id = e.lead_id
            left join public.courses c on c.id = e.course_id
            left join public.batches b on b.id = e.batch_id
            where e.institution_id = inst and e.status in ('waiting', 'offered')
              and (p_year_id is null or e.academic_year_id is not distinct from p_year_id)
              and (p_course_id is null or e.course_id = p_course_id)
              and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)), '[]'));
end
$$;

-- Every 15 minutes: offers that ran out go to the next person (cron `waitlist`).
create or replace function private.waitlist_tick()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    e public.waitlist_entries;
begin
    for e in select * from public.waitlist_entries where status = 'offered' and offer_expires_at <= now() for update skip locked loop
        update public.waitlist_entries set status = 'expired', closed_at = now() where id = e.id;
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (e.institution_id, e.lead_id, null, 'waitlist_expired', jsonb_build_object('batch_id', e.batch_id));
        perform private.waitlist_tell(e, '⌛ The held seat ran out', '⌛ রাখা আসনের সময় শেষ', 'waitlist-expired:' || e.id);
        if e.batch_id is not null then
            perform private.waitlist_offer_next(e.batch_id);
        end if;
    end loop;
end
$$;

-- ---------------------------------------------------------------------------
-- Defer a lead to another year (§3.2 0.10.4): also moves its waitlist entry and tells the assignee
-- ---------------------------------------------------------------------------

create or replace function public.set_lead_year(p_lead_id uuid, p_year_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    y public.academic_years;
begin
    l := private.pipeline_lead(p_lead_id);
    if l.admitted_at is not null then
        raise exception 'An admitted student stays in their year.' using errcode = '55000';
    end if;
    select * into y from public.academic_years where id = p_year_id and institution_id = inst;
    if y.id is null then
        raise exception 'Year not found.' using errcode = 'P0002';
    end if;
    if y.status in ('closed', 'archived') then
        raise exception 'This year is closed.' using errcode = '55000';
    end if;
    if l.academic_year_id is not distinct from y.id then
        return;
    end if;
    update public.leads set academic_year_id = y.id where id = l.id;
    -- a batch belongs to one year: the entry keeps its course and waits for a batch of the new year
    update public.waitlist_entries set academic_year_id = y.id, batch_id = null, status = 'waiting', offered_at = null,
        offer_expires_at = null
    where lead_id = l.id and status in ('waiting', 'offered');
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'year_changed', jsonb_build_object('from', l.academic_year_id, 'to', y.id, 'name', y.name));
    if l.assigned_to is not null and l.assigned_to <> auth.uid() then
        perform private.notify_i18n(inst, l.assigned_to, 'lead_deferred',
            jsonb_build_object('en', jsonb_build_object('title', '📅 ' || l.name || ' moved to ' || y.name, 'body', ''),
                               'bn', jsonb_build_object('title', '📅 ' || l.name || ' ' || y.name || '-এ গেছেন', 'body', '')),
            jsonb_build_object('lead_id', l.id), 'deferred:' || l.id || ':' || y.id, false);
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Create the next admission year from an old one (§3.2 0.10.2)
-- ---------------------------------------------------------------------------

-- What would be copied: the batches (with seats changed by p_seats_pct) and the counts.
create or replace function private.year_batches_to_copy(p_institution_id uuid, p_from uuid)
returns setof public.batches
language sql
stable
security definer
set search_path = ''
as $$
    select * from public.batches
    where institution_id = p_institution_id and is_active and (academic_year_id = p_from or academic_year_id is null)
$$;

create or replace function private.year_batch_name(p_name text, p_from text, p_to text)
returns text
language sql
immutable
set search_path = ''
as $$
    -- "HSC 2026–27 Morning" → "HSC 2027–28 Morning"; a name without the year gets it added ("Morning 2027–28")
    select left(case when p_from <> '' and strpos(p_name, p_from) > 0 then replace(p_name, p_from, p_to)
                     else p_name || ' ' || p_to end, 60)
$$;

-- p: {name, start_date, end_date, admission_opens, admission_closes, copy_batches bool, seats_pct int (−50…100)}
create or replace function public.year_create_next(p_from uuid, p jsonb, p_dry boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    src public.academic_years;
    v_id uuid;
    pct integer := coalesce((p ->> 'seats_pct')::int, 0);
    copy boolean := coalesce((p ->> 'copy_batches')::boolean, true);
    b public.batches;
    nb uuid;
    batches jsonb := '[]';
    s public.batch_sections;
begin
    if inst is null or not public.can_write() or not public.has_permission('year.manage') then
        raise exception 'Only an admin can change academic years.' using errcode = '42501';
    end if;
    select * into src from public.academic_years where id = p_from and institution_id = inst;
    if src.id is null then
        raise exception 'Year not found.' using errcode = 'P0002';
    end if;
    if pct < -50 or pct > 100 then
        raise exception 'Seats can change by −50%% to +100%%.' using errcode = '22023';
    end if;
    if copy then
        for b in select * from private.year_batches_to_copy(inst, src.id) order by course_id, sort_order, name loop
            batches := batches || jsonb_build_object('course', (select name from public.courses where id = b.course_id),
                'from', b.name, 'name', private.year_batch_name(b.name, src.name, btrim(coalesce(p ->> 'name', ''))),
                'seats', b.seat_capacity,
                'new_seats', case when b.seat_capacity is null then null else round(b.seat_capacity * (100 + pct) / 100.0)::int end);
        end loop;
    end if;
    if p_dry then
        return jsonb_build_object('batches', batches, 'year', jsonb_build_object('name', p ->> 'name', 'status', 'planning'));
    end if;
    -- the year starts as Planning (academic_year_save checks the name and dates)
    v_id := public.academic_year_save(null, (p - 'copy_batches' - 'seats_pct') || '{"status": "planning"}');
    if copy then
        for b in select * from private.year_batches_to_copy(inst, src.id) loop
            -- batches that belonged to every year now belong to the old one
            if b.academic_year_id is null then
                update public.batches set academic_year_id = src.id where id = b.id;
            end if;
            insert into public.batches (institution_id, course_id, name, class_time, seat_capacity, status, is_active, sort_order,
                academic_year_id)
            values (inst, b.course_id, private.year_batch_name(b.name, src.name, btrim(p ->> 'name')), b.class_time,
                case when b.seat_capacity is null then null else round(b.seat_capacity * (100 + pct) / 100.0)::int end,
                'open', true, b.sort_order, v_id)
            returning id into nb;
            for s in select * from public.batch_sections where batch_id = b.id and is_active loop
                insert into public.batch_sections (institution_id, batch_id, name, is_active, sort_order)
                values (inst, nb, s.name, true, s.sort_order);
            end loop;
        end loop;
    end if;
    perform private.audit(inst, 'academic_year.created_from', 'academic_year', v_id::text, null,
        jsonb_build_object('from', src.id, 'batches', jsonb_array_length(batches), 'seats_pct', pct));
    return jsonb_build_object('id', v_id, 'batches', batches);
end
$$;

-- Open admission (§3.2 0.10.2 step 4): Planning → Open, optionally the current year.
create or replace function public.year_open(p_id uuid, p_make_current boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    y public.academic_years;
begin
    if inst is null or not public.can_write() or not public.has_permission('year.manage') then
        raise exception 'Only an admin can change academic years.' using errcode = '42501';
    end if;
    select * into y from public.academic_years where id = p_id and institution_id = inst for update;
    if y.id is null then
        raise exception 'Year not found.' using errcode = 'P0002';
    end if;
    if y.status <> 'planning' then
        raise exception 'Only a year in Planning can be opened.' using errcode = '55000';
    end if;
    update public.academic_years set status = 'open', updated_at = now() where id = y.id;
    if p_make_current then
        perform public.academic_year_set_current(y.id);
    end if;
    perform private.audit(inst, 'academic_year.opened', 'academic_year', y.id::text, null, jsonb_build_object('name', y.name));
    return jsonb_build_object('leads', (select count(*) from public.leads where academic_year_id = y.id and deleted_at is null
        and merged_into is null));
end
$$;

-- ---------------------------------------------------------------------------
-- Close an admission year (§3.2 0.10.3): preview, per-stage choices, 7-day undo, audit
-- ---------------------------------------------------------------------------

create table public.year_closures (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    academic_year_id uuid not null references public.academic_years (id) on delete cascade,
    to_year_id uuid references public.academic_years (id) on delete set null,
    plan jsonb not null,
    -- one item per lead or waitlist entry moved: what it was before, to undo it
    moves jsonb not null default '[]',
    summary jsonb not null default '{}',
    closed_by uuid references auth.users (id) on delete set null default auth.uid(),
    closed_at timestamptz not null default now(),
    undone_at timestamptz,
    undone_by uuid references auth.users (id) on delete set null
);
create index year_closures_year_idx on public.year_closures (institution_id, academic_year_id, closed_at desc);
alter table public.year_closures enable row level security;
create policy year_closures_select on public.year_closures for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('year.close')));
revoke all on public.year_closures from anon, authenticated;
grant select on public.year_closures to authenticated;

-- Open leads of the year that did not admit, per stage, with how many are hot / warm / cold,
-- the waitlist, and the admitted (which stay).
create or replace function public.year_close_preview(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    y public.academic_years;
begin
    if inst is null or not public.has_permission('year.close') then
        raise exception 'You can''t close an admission year.' using errcode = '42501';
    end if;
    select * into y from public.academic_years where id = p_id and institution_id = inst;
    if y.id is null then
        raise exception 'Year not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object(
        'year', jsonb_build_object('id', y.id, 'name', y.name, 'status', y.status),
        'next_years', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'status', x.status)
                order by x.start_date)
            from public.academic_years x where x.institution_id = inst and x.id <> y.id and x.status in ('planning', 'open')
              and x.start_date > y.start_date), '[]'),
        'stages', coalesce((select jsonb_agg(jsonb_build_object('stage_id', st.id, 'name', st.name, 'name_bn', st.name_bn,
                'leads', n.total, 'hot', n.hot, 'warm', n.warm, 'cold', n.cold) order by st.sort_order)
            from public.pipeline_stages st
            join (select l.stage_id, count(*) total, count(*) filter (where l.rating = 'hot') hot,
                         count(*) filter (where l.rating = 'warm') warm, count(*) filter (where l.rating = 'cold') cold
                  from public.leads l
                  where l.institution_id = inst and l.academic_year_id = y.id and l.deleted_at is null and l.merged_into is null
                    and l.admitted_at is null
                  group by l.stage_id) n on n.stage_id = st.id
            where st.kind = 'open'), '[]'),
        'waitlist', (select count(*) from public.waitlist_entries w where w.institution_id = inst and w.academic_year_id = y.id
                     and w.status in ('waiting', 'offered')),
        'admitted', (select count(*) from public.leads l where l.institution_id = inst and l.academic_year_id = y.id
                     and l.admitted_at is not null and l.deleted_at is null and l.merged_into is null),
        'last_close', (select jsonb_build_object('id', c.id, 'closed_at', c.closed_at, 'summary', c.summary,
                'can_undo', c.undone_at is null and c.closed_at > now() - interval '7 days')
            from public.year_closures c where c.academic_year_id = y.id order by c.closed_at desc limit 1));
end
$$;

-- p: {to_year_id, keep_assignee bool, waitlist: carry|close,
--     rules: [{stage_id, action: carry|bank|not_now, ratings?: [hot, warm, cold, none] (only those carry; the rest
--              take `else`), else?: bank|not_now}]}
-- Stages without a rule carry over. Leads in Not Now, cancelled or admitted stay as they are.
create or replace function public.year_close(p_id uuid, p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    y public.academic_years;
    to_y public.academic_years;
    keep boolean := coalesce((p ->> 'keep_assignee')::boolean, true);
    first_open uuid;
    missed uuid;
    l public.leads;
    r jsonb;
    act text;
    moves jsonb := '[]';
    n_carry integer := 0;
    n_bank integer := 0;
    n_lost integer := 0;
    n_wait integer := 0;
    bank_ids uuid[] := '{}';
    e public.waitlist_entries;
    v_id uuid;
begin
    if inst is null or not public.can_write() or not public.has_permission('year.close') then
        raise exception 'You can''t close an admission year.' using errcode = '42501';
    end if;
    select * into y from public.academic_years where id = p_id and institution_id = inst for update;
    if y.id is null then
        raise exception 'Year not found.' using errcode = 'P0002';
    end if;
    if y.status in ('closed', 'archived') then
        raise exception 'This year is already closed.' using errcode = '55000';
    end if;
    if p ? 'to_year_id' and p ->> 'to_year_id' is not null then
        select * into to_y from public.academic_years
        where id = (p ->> 'to_year_id')::uuid and institution_id = inst and status in ('planning', 'open') and id <> y.id;
        if to_y.id is null then
            raise exception 'Choose an open or planned year to carry leads into.' using errcode = '22023';
        end if;
    end if;
    first_open := (select id from public.pipeline_stages where institution_id = inst and kind = 'open' and is_active
                   order by sort_order, name limit 1);
    -- "Missed the year" as a Not Now reason (made once)
    select id into missed from public.lost_reasons where institution_id = inst and lower(name) = 'missed the year' and parent_id is null;
    if missed is null then
        insert into public.lost_reasons (institution_id, name, name_bn, is_active, sort_order)
        values (inst, 'Missed the year', 'বছর পার হয়ে গেছে', true, 900) returning id into missed;
    end if;

    for l in select * from public.leads
             where institution_id = inst and academic_year_id = y.id and deleted_at is null and merged_into is null
               and admitted_at is null and banked_at is null
               and stage_id in (select id from public.pipeline_stages where institution_id = inst and kind = 'open')
             for update loop
        select x into r from jsonb_array_elements(coalesce(p -> 'rules', '[]')) x where (x ->> 'stage_id')::uuid = l.stage_id;
        act := coalesce(r ->> 'action', 'carry');
        if act = 'carry' and jsonb_typeof(r -> 'ratings') = 'array'
           and not coalesce(l.rating, 'none') in (select jsonb_array_elements_text(r -> 'ratings')) then
            act := coalesce(r ->> 'else', 'not_now');
        end if;
        if act = 'carry' and to_y.id is null then
            act := 'not_now';
        end if;
        moves := moves || jsonb_build_object('lead_id', l.id, 'action', act, 'year_id', l.academic_year_id,
            'stage_id', l.stage_id, 'assigned_to', l.assigned_to);
        if act = 'carry' then
            perform set_config('app.pipeline_action', 'on', true);
            perform set_config('app.lead_system_write', 'on', true);
            perform set_config('app.stage_note', 'Carried over to ' || to_y.name, true);
            update public.leads set academic_year_id = to_y.id, stage_id = coalesce(first_open, stage_id),
                assigned_to = case when keep then assigned_to else null end
            where id = l.id;
            perform set_config('app.stage_note', '', true);
            perform set_config('app.lead_system_write', 'off', true);
            perform set_config('app.pipeline_action', 'off', true);
            insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
            values (inst, l.id, auth.uid(), 'year_carried', jsonb_build_object('from', y.id, 'to', to_y.id, 'name', to_y.name));
            n_carry := n_carry + 1;
        elsif act = 'bank' then
            bank_ids := bank_ids || l.id;
        else
            perform public.mark_lost(l.id, missed, 'Missed the year ' || y.name, null, null, null, null);
            n_lost := n_lost + 1;
        end if;
    end loop;
    if cardinality(bank_ids) > 0 then
        n_bank := coalesce((public.bank_return(bank_ids, 'Missed the year ' || y.name, 30) ->> 'sent')::int, 0);
    end if;

    for e in select * from public.waitlist_entries where institution_id = inst and academic_year_id = y.id
               and status in ('waiting', 'offered') for update loop
        moves := moves || jsonb_build_object('waitlist_id', e.id, 'status', e.status, 'year_id', e.academic_year_id,
            'batch_id', e.batch_id, 'priority', e.priority, 'offer_expires_at', e.offer_expires_at);
        if coalesce(p ->> 'waitlist', 'carry') = 'carry' and to_y.id is not null then
            update public.waitlist_entries set academic_year_id = to_y.id, batch_id = null, status = 'waiting', priority = true,
                offered_at = null, offer_expires_at = null
            where id = e.id;
            perform set_config('app.lead_system_write', 'on', true);
            update public.leads set academic_year_id = to_y.id where id = e.lead_id and academic_year_id = y.id;
            perform set_config('app.lead_system_write', 'off', true);
        else
            update public.waitlist_entries set status = 'removed', closed_at = now(), closed_by = auth.uid(),
                close_note = 'Year closed' where id = e.id;
        end if;
        n_wait := n_wait + 1;
    end loop;

    update public.academic_years set status = 'closed', is_current = false, updated_at = now() where id = y.id;
    insert into public.year_closures (institution_id, academic_year_id, to_year_id, plan, moves, summary)
    values (inst, y.id, to_y.id, p, moves, jsonb_build_object('carried', n_carry, 'bank', n_bank, 'not_now', n_lost,
        'waitlist', n_wait, 'to', to_y.name))
    returning id into v_id;
    perform private.audit(inst, 'academic_year.closed', 'academic_year', y.id::text, null,
        jsonb_build_object('closure', v_id, 'carried', n_carry, 'bank', n_bank, 'not_now', n_lost, 'waitlist', n_wait));
    return jsonb_build_object('id', v_id, 'carried', n_carry, 'bank', n_bank, 'not_now', n_lost, 'waitlist', n_wait);
end
$$;

-- Undo a close within 7 days: the year opens again and every moved lead goes back (leads changed
-- since are left as they are and counted).
create or replace function public.year_close_undo(p_closure_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    c public.year_closures;
    m jsonb;
    l public.leads;
    back integer := 0;
    changed integer := 0;
    bank_rows uuid[];
begin
    if inst is null or not public.can_write() or not public.has_permission('year.close') then
        raise exception 'You can''t close an admission year.' using errcode = '42501';
    end if;
    select * into c from public.year_closures where id = p_closure_id and institution_id = inst for update;
    if c.id is null then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    if c.undone_at is not null then
        raise exception 'This close was already undone.' using errcode = '55000';
    end if;
    if c.closed_at < now() - interval '7 days' then
        raise exception 'A close can be undone for 7 days.' using errcode = '55000';
    end if;
    update public.academic_years set status = 'open', updated_at = now() where id = c.academic_year_id;
    for m in select * from jsonb_array_elements(c.moves) loop
        if m ? 'waitlist_id' then
            update public.waitlist_entries set status = 'waiting', academic_year_id = (m ->> 'year_id')::uuid,
                batch_id = (m ->> 'batch_id')::uuid, priority = (m ->> 'priority')::boolean, closed_at = null, closed_by = null,
                close_note = null, offered_at = null, offer_expires_at = null
            where id = (m ->> 'waitlist_id')::uuid and status in ('waiting', 'removed');
            continue;
        end if;
        select * into l from public.leads where id = (m ->> 'lead_id')::uuid for update;
        if l.id is null or l.merged_into is not null or l.admitted_at is not null then
            changed := changed + 1;
            continue;
        end if;
        if m ->> 'action' = 'bank' then
            bank_rows := array(select id from public.lead_bank where lead_id = l.id and status = 'returned');
            if l.banked_at is null or cardinality(bank_rows) = 0 then
                changed := changed + 1;
                continue;
            end if;
            perform public.bank_pull(bank_rows, null, case when m ->> 'assigned_to' is null then '{}'::uuid[]
                else array[(m ->> 'assigned_to')::uuid] end, (m ->> 'stage_id')::uuid);
        elsif m ->> 'action' = 'not_now' then
            if (select kind from public.pipeline_stages where id = l.stage_id) <> 'lost' then
                changed := changed + 1;
                continue;
            end if;
            perform public.reopen_lead(l.id, (m ->> 'stage_id')::uuid, 'Year close undone');
        else
            if l.academic_year_id is distinct from c.to_year_id then
                changed := changed + 1;
                continue;
            end if;
        end if;
        perform set_config('app.pipeline_action', 'on', true);
        perform set_config('app.lead_system_write', 'on', true);
        update public.leads set academic_year_id = (m ->> 'year_id')::uuid, stage_id = (m ->> 'stage_id')::uuid,
            assigned_to = (m ->> 'assigned_to')::uuid
        where id = l.id;
        perform set_config('app.lead_system_write', 'off', true);
        perform set_config('app.pipeline_action', 'off', true);
        back := back + 1;
    end loop;
    update public.year_closures set undone_at = now(), undone_by = auth.uid() where id = c.id;
    perform private.audit(inst, 'academic_year.close_undone', 'academic_year', c.academic_year_id::text, null,
        jsonb_build_object('closure', c.id, 'back', back, 'changed', changed));
    return jsonb_build_object('back', back, 'changed', changed);
end
$$;

-- ---------------------------------------------------------------------------
-- Cron and grants
-- ---------------------------------------------------------------------------

do $$
begin
    if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
        create extension if not exists pg_cron;
        perform cron.schedule('waitlist', '*/15 * * * *', 'select private.waitlist_tick()');
    end if;
end
$$;

revoke all on function private.batches_default_year(), private.batch_held(uuid, uuid), private.waitlist_cfg(uuid),
    private.waitlist_position(public.waitlist_entries), private.waitlist_tell(public.waitlist_entries, text, text, text),
    private.waitlist_offer_next(uuid), private.leads_seat_hold(), private.leads_seat_freed(), private.batches_seats_changed(),
    private.waitlist_row(public.waitlist_entries), private.waitlist_tick(), private.year_batches_to_copy(uuid, uuid),
    private.year_batch_name(text, text, text) from public, anon, authenticated;
revoke all on function public.admission_batches(uuid, uuid), public.waitlist_add(uuid, uuid, uuid, text),
    public.waitlist_close(uuid, text, text), public.lead_waitlist(uuid), public.waitlist_list(uuid, uuid),
    public.year_create_next(uuid, jsonb, boolean), public.year_open(uuid, boolean), public.year_close_preview(uuid),
    public.year_close(uuid, jsonb), public.year_close_undo(uuid) from public, anon;
grant execute on function public.admission_batches(uuid, uuid), public.waitlist_add(uuid, uuid, uuid, text),
    public.waitlist_close(uuid, text, text), public.lead_waitlist(uuid), public.waitlist_list(uuid, uuid),
    public.year_create_next(uuid, jsonb, boolean), public.year_open(uuid, boolean), public.year_close_preview(uuid),
    public.year_close(uuid, jsonb), public.year_close_undo(uuid) to authenticated;
