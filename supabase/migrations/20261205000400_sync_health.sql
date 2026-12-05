-- Stage 5-D: call-log sync health, reminders ("nudges") and "Sync required" (§5.3 5.8–5.9).
-- The phone already reports its state (report_sync_status, 2-D2); this adds the screen data,
-- reminders that the phone shows once, and a switch only Owners can turn on that makes call sync
-- necessary for a person. Decisions D186–D187.

alter table public.call_sync_devices add column sim_label text check (length(sim_label) <= 60);

-- ---------------------------------------------------------------------------
-- Reminders
-- ---------------------------------------------------------------------------

create table public.app_nudges (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    kind text not null default 'sync' check (kind in ('sync')),
    reason text not null check (reason in ('not_set_up', 'sync_off', 'permission_off', 'error', 'late', 'required')),
    message text check (length(message) <= 200),
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    seen_at timestamptz,
    closed_at timestamptz
);
create index app_nudges_user_idx on public.app_nudges (institution_id, user_id, created_at desc);
alter table public.app_nudges enable row level security;
revoke all on public.app_nudges from anon, authenticated;

-- Why a person's call sync needs a look; null when it works (§5.8 status rules).
create or replace function private.sync_nudge_reason(p_institution_id uuid, p_user uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    with d as (
        select * from public.call_sync_devices
        where institution_id = p_institution_id and user_id = p_user
        order by updated_at desc limit 1)
    select case
        when not exists (select 1 from d) then 'not_set_up'
        when (select not enabled from d) then 'sync_off'
        when (select permission <> 'granted' from d) then 'permission_off'
        when (select last_error is not null from d) then 'error'
        when (select last_sync_at is null or last_sync_at < now() - interval '24 hours' or coalesce(waiting, 0) >= 20 from d) then 'late'
        end
$$;

-- ---------------------------------------------------------------------------
-- Sync health (§5.8)
-- ---------------------------------------------------------------------------

-- Who the caller may see: everyone for settings.manage / users.manage, else themself and their team.
create or replace function private.sync_health_people(p_institution_id uuid)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
    select m.user_id from public.memberships m
    where m.institution_id = p_institution_id and m.status = 'active'
      and (public.has_permission('settings.manage') or public.has_permission('users.manage')
           or m.user_id = auth.uid()
           or (public.has_permission('leads.view_team') and m.team_lead_id = auth.uid()))
$$;

create or replace function public.call_sync_health()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    today date := (now() at time zone private.inst_tz(public.current_institution_id()))::date;
begin
    if not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    if not (public.has_permission('settings.manage') or public.has_permission('users.manage') or public.has_permission('leads.view_team')) then
        raise exception 'Only admins and Team Leaders can see sync health.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'can_remind', public.current_role_key() = 'owner' or public.has_permission('settings.manage'),
        'can_require', public.current_role_key() = 'owner',
        'rows', (
            select coalesce(jsonb_agg(x order by x ->> 'name'), '[]') from (
                select jsonb_build_object(
                    'user_id', m.user_id,
                    'name', private.person_name(m.user_id),
                    'role', m.role_key,
                    'team_lead', private.person_name(m.team_lead_id),
                    'allowed', private.can_user_sync_calls(inst, m.user_id),
                    'required', m.call_sync_required,
                    'device_id', d.device_id,
                    'device_label', d.device_label,
                    'app_version', d.app_version,
                    'permission', d.permission,
                    'enabled', d.enabled,
                    'sim_label', d.sim_label,
                    'waiting', d.waiting,
                    'last_sync_at', d.last_sync_at,
                    'last_error', d.last_error,
                    'reported_at', d.updated_at,
                    'calls_today', (select count(*) from public.call_logs c where c.institution_id = inst and c.user_id = m.user_id
                        and c.phone_verified and c.deleted_at is null
                        and (c.called_at at time zone private.inst_tz(inst))::date = today),
                    'last_phone_call', (select max(c.called_at) from public.call_logs c where c.institution_id = inst
                        and c.user_id = m.user_id and c.phone_verified),
                    'nudge', (select jsonb_build_object('created_at', n.created_at, 'seen_at', n.seen_at, 'open', n.closed_at is null)
                        from public.app_nudges n where n.institution_id = inst and n.user_id = m.user_id
                        order by n.created_at desc limit 1)) as x
                from public.memberships m
                left join public.call_sync_devices d on d.institution_id = inst and d.user_id = m.user_id
                where m.institution_id = inst and m.user_id in (select private.sync_health_people(inst))
            ) y)
    );
end
$$;

-- Remove an old phone from the list; its saved calls stay.
create or replace function public.forget_sync_device(p_user uuid, p_device_id text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.is_active_member() or p_user not in (select private.sync_health_people(inst)) then
        raise exception 'You can''t change this person''s phones.' using errcode = '42501';
    end if;
    delete from public.call_sync_devices where institution_id = inst and user_id = p_user and device_id = p_device_id;
end
$$;

-- ---------------------------------------------------------------------------
-- Reminders (§5.9)
-- ---------------------------------------------------------------------------

create or replace function private.sync_nudge_send(p_institution_id uuid, p_user uuid, p_reason text, p_message text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.app_nudges set closed_at = now()
    where institution_id = p_institution_id and user_id = p_user and closed_at is null;
    insert into public.app_nudges (institution_id, user_id, reason, message, created_by)
    values (p_institution_id, p_user, p_reason, nullif(left(btrim(p_message), 200), ''), auth.uid());
    perform private.notify_i18n(p_institution_id, p_user, 'sync_nudge',
        jsonb_build_object('en', jsonb_build_object('title', '📞 Turn on Call log sync',
                                                    'body', coalesce(nullif(btrim(p_message), ''), 'Open the app to set it up.')),
                           'bn', jsonb_build_object('title', '📞 কল লগ সিঙ্ক চালু করুন',
                                                    'body', coalesce(nullif(btrim(p_message), ''), 'চালু করতে অ্যাপ খুলুন।'))),
        jsonb_build_object('route', '/call-sync'), 'sync_nudge:' || p_user || ':' || extract(epoch from now())::bigint, false);
end
$$;

-- Owners and admins remind people; 15 minutes between reminders to the same person.
create or replace function public.send_sync_nudge(p_user_ids uuid[], p_message text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    u uuid;
    sent integer := 0;
    cool integer := 0;
    nope integer := 0;
begin
    if not public.is_active_member() or not public.institution_writable()
       or not (public.current_role_key() = 'owner' or public.has_permission('settings.manage')) then
        raise exception 'Only Owners and admins can send reminders.' using errcode = '42501';
    end if;
    if length(coalesce(p_message, '')) > 200 then
        raise exception 'Keep the message to 200 letters.' using errcode = '22023';
    end if;
    for u in select distinct x from unnest(p_user_ids) x loop
        if not exists (select 1 from public.memberships m where m.institution_id = inst and m.user_id = u and m.status = 'active')
           or not private.can_user_sync_calls(inst, u) then
            nope := nope + 1;
        elsif exists (select 1 from public.app_nudges n where n.institution_id = inst and n.user_id = u
                      and n.created_at > now() - interval '15 minutes') then
            cool := cool + 1;
        else
            perform private.sync_nudge_send(inst, u, coalesce(private.sync_nudge_reason(inst, u), 'late'), p_message);
            sent := sent + 1;
        end if;
    end loop;
    return jsonb_build_object('sent', sent, 'cooldown', cool, 'not_allowed', nope);
end
$$;

-- The phone asks on Home: an open reminder, and whether sync is required for me.
create or replace function public.my_open_nudge()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'required', coalesce((select m.call_sync_required from public.memberships m
                              where m.institution_id = public.current_institution_id() and m.user_id = auth.uid()), false)
                    and public.can_sync_calls(),
        'nudge', (select jsonb_build_object('id', n.id, 'reason', n.reason, 'message', n.message, 'created_at', n.created_at,
                    'seen', n.seen_at is not null, 'by', private.person_name(n.created_by))
                  from public.app_nudges n
                  where n.institution_id = public.current_institution_id() and n.user_id = auth.uid() and n.closed_at is null
                  order by n.created_at desc limit 1))
    where public.is_active_member()
$$;

create or replace function public.nudge_seen(p_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
    update public.app_nudges set seen_at = coalesce(seen_at, now())
    where id = p_id and user_id = auth.uid() and institution_id = public.current_institution_id()
$$;

-- A healthy report closes the person's open reminders.
create or replace function public.report_sync_status(p_device_id text, p_status jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    insert into public.call_sync_devices as d (institution_id, user_id, device_id, device_label, app_version, permission, enabled,
        last_sync_at, last_error, waiting, directory_size, sim_label, updated_at)
    values (public.current_institution_id(), auth.uid(), p_device_id, left(p_status ->> 'device_label', 120),
        left(p_status ->> 'app_version', 40), coalesce(p_status ->> 'permission', 'unknown'), coalesce((p_status ->> 'enabled')::boolean, false),
        (p_status ->> 'last_sync_at')::timestamptz, left(p_status ->> 'last_error', 300), (p_status ->> 'waiting')::int,
        (p_status ->> 'directory_size')::int, left(p_status ->> 'sim_label', 60), now())
    on conflict (institution_id, user_id, device_id) do update set device_label = excluded.device_label, app_version = excluded.app_version,
        permission = excluded.permission, enabled = excluded.enabled, last_sync_at = coalesce(excluded.last_sync_at, d.last_sync_at),
        last_error = excluded.last_error, waiting = excluded.waiting, directory_size = excluded.directory_size,
        sim_label = excluded.sim_label, updated_at = now();
    if coalesce((p_status ->> 'enabled')::boolean, false) and p_status ->> 'permission' = 'granted'
       and nullif(p_status ->> 'last_error', '') is null then
        update public.app_nudges set closed_at = now()
        where institution_id = public.current_institution_id() and user_id = auth.uid() and closed_at is null;
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Sync required (§5.9): only Owners switch it
-- ---------------------------------------------------------------------------

create or replace function private.memberships_sync_required_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.call_sync_required is distinct from old.call_sync_required and auth.uid() is not null
       and coalesce(public.current_role_key(), '') <> 'owner' then
        raise exception 'Only an Owner can make call sync required.' using errcode = '42501';
    end if;
    return new;
end
$$;
create trigger memberships_sync_required_guard before update of call_sync_required on public.memberships
    for each row execute function private.memberships_sync_required_guard();

create or replace function public.set_call_sync_required(p_user uuid, p_required boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    was boolean;
begin
    if not public.is_active_member() or not public.institution_writable() or public.current_role_key() <> 'owner' then
        raise exception 'Only an Owner can make call sync required.' using errcode = '42501';
    end if;
    select call_sync_required into was from public.memberships where institution_id = inst and user_id = p_user and status = 'active';
    if not found then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    update public.memberships set call_sync_required = coalesce(p_required, false) where institution_id = inst and user_id = p_user;
    perform private.audit(inst, 'call_sync.required', 'membership', p_user::text, jsonb_build_object('required', was),
        jsonb_build_object('required', coalesce(p_required, false)));
    if coalesce(p_required, false) and not coalesce(was, false) and p_user <> auth.uid() then
        perform private.sync_nudge_send(inst, p_user, 'required', null);
    end if;
end
$$;

revoke all on function private.sync_nudge_reason(uuid, uuid), private.sync_health_people(uuid),
    private.sync_nudge_send(uuid, uuid, text, text) from public, anon, authenticated;
revoke all on function public.call_sync_health(), public.forget_sync_device(uuid, text), public.send_sync_nudge(uuid[], text),
    public.my_open_nudge(), public.nudge_seen(uuid), public.set_call_sync_required(uuid, boolean) from public, anon;
grant execute on function public.call_sync_health(), public.forget_sync_device(uuid, text), public.send_sync_nudge(uuid[], text),
    public.my_open_nudge(), public.nudge_seen(uuid), public.set_call_sync_required(uuid, boolean) to authenticated;
