-- Voice notes on a lead (spec §2.44, D369). The audio is in the private bucket `lead-media` as
-- <institution>/<lead>/<id>.m4a; the row says who recorded it, where in the app and for which call.
-- Transcripts come in the next migration.

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('voice_notes',
     '{"type": "object", "additionalProperties": false, "properties": {
        "on": {"type": "boolean"}, "max_minutes": {"type": "integer", "minimum": 1, "maximum": 60}}}',
     '{"on": true, "max_minutes": 10}',
     'Voice notes on leads: on or off, and the longest recording (§2.44).', 'settings.manage');

create table public.lead_media (
    id uuid primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    -- the lead it was recorded on, when a merge moved it
    merged_from uuid,
    call_id uuid references public.call_logs (id) on delete set null,
    kind text not null default 'voice' check (kind in ('voice')),
    context text not null default 'note' check (context in ('call', 'whatsapp', 'note', 'follow_up', 'fee', 'visit', 'admission',
        'papers', 'lost', 'reopen', 'cancel', 'stage', 'lead', 'handover')),
    storage_path text not null unique,
    mime text not null default 'audio/mp4',
    size_bytes integer not null check (size_bytes between 1 and 20971520),
    duration_sec integer not null check (duration_sec between 1 and 3660),
    uploaded_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    deleted_at timestamptz,
    deleted_by uuid references auth.users (id) on delete set null
);
create index lead_media_lead_idx on public.lead_media (lead_id, created_at desc) where deleted_at is null;
create index lead_media_inst_idx on public.lead_media (institution_id, created_at desc);
create index lead_media_call_idx on public.lead_media (call_id) where call_id is not null;
create index lead_media_deleted_idx on public.lead_media (deleted_at) where deleted_at is not null;
alter table public.lead_media enable row level security;
revoke all on public.lead_media from public, anon, authenticated;

-- Audio whose row is gone (30 days after a delete, or the lead or institution was deleted): the media worker removes it.
-- lint: platform-table media_trash
create table private.media_trash (
    storage_path text primary key,
    created_at timestamptz not null default now(),
    tries integer not null default 0
);
alter table private.media_trash enable row level security;

create or replace function private.lead_media_gone()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into private.media_trash (storage_path) values (old.storage_path) on conflict do nothing;
    return null;
end
$$;
create trigger lead_media_gone after delete on public.lead_media
    for each row execute function private.lead_media_gone();

-- Voice notes follow a merge to the lead that stays, and go back when it is undone.
create or replace function private.leads_media_merge()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.merged_into is not null then
        update public.lead_media set lead_id = new.merged_into, merged_from = new.id where lead_id = new.id;
    else
        update public.lead_media set lead_id = new.id, merged_from = null where merged_from = new.id and lead_id = old.merged_into;
    end if;
    return null;
end
$$;
create trigger leads_media_merge after update of merged_into on public.leads
    for each row when (new.merged_into is distinct from old.merged_into) execute function private.leads_media_merge();

create or replace function private.voice_on(p_institution uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((private.setting(p_institution, 'voice_notes') ->> 'on')::boolean, true)
$$;

-- The lead a recording belongs to: a recording made without internet may arrive after its lead was merged.
create or replace function private.media_lead(p_lead uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
    with recursive t as (
        select id, merged_into, 1 as n from public.leads where id = p_lead and institution_id = public.current_institution_id()
        union all
        select l.id, l.merged_into, t.n + 1 from t join public.leads l on l.id = t.merged_into where t.n < 6
    )
    select id from t where merged_into is null limit 1
$$;

-- Storage: a member may add <own institution>/<a lead they see>/<uuid>.m4a, never replace one.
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
begin
    if inst is null or not public.can_write() or not private.voice_on(inst) or cardinality(part) <> 3 or part[1] <> inst::text
       or part[2] !~ '^[0-9a-f-]{36}$' or part[3] !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\.m4a$' then
        return false;
    end if;
    return exists (
        select 1 from public.leads l where l.id = private.media_lead(part[2]::uuid) and l.deleted_at is null
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at));
exception when invalid_text_representation then
    return false;
end
$$;

-- Everyone who sees the lead hears its voice notes, like its written notes.
create or replace function public.lead_media_file_ok(p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.is_active_member() and exists (
        select 1 from public.lead_media m join public.leads l on l.id = m.lead_id
        where m.storage_path = p_name and m.institution_id = public.current_institution_id() and m.deleted_at is null
          and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at))
$$;

do $$
begin
    if to_regclass('storage.buckets') is not null then
        insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
        values ('lead-media', 'lead-media', false, 20971520, array['audio/mp4'])
        on conflict (id) do nothing;
        execute $p$
            create policy lead_media_add on storage.objects for insert to authenticated
            with check (bucket_id = 'lead-media' and (select public.lead_media_add_ok(name)))
        $p$;
        execute $p$
            create policy lead_media_read on storage.objects for select to authenticated
            using (bucket_id = 'lead-media' and (select public.lead_media_file_ok(name)))
        $p$;
    end if;
end
$$;

-- True when the audio is really there. Where the database has no Storage nothing can be checked.
create or replace function private.media_uploaded(p_path text)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    found_ boolean;
begin
    if to_regclass('storage.objects') is null then
        return true;
    end if;
    execute 'select exists (select 1 from storage.objects where bucket_id = ''lead-media'' and name = $1)' into found_ using p_path;
    return found_;
end
$$;

-- Records a voice note after its upload. Sending the same one twice is fine: the phone retries until it hears back.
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
    l := private.call_lead(coalesce(private.media_lead(p_lead), p_lead));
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

-- Ties my recordings from the call sheet to the call once it is saved.
create or replace function public.voice_notes_link(p_ids uuid[], p_call uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    c public.call_logs;
    n integer;
begin
    if not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    select * into c from public.call_logs where id = p_call and institution_id = public.current_institution_id() and deleted_at is null;
    if c.id is null then
        return 0;
    end if;
    update public.lead_media set call_id = c.id
    where id = any (p_ids) and institution_id = c.institution_id and lead_id = c.lead_id and uploaded_by = auth.uid()
      and call_id is null and deleted_at is null;
    get diagnostics n = row_count;
    return n;
end
$$;

create or replace function public.lead_voice_notes(p_lead uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    cfg jsonb := private.setting(inst, 'voice_notes');
    l public.leads;
begin
    select * into l from public.leads where id = p_lead and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object(
        'folder', inst || '/' || l.id,
        'can_record', public.can_write() and l.deleted_at is null and private.voice_on(inst),
        'max_minutes', coalesce((cfg ->> 'max_minutes')::int, 10),
        'notes', coalesce((
            select jsonb_agg(jsonb_build_object('id', m.id, 'path', m.storage_path, 'context', m.context, 'call_id', m.call_id,
                       'duration_sec', m.duration_sec, 'size_bytes', m.size_bytes, 'at', m.created_at, 'by', p.full_name,
                       'can_delete', public.can_write() and (m.uploaded_by = auth.uid() or public.has_permission('settings.manage')))
                   order by m.created_at desc)
            from (select * from public.lead_media where lead_id = l.id and kind = 'voice' and deleted_at is null
                  order by created_at desc limit 200) m
            left join public.profiles p on p.id = m.uploaded_by), '[]'));
end
$$;

-- Deleting hides it at once; the audio is removed 30 days later, so it can be brought back until then.
create or replace function public.voice_note_delete(p_id uuid, p_restore boolean default false)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    m public.lead_media;
begin
    select * into m from public.lead_media where id = p_id and institution_id = public.current_institution_id() for update;
    if m.id is null then
        raise exception 'Voice note not found.' using errcode = 'P0002';
    end if;
    perform private.call_lead(m.lead_id);
    if m.uploaded_by is distinct from auth.uid() and not public.has_permission('settings.manage') then
        raise exception 'Only the person who recorded it, or an admin, can delete it.' using errcode = '42501';
    end if;
    if (m.deleted_at is null) = p_restore then
        return;
    end if;
    update public.lead_media set deleted_at = case when p_restore then null else now() end,
        deleted_by = case when p_restore then null else auth.uid() end where id = m.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (m.institution_id, m.lead_id, auth.uid(), case when p_restore then 'voice_restored' else 'voice_deleted' end,
        jsonb_build_object('media_id', m.id, 'context', m.context, 'duration_sec', m.duration_sec));
end
$$;

revoke execute on function public.lead_media_add_ok(text) from public, anon;
revoke execute on function public.lead_media_file_ok(text) from public, anon;
revoke execute on function public.voice_note_add(uuid, uuid, text, integer, integer, timestamptz, uuid) from public, anon;
revoke execute on function public.voice_notes_link(uuid[], uuid) from public, anon;
revoke execute on function public.lead_voice_notes(uuid) from public, anon;
revoke execute on function public.voice_note_delete(uuid, boolean) from public, anon;
grant execute on function public.lead_media_add_ok(text) to authenticated;
grant execute on function public.lead_media_file_ok(text) to authenticated;
grant execute on function public.voice_note_add(uuid, uuid, text, integer, integer, timestamptz, uuid) to authenticated;
grant execute on function public.voice_notes_link(uuid[], uuid) to authenticated;
grant execute on function public.lead_voice_notes(uuid) to authenticated;
grant execute on function public.voice_note_delete(uuid, boolean) to authenticated;

-- A voice note counts as a note for the double-call warning.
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
        where a.lead_id = l.id and a.action in ('note_added', 'voice_added') and a.created_at > now() - make_interval(mins => win)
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

