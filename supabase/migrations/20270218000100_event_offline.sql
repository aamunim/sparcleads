-- D319: leads captured at an event without internet, sent later (§6.5.4).

alter table public.lead_events add column client_id uuid;
create unique index lead_events_client_idx on public.lead_events (institution_id, event_id, client_id) where client_id is not null;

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
    -- a lead written down without internet keeps its own time; its id stops it from being counted twice (D319)
    v_client uuid := case when p_channel = 'staff' then nullif(p ->> 'client_id', '')::uuid end;
    v_at timestamptz := case when p_channel = 'staff' then least((p ->> 'captured_at')::timestamptz, now()) end;
begin
    v_at := coalesce(v_at, now());
    v_course := (select c.id from public.courses c where c.institution_id = e.institution_id and c.is_active
                 and c.id::text = p ->> 'course_id' and (cardinality(e.course_ids) = 0 or c.id = any (e.course_ids)));
    v_note := nullif(concat_ws(E'\n', nullif(btrim(coalesce(p ->> 'note', '')), ''),
        case when nullif(p ->> 'education', '') is not null then 'Education: ' || (p ->> 'education') end), '');
    if known is not null then
        insert into public.lead_events (institution_id, lead_id, event_id, channel, is_new, rating, captured_by, captured_at, client_id)
        values (e.institution_id, known, e.id, p_channel, false, v_rating, p_by, v_at, v_client);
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
    insert into public.lead_events (institution_id, lead_id, event_id, channel, is_new, rating, captured_by, captured_at, client_id)
    values (e.institution_id, v_id, e.id, p_channel, true, v_rating, p_by, v_at, v_client);
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (e.institution_id, v_id, p_by, 'event_captured', jsonb_build_object('event_id', e.id, 'event', e.name, 'channel', p_channel));
    return jsonb_build_object('lead_id', v_id, 'is_new', true);
end
$$;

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
    v_client uuid := nullif(p ->> 'client_id', '')::uuid;
    v_at timestamptz := (p ->> 'captured_at')::timestamptz;
    r record;
begin
    select * into e from public.events where id = p_event and institution_id = public.current_institution_id();
    if e.id is null or not public.can_write() or not (private.events_can('manage') or (private.events_can('capture')
        and exists (select 1 from public.event_staff s where s.event_id = e.id and s.user_id = auth.uid()))) then
        raise exception 'You are not on the staff of this event.' using errcode = '42501';
    end if;
    if v_client is not null then
        -- the phone may send the same lead twice when the answer got lost on the way
        perform pg_advisory_xact_lock(hashtextextended('event_capture:' || v_client, 0));
        select x.lead_id, x.is_new, l.name into recent
        from public.lead_events x join public.leads l on l.id = x.lead_id
        where x.institution_id = e.institution_id and x.event_id = e.id and x.client_id = v_client;
        if recent.lead_id is not null then
            return jsonb_build_object('ok', true, 'lead_id', recent.lead_id, 'is_new', recent.is_new, 'name', recent.name, 'repeat', true);
        end if;
    end if;
    if v_at is not null then
        -- written down without internet: it counts when the event was open at that time
        if v_at not between e.start_at - interval '1 hour' and least(e.end_at + interval '24 hours', coalesce(e.closed_at, 'infinity'))
            or v_at > now() + interval '10 minutes' or v_at < now() - interval '30 days' then
            raise exception 'This was saved on the phone when the event was not open.' using errcode = '22023';
        end if;
    elsif not private.event_live(e) then
        raise exception 'Capture is closed for this event.' using errcode = '22023';
    end if;
    if v_phone is null then
        raise exception 'Enter a valid mobile number (01XXXXXXXXX).' using errcode = '22023';
    end if;
    if v_at is null and not coalesce((p ->> 'again')::boolean, false) then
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
    -- the leads were already shared out: this late one goes to somebody too
    if e.status = 'closed' and e.assign_mode = 'share' and (out ->> 'is_new')::boolean then
        perform set_config('app.lead_system_write', 'on', true);
        for r in select (x ->> 'user_id')::uuid as u, (x ->> 'leads')::int as n from jsonb_array_elements(private.event_share(e, true)) x loop
            perform private.notify_i18n(e.institution_id, r.u, 'auto_assigned', jsonb_build_object(
                'en', jsonb_build_object('title', '🎪 You got ' || r.n || ' leads from ' || e.name, 'body', ''),
                'bn', jsonb_build_object('title', '🎪 ' || e.name || ' থেকে আপনি ' || r.n || 'টি লিড পেয়েছেন', 'body', '')),
                jsonb_build_object('route', '/leads'), 'event_late:' || e.id);
        end loop;
        perform set_config('app.lead_system_write', 'off', true);
    end if;
    return out || jsonb_build_object('ok', true,
        'name', (select l.name from public.leads l where l.id = (out ->> 'lead_id')::uuid),
        'visible', (select public.can_edit_lead(l.institution_id, l.assigned_to) or l.assigned_to = auth.uid()
                    from public.leads l where l.id = (out ->> 'lead_id')::uuid));
end
$$;
