-- Undo D319.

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

drop index public.lead_events_client_idx;
alter table public.lead_events drop column client_id;
