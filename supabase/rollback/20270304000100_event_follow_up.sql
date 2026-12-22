-- Rollback of D334 (run on a copy first).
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
        'institution', (select jsonb_strip_nulls(jsonb_build_object('id', i.id, 'name', i.name, 'name_bn', i.name_bn,
                'accent', b.v ->> 'accent_color', 'logo_path', b.v ->> 'logo_path'))
            from public.institutions i, (select coalesce(private.setting(e.institution_id, 'branding'), '{}') as v) b
            where i.id = e.institution_id),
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

drop function public.events_today();
drop function public.event_follow_options();
drop function private.event_morning();
drop function private.event_follow_tick();
drop function private.event_follow_sms(public.events, uuid);
drop function private.event_follow_call(public.events, uuid, boolean);
drop function private.event_call_due(public.events, boolean, timestamptz);
drop function private.event_over(public.events);
drop function private.event_share_tell(public.events, jsonb);
delete from public.notifications where kind = 'event';
delete from public.notification_kinds where key = 'event';
alter table public.sms_batches drop column event_id;
alter table public.lead_events drop column follow_call, drop column follow_sms;
alter table public.events drop column follow_sms, drop column follow_call_at, drop column follow_hot_today;
