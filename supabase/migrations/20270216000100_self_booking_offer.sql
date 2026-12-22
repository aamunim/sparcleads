-- D317: the applicant books a time for the admission test and answers the offer (§6.4.4 4-5).

update public.setting_definitions set
    schema = jsonb_set(schema, '{properties,offer_on}', '{"type": "boolean"}'),
    default_value = default_value || '{"offer_on": true}'
where key = 'self_service';

-- A test can be held at several times. Each time has its own seats; the applicant picks one.
alter table public.admission_tests add column booking_open boolean not null default false;
alter table public.admission_tests add column change_hours integer not null default 24 check (change_hours between 0 and 720);

create table public.test_slots (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    test_id uuid not null references public.admission_tests (id) on delete cascade,
    starts_at timestamptz not null,
    place text check (length(place) <= 200),
    capacity integer not null check (capacity between 1 and 5000),
    created_at timestamptz not null default now()
);
create index test_slots_test_idx on public.test_slots (institution_id, test_id, starts_at);
alter table public.test_slots enable row level security;
revoke all on public.test_slots from public, anon, authenticated;

alter table public.test_marks add column slot_id uuid references public.test_slots (id) on delete set null;
alter table public.test_marks add column self_booked boolean not null default false;
create index test_marks_slot_idx on public.test_marks (slot_id) where slot_id is not null;

-- What the applicant said to the offer: one answer per test, given in a browser unlocked with a code.
create table public.offer_answers (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    test_id uuid not null references public.admission_tests (id) on delete cascade,
    merit_list_id uuid references public.merit_lists (id) on delete set null,
    answer text not null check (answer in ('accepted', 'declined')),
    typed_name text check (length(typed_name) <= 80),
    reason text check (length(reason) <= 200),
    phone_used text,
    user_agent text check (length(user_agent) <= 300),
    answered_at timestamptz not null default now(),
    unique (institution_id, test_id, lead_id)
);
create index offer_answers_lead_idx on public.offer_answers (lead_id);
alter table public.offer_answers enable row level security;
revoke all on public.offer_answers from public, anon, authenticated;

-- The times of a test: {open, change_hours, slots: [{id, starts_at, place, capacity}]}. The list replaces the old one.
create or replace function public.test_slots_save(p_test_id uuid, p jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    t public.admission_tests := private.test_manage(p_test_id);
    x jsonb;
    s public.test_slots;
    keep uuid[] := '{}';
    v_at timestamptz;
    v_place text;
    v_cap integer;
    v_booked integer;
begin
    if jsonb_typeof(p -> 'slots') is distinct from 'array' or jsonb_array_length(p -> 'slots') > 60 then
        raise exception 'A test can have up to 60 times.' using errcode = '22023';
    end if;
    for x in select value from jsonb_array_elements(p -> 'slots') loop
        v_at := (x ->> 'starts_at')::timestamptz;
        v_place := nullif(left(btrim(coalesce(x ->> 'place', '')), 200), '');
        v_cap := (x ->> 'capacity')::int;
        if v_at is null or v_cap is null or v_cap not between 1 and 5000 then
            raise exception 'Each time needs a date, a time and its seats.' using errcode = '22023';
        end if;
        s := null;
        if x ->> 'id' is not null then
            select * into s from public.test_slots where id = (x ->> 'id')::uuid and test_id = t.id for update;
            if s.id is null then
                raise exception 'Someone changed these times. Open the test again.' using errcode = '40001';
            end if;
            select count(*) into v_booked from public.test_marks where slot_id = s.id;
            if v_cap < v_booked then
                raise exception '% people already have this time.', v_booked using errcode = '22023';
            end if;
            update public.test_slots set starts_at = v_at, place = v_place, capacity = v_cap where id = s.id;
            if v_booked > 0 and (s.starts_at, coalesce(s.place, '')) is distinct from (v_at, coalesce(v_place, '')) then
                insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
                select t.institution_id, m.lead_id, auth.uid(), 'test_time_moved', jsonb_build_object('test', t.name, 'from', s.starts_at, 'to', v_at)
                from public.test_marks m where m.slot_id = s.id;
            end if;
        else
            insert into public.test_slots (institution_id, test_id, starts_at, place, capacity)
            values (t.institution_id, t.id, v_at, v_place, v_cap) returning * into s;
        end if;
        keep := keep || s.id;
    end loop;
    if exists (select 1 from public.test_slots z join public.test_marks m on m.slot_id = z.id where z.test_id = t.id and not z.id = any (keep)) then
        raise exception 'Someone has booked a time you removed.' using errcode = '55000';
    end if;
    delete from public.test_slots where test_id = t.id and not id = any (keep);
    if coalesce((p ->> 'open')::boolean, false) and cardinality(keep) = 0 then
        raise exception 'Add a time first.' using errcode = '22023';
    end if;
    update public.admission_tests set booking_open = coalesce((p ->> 'open')::boolean, false),
        change_hours = coalesce((p ->> 'change_hours')::int, change_hours)
    where id = t.id;
end
$$;

-- The tests this applicant can book, or has: with an opaque key, the times and the seats left.
create or replace function private.self_tests(p_link uuid, p_lead uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
        'key', private.self_paper_key(p_link, t.id), 'name', t.name,
        'booked', case when m.id is not null and coalesce(sl.starts_at, t.held_at) is not null then jsonb_strip_nulls(jsonb_build_object(
            'at', coalesce(sl.starts_at, t.held_at), 'place', coalesce(sl.place, t.centre), 'room', m.room, 'card', m.admit_card_no,
            'slot', private.self_paper_key(p_link, sl.id),
            'can_change', t.booking_open and t.status = 'draft' and sl.id is not null and m.marks is null and not m.absent
                and sl.starts_at - make_interval(hours => t.change_hours) > now(),
            'can_cancel', m.self_booked)) end,
        'slots', case when t.booking_open and t.status = 'draft' then (
            select coalesce(jsonb_agg(jsonb_build_object('key', private.self_paper_key(p_link, s.id), 'at', s.starts_at,
                'place', coalesce(s.place, t.centre), 'left', greatest(s.capacity - c.n, 0)) order by s.starts_at, s.place), '[]')
            from public.test_slots s cross join lateral (select count(*)::int n from public.test_marks x where x.slot_id = s.id) c
            where s.test_id = t.id and s.starts_at > now()) else '[]' end))
        order by coalesce(sl.starts_at, t.held_at) nulls first, t.created_at), '[]')
    from public.leads l
    join public.admission_tests t on t.institution_id = l.institution_id
    left join public.test_marks m on m.test_id = t.id and m.lead_id = l.id
    left join public.test_slots sl on sl.id = m.slot_id
    where l.id = p_lead and t.status <> 'closed'
      and (m.id is not null or t.booking_open and t.status = 'draft' and t.course_id = any (l.course_ids || l.pipeline_course_id)
           and (t.academic_year_id is null or l.academic_year_id is null or t.academic_year_id = l.academic_year_id))
$$;

-- Book a time, or move to another one. The test row is locked, so the last seat goes to one person.
create or replace function public.self_book_slot(p_token text, p_session text, p_slot text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.self_open_lead(p_token, p_session);
    link uuid;
    s public.test_slots;
    t public.admission_tests;
    m public.test_marks;
    old public.test_slots;
    v_next integer;
begin
    if l.id is null then
        return jsonb_build_object('ok', false, 'error', 'code');
    end if;
    select k.id into link from public.self_service_links k where k.token_hash = private.sha256_hex(p_token);
    select x.* into s from public.test_slots x where x.institution_id = l.institution_id and private.self_paper_key(link, x.id) = p_slot;
    if s.id is null or l.admitted_at is not null then
        return jsonb_build_object('ok', false, 'error', 'closed');
    end if;
    select * into t from public.admission_tests where id = s.test_id for update;
    select * into m from public.test_marks where test_id = t.id and lead_id = l.id;
    if not t.booking_open or t.status <> 'draft'
       or m.id is null and (not coalesce(t.course_id = any (l.course_ids || l.pipeline_course_id), false)
           or t.academic_year_id <> l.academic_year_id) then
        return jsonb_build_object('ok', false, 'error', 'closed');
    end if;
    -- read again under the lock
    select * into s from public.test_slots where id = s.id;
    if s.id is null or s.starts_at <= now() then
        return jsonb_build_object('ok', false, 'error', 'closed');
    end if;
    if m.slot_id = s.id then
        return jsonb_build_object('ok', true);
    end if;
    if m.id is not null then
        select * into old from public.test_slots where id = m.slot_id;
        if m.marks is not null or m.absent
           or old.id is not null and old.starts_at - make_interval(hours => t.change_hours) <= now() then
            return jsonb_build_object('ok', false, 'error', 'late');
        end if;
    end if;
    if (select count(*) from public.test_marks where slot_id = s.id) >= s.capacity
       or m.id is null and t.capacity is not null and (select count(*) from public.test_marks where test_id = t.id) >= t.capacity then
        return jsonb_build_object('ok', false, 'error', 'full');
    end if;
    if m.id is not null then
        update public.test_marks set slot_id = s.id where id = m.id;
    else
        select coalesce(max(substring(admit_card_no from length(t.card_prefix) + 1)::int), 0) + 1 into v_next
        from public.test_marks where test_id = t.id and substring(admit_card_no from length(t.card_prefix) + 1) ~ '^[0-9]{1,9}$';
        insert into public.test_marks (institution_id, test_id, lead_id, admit_card_no, slot_id, self_booked)
        values (l.institution_id, t.id, l.id, t.card_prefix || lpad(v_next::text, 4, '0'), s.id, true);
    end if;
    perform private.test_seat(t.id);
    insert into public.lead_activity (institution_id, lead_id, action, details)
    values (l.institution_id, l.id, case when old.id is null then 'self_slot_booked' else 'self_slot_changed' end,
        jsonb_build_object('test_id', t.id, 'test', t.name, 'at', s.starts_at));
    perform private.self_notice(l.id, 'slot', 'An applicant booked the test', 'আবেদনকারী পরীক্ষার সময় বুক করেছেন');
    return jsonb_build_object('ok', true);
end
$$;

-- Give the seat back, until the same hour as a change. Only what the applicant booked.
create or replace function public.self_cancel_slot(p_token text, p_session text, p_test text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.self_open_lead(p_token, p_session);
    link uuid;
    t public.admission_tests;
    m public.test_marks;
    s public.test_slots;
begin
    if l.id is null then
        return jsonb_build_object('ok', false, 'error', 'code');
    end if;
    select k.id into link from public.self_service_links k where k.token_hash = private.sha256_hex(p_token);
    select x.* into t from public.admission_tests x where x.institution_id = l.institution_id and private.self_paper_key(link, x.id) = p_test for update;
    select * into m from public.test_marks where test_id = t.id and lead_id = l.id and self_booked;
    select * into s from public.test_slots where id = m.slot_id;
    if s.id is null or t.status <> 'draft' then
        return jsonb_build_object('ok', false, 'error', 'closed');
    end if;
    if m.marks is not null or m.absent or s.starts_at - make_interval(hours => t.change_hours) <= now() then
        return jsonb_build_object('ok', false, 'error', 'late');
    end if;
    delete from public.test_marks where id = m.id;
    perform private.test_seat(t.id);
    insert into public.lead_activity (institution_id, lead_id, action, details)
    values (l.institution_id, l.id, 'self_slot_cancelled', jsonb_build_object('test_id', t.id, 'test', t.name, 'at', s.starts_at));
    perform private.self_notice(l.id, 'slot_off', 'An applicant cancelled the test time', 'আবেদনকারী পরীক্ষার সময় বাতিল করেছেন');
    return jsonb_build_object('ok', true);
end
$$;

-- The newest published result of this lead that is an offer or a place on the waitlist.
create or replace function private.self_offer(p_lead uuid)
returns table (result text, offer_until timestamptz, test_id uuid, test_name text, merit_list_id uuid, answer text)
language sql
stable
security definer
set search_path = ''
as $$
    select e ->> 'status', m.offer_until, t.id, t.name, m.id, a.answer
    from public.leads l
    join public.merit_lists m on m.institution_id = l.institution_id and m.is_current
    join public.admission_tests t on t.id = m.test_id
    cross join lateral jsonb_array_elements(m.list) e
    left join public.offer_answers a on a.test_id = t.id and a.lead_id = l.id
    where l.id = p_lead and e ->> 'lead_id' = l.id::text and e ->> 'status' in ('selected', 'waitlist')
    order by m.published_at desc limit 1
$$;

-- Accept (with the full name typed) or decline (with a reason) the offer. Declining moves the lead to Not Now.
create or replace function public.self_offer_answer(p_token text, p_session text, p_accept boolean, p_text text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.self_open_lead(p_token, p_session);
    o record;
    ses public.self_service_sessions;
    v_text text := nullif(left(btrim(regexp_replace(coalesce(p_text, ''), '[[:cntrl:]]+', ' ', 'g')), case when p_accept then 80 else 200 end), '');
    who uuid;
    why public.lost_reasons;
    kind text;
begin
    if l.id is null then
        return jsonb_build_object('ok', false, 'error', 'code');
    end if;
    perform 1 from public.leads where id = l.id for update;
    select * into o from private.self_offer(l.id);
    select s.kind into kind from public.pipeline_stages s where s.id = l.stage_id;
    if p_accept is null or o.test_id is null or o.result <> 'selected' or kind <> 'open' or l.admitted_at is not null
       or not (private.self_cfg(l.institution_id) ->> 'offer_on')::boolean then
        return jsonb_build_object('ok', false, 'error', 'closed');
    end if;
    if o.answer is not null then
        return jsonb_build_object('ok', false, 'error', 'answered');
    end if;
    if o.offer_until <= now() then
        return jsonb_build_object('ok', false, 'error', 'late');
    end if;
    if p_accept and length(coalesce(v_text, '')) < 3 then
        return jsonb_build_object('ok', false, 'error', 'name');
    end if;
    if not p_accept and v_text is null then
        return jsonb_build_object('ok', false, 'error', 'reason');
    end if;
    select x.* into ses from public.self_service_sessions x where x.session_hash = private.sha256_hex(p_session);
    insert into public.offer_answers (institution_id, lead_id, test_id, merit_list_id, answer, typed_name, reason, phone_used, user_agent)
    values (l.institution_id, l.id, o.test_id, o.merit_list_id, case when p_accept then 'accepted' else 'declined' end,
        case when p_accept then v_text end, case when not p_accept then v_text end, ses.phone_used, ses.user_agent);
    insert into public.lead_activity (institution_id, lead_id, action, details)
    values (l.institution_id, l.id, case when p_accept then 'self_offer_accepted' else 'self_offer_declined' end,
        jsonb_strip_nulls(jsonb_build_object('test_id', o.test_id, 'test', o.test_name,
            'name', case when p_accept then v_text end, 'reason', case when not p_accept then v_text end)));
    if not p_accept then
        select * into why from public.lost_reasons r
        where r.institution_id = l.institution_id and r.name = 'Declined offer' and r.parent_id is null limit 1;
        if why.id is null then
            insert into public.lost_reasons (institution_id, name, name_bn, group_key, sort_order)
            values (l.institution_id, 'Declined offer', 'ভর্তির প্রস্তাব নেননি', 'not_interested',
                (select coalesce(max(r.sort_order), 0) + 1 from public.lost_reasons r where r.institution_id = l.institution_id))
            returning * into why;
        end if;
        perform set_config('app.pipeline_action', 'on', true);
        perform set_config('app.stage_note', 'Not Now: Declined offer · ' || v_text, true);
        update public.leads set stage_id = private.stage_of_kind(l.institution_id, 'lost'), lost_reason_id = why.id, lost_sub_reason_id = null,
            lost_competitor_id = null, lost_competitor_text = null, lost_at = now(), lost_by = null, lost_note = v_text
        where id = l.id;
        perform set_config('app.stage_note', '', true);
        perform set_config('app.pipeline_action', 'off', true);
        update public.follow_ups set status = 'done', completed_at = now() where lead_id = l.id and status = 'pending';
    end if;
    -- the lead's person and their Team Lead
    for who in
        select l.assigned_to where l.assigned_to is not null
        union
        select m.team_lead_id from public.memberships m
        where m.institution_id = l.institution_id and m.user_id = l.assigned_to and m.team_lead_id is not null
    loop
        perform private.notify_i18n(l.institution_id, who, 'self_service',
            jsonb_build_object('en', jsonb_build_object('title', case when p_accept then '✅ An applicant accepted the offer' else '✕ An applicant declined the offer' end,
                                   'body', l.name || case when p_accept then '' else ' · ' || v_text end),
                               'bn', jsonb_build_object('title', case when p_accept then '✅ আবেদনকারী ভর্তির প্রস্তাব নিয়েছেন' else '✕ আবেদনকারী ভর্তির প্রস্তাব ফিরিয়ে দিয়েছেন' end,
                                   'body', l.name || case when p_accept then '' else ' · ' || v_text end)),
            jsonb_build_object('lead_id', l.id), 'offer:' || o.test_id || ':' || l.id, false);
    end loop;
    return jsonb_build_object('ok', true);
end
$$;

create or replace function private.test_seat(p_test_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    t public.admission_tests;
begin
    select * into t from public.admission_tests where id = p_test_id;
    update public.test_marks m set room = s.room
    from (
        select x.id, (select r ->> 'name' from jsonb_array_elements(t.rooms) with ordinality q(r, o)
                      where x.n <= (select sum((r2 ->> 'seats')::int) from jsonb_array_elements(t.rooms) with ordinality q2(r2, o2) where o2 <= o)
                      order by o limit 1) as room
        from (select id, row_number() over (partition by slot_id order by length(admit_card_no), admit_card_no) as n from public.test_marks where test_id = t.id) x
    ) s where m.id = s.id and m.room is distinct from s.room;
end
$$;

create or replace function public.test_candidates_add(p_test_id uuid, p_lead_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    t public.admission_tests := private.test_manage(p_test_id);
    l public.leads;
    v_next integer;
    n integer := 0;
begin
    if t.status <> 'draft' then
        raise exception 'The merit list is published. Unpublish it to add candidates.' using errcode = '55000';
    end if;
    select coalesce(max(substring(admit_card_no from length(t.card_prefix) + 1)::int), 0) into v_next
    from public.test_marks where test_id = t.id and substring(admit_card_no from length(t.card_prefix) + 1) ~ '^[0-9]{1,9}$';
    for l in select * from public.leads where id = any (p_lead_ids) and institution_id = inst
             and deleted_at is null and merged_into is null order by name, id loop
        if not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
            raise exception 'Lead not found.' using errcode = 'P0002';
        end if;
        continue when exists (select 1 from public.test_marks where test_id = t.id and lead_id = l.id);
        v_next := v_next + 1;
        insert into public.test_marks (institution_id, test_id, lead_id, admit_card_no)
        values (inst, t.id, l.id, t.card_prefix || lpad(v_next::text, 4, '0'));
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, l.id, auth.uid(), 'test_registered', jsonb_build_object('test_id', t.id, 'test', t.name,
            'admit_card_no', t.card_prefix || lpad(v_next::text, 4, '0')));
        n := n + 1;
    end loop;
    if t.capacity is not null and (select count(*) from public.test_marks where test_id = t.id) > t.capacity
       or jsonb_array_length(t.rooms) > 0
          and (select count(*) from public.test_marks where test_id = t.id and slot_id is null) > (select sum((r ->> 'seats')::int) from jsonb_array_elements(t.rooms) r) then
        raise exception 'The test is full.' using errcode = '55000';
    end if;
    perform private.test_seat(t.id);
    return n;
end
$$;

create or replace function private.test_row(t public.admission_tests)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', t.id, 'name', t.name, 'held_at', t.held_at, 'centre', t.centre, 'rooms', t.rooms,
        'capacity', t.capacity, 'total_marks', t.total_marks, 'tie_rule', t.tie_rule, 'card_prefix', t.card_prefix,
        'status', t.status, 'public_token', t.public_token, 'booking_open', t.booking_open, 'change_hours', t.change_hours,
        'slots', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'starts_at', s.starts_at, 'place', s.place, 'capacity', s.capacity,
                'booked', (select count(*) from public.test_marks m where m.slot_id = s.id)) order by s.starts_at, s.place)
            from public.test_slots s where s.test_id = t.id), '[]'),
        'course_id', t.course_id, 'course', c.name, 'course_bn', c.name_bn, 'academic_year_id', t.academic_year_id, 'year', y.name,
        'counts', (select jsonb_build_object('candidates', count(*), 'marked', count(*) filter (where m.marks is not null),
                'absent', count(*) filter (where m.absent)) from public.test_marks m where m.test_id = t.id),
        'merit', (select jsonb_build_object('id', ml.id, 'cut_off', ml.cut_off, 'seats', ml.seats, 'waitlist', ml.waitlist,
                'offer_until', ml.offer_until, 'published_at', ml.published_at,
                'selected', (select count(*) from jsonb_array_elements(ml.list) x where x ->> 'status' = 'selected'),
                'waiting', (select count(*) from jsonb_array_elements(ml.list) x where x ->> 'status' = 'waitlist'))
            from public.merit_lists ml where ml.test_id = t.id and ml.is_current))
    from public.courses c
    left join public.academic_years y on y.id = t.academic_year_id
    where c.id = t.course_id
$$;

create or replace function public.test_get(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    t public.admission_tests;
    v_merit jsonb;
begin
    select * into t from public.admission_tests where id = p_id and institution_id = inst;
    if t.id is null or not public.is_active_member() then
        raise exception 'Test not found.' using errcode = 'P0002';
    end if;
    select list into v_merit from public.merit_lists where test_id = t.id and is_current;
    return private.test_row(t) || jsonb_build_object(
        'can_manage', public.has_permission('tests.manage') and public.can_write(),
        'can_mark', (public.has_permission('tests.marks_entry') or public.has_permission('tests.manage')) and public.can_write(),
        'candidates', coalesce((select jsonb_agg(jsonb_build_object('lead_id', m.lead_id, 'lead', l.name, 'phone', l.phone,
                'admit_card_no', m.admit_card_no, 'room', m.room, 'marks', m.marks, 'absent', m.absent,
                'slot_at', sl.starts_at, 'self_booked', m.self_booked, 'answer', oa.answer,
                'rank', r.rank, 'status', x ->> 'status', 'wait_no', (x ->> 'wait_no')::int)
                order by r.rank nulls last, length(m.admit_card_no), m.admit_card_no)
            from public.test_marks m
            join public.leads l on l.id = m.lead_id
            left join public.test_slots sl on sl.id = m.slot_id
            left join public.offer_answers oa on oa.test_id = m.test_id and oa.lead_id = m.lead_id
            left join private.test_rank(t.id) r on r.lead_id = m.lead_id
            left join lateral (select y from jsonb_array_elements(coalesce(v_merit, '[]')) y where y ->> 'lead_id' = m.lead_id::text) z(x) on true
            where m.test_id = t.id
              and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)), '[]'));
end
$$;

create or replace function public.lead_selection(p_lead_id uuid)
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
        'can_edit', public.can_edit_lead(inst, l.assigned_to) and public.can_write() and l.deleted_at is null,
        'lotteries', coalesce((select jsonb_agg(jsonb_build_object('entry_id', e.id, 'lottery_id', lt.id, 'name', lt.name,
                'status', lt.status, 'serial', e.serial, 'quota', e.quota, 'won_quota', e.won_quota,
                'result', case when lt.status in ('published', 'closed') then e.result else 'pending' end,
                'wait_no', case when lt.status in ('published', 'closed') then e.wait_no end, 'confirm_by', e.confirm_by)
                order by lt.created_at desc)
            from public.lottery_entries e join public.lotteries lt on lt.id = e.lottery_id where e.lead_id = l.id), '[]'),
        'tests', coalesce((select jsonb_agg(jsonb_build_object('test_id', t.id, 'name', t.name, 'held_at', coalesce(sl.starts_at, t.held_at),
                'centre', coalesce(sl.place, t.centre), 'self_booked', m.self_booked, 'answer', oa.answer, 'answer_at', oa.answered_at,
                'answer_name', oa.typed_name, 'answer_reason', oa.reason, 'room', m.room, 'admit_card_no', m.admit_card_no, 'marks', m.marks, 'absent', m.absent,
                'total_marks', t.total_marks, 'status', t.status,
                'merit', (select x from public.merit_lists ml, jsonb_array_elements(ml.list) x
                          where ml.test_id = t.id and ml.is_current and x ->> 'lead_id' = l.id::text),
                'offer_until', (select ml.offer_until from public.merit_lists ml where ml.test_id = t.id and ml.is_current))
                order by coalesce(sl.starts_at, t.held_at) desc nulls first)
            from public.test_marks m join public.admission_tests t on t.id = m.test_id
                left join public.test_slots sl on sl.id = m.slot_id
                left join public.offer_answers oa on oa.test_id = m.test_id and oa.lead_id = m.lead_id
            where m.lead_id = l.id), '[]'),
        'applications', coalesce((select jsonb_agg(private.external_app_row(a) order by a.created_at)
            from public.external_applications a where a.lead_id = l.id), '[]'));
end
$$;

create or replace function public.document_issue(p_doc_type text, p_lead_id uuid, p_ref uuid default null, p_language text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    lang text;
    tpl jsonb;
    d public.issued_documents;
    pay public.fee_payments;
    tm public.test_marks;
    t public.admission_tests;
    ml jsonb;
    slot public.test_slots;
    np public.number_patterns;
    v_number text;
    v_course uuid;
    brand jsonb := coalesce(private.setting(inst, 'message_templates') -> 'institute', '{}');
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    neg jsonb;
    vals jsonb;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if p_doc_type not in ('receipt', 'refund_receipt', 'offer_letter', 'admission_confirmation', 'admit_card',
                          'waitlist_letter', 'seat_offer_letter') then
        raise exception 'Unknown document type.' using errcode = '22023';
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = inst and deleted_at is null and merged_into is null;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    lang := coalesce(p_language, case when private.setting(inst, 'language_defaults') ->> 'ui' = 'en' then 'en' else 'bn' end);
    if lang not in ('bn', 'en') then
        lang := 'bn';
    end if;
    v_course := coalesce(l.admitted_course_id, l.pipeline_course_id, l.course_ids[1]);

    if p_doc_type in ('receipt', 'refund_receipt') then
        select * into pay from public.fee_payments where id = p_ref and institution_id = inst and lead_id = l.id
            and kind = case when p_doc_type = 'receipt' then 'payment' else 'refund' end;
        if pay.id is null then
            raise exception 'Payment not found.' using errcode = 'P0002';
        end if;
        v_course := coalesce(pay.course_id, v_course);
        select * into d from public.issued_documents where institution_id = inst and payment_id = pay.id;
        v_number := pay.receipt_no;
    elsif p_doc_type = 'admit_card' then
        select * into tm from public.test_marks where test_id = p_ref and lead_id = l.id and institution_id = inst;
        if tm.lead_id is null then
            raise exception 'This lead is not registered for the test.' using errcode = 'P0002';
        end if;
        select * into t from public.admission_tests where id = tm.test_id;
        v_course := t.course_id;
        select * into d from public.issued_documents where institution_id = inst and doc_type = 'admit_card'
            and test_id = t.id and lead_id = l.id and status = 'valid';
        v_number := tm.admit_card_no;
    else
        if p_doc_type = 'admission_confirmation' and l.admitted_at is null then
            raise exception 'This lead is not admitted.' using errcode = '55000';
        end if;
        select * into d from public.issued_documents where institution_id = inst and doc_type = p_doc_type
            and lead_id = l.id and status = 'valid' order by issued_at desc limit 1;
    end if;

    if d.id is null then
        if v_number is null then
            select * into np from public.number_patterns where institution_id = inst and doc_type = p_doc_type;
            if np.id is null then
                -- the built-in pattern, counted like a saved one
                insert into public.number_patterns (institution_id, doc_type, pattern, scope)
                values (inst, p_doc_type, private.number_default(p_doc_type), 'year')
                on conflict (institution_id, doc_type) do nothing;
                select * into np from public.number_patterns where institution_id = inst and doc_type = p_doc_type;
            end if;
            v_number := (private.number_next(np, now(), v_course, true))[1];
        end if;
        insert into public.issued_documents (institution_id, doc_type, number, lead_id, payment_id, test_id, template_version,
            language, verify_token, holder_initial, status, voided_at)
        values (inst, p_doc_type, v_number, l.id, pay.id, t.id,
            (select version from public.document_templates where institution_id = inst and doc_type = p_doc_type and language = lang),
            lang, private.random_token(), upper(left(btrim(l.name), 1)),
            case when pay.voided_at is not null then 'void' else 'valid' end, pay.voided_at)
        returning * into d;
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, l.id, auth.uid(), 'document_issued', jsonb_build_object('document_id', d.id, 'doc_type', p_doc_type,
            'number', d.number));
    end if;

    select coalesce((select jsonb_build_object('page', x.page, 'copies', x.copies, 'blocks', x.blocks, 'version', x.version,
                        'language', x.language)
                     from public.document_templates x where x.institution_id = inst and x.doc_type = p_doc_type and x.language = lang),
                    private.document_default(p_doc_type, lang)) into tpl;
    if t.id is null and p_doc_type in ('offer_letter', 'seat_offer_letter') then
        -- the newest test this lead sat with a published merit list, for {merit_rank} and {offer_until}
        select * into t from public.admission_tests x where x.institution_id = inst
            and exists (select 1 from public.test_marks m where m.test_id = x.id and m.lead_id = l.id)
        order by x.held_at desc nulls last limit 1;
        select * into tm from public.test_marks where test_id = t.id and lead_id = l.id;
    end if;
    select * into slot from public.test_slots where id = tm.slot_id;
    if t.id is not null then
        select jsonb_build_object('rank', r ->> 'rank', 'marks', r ->> 'marks', 'offer_until', m.offer_until) into ml
        from public.merit_lists m cross join lateral jsonb_array_elements(m.list) r
        where m.test_id = t.id and m.is_current and r ->> 'lead_id' = l.id::text limit 1;
    end if;
    select private.neg_numbers(n.id) into neg from public.lead_negotiations n where n.lead_id = l.id and n.course_id = v_course;

    vals := jsonb_build_object(
        'name', l.name, 'first_name', split_part(btrim(l.name), ' ', 1), 'student_id', coalesce(l.student_ref, ''),
        'course', coalesce((select name from public.courses where id = v_course), ''),
        'course_bn', coalesce((select coalesce(name_bn, name) from public.courses where id = v_course), ''),
        'batch', coalesce((select name from public.batches where id = l.admitted_batch_id), ''),
        'year', coalesce((select name from public.academic_years where id = l.academic_year_id), ''),
        'institute', coalesce(nullif(brand ->> 'name', ''), (select name from public.institutions where id = inst)),
        'address', coalesce(brand ->> 'address', ''), 'office_phone', coalesce(brand ->> 'phone', ''),
        'my_name', coalesce((select full_name from public.profiles where id = auth.uid()), ''),
        'doc_number', d.number, 'issued_date', to_char(d.issued_at at time zone tz, 'DD Mon YYYY'),
        'amount', coalesce(pay.amount, 0), 'receipt_no', coalesce(pay.receipt_no, ''), 'method', coalesce(pay.method, ''),
        'txn_id', coalesce(pay.txn_id, ''), 'paid_at', coalesce(to_char(pay.paid_at at time zone tz, 'DD Mon YYYY'), ''),
        'received_by', coalesce((select full_name from public.profiles where id = pay.received_by), ''),
        'fee_full', coalesce(neg ->> 'full', ''), 'fee_discount', coalesce(neg ->> 'discount', ''),
        'fee_final', coalesce(neg ->> 'final', ''), 'fee_paid', coalesce(l.fee_paid::text, ''), 'fee_due', coalesce(l.fee_due::text, ''),
        'admit_card_no', coalesce(tm.admit_card_no, ''), 'test_name', coalesce(t.name, ''),
        'test_at', coalesce(to_char(coalesce(slot.starts_at, t.held_at) at time zone tz, 'DD Mon YYYY HH12:MI AM'), ''), 'test_centre', coalesce(slot.place, t.centre, ''),
        'test_room', coalesce(tm.room, ''), 'merit_rank', coalesce(ml ->> 'rank', ''), 'merit_marks', coalesce(ml ->> 'marks', ''),
        'offer_until', coalesce(to_char((ml ->> 'offer_until')::timestamptz at time zone tz, 'DD Mon YYYY'), ''));
    return jsonb_build_object('id', d.id, 'doc_type', d.doc_type, 'number', d.number, 'status', d.status,
        'issued_at', d.issued_at, 'verify_token', d.verify_token, 'template', tpl, 'values', vals,
        'logo_path', (select case when b ? 'logo_path' then 'branding/' || inst || '/' || (b ->> 'logo_path') end
                      from (select private.setting(inst, 'branding') as b) x),
        'tables', jsonb_build_object(
            'payments', coalesce((select jsonb_agg(jsonb_build_object('receipt_no', x.receipt_no, 'kind', x.kind, 'amount', x.amount,
                    'method', x.method, 'paid_at', x.paid_at) order by x.paid_at)
                from public.fee_payments x where x.lead_id = l.id and x.voided_at is null), '[]'),
            'fees', coalesce(neg -> 'items', '[]'),
            'totals', jsonb_build_object('full', neg -> 'full', 'discount', neg -> 'discount', 'final', neg -> 'final',
                'paid', l.fee_paid, 'due', l.fee_due)));
end
$$;

create or replace function public.self_info(p_token text, p_session text default null, p_user_agent text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    k public.self_service_links := private.self_link(p_token);
    l public.leads;
    cfg jsonb;
    unlocked boolean;
    brand jsonb;
    cur public.pipeline_stages;
    course uuid;
    papers jsonb;
    pay jsonb;
    offer jsonb;
    can_upload boolean;
    tests jsonb;
    form public.self_forms;
    out jsonb;
begin
    if k.id is null then
        return jsonb_build_object('active', false);
    end if;
    select * into l from public.leads where id = k.lead_id;
    cfg := private.self_cfg(k.institution_id);
    unlocked := private.self_session_ok(k.id, p_session);
    -- link previews only look; they are not counted as opens
    if coalesce(p_user_agent, '') !~* '(whatsapp|facebookexternalhit|bot|preview|slack|telegram)' then
        update public.self_service_links set opens = opens + 1, last_opened_at = now() where id = k.id;
        if k.last_opened_at is null
           or (k.last_opened_at at time zone 'Asia/Dhaka')::date < (now() at time zone 'Asia/Dhaka')::date then
            insert into public.lead_activity (institution_id, lead_id, action, details)
            values (k.institution_id, l.id, 'self_opened', '{}');
        end if;
    end if;
    brand := coalesce(private.setting(k.institution_id, 'branding'), '{}');
    select * into cur from public.pipeline_stages where id = l.stage_id;
    course := coalesce(l.admitted_course_id, l.pipeline_course_id, l.course_ids[1]);
    out := jsonb_strip_nulls(jsonb_build_object(
        'active', true,
        'unlocked', unlocked,
        'need_code', coalesce((cfg ->> 'require_otp_all')::boolean, false) and not unlocked,
        'institution', (select name from public.institutions where id = k.institution_id),
        'short_name', nullif(brand ->> 'short_name', ''),
        'phone', nullif(brand ->> 'phone', ''),
        'address', nullif(brand ->> 'address', ''),
        'first_name', split_part(btrim(l.name), ' ', 1),
        'counsellor', (select nullif(split_part(btrim(p.full_name), ' ', 1), '') from public.profiles p where p.id = l.assigned_to),
        'expires_at', k.expires_at,
        'targets', (select coalesce(jsonb_agg(jsonb_build_object('key', t.key, 'masked', private.mask_phone(t.phone))), '[]')
                    from private.self_targets(l.id) t)));
    if coalesce((cfg ->> 'require_otp_all')::boolean, false) and not unlocked then
        return out;
    end if;
    out := out || jsonb_strip_nulls(jsonb_build_object(
        'course', (select jsonb_build_object('name', c.name, 'name_bn', c.name_bn) from public.courses c where c.id = course),
        'year', (select y.name from public.academic_years y where y.id = l.academic_year_id),
        'admitted', l.admitted_at is not null and l.cancelled_at is null,
        'student_ref', case when unlocked and l.admitted_at is not null then l.student_ref end,
        'steps', (select coalesce(jsonb_agg(jsonb_build_object('name', s.name, 'name_bn', s.name_bn,
                      'state', case when l.admitted_at is not null or s.sort_order < cur.sort_order then 'done'
                                    when s.id = cur.id then 'current' else 'todo' end) order by s.sort_order), '[]')
                  from public.pipeline_stages s
                  where s.institution_id = k.institution_id and s.is_active and s.kind in ('open', 'won')
                    and (s.course_ids is null or cardinality(s.course_ids) = 0 or l.pipeline_course_id = any (s.course_ids)))));
    can_upload := unlocked and l.admitted_at is null and (cfg ->> 'papers_on')::boolean;
    -- what is still to do; the papers and the payment need an unlocked browser
    select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('name', p.name, 'name_bn', p.name_bn,
               'about', p.description,
               'key', case when can_upload and lp.status is null then private.self_paper_key(k.id, p.id) end,
               'reason', case when lp.status is null and f.waiting = 0 then f.reason end,
               'files', case when unlocked and lp.status is null then f.files end,
               'state', coalesce(lp.status, case when f.waiting > 0 then 'waiting' when f.reason is not null then 'rejected'
                   when p.is_required then 'missing' else 'optional' end))) order by p.sort_order, p.name), '[]')
    into papers
    from public.admission_papers p
    left join public.lead_papers lp on lp.paper_id = p.id and lp.lead_id = l.id 
    left join lateral (
        select count(*) filter (where x.status = 'waiting') as waiting,
            (array_agg(x.reject_reason order by x.created_at desc) filter (where x.status = 'rejected'))[1] as reason,
            jsonb_agg(jsonb_build_object('key', private.self_paper_key(k.id, x.id), 'name', x.name) order by x.created_at)
                filter (where x.status = 'waiting') as files
        from public.lead_paper_files x where x.lead_id = l.id and x.paper_id = p.id) f on true
    where p.institution_id = k.institution_id and p.is_active
      and (cardinality(p.course_ids) = 0 or p.course_ids && l.course_ids or course = any (p.course_ids));
    select jsonb_build_object('head', x.head, 'amount', x.amount, 'expires_at', x.expires_at,
               'token', case when unlocked then x.token end)
    into pay
    from public.payment_links x where x.lead_id = l.id and x.status = 'open' and x.expires_at > now()
    order by x.created_at desc limit 1;
    select jsonb_build_object('result', o.result, 'confirm_by', o.offer_until, 'answer', o.answer,
        'can_answer', unlocked and o.result = 'selected' and o.answer is null and (cfg ->> 'offer_on')::boolean
            and coalesce(o.offer_until > now(), true),
        'late', o.answer is null and o.offer_until <= now(),
        'test', case when unlocked then o.test_name end,
        'fee', case when unlocked then l.fee_final end, 'discount', case when unlocked and l.fee_discount > 0 then l.fee_discount end)
    into offer
    from private.self_offer(l.id) o;
    tests := private.self_tests(k.id, l.id);
    select * into form from public.self_forms where lead_id = l.id;
    return out || jsonb_strip_nulls(jsonb_build_object(
        'form', case when l.admitted_at is null and (cfg ->> 'form_on')::boolean then
            case when form.submitted_at is not null then 'submitted' when form.saved_at is not null then 'draft' else 'todo' end end,
        'papers_missing', (select count(*) from jsonb_array_elements(papers) e where e ->> 'state' in ('missing', 'rejected')),
        'papers', case when unlocked then papers end,
        'payment', pay,
        'tests', case when unlocked and l.admitted_at is null then tests end,
        'tests_to_book', case when l.admitted_at is null then (select count(*) from jsonb_array_elements(tests) x
            where not x ? 'booked' and x -> 'slots' <> '[]') end,
        'offer', case when l.admitted_at is null then offer end));
end
$$;

revoke all on function private.self_tests(uuid, uuid), private.self_offer(uuid) from public, anon, authenticated;
revoke all on function public.test_slots_save(uuid, jsonb) from public, anon;
grant execute on function public.test_slots_save(uuid, jsonb) to authenticated;
revoke all on function public.self_book_slot(text, text, text), public.self_cancel_slot(text, text, text),
    public.self_offer_answer(text, text, boolean, text) from public;
grant execute on function public.self_book_slot(text, text, text), public.self_cancel_slot(text, text, text),
    public.self_offer_answer(text, text, boolean, text) to anon, authenticated;
