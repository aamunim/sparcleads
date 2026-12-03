-- 2-P: working days, office hours and holidays (§2.46 and review additions). The app's next-call and
-- date chips skip days off and holidays; saving a holiday says how many next calls and visits fall on
-- it. Decision D127.

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('office_calendar',
     '{"type": "object", "additionalProperties": false, "properties": {
        "working_days": {"type": "array", "items": {"type": "integer", "minimum": 1, "maximum": 7}, "minItems": 1, "maxItems": 7},
        "opens": {"type": "string", "pattern": "^([01][0-9]|2[0-3]):[0-5][0-9]$"},
        "closes": {"type": "string", "pattern": "^([01][0-9]|2[0-3]):[0-5][0-9]$"}}}',
     '{"working_days": [1, 2, 3, 4, 6, 7], "opens": "09:00", "closes": "18:00"}',
     'Working days (ISO 1 = Mon … 7 = Sun) and office hours (§2.46).', 'settings.manage');

create table public.holidays (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 60),
    start_date date not null,
    end_date date not null,
    kind text not null default 'closed' check (kind in ('closed', 'half_day')),
    opens time,
    closes time,
    is_active boolean not null default true,
    created_by uuid references auth.users (id) on delete set null default auth.uid(),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    check (end_date >= start_date and end_date <= start_date + 60),
    check (kind = 'closed' or (opens is not null and closes is not null and closes > opens))
);
create index holidays_dates_idx on public.holidays (institution_id, start_date, end_date);

alter table public.holidays enable row level security;
create policy holidays_select on public.holidays for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
revoke all on public.holidays from anon, authenticated;
grant select on public.holidays to authenticated;

-- Is this a working day (not a day off, not inside an active closed holiday)? For server jobs.
create or replace function private.is_working_day(p_institution_id uuid, p_day date)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(private.setting(p_institution_id, 'office_calendar') -> 'working_days', '[1,2,3,4,6,7]')
               @> to_jsonb(extract(isodow from p_day)::int)
       and not exists (select 1 from public.holidays h where h.institution_id = p_institution_id and h.is_active
                       and h.kind = 'closed' and p_day between h.start_date and h.end_date)
$$;

-- What the app needs: the week, the hours and the holidays between two dates.
create or replace function public.office_calendar(p_from date, p_to date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    cfg jsonb;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if p_to < p_from or p_to > p_from + 800 then
        raise exception 'Choose a shorter period.' using errcode = '22023';
    end if;
    cfg := private.setting(inst, 'office_calendar');
    return jsonb_build_object(
        'working_days', coalesce(cfg -> 'working_days', '[1,2,3,4,6,7]'),
        'opens', coalesce(cfg ->> 'opens', '09:00'),
        'closes', coalesce(cfg ->> 'closes', '18:00'),
        'time_zone', (select time_zone from public.institutions where id = inst),
        'holidays', coalesce((select jsonb_agg(jsonb_build_object('id', h.id, 'name', h.name, 'start_date', h.start_date,
                'end_date', h.end_date, 'kind', h.kind, 'opens', to_char(h.opens, 'HH24:MI'), 'closes', to_char(h.closes, 'HH24:MI'),
                'is_active', h.is_active) order by h.start_date, h.name)
            from public.holidays h
            where h.institution_id = inst and h.end_date >= p_from and h.start_date <= p_to), '[]'));
end
$$;

-- Add or change a holiday (admins). Answers the id, an overlapping holiday's name, and how many next
-- calls and visits already fall on it (they are not moved).
create or replace function public.holiday_save(p_id uuid, p_row jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text;
    v_name text := btrim(coalesce(p_row ->> 'name', ''));
    v_start date;
    v_end date;
    v_kind text := coalesce(p_row ->> 'kind', 'closed');
    v_opens time;
    v_closes time;
    old public.holidays;
    v_id uuid;
    overlap text;
begin
    if inst is null or not public.can_write() or not public.has_permission('settings.manage') then
        raise exception 'Only an admin can change holidays.' using errcode = '42501';
    end if;
    if v_name = '' or length(v_name) > 60 then
        raise exception 'Please enter a name for the holiday.' using errcode = '22023';
    end if;
    begin
        v_start := (p_row ->> 'start_date')::date;
    exception when others then
        raise exception 'Start date must look like 2026-03-30.' using errcode = '22023';
    end;
    if v_start is null then
        raise exception 'Start date must look like 2026-03-30.' using errcode = '22023';
    end if;
    begin
        v_end := coalesce((p_row ->> 'end_date')::date, v_start);
    exception when others then
        raise exception 'End date must look like 2026-03-30.' using errcode = '22023';
    end;
    if v_end < v_start then
        raise exception 'End date cannot be before the start date.' using errcode = '22023';
    end if;
    if v_end > v_start + 60 then
        raise exception 'A holiday can be at most 60 days long.' using errcode = '22023';
    end if;
    if v_kind not in ('closed', 'half_day') then
        raise exception 'Unknown kind.' using errcode = '22023';
    end if;
    if v_kind = 'half_day' then
        begin
            v_opens := (p_row ->> 'opens')::time;
            v_closes := (p_row ->> 'closes')::time;
        exception when others then
            raise exception 'Office hours must look like 09:00 and 13:00.' using errcode = '22023';
        end;
        if v_opens is null or v_closes is null then
            raise exception 'Office hours must look like 09:00 and 13:00.' using errcode = '22023';
        end if;
        if v_closes <= v_opens then
            raise exception 'Closing time must be after opening time.' using errcode = '22023';
        end if;
    end if;
    if p_id is not null then
        select * into old from public.holidays where id = p_id and institution_id = inst for update;
        if old.id is null then
            raise exception 'Holiday not found.' using errcode = 'P0002';
        end if;
        update public.holidays set name = v_name, start_date = v_start, end_date = v_end, kind = v_kind,
            opens = v_opens, closes = v_closes, is_active = coalesce((p_row ->> 'is_active')::boolean, is_active), updated_at = now()
        where id = p_id returning id into v_id;
    else
        insert into public.holidays (institution_id, name, start_date, end_date, kind, opens, closes, is_active)
        values (inst, v_name, v_start, v_end, v_kind, v_opens, v_closes, coalesce((p_row ->> 'is_active')::boolean, true))
        returning id into v_id;
    end if;
    insert into public.audit_log (institution_id, actor_id, action, object_kind, object_id, before, after)
    values (inst, auth.uid(), case when p_id is null then 'holiday.create' else 'holiday.update' end, 'holiday', v_id,
        case when old.id is not null then to_jsonb(old) end, (select to_jsonb(h) from public.holidays h where h.id = v_id));
    select h.name into overlap from public.holidays h
    where h.institution_id = inst and h.id <> v_id and h.is_active and h.start_date <= v_end and h.end_date >= v_start
    order by h.start_date limit 1;
    tz := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    return jsonb_build_object('id', v_id, 'overlaps', overlap,
        'follow_ups', (select count(*) from public.follow_ups f join public.leads l on l.id = f.lead_id
                       where f.institution_id = inst and f.status = 'pending' and l.deleted_at is null
                         and (f.due_at at time zone tz)::date between v_start and v_end),
        'visits', (select count(*) from public.lead_visits v
                   where v.institution_id = inst and v.status = 'planned' and (v.planned_at at time zone tz)::date between v_start and v_end));
end
$$;

create or replace function public.holiday_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    old public.holidays;
begin
    if inst is null or not public.can_write() or not public.has_permission('settings.manage') then
        raise exception 'Only an admin can change holidays.' using errcode = '42501';
    end if;
    delete from public.holidays where id = p_id and institution_id = inst returning * into old;
    if old.id is null then
        raise exception 'Holiday not found.' using errcode = 'P0002';
    end if;
    insert into public.audit_log (institution_id, actor_id, action, object_kind, object_id, before)
    values (inst, auth.uid(), 'holiday.delete', 'holiday', old.id, to_jsonb(old));
end
$$;

revoke execute on function private.is_working_day(uuid, date) from public, anon, authenticated;
revoke execute on function public.office_calendar(date, date), public.holiday_save(uuid, jsonb), public.holiday_delete(uuid) from public, anon;
grant execute on function public.office_calendar(date, date), public.holiday_save(uuid, jsonb), public.holiday_delete(uuid) to authenticated;
