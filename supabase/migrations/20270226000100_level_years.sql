-- D328: academic years per level (§3.2 0.10; continues D131). A year may belong to one level ("School", "College"): then only the
-- classes of that level use it. A level without years of its own uses the shared ones, so nothing changes until one is added.

-- The current year of a level: its own, else the shared one.
create or replace function private.level_year(p_institution_id uuid, p_level_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
    select id from public.academic_years
    where institution_id = p_institution_id and is_current and (level_id is null or level_id = p_level_id)
    order by level_id nulls last limit 1
$$;

-- The year to use for a level when a lead or a form has p_year_id: the same one while it fits, else the current year of the level.
-- It does not fit when it belongs to another level, or when it is the shared current year and the level has its own.
create or replace function private.fitting_year(p_institution_id uuid, p_level_id uuid, p_year_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(case when y.id is not null and (y.level_id = p_level_id or y.level_id is null and not y.is_current) then y.id
                         else private.level_year(p_institution_id, p_level_id) end, p_year_id)
    from (select 1) one left join public.academic_years y on y.id = p_year_id and y.institution_id = p_institution_id
$$;

-- The level of a lead: of the class it is followed up for, else of its first class.
create or replace function private.lead_level(p_course_ids uuid[], p_course_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
    select level_id from public.courses where id = coalesce(p_course_id, p_course_ids[1])
$$;

-- A new lead gets the shared year first (its classes are saved after it); its classes then decide. A year that somebody chose for
-- later, and an admitted student, are left alone.
create or replace function private.leads_level_year()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.admitted_at is null and new.academic_year_id is not distinct from old.academic_year_id
       and exists (select 1 from public.academic_years where institution_id = new.institution_id and level_id is not null) then
        new.academic_year_id := private.fitting_year(new.institution_id, private.lead_level(new.course_ids, new.pipeline_course_id),
            new.academic_year_id);
    end if;
    return new;
end
$$;
create trigger leads_3_level_year before update of course_ids, pipeline_course_id on public.leads
    for each row execute function private.leads_level_year();

create or replace function private.current_year(p_institution_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
    select id from public.academic_years
    where institution_id = p_institution_id and is_current and level_id is null
$$;

create or replace function private.batches_default_year()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.academic_year_id is null then
        new.academic_year_id := private.level_year(new.institution_id,
            (select level_id from public.courses where id = new.course_id));
    end if;
    return new;
end
$$;

create or replace function public.academic_years_list()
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
    return coalesce((select jsonb_agg(jsonb_build_object('id', y.id, 'name', y.name, 'start_date', y.start_date,
            'end_date', y.end_date, 'admission_opens', y.admission_opens, 'admission_closes', y.admission_closes,
            'status', y.status, 'is_current', y.is_current, 'level_id', y.level_id, 'level', v.name,
            'leads', (select count(*) from public.leads l where l.academic_year_id = y.id and l.deleted_at is null and l.merged_into is null),
            'admitted', (select count(*) from public.leads l where l.academic_year_id = y.id and l.admitted_at is not null
                         and l.deleted_at is null and l.merged_into is null))
        order by y.start_date desc, y.name)
        from public.academic_years y left join public.institution_levels v on v.id = y.level_id
        where y.institution_id = inst), '[]');
end
$$;

create or replace function public.academic_year_save(p_id uuid, p_row jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_name text := btrim(coalesce(p_row ->> 'name', ''));
    v_start date;
    v_end date;
    v_opens date;
    v_closes date;
    v_status text := coalesce(p_row ->> 'status', 'open');
    old public.academic_years;
    v_id uuid;
    v_flow public.approval_flows;
    v_level uuid;
begin
    if inst is null or not public.can_write() or not public.has_permission('year.manage') and not private.approval_replaying() then
        raise exception 'Only an admin can change academic years.' using errcode = '42501';
    end if;
    if v_name = '' or length(v_name) > 40 then
        raise exception 'Please enter a name, e.g. 2026–27.' using errcode = '22023';
    end if;
    begin
        v_start := (p_row ->> 'start_date')::date;
        v_end := (p_row ->> 'end_date')::date;
        v_opens := (p_row ->> 'admission_opens')::date;
        v_closes := (p_row ->> 'admission_closes')::date;
    exception when others then
        raise exception 'Dates must look like 2026-07-01.' using errcode = '22023';
    end;
    if v_start is null or v_end is null then
        raise exception 'Please choose the start and end dates.' using errcode = '22023';
    end if;
    if v_end <= v_start then
        raise exception 'The end date must be after the start date.' using errcode = '22023';
    end if;
    if v_end > v_start + 800 then
        raise exception 'A year can be at most two years long.' using errcode = '22023';
    end if;
    if v_opens is not null and v_closes is not null and v_closes < v_opens then
        raise exception 'Admission must close after it opens.' using errcode = '22023';
    end if;
    if v_status not in ('planning', 'open', 'closed', 'archived') then
        raise exception 'Unknown status.' using errcode = '22023';
    end if;
    if p_id is not null then
        select * into old from public.academic_years where id = p_id and institution_id = inst for update;
        if old.id is null then
            raise exception 'Year not found.' using errcode = 'P0002';
        end if;
    end if;
    -- the level of a year (null: every level without years of its own); it stays once the year is in use
    v_level := old.level_id;
    if p_row ? 'level_id' then
        v_level := (p_row ->> 'level_id')::uuid;
        if v_level is not null and not exists (select 1 from public.institution_levels where id = v_level and institution_id = inst) then
            raise exception 'Unknown level.' using errcode = '22023';
        end if;
        if old.id is not null and v_level is distinct from old.level_id and (old.is_current
           or exists (select 1 from public.leads where academic_year_id = old.id)
           or exists (select 1 from public.batches where academic_year_id = old.id)) then
            raise exception 'This year is in use, so its level can''t change. Add a new year for the level.' using errcode = '55000';
        end if;
    end if;
    if v_status in ('closed', 'archived') and coalesce(old.status, 'open') not in ('closed', 'archived')
       and not public.has_permission('year.close') then
        raise exception 'You can''t close an admission year.' using errcode = '42501';
    end if;
    if old.status in ('closed', 'archived') and v_status in ('planning', 'open') then
        v_flow := private.approval_flow_for(inst, 'year_reopen', null, null);
        if v_flow.id is not null then
            -- the year stays closed until the flow approves; the request runs this save again
            perform private.approval_open(v_flow, 'year_reopen', old.id, null, p_row, 'Reopen the year ' || old.name, null, null);
            return old.id;
        end if;
    end if;
    if old.status in ('closed', 'archived') and v_status in ('planning', 'open') and not public.has_permission('year.reopen')
       and not private.approval_replaying() then
        raise exception 'Only someone who may reopen years can open a closed year.' using errcode = '42501';
    end if;
    begin
        if old.id is null then
            insert into public.academic_years (institution_id, name, start_date, end_date, admission_opens, admission_closes, status,
                level_id)
            values (inst, v_name, v_start, v_end, v_opens, v_closes, v_status, v_level)
            returning id into v_id;
        else
            update public.academic_years set name = v_name, start_date = v_start, end_date = v_end, admission_opens = v_opens,
                admission_closes = v_closes, status = v_status, level_id = v_level, updated_at = now()
            where id = old.id
            returning id into v_id;
        end if;
    exception when unique_violation then
        raise exception 'A year with this name already exists.' using errcode = '23505';
    end;
    perform private.audit(inst, 'academic_year.saved', 'academic_year', v_id::text,
        case when old.id is null then null else to_jsonb(old) end,
        (select to_jsonb(y) from public.academic_years y where y.id = v_id));
    return v_id;
end
$$;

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
    if y.level_id is not null and private.lead_level(l.course_ids, l.pipeline_course_id) is not null
       and y.level_id <> private.lead_level(l.course_ids, l.pipeline_course_id) then
        raise exception 'This year is for %.', (select name from public.institution_levels where id = y.level_id) using errcode = '22023';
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

create or replace function public.admission_batches(p_course_id uuid, p_year_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_year uuid;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    -- a class of a level with its own years is looked up in that level's year
    if p_year_id is not null then
        v_year := private.fitting_year(inst, (select level_id from public.courses where id = p_course_id and institution_id = inst), p_year_id);
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'start_date', b.start_date,
            'class_time', b.class_time, 'status', b.status, 'seat_capacity', b.seat_capacity,
            'taken', private.batch_taken(b.id), 'held', private.batch_held(b.id, null),
            'waiting', (select count(*) from public.waitlist_entries w where w.batch_id = b.id and w.status = 'waiting'),
            'left', case when b.seat_capacity is null then null
                         else greatest(b.seat_capacity - private.batch_taken(b.id) - private.batch_held(b.id, null), 0) end,
            'sections', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'seats', s.seat_capacity,
                                      'left', case when s.seat_capacity is null then null
                                                   else greatest(s.seat_capacity - private.section_taken(s.id), 0) end)
                                  order by s.sort_order, s.name)
                                  from public.batch_sections s where s.batch_id = b.id and s.is_active), '[]'))
        order by b.start_date nulls last, b.sort_order, b.name)
        from public.batches b
        where b.course_id = p_course_id and b.institution_id = inst and b.is_active
          and (v_year is null or b.academic_year_id is null or b.academic_year_id = v_year)), '[]');
end
$$;

create or replace function private.year_batches_to_copy(p_institution_id uuid, p_from uuid)
returns setof public.batches
language sql
stable
security definer
set search_path = ''
as $$
    select b.* from public.batches b
    left join public.academic_years y on y.id = p_from
    where b.institution_id = p_institution_id and b.is_active
      and (b.academic_year_id = p_from or b.academic_year_id is null
           and (y.level_id is null or y.level_id = (select c.level_id from public.courses c where c.id = b.course_id)))
$$;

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
    v_id := public.academic_year_save(null, (p - 'copy_batches' - 'seats_pct') || '{"status": "planning"}'
        || jsonb_build_object('level_id', src.level_id));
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
              and x.start_date > y.start_date
              and (x.level_id is null or x.level_id = y.level_id)), '[]'),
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
        where id = (p ->> 'to_year_id')::uuid and institution_id = inst and status in ('planning', 'open') and id <> y.id
          and (level_id is null or level_id = y.level_id);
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

create or replace function public.students_summary(p_year_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    month_start timestamptz := date_trunc('month', now() at time zone tz) at time zone tz;
    out jsonb;
begin
    if not public.can_see_students() then
        raise exception 'You can''t see the Students tab.' using errcode = '42501';
    end if;
    select jsonb_build_object(
            'students', count(*),
            'new_month', count(*) filter (where l.admitted_at >= month_start),
            'mine', count(*) filter (where l.assigned_to = auth.uid()),
            'papers_missing', count(*) filter (where private.papers_missing(l.id) > 0),
            'fee_due', count(*) filter (where coalesce(l.fee_due, 0) > 0),
            'steps_ready', count(*) filter (where l.wf_next_ready),
            'not_confirmed', count(*) filter (where l.wf_next is not null),
            'confirmed', count(*) filter (where l.wf_confirmed_at is not null),
            'no_section', count(*) filter (where l.admitted_section_id is null and exists (
                select 1 from public.batch_sections x where x.batch_id = l.admitted_batch_id and x.is_active)))
    into out
    from public.leads l
    where l.institution_id = inst and l.admitted_at is not null and l.deleted_at is null and l.merged_into is null
      and (p_year_id is null or l.academic_year_id = p_year_id)
      and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at);
    return out || jsonb_build_object(
        'seats', coalesce((select jsonb_agg(jsonb_build_object('batch_id', b.id, 'course', c.name, 'batch', b.name,
                    'taken', private.batch_taken(b.id), 'capacity', b.seat_capacity)
                order by c.sort_order, c.name, b.sort_order, b.name)
            from public.batches b join public.courses c on c.id = b.course_id
            where b.institution_id = inst and b.is_active and c.is_active and b.seat_capacity is not null
              and b.status <> 'closed'), '[]'),
        'years', coalesce((select jsonb_agg(jsonb_build_object('id', y.id, 'name', y.name || coalesce(' · ' || v.name, ''), 'status', y.status,
                    'is_current', y.is_current) order by y.start_date desc)
            from public.academic_years y left join public.institution_levels v on v.id = y.level_id
            where y.institution_id = inst and y.status <> 'archived'), '[]'));
end
$$;

create or replace function public.mark_admitted(p_lead_id uuid, p_course_id uuid, p_batch_id uuid default null,
    p_admitted_at timestamptz default null, p_student_ref text default null, p_note text default null,
    p_section_id uuid default null, p_custom jsonb default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    miss text := private.form_missing(inst, 'admission', jsonb_build_object('note', p_note));
    r jsonb;
begin
    if miss is not null then
        raise exception 'Please fill in %.', miss using errcode = '22023';
    end if;
    perform private.check_record_custom(inst, 'admission', p_custom);
    -- a class of a level with its own years is admitted into that level's year (D328)
    perform set_config('app.lead_system_write', 'on', true);
    update public.leads l set academic_year_id = private.fitting_year(inst, c.level_id, l.academic_year_id)
    from public.courses c
    where l.id = p_lead_id and l.institution_id = inst and l.admitted_at is null and c.id = p_course_id and c.institution_id = inst
      and l.academic_year_id is distinct from private.fitting_year(inst, c.level_id, l.academic_year_id);
    perform set_config('app.lead_system_write', 'off', true);
    r := private.admit_lead(p_lead_id, p_course_id, p_batch_id, p_admitted_at, p_student_ref, p_note, p_section_id);
    -- a student admitted to a class of one branch belongs to that branch (D290)
    update public.leads l set branch_id = c.branch_id
    from public.courses c
    where l.id = p_lead_id and l.institution_id = inst and c.id = p_course_id and c.institution_id = inst
      and c.branch_id is not null and l.branch_id is distinct from c.branch_id;
    if p_custom is not null then
        update public.leads set student_custom = jsonb_strip_nulls(p_custom) where id = p_lead_id and institution_id = inst;
    end if;
    return r;
end
$$;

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
    values (inst, l.id, p_course_id, b.id,
        private.fitting_year(inst, (select level_id from public.courses where id = p_course_id), l.academic_year_id), nullif(left(btrim(coalesce(p_note, '')), 500), ''))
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

create or replace function public.lottery_save(p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    lt public.lotteries;
    v_quotas jsonb := coalesce(p -> 'quotas', '[]');
    q jsonb;
    v_seats integer := (p ->> 'seats')::int;
begin
    if jsonb_typeof(v_quotas) <> 'array' or jsonb_array_length(v_quotas) > 10 then
        raise exception 'Up to 10 quotas.' using errcode = '22023';
    end if;
    for q in select value from jsonb_array_elements(v_quotas) loop
        if coalesce(q ->> 'key', '') !~ '^[a-z][a-z0-9_]{0,29}$' or length(btrim(coalesce(q ->> 'label', ''))) = 0
           or coalesce((q ->> 'seats')::int, -1) < 0 then
            raise exception 'Each quota needs a name and its seats.' using errcode = '22023';
        end if;
    end loop;
    if (select count(distinct value ->> 'key') from jsonb_array_elements(v_quotas)) <> jsonb_array_length(v_quotas) then
        raise exception 'Two quotas have the same name.' using errcode = '22023';
    end if;
    if v_seats is null or v_seats < 1 then
        raise exception 'Please enter the number of seats.' using errcode = '22023';
    end if;
    if (select coalesce(sum((value ->> 'seats')::int), 0) from jsonb_array_elements(v_quotas)) > v_seats then
        raise exception 'The quotas have more seats than the lottery.' using errcode = '22023';
    end if;
    if length(btrim(coalesce(p ->> 'name', ''))) = 0 then
        raise exception 'Please enter a name.' using errcode = '22023';
    end if;
    if p_id is null then
        if not (public.has_permission('lottery.manage') and public.can_write()) then
            raise exception 'You can''t manage lotteries.' using errcode = '42501';
        end if;
        if not exists (select 1 from public.courses where id = (p ->> 'course_id')::uuid and institution_id = inst) then
            raise exception 'Please choose a course.' using errcode = '22023';
        end if;
        insert into public.lotteries (institution_id, course_id, academic_year_id, name, source, seats, quotas, confirm_by, confirm_hours)
        values (inst, (p ->> 'course_id')::uuid,
            coalesce((select id from public.academic_years where id = (p ->> 'academic_year_id')::uuid and institution_id = inst),
                     private.level_year(inst, (select level_id from public.courses where id = (p ->> 'course_id')::uuid))),
            left(btrim(p ->> 'name'), 120), coalesce(p ->> 'source', 'own'), v_seats, v_quotas,
            (p ->> 'confirm_by')::timestamptz, coalesce((p ->> 'confirm_hours')::int, 48))
        returning * into lt;
        return lt.id;
    end if;
    lt := private.lottery_manage(p_id);
    if lt.status = 'closed' then
        raise exception 'This lottery is closed.' using errcode = '55000';
    end if;
    if lt.status = 'published' and (v_seats <> lt.seats or v_quotas <> lt.quotas or coalesce(p ->> 'source', lt.source) <> lt.source) then
        raise exception 'The seats and quotas can''t change after the result is published.' using errcode = '55000';
    end if;
    update public.lotteries set name = left(btrim(p ->> 'name'), 120), seats = v_seats, quotas = v_quotas,
        source = coalesce(p ->> 'source', source), confirm_by = (p ->> 'confirm_by')::timestamptz,
        confirm_hours = coalesce((p ->> 'confirm_hours')::int, confirm_hours)
    where id = lt.id;
    -- published winners keep their own deadline unless the lottery's one moves
    if lt.status = 'published' and (p ->> 'confirm_by')::timestamptz is distinct from lt.confirm_by then
        update public.lottery_entries set confirm_by = (p ->> 'confirm_by')::timestamptz
        where lottery_id = lt.id and result = 'won' and confirm_by is not distinct from lt.confirm_by;
    end if;
    return lt.id;
end
$$;

create or replace function public.test_save(p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    t public.admission_tests;
    v_rooms jsonb := coalesce(p -> 'rooms', '[]');
begin
    if length(btrim(coalesce(p ->> 'name', ''))) = 0 then
        raise exception 'Please enter a name.' using errcode = '22023';
    end if;
    if jsonb_typeof(v_rooms) <> 'array' or exists (select 1 from jsonb_array_elements(v_rooms) r
            where length(btrim(coalesce(r ->> 'name', ''))) = 0 or coalesce((r ->> 'seats')::int, 0) < 1) then
        raise exception 'Each room needs a name and its seats.' using errcode = '22023';
    end if;
    if p_id is null then
        if not (public.has_permission('tests.manage') and public.can_write()) then
            raise exception 'You can''t manage tests.' using errcode = '42501';
        end if;
        if not exists (select 1 from public.courses where id = (p ->> 'course_id')::uuid and institution_id = inst) then
            raise exception 'Please choose a course.' using errcode = '22023';
        end if;
        insert into public.admission_tests (institution_id, course_id, academic_year_id, name, held_at, centre, rooms, capacity,
            total_marks, tie_rule, card_prefix)
        values (inst, (p ->> 'course_id')::uuid,
            coalesce((select id from public.academic_years where id = (p ->> 'academic_year_id')::uuid and institution_id = inst),
                     private.level_year(inst, (select level_id from public.courses where id = (p ->> 'course_id')::uuid))),
            left(btrim(p ->> 'name'), 120), (p ->> 'held_at')::timestamptz, nullif(left(btrim(coalesce(p ->> 'centre', '')), 200), ''),
            v_rooms, (p ->> 'capacity')::int, coalesce((p ->> 'total_marks')::numeric, 100), coalesce(p ->> 'tie_rule', 'admit_card'),
            upper(coalesce(p ->> 'card_prefix', '')))
        returning * into t;
        return t.id;
    end if;
    t := private.test_manage(p_id);
    if (p ->> 'total_marks')::numeric < (select max(marks) from public.test_marks where test_id = t.id) then
        raise exception 'Some marks are above the new total.' using errcode = '22023';
    end if;
    if (p ->> 'capacity')::int < (select count(*) from public.test_marks where test_id = t.id) then
        raise exception 'More candidates than the new capacity.' using errcode = '22023';
    end if;
    update public.admission_tests set name = left(btrim(p ->> 'name'), 120), held_at = (p ->> 'held_at')::timestamptz,
        centre = nullif(left(btrim(coalesce(p ->> 'centre', '')), 200), ''), rooms = v_rooms, capacity = (p ->> 'capacity')::int,
        total_marks = coalesce((p ->> 'total_marks')::numeric, total_marks), tie_rule = coalesce(p ->> 'tie_rule', tie_rule),
        card_prefix = upper(coalesce(p ->> 'card_prefix', card_prefix))
    where id = t.id;
    return t.id;
end
$$;

create or replace function public.set_admission_placement(p_lead_id uuid, p_course_id uuid, p_batch_id uuid, p_section_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    c public.courses;
    b public.batches;
    s public.batch_sections;
    cfg jsonb := coalesce(private.setting(inst, 'admission'), '{}');
    taken integer;
    v_from text;
    v_to text;
begin
    if not public.can_officer() then
        raise exception 'The Admission Officer does these steps.' using errcode = '42501';
    end if;
    l := private.fee_lead(p_lead_id);
    if l.admitted_at is null or private.stage_kind(l.stage_id) <> 'won' then
        raise exception 'Only an admitted student can be moved.' using errcode = '55000';
    end if;
    select * into c from public.courses where id = p_course_id and institution_id = inst and is_active;
    if c.id is null then
        raise exception 'Please choose a course.' using errcode = '22023';
    end if;
    select * into b from public.batches where id = p_batch_id and institution_id = inst and course_id = c.id and is_active;
    if b.id is null then
        raise exception 'This course has no open batch. Please choose a batch.' using errcode = '22023';
    end if;
    if p_section_id is not null then
        select * into s from public.batch_sections where id = p_section_id and batch_id = b.id and is_active;
        if s.id is null then
            raise exception 'This section is not part of the batch.' using errcode = '22023';
        end if;
    elsif exists (select 1 from public.batch_sections x where x.batch_id = b.id and x.is_active) then
        raise exception 'Please choose a section.' using errcode = '22023';
    end if;
    if b.id is distinct from l.admitted_batch_id then
        perform pg_advisory_xact_lock(hashtextextended('batch-seat:' || b.id::text, 0));
        taken := private.batch_taken(b.id);
        if b.seat_capacity is not null and taken >= b.seat_capacity
           and not coalesce((cfg ->> 'allow_overbooking')::boolean, false) then
            raise exception '% is full (% of % seats).', b.name, taken, b.seat_capacity using errcode = '55000';
        end if;
    end if;
    select concat_ws(' · ', oc.name, ob.name, os.name) into v_from
    from (select 1) one
    left join public.courses oc on oc.id = l.admitted_course_id
    left join public.batches ob on ob.id = l.admitted_batch_id
    left join public.batch_sections os on os.id = l.admitted_section_id;
    v_to := concat_ws(' · ', c.name, b.name, s.name);
    perform set_config('app.pipeline_action', 'on', true);
    update public.leads set admitted_course_id = c.id, admitted_batch_id = b.id, admitted_section_id = s.id,
        academic_year_id = case when c.id is distinct from l.admitted_course_id
            then private.fitting_year(inst, c.level_id, academic_year_id) else academic_year_id end,
        course_ids = case when c.id = any (course_ids) then course_ids else course_ids || c.id end
    where id = l.id;
    perform set_config('app.pipeline_action', 'off', true);
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'placement_changed', jsonb_build_object('from', v_from, 'to', v_to,
        'course_changed', c.id is distinct from l.admitted_course_id));
    perform private.refresh_workflow(l.id);
    return jsonb_build_object('place', v_to);
end
$$;

-- Settings → Academic years: the levels, the year each one uses, and which classes belong to which level.
create or replace function public.year_levels()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() or not public.has_permission('year.manage') then
        raise exception 'Only an admin can change academic years.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'levels', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'name', v.name,
                'year', (select y.name from public.academic_years y where y.id = private.level_year(inst, v.id)),
                'own', exists (select 1 from public.academic_years y where y.institution_id = inst and y.level_id = v.id and y.is_current))
                order by v.sort, v.name)
            from public.institution_levels v where v.institution_id = inst), '[]'),
        'courses', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'level_id', c.level_id)
                order by c.sort_order, c.name)
            from public.courses c where c.institution_id = inst and c.is_active), '[]'));
end
$$;

-- The classes of a level: the ones given get it, the others that had it lose it.
create or replace function public.level_courses_set(p_level_id uuid, p_course_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    ids uuid[] := coalesce(p_course_ids, '{}');
    n integer;
begin
    if inst is null or not public.can_write() or not public.has_permission('year.manage') then
        raise exception 'Only an admin can change academic years.' using errcode = '42501';
    end if;
    if not exists (select 1 from public.institution_levels where id = p_level_id and institution_id = inst) then
        raise exception 'Unknown level.' using errcode = '22023';
    end if;
    if cardinality(ids) > 500 or exists (select 1 from unnest(ids) x
            where not exists (select 1 from public.courses c where c.id = x and c.institution_id = inst)) then
        raise exception 'Unknown course.' using errcode = '22023';
    end if;
    update public.courses set level_id = case when id = any (ids) then p_level_id end, updated_at = now()
    where institution_id = inst and (id = any (ids) and level_id is distinct from p_level_id
                                     or level_id = p_level_id and is_active and not id = any (ids));
    get diagnostics n = row_count;
    if n > 0 then
        perform private.audit(inst, 'level.classes_changed', 'institution_level', p_level_id::text, null,
            jsonb_build_object('courses', to_jsonb(ids)));
    end if;
    return n;
end
$$;

-- "Move here": the open leads, waitlist and empty batches of the level go from the shared current year to the level's own year.
-- Admitted students and the batches they sit in stay where they are. p_dry only counts.
create or replace function public.year_level_move(p_id uuid, p_dry boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    y public.academic_years;
    shared uuid;
    lead_ids uuid[];
    batch_ids uuid[];
begin
    if inst is null or not public.can_write() or not public.has_permission('year.manage') then
        raise exception 'Only an admin can change academic years.' using errcode = '42501';
    end if;
    select * into y from public.academic_years where id = p_id and institution_id = inst;
    if y.id is null then
        raise exception 'Year not found.' using errcode = 'P0002';
    end if;
    if y.level_id is null then
        raise exception 'This year is for every level.' using errcode = '22023';
    end if;
    if y.status in ('closed', 'archived') then
        raise exception 'This year is closed.' using errcode = '55000';
    end if;
    shared := private.current_year(inst);
    lead_ids := array(select l.id from public.leads l
        where l.institution_id = inst and l.academic_year_id is not distinct from shared and l.admitted_at is null
          and l.deleted_at is null and l.merged_into is null
          and private.lead_level(l.course_ids, l.pipeline_course_id) = y.level_id);
    batch_ids := array(select b.id from public.batches b join public.courses c on c.id = b.course_id
        where b.institution_id = inst and b.is_active and c.level_id = y.level_id
          and (b.academic_year_id is null or b.academic_year_id = shared) and private.batch_taken(b.id) = 0);
    if not p_dry then
        perform set_config('app.lead_system_write', 'on', true);
        update public.leads set academic_year_id = y.id where id = any (lead_ids);
        perform set_config('app.lead_system_write', 'off', true);
        update public.waitlist_entries set academic_year_id = y.id
        where lead_id = any (lead_ids) and status in ('waiting', 'offered');
        update public.batches set academic_year_id = y.id where id = any (batch_ids);
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        select inst, x, auth.uid(), 'year_changed', jsonb_build_object('from', shared, 'to', y.id, 'name', y.name) from unnest(lead_ids) x;
        perform private.audit(inst, 'academic_year.level_moved', 'academic_year', y.id::text, null,
            jsonb_build_object('leads', cardinality(lead_ids), 'batches', cardinality(batch_ids)));
    end if;
    return jsonb_build_object('leads', cardinality(lead_ids), 'batches', cardinality(batch_ids));
end
$$;

-- The years one lead can move to: open ones that are shared or of the lead's level.
create or replace function public.lead_year_options(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_level uuid;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    select private.lead_level(l.course_ids, l.pipeline_course_id) into v_level from public.leads l
    where l.id = p_lead_id and l.institution_id = inst;
    return coalesce((select jsonb_agg(x order by x ->> 'start_date' desc, x ->> 'name') from jsonb_array_elements(public.academic_years_list()) x
        where x ->> 'status' in ('planning', 'open')
          and (x ->> 'level_id' is null or v_level is null or (x ->> 'level_id')::uuid = v_level)), '[]');
end
$$;

revoke execute on function public.year_levels(), public.level_courses_set(uuid, uuid[]), public.year_level_move(uuid, boolean),
    public.lead_year_options(uuid) from public, anon;
grant execute on function public.year_levels(), public.level_courses_set(uuid, uuid[]), public.year_level_move(uuid, boolean),
    public.lead_year_options(uuid) to authenticated;
revoke execute on function private.level_year(uuid, uuid), private.fitting_year(uuid, uuid, uuid), private.lead_level(uuid[], uuid),
    private.leads_level_year() from public, anon, authenticated;
