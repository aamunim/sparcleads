-- Per-person quiet hours (§2.35 review additions, D265): on More → My quiet hours a person adds
-- their own quiet window. It is joined to the institution's window (never narrower): a normal
-- notice waits until both are over, an urgent one goes at once.

alter table public.notification_prefs
    add column quiet_start time,
    add column quiet_end time,
    add constraint notification_prefs_quiet_pair check ((quiet_start is null) = (quiet_end is null) and (quiet_start is null or quiet_start <> quiet_end));

-- When a window [s, e) in zone tz is over, for a moment inside it; p_at when outside.
create or replace function private.window_end(p_start time, p_end time, p_tz text, p_at timestamptz)
returns timestamptz
language plpgsql
immutable
set search_path = ''
as $$
declare
    local timestamp := p_at at time zone p_tz;
    t time := local::time;
    end_local timestamp;
begin
    if p_start is null or p_end is null or p_start = p_end then
        return p_at;
    end if;
    if not (case when p_start < p_end then t >= p_start and t < p_end else t >= p_start or t < p_end end) then
        return p_at;
    end if;
    end_local := date_trunc('day', local) + p_end;
    if end_local <= local then
        end_local := end_local + interval '1 day';
    end if;
    return end_local at time zone p_tz;
end
$$;

-- The institution's quiet hours joined with the person's own: moves on until neither window holds.
create or replace function private.quiet_until_for(p_institution_id uuid, p_user_id uuid, p_at timestamptz)
returns timestamptz
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    tz text := coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka');
    s time;
    e time;
    t timestamptz := p_at;
    nxt timestamptz;
begin
    select quiet_start, quiet_end into s, e from public.notification_prefs
    where institution_id = p_institution_id and user_id = p_user_id;
    for i in 1..4 loop
        nxt := private.window_end(s, e, tz, private.quiet_until(p_institution_id, t));
        exit when nxt = t;
        t := nxt;
    end loop;
    return t;
end
$$;

create or replace function private.notify(
    p_institution_id uuid,
    p_user_id uuid,
    p_kind text,
    p_title text,
    p_body text default '',
    p_data jsonb default '{}',
    p_dedupe text default null,
    p_urgent boolean default false)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    k public.notification_kinds;
    settings jsonb;
    inst_name text;
    title text := btrim(p_title);
    urgent boolean := p_urgent;
    new_id uuid;
begin
    if p_user_id is null or p_institution_id is null then
        return null;
    end if;
    select * into k from public.notification_kinds where key = p_kind;
    if k.key is null then
        raise exception 'Unknown notification kind: %', p_kind using errcode = '22023';
    end if;
    if k.module_key is not null and not private.module_enabled(p_institution_id, k.module_key) then
        return null;
    end if;
    if not exists (
        select 1 from public.memberships m join public.institutions i on i.id = m.institution_id
        where m.institution_id = p_institution_id and m.user_id = p_user_id and m.status = 'active'
          and i.status not in ('suspended', 'deleted', 'pending_deletion')) then
        return null;
    end if;
    if k.switchable then
        settings := private.setting(p_institution_id, 'notifications');
        if (settings -> 'kinds' ->> p_kind) = 'false' then
            return null;
        end if;
        if exists (select 1 from public.notification_prefs
                   where institution_id = p_institution_id and user_id = p_user_id and p_kind = any (muted)) then
            return null;
        end if;
        if p_kind = 'assigned' and coalesce((settings ->> 'assigned_in_quiet_hours')::boolean, false) then
            urgent := true;
        end if;
    end if;
    if (select count(*) from public.memberships where user_id = p_user_id and status = 'active') > 1 then
        select name into inst_name from public.institutions where id = p_institution_id;
        title := left(inst_name || ': ' || title, 120);
    end if;

    insert into public.notifications (institution_id, user_id, kind, title, body, data, dedupe, urgent, deliver_after)
    values (p_institution_id, p_user_id, p_kind, left(title, 120), left(coalesce(p_body, ''), 400),
            coalesce(p_data, '{}'), p_dedupe, urgent,
            case when urgent then now() else private.quiet_until_for(p_institution_id, p_user_id, now()) end)
    on conflict (institution_id, user_id, dedupe) where dedupe is not null do nothing
    returning id into new_id;

    if new_id is not null and (select deliver_after <= now() from public.notifications where id = new_id) then
        perform private.push_dispatch();
    end if;
    return new_id;
end
$$;


-- The institution's quiet hours and mine (null = none of my own).
create or replace function public.my_quiet_hours()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'institution', private.setting(public.current_institution_id(), 'quiet_hours'),
        'mine', (select jsonb_build_object('start', to_char(p.quiet_start, 'HH24:MI'), 'end', to_char(p.quiet_end, 'HH24:MI'))
                 from public.notification_prefs p
                 where p.institution_id = public.current_institution_id() and p.user_id = auth.uid() and p.quiet_start is not null))
    where public.current_institution_id() is not null and public.is_active_member()
$$;

-- Sets my own quiet hours ("HH:MM"), or clears them with nulls.
create or replace function public.set_my_quiet_hours(p_start text, p_end text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    s time;
    e time;
begin
    if public.current_institution_id() is null or not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    if (p_start is null) <> (p_end is null) then
        raise exception 'Choose both a start and an end.' using errcode = '22023';
    end if;
    if p_start is not null then
        if p_start !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or p_end !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then
            raise exception 'Times are like 22:00.' using errcode = '22023';
        end if;
        s := p_start::time;
        e := p_end::time;
        if s = e then
            raise exception 'The start and the end must differ.' using errcode = '22023';
        end if;
    end if;
    insert into public.notification_prefs (institution_id, user_id, quiet_start, quiet_end, updated_at)
    values (public.current_institution_id(), auth.uid(), s, e, now())
    on conflict (institution_id, user_id) do update set quiet_start = excluded.quiet_start, quiet_end = excluded.quiet_end, updated_at = now();
    return public.my_quiet_hours();
end
$$;

revoke all on function public.my_quiet_hours(), public.set_my_quiet_hours(text, text) from public, anon;
grant execute on function public.my_quiet_hours(), public.set_my_quiet_hours(text, text) to authenticated;
