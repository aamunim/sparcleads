-- 2-D2: phone call-log sync (§2.38.7–2.38.8, §5.3–5.5 of the calls area), held calls, the on-phone
-- lead directory and sync health, the double-call warning (§2.39) and the call lock (§2.40).
-- Decisions D79–D83.

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('double_call',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"}, "minutes": {"type": "integer", "minimum": 1, "maximum": 1440},
        "count_attempts": {"type": "boolean"}, "count_notes": {"type": "boolean"}, "count_whatsapp": {"type": "boolean"},
        "own": {"type": "boolean"}, "log_anyway": {"type": "boolean"}}}',
     '{"enabled": true, "minutes": 30, "count_attempts": false, "count_notes": true, "count_whatsapp": false, "own": false, "log_anyway": true}',
     'Warn before calling a lead someone else just talked to (§2.39).', 'settings.manage'),
    ('call_lock',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"}, "mode": {"enum": ["block", "warn"]},
        "minutes": {"type": "integer", "minimum": 3, "maximum": 60}, "override": {"enum": ["none", "admin", "admin_tl"]},
        "whatsapp": {"type": "boolean"}, "cards": {"type": "boolean"}}}',
     '{"enabled": true, "mode": "block", "minutes": 15, "override": "admin", "whatsapp": false, "cards": true}',
     'One person on a call with a lead at a time (§2.40).', 'settings.manage');

-- ---------------------------------------------------------------------------
-- Who may sync (§2.38.7)
-- ---------------------------------------------------------------------------

create or replace function private.can_user_sync_calls(p_institution_id uuid, p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((
        select (c ->> 'enabled')::boolean is not false and m.status = 'active' and (
            coalesce(c ->> 'mode', 'all') = 'all'
            or '*' = any (r.permissions) or 'settings.manage' = any (r.permissions)
            or (c ->> 'mode' = 'roles' and ((c -> 'roles') ? r.acts_as or (c -> 'roles') ? r.key))
            or (c ->> 'mode' = 'users' and (c -> 'user_ids') ? p_user::text))
        from public.memberships m
        join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
        cross join (select private.setting(p_institution_id, 'call_sync') as c) s
        where m.institution_id = p_institution_id and m.user_id = p_user), false)
$$;

create or replace function public.can_sync_calls()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.is_active_member() and public.module_on('call_sync')
       and private.can_user_sync_calls(public.current_institution_id(), auth.uid())
$$;

-- ---------------------------------------------------------------------------
-- Held calls: calls with numbers that are not leads yet (§2.38.8)
-- ---------------------------------------------------------------------------

create table public.held_calls (
    id bigint generated always as identity primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    device_id text not null check (length(device_id) <= 100),
    device_call_id text not null check (length(device_call_id) <= 100),
    phone_hash text not null check (phone_hash ~ '^[0-9a-f]{64}$'),
    direction text not null check (direction in ('outgoing', 'incoming', 'missed', 'rejected')),
    duration_sec integer check (duration_sec >= 0),
    called_at timestamptz not null,
    sim_label text check (length(sim_label) <= 60),
    created_at timestamptz not null default now(),
    unique (institution_id, user_id, device_id, device_call_id)
);
create index held_calls_hash_idx on public.held_calls (institution_id, phone_hash);
-- nobody reads it: the server holds and claims
alter table public.held_calls enable row level security;
revoke all on public.held_calls from anon, authenticated;

-- The outcome a phone call gets (§5.4 step 3).
create or replace function private.phone_outcome(p_direction text, p_duration integer, p_connected_min integer)
returns text
language sql
immutable
set search_path = ''
as $$
    select case p_direction
        when 'outgoing' then case when coalesce(p_duration, 0) >= p_connected_min then 'connected' else 'no_answer' end
        when 'incoming' then case when coalesce(p_duration, 0) > 0 then 'connected' else 'missed' end
        else p_direction end
$$;

-- When a lead gets a number, its held calls become its calls, as "earlier" calls: they set last contact
-- but do not close follow-ups, count attempts, add call-backs or send alerts.
create or replace function private.claim_held_calls()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    hashes text[] := array_remove(array[new.phone_hash, new.alt_phone_hash] || new.extra_phone_hashes, null);
    cfg jsonb := private.setting(new.institution_id, 'call_sync');
    h public.held_calls;
begin
    if cardinality(hashes) = 0 or not exists (select 1 from public.held_calls where institution_id = new.institution_id
                                              and phone_hash = any (hashes)) then
        return new;
    end if;
    perform set_config('app.earlier_calls', 'on', true);
    for h in delete from public.held_calls where institution_id = new.institution_id and phone_hash = any (hashes) returning * loop
        continue when h.direction <> 'outgoing' and not coalesce((cfg ->> 'incoming')::boolean, true);
        insert into public.call_logs (institution_id, lead_id, user_id, called_at, outcome, duration_sec, direction, source, channel,
            device_id, device_call_id, sim_label, phone_verified)
        values (h.institution_id, new.id, h.user_id, h.called_at,
            private.phone_outcome(h.direction, h.duration_sec, coalesce((cfg ->> 'connected_min_sec')::int, 5)),
            h.duration_sec, h.direction, 'phone', 'phone', h.device_id, h.device_call_id, h.sim_label, true)
        on conflict (user_id, device_id, device_call_id) where device_call_id is not null do nothing;
    end loop;
    perform set_config('app.earlier_calls', 'off', true);
    return new;
end
$$;
create trigger leads_claim_held_calls after insert or update of phone_hash, alt_phone_hash, extra_phone_hashes on public.leads
    for each row execute function private.claim_held_calls();

-- ---------------------------------------------------------------------------
-- Sync from the phone (§5.4) and the on-phone directory (§5.5)
-- ---------------------------------------------------------------------------

-- calls: [{id, hash, direction, duration_sec, called_at, sim}]. Only numbers of leads the person can
-- see are saved; others are held for hold_days. Returns {added, matched, held, ignored}.
create or replace function public.sync_phone_calls(p_device_id text, p_calls jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    me uuid := auth.uid();
    cfg jsonb := private.setting(inst, 'call_sync');
    c jsonb;
    dir text;
    lead uuid;
    hand uuid;
    added integer := 0;
    matched integer := 0;
    held integer := 0;
    ignored integer := 0;
    v_at timestamptz;
begin
    if not public.can_sync_calls() or not public.can_write() then
        raise exception 'Call log sync is not turned on for you.' using errcode = '42501';
    end if;
    if coalesce(p_device_id, '') = '' or jsonb_typeof(p_calls) <> 'array' or jsonb_array_length(p_calls) > 200 then
        raise exception 'Send at most 200 calls with this phone''s id.' using errcode = '22023';
    end if;
    for c in select * from jsonb_array_elements(p_calls) loop
        dir := c ->> 'direction';
        v_at := (c ->> 'called_at')::timestamptz;
        if dir not in ('outgoing', 'incoming', 'missed', 'rejected') or coalesce(c ->> 'hash', '') !~ '^[0-9a-f]{64}$'
           or coalesce(c ->> 'id', '') = '' or v_at is null or v_at > now() + interval '5 minutes'
           or (dir <> 'outgoing' and not coalesce((cfg ->> 'incoming')::boolean, true))
           or exists (select 1 from public.call_logs where user_id = me and device_id = p_device_id and device_call_id = c ->> 'id') then
            ignored := ignored + 1;
            continue;
        end if;
        select l.id into lead from public.leads l
        where l.institution_id = inst and l.deleted_at is null and l.merged_into is null
          and (l.phone_hash = c ->> 'hash' or l.alt_phone_hash = c ->> 'hash' or (c ->> 'hash') = any (l.extra_phone_hashes))
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
        order by l.updated_at desc limit 1;
        if lead is null then
            if coalesce((cfg ->> 'hold_calls')::boolean, true)
               and v_at > now() - make_interval(days => greatest(coalesce((cfg ->> 'hold_days')::int, 15), 1)) then
                insert into public.held_calls (institution_id, user_id, device_id, device_call_id, phone_hash, direction, duration_sec,
                    called_at, sim_label)
                values (inst, me, p_device_id, c ->> 'id', c ->> 'hash', dir, (c ->> 'duration_sec')::int, v_at, left(c ->> 'sim', 60))
                on conflict do nothing;
                held := held + 1;
            else
                ignored := ignored + 1;
            end if;
            continue;
        end if;
        -- a hand-written call by me within ±10 minutes takes the phone's details
        select id into hand from public.call_logs
        where lead_id = lead and user_id = me and device_call_id is null and channel = 'phone' and deleted_at is null
          and called_at between v_at - interval '10 minutes' and v_at + interval '10 minutes'
        order by abs(extract(epoch from called_at - v_at)) limit 1;
        if hand is not null then
            update public.call_logs set device_id = p_device_id, device_call_id = c ->> 'id', duration_sec = (c ->> 'duration_sec')::int,
                direction = dir, sim_label = left(c ->> 'sim', 60), phone_verified = true
            where id = hand;
            matched := matched + 1;
            continue;
        end if;
        insert into public.call_logs (institution_id, lead_id, user_id, called_at, outcome, duration_sec, direction, source, channel,
            device_id, device_call_id, sim_label, phone_verified)
        values (inst, lead, me, v_at,
            private.phone_outcome(dir, (c ->> 'duration_sec')::int, coalesce((cfg ->> 'connected_min_sec')::int, 5)),
            (c ->> 'duration_sec')::int, dir, 'phone', 'phone', p_device_id, c ->> 'id', left(c ->> 'sim', 60), true)
        on conflict (user_id, device_id, device_call_id) where device_call_id is not null do nothing;
        added := added + 1;
    end loop;
    return jsonb_build_object('added', added, 'matched', matched, 'held', held, 'ignored', ignored);
end
$$;

-- The lead directory kept on the phone for the caller card (§5.5): up to 10,000 visible leads,
-- one row per number hash (phone, alt, extra, WhatsApp) and per WhatsApp username.
create or replace function public.my_lead_directory(p_ids uuid[] default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.can_sync_calls() then
        return '[]';
    end if;
    return coalesce((
        with l as (
            select l.*, s.kind, s.name as stage_name
            from public.leads l join public.pipeline_stages s on s.id = l.stage_id
            where l.institution_id = inst and l.deleted_at is null and l.merged_into is null
              and (p_ids is null or l.id = any (p_ids))
              and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
            order by l.updated_at desc limit 10000
        ), keys as (
            select l.id, h.k from l cross join lateral unnest(array_remove(
                array[l.phone_hash, l.alt_phone_hash,
                      case when l.whatsapp_number is not null then private.sha256_hex(l.whatsapp_number) end,
                      case when l.whatsapp_username is not null then 'u:' || l.whatsapp_username end] || l.extra_phone_hashes, null)) as h(k)
        )
        select jsonb_agg(jsonb_build_object('hash', k.k, 'lead_id', l.id, 'name', l.name, 'rating', l.rating,
            'stage', case l.kind when 'won' then '🎓 Admitted' when 'lost' then '✕ Not Now' || coalesce(' · ' || r.name, '')
                                 when 'cancelled' then 'Admission cancelled' else l.stage_name end,
            'course', (select c.name from public.courses c where c.id = coalesce(l.pipeline_course_id, l.course_ids[1])),
            'last_note', left(l.notes, 120), 'next_call', l.next_follow_up_at,
            'owner', (select p.full_name from public.profiles p where p.id = l.assigned_to)))
        from keys k join l on l.id = k.id left join public.lost_reasons r on r.id = l.lost_reason_id), '[]');
end
$$;

-- Sync health per person and phone (§5.8): the phone reports, admins read it in a later screen.
create table public.call_sync_devices (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    device_id text not null check (length(device_id) <= 100),
    device_label text check (length(device_label) <= 120),
    app_version text check (length(app_version) <= 40),
    permission text check (permission in ('granted', 'denied', 'unknown')),
    enabled boolean not null default false,
    last_sync_at timestamptz,
    last_error text check (length(last_error) <= 300),
    waiting integer check (waiting >= 0),
    directory_size integer check (directory_size >= 0),
    updated_at timestamptz not null default now(),
    primary key (institution_id, user_id, device_id)
);
alter table public.call_sync_devices enable row level security;
create policy call_sync_devices_select on public.call_sync_devices for select to authenticated
    using (institution_id = (select public.current_institution_id())
           and (user_id = (select auth.uid()) or (select public.has_permission('settings.manage'))));
revoke all on public.call_sync_devices from anon, authenticated;
grant select on public.call_sync_devices to authenticated;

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
        last_sync_at, last_error, waiting, directory_size, updated_at)
    values (public.current_institution_id(), auth.uid(), p_device_id, left(p_status ->> 'device_label', 120),
        left(p_status ->> 'app_version', 40), coalesce(p_status ->> 'permission', 'unknown'), coalesce((p_status ->> 'enabled')::boolean, false),
        (p_status ->> 'last_sync_at')::timestamptz, left(p_status ->> 'last_error', 300), (p_status ->> 'waiting')::int,
        (p_status ->> 'directory_size')::int, now())
    on conflict (institution_id, user_id, device_id) do update set device_label = excluded.device_label, app_version = excluded.app_version,
        permission = excluded.permission, enabled = excluded.enabled, last_sync_at = coalesce(excluded.last_sync_at, d.last_sync_at),
        last_error = excluded.last_error, waiting = excluded.waiting, directory_size = excluded.directory_size, updated_at = now();
end
$$;

-- Held calls older than hold_days go every night; everything goes when holding is off.
create or replace function private.held_calls_cleanup()
returns void
language sql
security definer
set search_path = ''
as $$
    delete from public.held_calls h
    where not coalesce((private.setting(h.institution_id, 'call_sync') ->> 'hold_calls')::boolean, true)
       or h.called_at < now() - make_interval(days => greatest(coalesce((private.setting(h.institution_id, 'call_sync') ->> 'hold_days')::int, 15), 1));
$$;

-- ---------------------------------------------------------------------------
-- Double-call warning (§2.39)
-- ---------------------------------------------------------------------------

create or replace function public.recent_contact(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    cfg jsonb := private.setting(inst, 'double_call');
    win integer := least(greatest(coalesce((cfg ->> 'minutes')::int, 30), 1), 1440);
    own boolean := coalesce((cfg ->> 'own')::boolean, false);
    l public.leads;
    c record;
    n record;
    pick text;
begin
    if not coalesce((cfg ->> 'enabled')::boolean, true) then
        return null;
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        return null;
    end if;
    select cl.called_at, cl.user_id, p.full_name, cl.outcome, cl.duration_sec, cl.channel, cl.direction into c
    from public.call_logs cl left join public.profiles p on p.id = cl.user_id
    where cl.lead_id = l.id and cl.deleted_at is null and cl.called_at > now() - make_interval(mins => win)
      and (own or cl.user_id <> auth.uid())
      and (cl.channel = 'phone' or (cl.channel = 'whatsapp' and coalesce((cfg ->> 'count_whatsapp')::boolean, false)))
      and (coalesce((cfg ->> 'count_attempts')::boolean, false) or cl.outcome in ('connected', 'message'))
    order by cl.called_at desc limit 1;
    if coalesce((cfg ->> 'count_notes')::boolean, true) then
        select a.created_at, a.user_id, p.full_name into n
        from public.lead_activity a left join public.profiles p on p.id = a.user_id
        where a.lead_id = l.id and a.action = 'note_added' and a.created_at > now() - make_interval(mins => win)
          and (own or a.user_id <> auth.uid())
        order by a.created_at desc limit 1;
    end if;
    pick := case when c.called_at is null and n.created_at is null then null
                 when n.created_at is null or (c.called_at is not null and c.called_at >= n.created_at) then 'call'
                 else 'note' end;
    if pick is null then
        return null;
    end if;
    return jsonb_build_object(
        'kind', pick,
        'at', case pick when 'call' then c.called_at else n.created_at end,
        'user_id', case pick when 'call' then c.user_id else n.user_id end,
        'user_name', case pick when 'call' then c.full_name else n.full_name end,
        'minutes_ago', floor(extract(epoch from now() - case pick when 'call' then c.called_at else n.created_at end) / 60)::int,
        'window', win,
        'last_note', left(l.notes, 140),
        'call', case when c.called_at is not null then jsonb_build_object('at', c.called_at, 'user_name', c.full_name, 'outcome', c.outcome,
                    'duration_sec', c.duration_sec, 'channel', c.channel, 'direction', c.direction) end,
        'log_anyway', coalesce((cfg ->> 'log_anyway')::boolean, true));
end
$$;

create or replace function public.log_double_call(p_lead_id uuid, p_other_name text, p_minutes integer, p_kind text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.call_lead(p_lead_id);
begin
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (l.institution_id, l.id, auth.uid(), 'double_call',
        jsonb_build_object('other', left(p_other_name, 120), 'minutes', p_minutes, 'kind', p_kind));
end
$$;

-- ---------------------------------------------------------------------------
-- Call lock (§2.40)
-- ---------------------------------------------------------------------------

create table public.call_locks (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    channel text not null default 'phone' check (channel in ('phone', 'whatsapp')),
    source text not null default 'app' check (source in ('app', 'incoming')),
    started_at timestamptz not null default now(),
    expires_at timestamptz not null,
    primary key (institution_id, lead_id)
);
create index call_locks_user_idx on public.call_locks (user_id);
alter table public.call_locks enable row level security;
revoke all on public.call_locks from anon, authenticated;

create or replace function private.call_lock_can_override(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select case coalesce(private.setting(p_institution_id, 'call_lock') ->> 'override', 'admin')
        when 'none' then false
        when 'admin_tl' then private.my_acts_as(p_institution_id) in ('admin', 'team_lead')
        else private.my_acts_as(p_institution_id) = 'admin' end
$$;

-- Take the lock before calling; {ok} or who holds it and whether I may call anyway.
create or replace function public.start_call_lock(p_lead_id uuid, p_channel text default 'phone', p_force boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    cfg jsonb := private.setting(inst, 'call_lock');
    l public.leads;
    held public.call_locks;
    can_override boolean;
begin
    if not coalesce((cfg ->> 'enabled')::boolean, true) or (p_channel = 'whatsapp' and not coalesce((cfg ->> 'whatsapp')::boolean, false))
       or auth.uid() is null then
        return jsonb_build_object('ok', true);
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        return jsonb_build_object('ok', true);
    end if;
    delete from public.call_locks where institution_id = inst and lead_id = l.id and expires_at < now();
    select * into held from public.call_locks where institution_id = inst and lead_id = l.id and user_id <> auth.uid() for update;
    if held.lead_id is not null then
        can_override := cfg ->> 'mode' = 'warn' or private.call_lock_can_override(inst);
        if not (p_force and can_override) then
            return jsonb_build_object('ok', false, 'mode', coalesce(cfg ->> 'mode', 'block'), 'by', held.user_id,
                'by_name', (select full_name from public.profiles where id = held.user_id),
                'minutes', floor(extract(epoch from now() - held.started_at) / 60)::int, 'channel', held.channel,
                'can_override', can_override);
        end if;
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, l.id, auth.uid(), 'call_lock_override', jsonb_build_object('other', held.user_id,
            'other_name', (select full_name from public.profiles where id = held.user_id)));
    end if;
    delete from public.call_locks where user_id = auth.uid() and institution_id = inst;
    insert into public.call_locks (institution_id, lead_id, user_id, channel, expires_at)
    values (inst, l.id, auth.uid(), p_channel, now() + make_interval(mins => least(greatest(coalesce((cfg ->> 'minutes')::int, 15), 3), 60)))
    on conflict (institution_id, lead_id) do update set user_id = excluded.user_id, channel = excluded.channel, source = 'app',
        started_at = now(), expires_at = excluded.expires_at;
    return jsonb_build_object('ok', true);
end
$$;

create or replace function public.end_call_lock(p_lead_id uuid default null)
returns void
language sql
security definer
set search_path = ''
as $$
    delete from public.call_locks
    where user_id = auth.uid() and institution_id = public.current_institution_id() and (p_lead_id is null or lead_id = p_lead_id)
$$;

-- Others' current locks on these leads, for "📞 Rahim is on a call · 3 min" on cards.
create or replace function public.active_call_locks(p_lead_ids uuid[])
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when coalesce((private.setting(public.current_institution_id(), 'call_lock') ->> 'enabled')::boolean, true)
                 and coalesce((private.setting(public.current_institution_id(), 'call_lock') ->> 'cards')::boolean, true)
                 and public.is_active_member()
           then coalesce((select jsonb_agg(jsonb_build_object('lead_id', k.lead_id, 'by_name', p.full_name, 'channel', k.channel,
                                  'minutes', floor(extract(epoch from now() - k.started_at) / 60)::int))
                          from public.call_locks k left join public.profiles p on p.id = k.user_id
                          where k.institution_id = public.current_institution_id() and k.lead_id = any (p_lead_ids[1:300])
                            and k.user_id <> auth.uid() and k.expires_at > now()), '[]')
           else '[]' end
$$;

create or replace function private.call_lock_clean()
returns void
language sql
security definer
set search_path = ''
as $$
    delete from public.call_locks where expires_at < now();
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('held-calls-cleanup', '23 21 * * *', 'select private.held_calls_cleanup()');
        perform cron.schedule('call-lock-clean', '*/30 * * * *', 'select private.call_lock_clean()');
    end if;
end
$$;

revoke execute on function public.can_sync_calls(), public.sync_phone_calls(text, jsonb), public.my_lead_directory(uuid[]),
    public.report_sync_status(text, jsonb), public.recent_contact(uuid), public.log_double_call(uuid, text, integer, text),
    public.start_call_lock(uuid, text, boolean), public.end_call_lock(uuid), public.active_call_locks(uuid[])
    from public, anon;
grant execute on function public.can_sync_calls(), public.sync_phone_calls(text, jsonb), public.my_lead_directory(uuid[]),
    public.report_sync_status(text, jsonb), public.recent_contact(uuid), public.log_double_call(uuid, text, integer, text),
    public.start_call_lock(uuid, text, boolean), public.end_call_lock(uuid), public.active_call_locks(uuid[])
    to authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
