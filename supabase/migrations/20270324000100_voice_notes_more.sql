-- Voice notes in the fee, admission, papers and hand-over sheets, and what is said in them for the AI (spec §2.44, D377).

alter table public.lead_media drop constraint lead_media_context_check;
alter table public.lead_media add constraint lead_media_context_check check (context in ('call', 'whatsapp', 'note', 'follow_up', 'fee',
    'payment', 'discount', 'refund', 'visit', 'admission', 'papers', 'lost', 'reopen', 'cancel', 'stage', 'lead', 'handover'));

alter table public.note_insights drop constraint note_insights_source_check;
alter table public.note_insights add constraint note_insights_source_check check (source in ('call', 'note', 'voice'));
alter table public.lead_media add column transcribed_at timestamptz;
update public.lead_media set transcribed_at = created_at where transcript_status = 'done';

-- A person who just gave a lead away may still send what they recorded for it: the recording often goes up after the hand-over.
create or replace function private.lead_given_away(p_lead uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from public.lead_activity a where a.lead_id = p_lead and a.user_id = auth.uid()
                   and a.institution_id = public.current_institution_id() and a.action in ('assigned', 'handover', 'handover_created')
                   and a.created_at > now() - interval '7 days')
$$;

create or replace function public.lead_media_add_ok(p_name text)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    part text[] := string_to_array(p_name, '/');
    ok boolean;
begin
    if inst is null or not public.can_write() or cardinality(part) not in (3, 4) or part[1] <> inst::text or part[2] !~ '^[0-9a-f-]{36}$' then
        return false;
    end if;
    if cardinality(part) = 3 then
        ok := part[3] ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\.m4a$' and private.voice_on(inst);
    else
        ok := part[3] = 'files' and part[4] ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\.[a-z0-9]{1,5}$' and private.files_on(inst);
    end if;
    return ok and exists (
        select 1 from public.leads l where l.id = private.media_lead(part[2]::uuid) and l.deleted_at is null
          and (public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
               or (cardinality(part) = 3 and private.lead_given_away(l.id))));
exception when invalid_text_representation then
    return false;
end
$$;

create or replace function public.voice_note_add(
    p_id uuid, p_lead uuid, p_context text, p_duration integer, p_size integer,
    p_recorded_at timestamptz default null, p_call uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    m public.lead_media;
    path text;
begin
    select * into m from public.lead_media where id = p_id;
    if m.id is not null then
        if m.institution_id is distinct from inst or m.uploaded_by is distinct from auth.uid() then
            raise exception 'Lead not found.' using errcode = 'P0002';
        end if;
        if p_call is not null then
            perform public.voice_notes_link(array[p_id], p_call);
        end if;
        return jsonb_build_object('id', p_id);
    end if;
    select * into l from public.leads where id = private.media_lead(p_lead) and deleted_at is null;
    if l.id is null or not public.can_write() or not private.lead_given_away(l.id) then
        l := private.call_lead(coalesce(private.media_lead(p_lead), p_lead));
    end if;
    if not private.voice_on(inst) then
        raise exception 'Voice notes are turned off.' using errcode = '55000';
    end if;
    path := inst || '/' || p_lead || '/' || p_id || '.m4a';
    if not private.media_uploaded(path) then
        raise exception 'The recording has not arrived yet.' using errcode = 'P0002', detail = 'media_missing';
    end if;
    insert into public.lead_media (id, institution_id, lead_id, context, storage_path, size_bytes, duration_sec, uploaded_by, created_at)
    values (p_id, inst, l.id, coalesce(p_context, 'note'), path, p_size, greatest(p_duration, 1), auth.uid(),
        case when p_recorded_at between now() - interval '60 days' and now() then p_recorded_at else now() end);
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'voice_added',
        jsonb_build_object('media_id', p_id, 'context', coalesce(p_context, 'note'), 'duration_sec', greatest(p_duration, 1)));
    if p_call is not null then
        perform public.voice_notes_link(array[p_id], p_call);
    end if;
    return jsonb_build_object('id', p_id);
end
$$;

create or replace function private.ai_chance_input(p_lead_id uuid)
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
    ev_json jsonb;
    people jsonb;
    hours jsonb;
    similar_ jsonb;
begin
    select * into l from public.leads where id = p_lead_id;
    if not found then
        return null;
    end if;
    select time_zone into tz from public.institutions where id = l.institution_id;
    win := coalesce((private.ai_chance_cfg(l.institution_id) ->> 'window_days')::int, 180);
    since := now() - make_interval(days => win);

    -- every event in the window (the newest 80, given oldest first), people as codes P1, P2… in order of first appearance
    with ev0 as (
        select c.called_at as at, c.user_id as who, null::uuid as to_user,
               case when c.channel = 'whatsapp' then 'whatsapp' when c.channel = 'sms' then 'sms' else 'call' end as kind,
               jsonb_strip_nulls(jsonb_build_object('direction', c.direction, 'result', c.outcome,
                   'minutes', case when c.duration_sec > 0 then round(c.duration_sec / 60.0, 1) end,
                   'note', nullif(left(public.ai_mask(c.notes), 600), ''))) as detail
        from public.call_logs c where c.lead_id = p_lead_id and c.deleted_at is null and c.called_at >= since
        union all
        select a.created_at, a.user_id, null::uuid,
               case when a.action in ('note', 'note_added') then 'note' when a.action in ('stage', 'stage_changed') then 'stage'
                    else a.action end,
               jsonb_strip_nulls(jsonb_build_object(
                   'text', nullif(left(public.ai_mask(coalesce(a.details ->> 'text', a.details ->> 'note')), 600), ''),
                   'to', (select coalesce(s.name, s.key) from public.pipeline_stages s
                          where s.id::text = coalesce(a.details ->> 'to_stage_id', a.details ->> 'stage_id')),
                   'reason', nullif(left(public.ai_mask(a.details ->> 'reason'), 200), '')))
        from public.lead_activity a
        where a.lead_id = p_lead_id and a.created_at >= since
          and a.action in ('note', 'note_added', 'stage', 'stage_changed', 'visit_done', 'visit_planned', 'visit_missed',
                           'reopened', 'created', 're_enquiry', 'fee_payment', 'paper_received')
        union all
        select h.created_at, h.from_user, h.to_user, 'handover',
               jsonb_strip_nulls(jsonb_build_object('note', nullif(left(public.ai_mask(h.note), 300), '')))
        from public.lead_handovers h where h.lead_id = p_lead_id and h.created_at >= since
        union all
        select m.created_at, m.uploaded_by, null::uuid, 'voice_note',
               jsonb_build_object('minutes', round(m.duration_sec / 60.0, 1), 'about', m.context, 'text', left(public.ai_mask(m.transcript), 1000))
        from public.lead_media m where m.lead_id = p_lead_id and m.deleted_at is null and m.transcript_status = 'done'
          and length(btrim(m.transcript)) >= 3 and m.created_at >= since
    ), ev as (
        select * from ev0 order by at desc limit 80
    ), u as (
        select who, min(at) as first from (
            select who, at from ev where who is not null
            union all select to_user, at from ev where to_user is not null
            union all select l.assigned_to, now() where l.assigned_to is not null) x
        group by who
    ), codes as (
        select who, 'P' || row_number() over (order by first, who) as code from u
    )
    select (select coalesce(jsonb_object_agg(who::text, code), '{}') from codes),
           (select coalesce(jsonb_agg(jsonb_build_object('at', to_char(ev.at at time zone tz, 'YYYY-MM-DD HH24:MI'),
                                                         'by', cw.code, 'kind', ev.kind)
                                      || ev.detail
                                      || case when ev.to_user is not null then jsonb_build_object('to', ct.code) else '{}' end
                                      order by ev.at), '[]')
            from ev left join codes cw on cw.who = ev.who left join codes ct on ct.who = ev.to_user)
    into people, ev_json;

    -- the local hours at which this lead answered calls
    select coalesce(jsonb_agg(h order by h), '[]') into hours from (
        select distinct extract(hour from c.called_at at time zone tz)::int as h
        from public.call_logs c where c.lead_id = p_lead_id and c.deleted_at is null and c.outcome = 'connected') x;

    -- how often similar leads (same course) closed in the last year were admitted
    select jsonb_build_object('closed', count(*), 'admitted', count(*) filter (where s.kind = 'won')) into similar_
    from public.leads o join public.pipeline_stages s on s.id = o.stage_id
    where o.institution_id = l.institution_id and o.closed_at >= now() - interval '1 year' and o.deleted_at is null
      and o.id <> l.id and (l.pipeline_course_id is null or o.pipeline_course_id = l.pipeline_course_id);

    return jsonb_strip_nulls(jsonb_build_object(
        'today', to_char(now() at time zone tz, 'YYYY-MM-DD HH24:MI (Dy)'),
        'lead', jsonb_strip_nulls(jsonb_build_object(
            'added', to_char(l.created_at at time zone tz, 'YYYY-MM-DD'),
            'stage', (select coalesce(s.name, s.key) from public.pipeline_stages s where s.id = l.stage_id),
            'courses', (select jsonb_agg(c.name) from public.courses c where c.id = any (l.course_ids)),
            'source', (select s.name from public.lead_sources s where s.id = l.source_id),
            'rating', l.rating,
            'area', nullif(public.ai_mask(l.area), ''),
            'owner', people ->> l.assigned_to::text,
            'call_attempts', l.call_attempts,
            'last_talk', to_char(l.last_contacted_at at time zone tz, 'YYYY-MM-DD HH24:MI'),
            'next_call', to_char(l.next_follow_up_at at time zone tz, 'YYYY-MM-DD HH24:MI'),
            'next_call_missed', l.next_follow_up_at < now(),
            'notes', nullif(left(public.ai_mask(l.notes), 1500), ''))),
        'events', ev_json,
        'answered_hours', hours,
        'similar_leads', similar_,
        'window_days', win));
end
$$;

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
        select m.created_at, m.uploaded_by, null::uuid, 'voice_note',
               jsonb_build_object('minutes', round(m.duration_sec / 60.0, 1), 'about', m.context, 'text', left(public.ai_mask(m.transcript), 600))
        from public.lead_media m where m.lead_id = p_lead_id and m.deleted_at is null and m.transcript_status = 'done'
          and length(btrim(m.transcript)) >= 3 and m.created_at between since and until_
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

create or replace function private.ai_chance_changed(p_lead_id uuid, p_since timestamptz)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select p_since is null
        or exists (select 1 from public.call_logs c where c.lead_id = p_lead_id and c.deleted_at is null and c.created_at > p_since)
        or exists (select 1 from public.lead_activity a where a.lead_id = p_lead_id and a.created_at > p_since
                   and a.action in ('note', 'note_added', 'note_edited', 'visit_done', 'visit_planned', 'visit_missed', 'stage',
                                    'stage_changed', 'reopened', 'assigned', 'handover', 'fee_payment', 'paper_received'))
        or exists (select 1 from public.lead_media m where m.lead_id = p_lead_id and m.deleted_at is null and m.transcribed_at > p_since)
$$;

create or replace function public.media_worker_done(p_id uuid, p_text text, p_segments jsonb default null, p_seconds integer default null,
    p_error text default null, p_again boolean default true)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    m public.lead_media;
begin
    select * into m from public.lead_media where id = p_id and transcript_status = 'pending' for update;
    if m.id is null then
        return;
    end if;
    if p_text is null then
        update public.lead_media set transcript_error = left(p_error, 300),
            transcript_status = case when not p_again or transcript_tries >= 3 then 'failed' else 'pending' end
        where id = m.id;
        return;
    end if;
    update public.lead_media set transcript_status = 'done', transcript = left(p_text, 200000), segments = coalesce(p_segments, '[]'),
        transcript_error = null, transcribed_at = now() where id = m.id;
    insert into private.voice_seconds (tenant_id, month, seconds)
    values (m.institution_id, date_trunc('month', now() at time zone 'Asia/Dhaka')::date, greatest(coalesce(p_seconds, m.duration_sec), 1))
    on conflict (tenant_id, month) do update set seconds = private.voice_seconds.seconds + excluded.seconds;
    if length(btrim(p_text)) >= 3 then
        perform private.ai_chance_auto(m.institution_id, m.lead_id);
    end if;
end
$$;

create or replace function private.sup_notes_collect(p_institution_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    n integer;
begin
    with ins as (
        insert into public.note_insights (institution_id, source, source_id, lead_id, user_id, note_at, text_hash)
        select p_institution_id, 'call', c.id::text, c.lead_id, c.user_id, c.called_at, md5(lower(btrim(c.notes)))
        from public.call_logs c
        where c.institution_id = p_institution_id and c.deleted_at is null and length(btrim(coalesce(c.notes, ''))) >= 3
          and c.called_at > now() - interval '2 days'
        union all
        select p_institution_id, 'note', a.id::text, a.lead_id, a.user_id, a.created_at,
               md5(lower(btrim(coalesce(a.details ->> 'text', a.details ->> 'note'))))
        from public.lead_activity a
        where a.institution_id = p_institution_id and a.action in ('note', 'note_added') and a.created_at > now() - interval '2 days'
          and length(btrim(coalesce(a.details ->> 'text', a.details ->> 'note', ''))) >= 3
        union all
        select p_institution_id, 'voice', m.id::text, m.lead_id, m.uploaded_by, m.created_at, md5(lower(btrim(m.transcript)))
        from public.lead_media m
        where m.institution_id = p_institution_id and m.deleted_at is null and m.transcribed_at > now() - interval '2 days'
          and length(btrim(m.transcript)) >= 3
        on conflict (institution_id, source, source_id) do nothing
        returning 1)
    select count(*) into n from ins;
    return n;
end
$$;

create or replace function private.sup_notes_todo(p_institution_id uuid, p_job uuid, p_limit integer default 20)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    tz text := coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka');
    who uuid;
    lim integer := least(coalesce(p_limit, 20), private.sup_notes_left(p_institution_id));
    out_ jsonb;
begin
    if lim <= 0 then
        return null;
    end if;
    select n.user_id into who from public.note_insights n
    where n.institution_id = p_institution_id and n.status = 'pending' order by n.note_at limit 1;
    if not found then
        return null;
    end if;
    with pick as (
        select distinct on (n.text_hash) n.id, n.text_hash
        from public.note_insights n
        where n.institution_id = p_institution_id and n.status = 'pending' and n.user_id is not distinct from who
        order by n.text_hash, n.note_at
        limit lim
    ), mark as (
        update public.note_insights n set status = 'working', job_id = p_job, tries = n.tries + 1, read_at = now()
        from pick where n.institution_id = p_institution_id and n.status = 'pending' and n.text_hash = pick.text_hash
          and n.user_id is not distinct from who
        returning n.id, n.text_hash, n.source, n.source_id, n.note_at, n.lead_id
    )
    select jsonb_agg(jsonb_build_object('ref', 'n' || r.rn, 'at', to_char(r.note_at at time zone tz, 'YYYY-MM-DD HH24:MI'),
                                        'kind', r.source, 'text', r.txt) order by r.rn)
    into out_
    from (select m.text_hash, min(m.note_at) as note_at, min(m.source) as source,
                 row_number() over (order by min(m.note_at)) as rn,
                 left(public.ai_mask(case when (array_agg(m.source order by m.note_at))[1] = 'call'
                     then (select c.notes from public.call_logs c where c.id::text = (array_agg(m.source_id order by m.note_at))[1])
                     when (array_agg(m.source order by m.note_at))[1] = 'voice'
                     then (select v.transcript from public.lead_media v where v.id::text = (array_agg(m.source_id order by m.note_at))[1])
                     else (select coalesce(a.details ->> 'text', a.details ->> 'note') from public.lead_activity a
                           where a.id::text = (array_agg(m.source_id order by m.note_at))[1]) end), 1000) as txt
          from mark m group by m.text_hash) r;
    -- refs → hashes, for the answer
    return jsonb_build_object('user', private.sup_first_name(who), 'today', to_char(now() at time zone tz, 'YYYY-MM-DD'),
        'weekday', to_char(now() at time zone tz, 'FMDay'), 'notes', coalesce(out_, '[]'),
        'refs', (select jsonb_object_agg('n' || rn, text_hash) from (
                     select text_hash, row_number() over (order by min(note_at)) as rn
                     from public.note_insights where job_id = p_job and status = 'working' group by text_hash) x));
end
$$;
