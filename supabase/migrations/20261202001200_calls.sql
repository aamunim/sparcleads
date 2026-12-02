-- 2-D1: calls and the after-call rules (§2.37, §2.38): call_logs with its guard, the server rules on
-- every call (last contact, follow-ups done, attempts and unreachable, missed-call call-backs, the
-- timeline and the missed-call notice), writing calls, a note once within 24 h, deleting and
-- restoring hand-written entries, and the lead page's calls list. Phone call-log sync and held calls
-- follow in 2-D2. Decisions D74–D77.

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('call_sync',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"}, "mode": {"enum": ["all", "roles", "users"]},
        "roles": {"type": "array", "items": {"type": "string"}}, "user_ids": {"type": "array", "items": {"type": "string"}},
        "incoming": {"type": "boolean"}, "missed_follow_up": {"type": "boolean"},
        "connected_min_sec": {"type": "integer", "minimum": 0, "maximum": 60},
        "unreachable_after": {"type": "integer", "minimum": 1, "maximum": 50},
        "unreachable_retry_days": {"type": "integer", "minimum": 1, "maximum": 90},
        "whatsapp_ask_after": {"type": "boolean"}, "hold_calls": {"type": "boolean"},
        "hold_days": {"type": "integer", "minimum": 1, "maximum": 60}}}',
     '{"enabled": true, "mode": "all", "roles": ["admin", "team_lead", "caller"], "user_ids": [], "incoming": true,
       "missed_follow_up": true, "connected_min_sec": 5, "unreachable_after": 5, "unreachable_retry_days": 7,
       "whatsapp_ask_after": true, "hold_calls": true, "hold_days": 15}',
     'Call log sync and the after-call rules (§2.38.6, §2.38.7).', 'settings.manage');

-- A missed call from a lead is seen through the phone's call log, so its notice follows the call
-- sync module, not the hotline module of §2.58 (D76).
update public.notification_kinds set module_key = 'call_sync' where key = 'missed_call';

create table public.call_logs (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    user_id uuid not null references auth.users (id),
    called_at timestamptz not null default now(),
    outcome text not null check (outcome in ('connected', 'no_answer', 'busy', 'switched_off', 'wrong_number', 'call_back',
        'missed', 'rejected', 'message')),
    duration_sec integer check (duration_sec >= 0),
    notes text check (length(notes) <= 5000),
    direction text not null default 'outgoing' check (direction in ('outgoing', 'incoming', 'missed', 'rejected')),
    source text not null default 'app' check (source in ('app', 'phone', 'whatsapp')),
    channel text not null default 'phone' check (channel in ('phone', 'whatsapp', 'sms')),
    media text check (media in ('voice', 'video', 'message')),
    device_id text check (length(device_id) <= 100),
    device_call_id text check (length(device_call_id) <= 100),
    sim_label text check (length(sim_label) <= 60),
    phone_verified boolean not null default false,
    template_id uuid,
    deleted_at timestamptz,
    deleted_by uuid references auth.users (id),
    delete_reason text check (length(delete_reason) <= 300),
    created_at timestamptz not null default now(),
    constraint call_logs_media_ok check ((outcome = 'message') = (media is not distinct from 'message')
        and (channel <> 'phone' or media is null or media = 'message'))
);
-- lint: global-unique call_logs_device_key
create unique index call_logs_device_key on public.call_logs (user_id, device_id, device_call_id) where device_call_id is not null;
create index call_logs_lead_idx on public.call_logs (lead_id, called_at desc);
create index call_logs_user_idx on public.call_logs (institution_id, user_id, called_at desc);
create index call_logs_whatsapp_idx on public.call_logs (institution_id, called_at desc) where channel = 'whatsapp';

alter table public.call_logs enable row level security;
create policy call_logs_select on public.call_logs for select to authenticated
    using (institution_id = (select public.current_institution_id()) and deleted_at is null
           and exists (select 1 from public.leads l where l.id = lead_id));
revoke all on public.call_logs from anon, authenticated;
grant select on public.call_logs to authenticated;

-- Call history cannot be changed; a note once within 24 h; phone details only while unmatched (§2.37.1).
create or replace function private.call_logs_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if auth.uid() is null or current_setting('app.call_admin', true) = 'on' or current_setting('app.tenant_delete', true) = 'on' then
        return new;
    end if;
    if new.lead_id <> old.lead_id or new.user_id <> old.user_id or new.outcome <> old.outcome or new.called_at <> old.called_at
       or new.created_at <> old.created_at or new.deleted_at is distinct from old.deleted_at then
        raise exception 'Call history cannot be changed.' using errcode = '42501';
    end if;
    if new.notes is distinct from old.notes and (old.notes is not null or old.called_at < now() - interval '24 hours') then
        raise exception 'A note can only be added once, within 24 hours of the call.' using errcode = '42501';
    end if;
    if old.device_call_id is not null and (new.device_id is distinct from old.device_id or new.device_call_id is distinct from old.device_call_id
        or new.duration_sec is distinct from old.duration_sec or new.direction <> old.direction or new.sim_label is distinct from old.sim_label
        or new.phone_verified <> old.phone_verified) then
        raise exception 'Call history cannot be changed.' using errcode = '42501';
    end if;
    return new;
end
$$;
create trigger call_logs_guard before update on public.call_logs
    for each row execute function private.call_logs_guard();

-- The server rules on every call (§2.38.6). "Earlier" calls (held, 2-D2) only move last contact.
create or replace function private.after_call_logged()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    cfg jsonb := private.setting(new.institution_id, 'call_sync');
    earlier boolean := coalesce(current_setting('app.earlier_calls', true) = 'on', false);
    l public.leads;
    kind text;
    tz text := coalesce((select time_zone from public.institutions where id = new.institution_id), 'Asia/Dhaka');
    end_of_today timestamptz := ((now() at time zone tz)::date + 1)::timestamp at time zone tz;
    reached boolean := new.direction = 'outgoing' or new.outcome = 'connected';
    attempts integer;
    owner_name text;
    caller_name text;
begin
    select * into l from public.leads where id = new.lead_id for update;
    select s.kind into kind from public.pipeline_stages s where s.id = l.stage_id;
    perform set_config('app.lead_system_write', 'on', true);
    -- 1. reached: last contact, and today's pending call is done
    if reached then
        update public.leads set last_contacted_at = greatest(coalesce(last_contacted_at, new.called_at), new.called_at) where id = l.id;
        if not earlier then
            update public.follow_ups set status = 'done', completed_at = new.called_at, completed_by = new.user_id, call_id = new.id
            where lead_id = l.id and status = 'pending' and due_at < end_of_today;
        end if;
    end if;
    -- 2. attempts in a row while open (never for messages)
    if kind = 'open' and not earlier and new.outcome <> 'message' then
        if new.outcome = 'connected' then
            update public.leads set call_attempts = 0, unreachable_at = null where id = l.id;
        elsif new.direction = 'outgoing' and new.outcome in ('no_answer', 'busy', 'switched_off') then
            update public.leads set call_attempts = call_attempts + 1 where id = l.id returning call_attempts into attempts;
            if attempts >= coalesce((cfg ->> 'unreachable_after')::int, 5) then
                update public.leads set unreachable_at = coalesce(unreachable_at, now()) where id = l.id;
                if not exists (select 1 from public.follow_ups where lead_id = l.id and status = 'pending') then
                    insert into public.follow_ups (institution_id, lead_id, due_at, note, purpose, created_by)
                    values (l.institution_id, l.id, now() + make_interval(days => coalesce((cfg ->> 'unreachable_retry_days')::int, 7)),
                        '🔕 No answer ' || attempts || ' times in a row. Try again.', 'unreachable', new.user_id);
                end if;
            end if;
        end if;
    end if;
    perform set_config('app.lead_system_write', 'off', true);
    -- 3. the timeline line
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (new.institution_id, new.lead_id, new.user_id, 'call_logged',
        jsonb_strip_nulls(jsonb_build_object('outcome', new.outcome, 'call_id', new.id, 'direction', new.direction, 'source', new.source,
            'channel', new.channel, 'media', new.media, 'earlier', case when earlier then true end)));
    -- 4. a missed call from the lead: a call-back, and a notice to the owner
    if new.direction in ('missed', 'rejected') and not earlier then
        if coalesce((cfg ->> 'missed_follow_up')::boolean, true)
           and not exists (select 1 from public.follow_ups where lead_id = l.id and status = 'pending') and kind in ('open', 'lost') then
            insert into public.follow_ups (institution_id, lead_id, due_at, note, purpose, created_by)
            values (l.institution_id, l.id, new.called_at,
                case when kind = 'lost' then '♻️ This Not Now lead called you. Call back, they may be interested again.'
                     when new.channel = 'whatsapp' then '📵 Missed WhatsApp call from this lead. Call back.'
                     else '📵 Missed call from this lead. Call back.' end,
                case when kind = 'lost' then 'revive' else 'missed_call' end, new.user_id);
        end if;
        if l.assigned_to is not null and l.assigned_to <> new.user_id then
            select full_name into caller_name from public.profiles where id = new.user_id;
            perform private.notify_i18n(new.institution_id, l.assigned_to, 'missed_call',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '📵 Missed ' || case when new.channel = 'whatsapp' then 'WhatsApp ' else '' end
                                                      || 'call from ' || l.name,
                        'body', coalesce(l.phone, l.name) || ' called ' || coalesce(caller_name, 'a colleague')
                                || case when new.channel = 'whatsapp' then ' on WhatsApp' else '' end || '. Call back?'),
                    'bn', jsonb_build_object('title', '📵 ' || l.name || '-এর ' || case when new.channel = 'whatsapp' then 'হোয়াটসঅ্যাপ ' else '' end
                                                      || 'কল ধরা হয়নি',
                        'body', coalesce(l.phone, l.name) || ' ' || coalesce(caller_name, 'একজন সহকর্মী') || '-কে কল করেছিলেন। কল ব্যাক করবেন?')),
                jsonb_build_object('lead_id', l.id), 'missed:' || new.id, true);
        end if;
    end if;
    return new;
end
$$;
create trigger call_logs_after_insert after insert on public.call_logs
    for each row execute function private.after_call_logged();

-- Recomputes last contact from the calls still shown (after a delete or restore).
create or replace function private.refresh_last_contacted(p_lead uuid)
returns void
language sql
security definer
set search_path = ''
as $$
    select set_config('app.lead_system_write', 'on', true);
    update public.leads set last_contacted_at = (select max(c.called_at) from public.call_logs c
        where c.lead_id = p_lead and c.deleted_at is null and (c.direction = 'outgoing' or c.outcome = 'connected'))
    where id = p_lead;
    select set_config('app.lead_system_write', 'off', true);
$$;

-- Checks shared by the call RPCs: active, and the lead is visible and not deleted.
create or replace function private.call_lead(p_lead uuid)
returns public.leads
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    if not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    select * into l from public.leads where id = p_lead and institution_id = inst;
    if l.id is null or l.deleted_at is not null or l.merged_into is not null
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return l;
end
$$;

-- Writes a call or WhatsApp / SMS entry by hand (§2.38.4 "everything else"). Returns its id.
create or replace function public.log_call(
    p_lead_id uuid, p_outcome text, p_notes text default null, p_duration_sec integer default null,
    p_called_at timestamptz default null, p_direction text default 'outgoing', p_channel text default 'phone',
    p_media text default null, p_device_id text default null, p_device_call_id text default null, p_sim_label text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.call_lead(p_lead_id);
    v_id uuid;
    v_media text := case when p_channel = 'whatsapp' then coalesce(p_media, 'message') when p_outcome = 'message' then 'message' else p_media end;
begin
    if coalesce(p_called_at, now()) > now() + interval '5 minutes' then
        raise exception 'A call cannot be in the future.' using errcode = '22023';
    end if;
    if p_channel = 'whatsapp' and p_outcome = 'switched_off' then
        raise exception 'WhatsApp calls have no "switched off".' using errcode = '22023';
    end if;
    insert into public.call_logs (institution_id, lead_id, user_id, called_at, outcome, duration_sec, notes, direction, source, channel,
        media, device_id, device_call_id, sim_label, phone_verified)
    values (l.institution_id, l.id, auth.uid(), coalesce(p_called_at, now()),
        case when v_media = 'message' then 'message' else p_outcome end, p_duration_sec,
        nullif(btrim(coalesce(p_notes, '')), ''), p_direction, case when p_channel = 'whatsapp' and p_device_call_id like 'wa:%' then 'whatsapp' else 'app' end,
        p_channel, v_media, p_device_id, p_device_call_id, p_sim_label, p_device_call_id is not null)
    returning id into v_id;
    return v_id;
end
$$;

-- A call found in the phone's call log right after the app placed it (§2.38.4). If the sync saved it
-- first, the person's result wins and the notes are joined.
create or replace function public.save_phone_call(
    p_lead_id uuid, p_outcome text, p_notes text, p_duration_sec integer, p_called_at timestamptz, p_direction text,
    p_device_id text, p_device_call_id text, p_sim_label text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.call_lead(p_lead_id);
    v_id uuid;
begin
    if coalesce(p_device_id, '') = '' or coalesce(p_device_call_id, '') = '' then
        raise exception 'Could not read this phone. Please try again.' using errcode = '22023';
    end if;
    insert into public.call_logs (institution_id, lead_id, user_id, called_at, outcome, duration_sec, notes, direction, source, channel,
        device_id, device_call_id, sim_label, phone_verified)
    values (l.institution_id, l.id, auth.uid(), p_called_at, p_outcome, p_duration_sec, nullif(btrim(coalesce(p_notes, '')), ''),
        p_direction, 'app', 'phone', p_device_id, p_device_call_id, p_sim_label, true)
    on conflict (user_id, device_id, device_call_id) where device_call_id is not null do nothing
    returning id into v_id;
    if v_id is null then
        perform set_config('app.call_admin', 'on', true);
        update public.call_logs set outcome = p_outcome,
            notes = nullif(concat_ws(E'\n', notes, nullif(btrim(coalesce(p_notes, '')), '')), '')
        where user_id = auth.uid() and device_id = p_device_id and device_call_id = p_device_call_id
        returning id into v_id;
        perform set_config('app.call_admin', 'off', true);
        update public.lead_activity set details = jsonb_set(details, '{outcome}', to_jsonb(p_outcome))
        where lead_id = l.id and action = 'call_logged' and details ->> 'call_id' = v_id::text;
    end if;
    return v_id;
end
$$;

-- "Add a note" to a call later: once, within 24 h, own calls only (the guard enforces the rules).
create or replace function public.add_call_note(p_call_id uuid, p_note text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    c public.call_logs;
begin
    select * into c from public.call_logs where id = p_call_id and institution_id = public.current_institution_id() and deleted_at is null;
    if c.id is null or c.user_id <> auth.uid() then
        raise exception 'Call not found.' using errcode = 'P0002';
    end if;
    perform private.call_lead(c.lead_id);
    if c.notes is not null then
        raise exception 'This call already has a note.' using errcode = '55000';
    end if;
    update public.call_logs set notes = nullif(btrim(coalesce(p_note, '')), '') where id = p_call_id;
end
$$;

-- Own entries within 24 hours, or anyone with leads.edit_all (§2.38.5).
create or replace function private.can_delete_entry(p_writer uuid, p_written_at timestamptz)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.can_write() and (public.has_permission('leads.edit_all') or (p_writer = auth.uid() and p_written_at > now() - interval '24 hours'))
$$;

-- Soft-deletes a hand-written call; returns the timeline line's id (for Undo).
create or replace function public.delete_call_log(p_call_id uuid, p_reason text default null)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
    c public.call_logs;
    act bigint;
begin
    select * into c from public.call_logs where id = p_call_id and institution_id = public.current_institution_id() and deleted_at is null;
    if c.id is null then
        raise exception 'Call not found.' using errcode = 'P0002';
    end if;
    perform private.call_lead(c.lead_id);
    if c.source <> 'app' or c.device_call_id is not null then
        raise exception 'Calls read from the phone or from WhatsApp can''t be deleted.' using errcode = '42501';
    end if;
    if not private.can_delete_entry(c.user_id, c.created_at) then
        raise exception 'You can delete your own entries within 24 hours. Admins can delete any.' using errcode = '42501';
    end if;
    perform set_config('app.call_admin', 'on', true);
    update public.call_logs set deleted_at = now(), deleted_by = auth.uid(), delete_reason = nullif(left(btrim(coalesce(p_reason, '')), 300), '')
    where id = c.id;
    perform set_config('app.call_admin', 'off', true);
    perform private.refresh_last_contacted(c.lead_id);
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (c.institution_id, c.lead_id, auth.uid(), 'call_deleted', jsonb_strip_nulls(jsonb_build_object(
        'call_id', c.id, 'outcome', c.outcome, 'direction', c.direction, 'channel', c.channel, 'media', c.media,
        'called_at', c.called_at, 'note', left(c.notes, 300), 'by', c.user_id, 'reason', p_reason)))
    returning id into act;
    return act;
end
$$;

create or replace function public.delete_call_note(p_call_id uuid, p_reason text default null)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
    c public.call_logs;
    act bigint;
begin
    select * into c from public.call_logs where id = p_call_id and institution_id = public.current_institution_id() and deleted_at is null;
    if c.id is null or c.notes is null then
        raise exception 'Call not found.' using errcode = 'P0002';
    end if;
    perform private.call_lead(c.lead_id);
    if not private.can_delete_entry(c.user_id, c.created_at) then
        raise exception 'You can delete your own entries within 24 hours. Admins can delete any.' using errcode = '42501';
    end if;
    perform set_config('app.call_admin', 'on', true);
    update public.call_logs set notes = null where id = c.id;
    perform set_config('app.call_admin', 'off', true);
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (c.institution_id, c.lead_id, auth.uid(), 'call_note_deleted',
        jsonb_build_object('call_id', c.id, 'note', c.notes, 'reason', p_reason))
    returning id into act;
    return act;
end
$$;

-- Undo within 10 minutes for the person who deleted, any time for leads.edit_all (§2.38.5).
create or replace function public.restore_deleted(p_activity_id bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    a public.lead_activity;
    c uuid;
begin
    select * into a from public.lead_activity where id = p_activity_id and institution_id = public.current_institution_id()
        and action in ('call_deleted', 'call_note_deleted');
    if a.id is null then
        raise exception 'Nothing to restore.' using errcode = 'P0002';
    end if;
    perform private.call_lead(a.lead_id);
    if a.details ? 'restored_at' then
        raise exception 'Already restored.' using errcode = '55000';
    end if;
    if not (public.has_permission('leads.edit_all') or (a.user_id = auth.uid() and a.created_at > now() - interval '10 minutes')) then
        raise exception 'You can undo your own delete within 10 minutes.' using errcode = '42501';
    end if;
    c := (a.details ->> 'call_id')::uuid;
    perform set_config('app.call_admin', 'on', true);
    if a.action = 'call_deleted' then
        update public.call_logs set deleted_at = null, deleted_by = null, delete_reason = null where id = c;
        perform private.refresh_last_contacted(a.lead_id);
    else
        update public.call_logs set notes = a.details ->> 'note' where id = c;
    end if;
    perform set_config('app.call_admin', 'off', true);
    update public.lead_activity set details = details || jsonb_build_object('restored_at', now(), 'restored_by', auth.uid()) where id = a.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (a.institution_id, a.lead_id, auth.uid(), 'entry_restored', jsonb_build_object('activity_id', a.id, 'what', a.action));
end
$$;

-- The lead page's "Calls & notes" (§2.38.5): the newest 50 with the stats line.
create or replace function public.lead_calls(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    l public.leads;
begin
    l := private.call_lead(p_lead_id);
    return (
        with c as (
            select cl.*, p.full_name as by_name,
                   not exists (select 1 from public.memberships m where m.institution_id = cl.institution_id
                               and m.user_id = cl.user_id and m.status = 'active') as by_inactive
            from public.call_logs cl left join public.profiles p on p.id = cl.user_id
            where cl.lead_id = l.id and cl.deleted_at is null
            order by cl.called_at desc limit 50
        ), phone as (select * from c where channel = 'phone' and outcome <> 'message')
        select jsonb_build_object(
            'calls', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'called_at', c.called_at, 'outcome', c.outcome,
                         'duration_sec', c.duration_sec, 'notes', c.notes, 'direction', c.direction, 'source', c.source,
                         'channel', c.channel, 'media', c.media, 'sim_label', c.sim_label, 'phone_verified', c.phone_verified,
                         'by', c.by_name, 'by_inactive', c.by_inactive, 'mine', c.user_id = auth.uid(),
                         'can_delete', c.source = 'app' and c.device_call_id is null and private.can_delete_entry(c.user_id, c.created_at),
                         'can_delete_note', c.notes is not null and private.can_delete_entry(c.user_id, c.created_at))
                         order by c.called_at desc) from c), '[]'),
            'stats', jsonb_build_object(
                'calls', (select count(*) from phone),
                'answered', (select count(*) from phone where outcome = 'connected'),
                'talk_sec', (select coalesce(sum(duration_sec), 0) from c where outcome = 'connected'),
                'avg_sec', (select round(avg(duration_sec)) from phone where outcome = 'connected' and duration_sec is not null),
                'every_days', (select case when count(*) >= 3 and max(called_at) - min(called_at) >= interval '1 day'
                                           then round(extract(epoch from max(called_at) - min(called_at)) / 86400.0 / (count(*) - 1), 1) end
                               from phone),
                'limited', (select count(*) >= 50 from c),
                'has_whatsapp', exists (select 1 from c where channel = 'whatsapp'))));
end
$$;

revoke execute on function public.log_call(uuid, text, text, integer, timestamptz, text, text, text, text, text, text),
    public.save_phone_call(uuid, text, text, integer, timestamptz, text, text, text, text), public.add_call_note(uuid, text),
    public.delete_call_log(uuid, text), public.delete_call_note(uuid, text), public.restore_deleted(bigint), public.lead_calls(uuid)
    from public, anon;
grant execute on function public.log_call(uuid, text, text, integer, timestamptz, text, text, text, text, text, text),
    public.save_phone_call(uuid, text, text, integer, timestamptz, text, text, text, text), public.add_call_note(uuid, text),
    public.delete_call_log(uuid, text), public.delete_call_note(uuid, text), public.restore_deleted(bigint), public.lead_calls(uuid)
    to authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
