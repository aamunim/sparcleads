-- Transcripts of voice notes with times (spec §2.44, D370), made by the Edge Function `media-worker`
-- with the platform's ElevenLabs key; minutes are counted per institution and month. The same worker
-- removes audio nobody needs any more.

alter table public.lead_media
    add column transcript_status text not null default 'off' check (transcript_status in ('off', 'pending', 'done', 'failed', 'limit')),
    add column transcript text,
    -- [{"s": start in seconds, "e": end, "t": text}]
    add column segments jsonb,
    add column transcript_tries integer not null default 0,
    add column transcript_next timestamptz,
    add column transcript_error text;
create index lead_media_transcript_idx on public.lead_media (transcript_next)
    where transcript_status = 'pending' and deleted_at is null;

-- Seconds sent for transcription, by month; they stay when a voice note is deleted.
-- lint: platform-table voice_seconds
create table private.voice_seconds (
    tenant_id uuid not null references public.institutions (id) on delete cascade,
    month date not null,
    seconds integer not null default 0,
    primary key (tenant_id, month)
);
alter table private.voice_seconds enable row level security;

-- What the worker said last: does it have a key.
-- lint: platform-table media_worker
create table private.media_worker (
    one boolean primary key default true check (one),
    has_key boolean not null,
    seen_at timestamptz not null default now()
);
alter table private.media_worker enable row level security;

create or replace function private.plan_meters()
returns text[]
language sql
immutable
set search_path = ''
as $$
    select array['members', 'open_leads', 'branches', 'levels', 'sms_month', 'voice_month']
$$;

create or replace function private.plan_usage(p_inst uuid, p_meter text)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select case p_meter
        when 'members' then (select count(*)::int from public.memberships where institution_id = p_inst and status = 'active')
        when 'open_leads' then (select count(*)::int from public.leads where institution_id = p_inst and deleted_at is null
                                and merged_into is null and closed_at is null and banked_at is null)
        when 'branches' then (select count(*)::int from public.branches where institution_id = p_inst and is_active)
        when 'levels' then (select count(*)::int from public.institution_levels where institution_id = p_inst)
        when 'voice_month' then (select coalesce(ceil(sum(seconds) / 60.0), 0)::int from private.voice_seconds
                               where tenant_id = p_inst and month = date_trunc('month', now() at time zone 'Asia/Dhaka')::date)
        when 'sms_month' then (select coalesce(sum(parts), 0)::int from public.sms_messages where institution_id = p_inst
                               and status in ('sent', 'delivered')
                               and created_at >= date_trunc('month', now() at time zone 'Asia/Dhaka') at time zone 'Asia/Dhaka')
    end
$$; 

-- Minutes an institution may use in a month: the plan's number, else 300.
create or replace function private.voice_minutes_max(p_institution uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(nullif(private.plan_limit(p_institution, 'voice_month') ->> 'max', '')::int, 300)
$$;

-- Can a new voice note get a transcript here: the module is on and the platform has a key.
create or replace function private.transcripts_on(p_institution uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select private.module_enabled(p_institution, 'voice_notes')
       and exists (select 1 from private.media_worker where has_key)
$$;

create or replace function private.lead_media_transcript()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.kind = 'voice' and private.module_enabled(new.institution_id, 'voice_notes') then
        new.transcript_status := 'pending';
        new.transcript_next := now();
    end if;
    return new;
end
$$;
create trigger lead_media_transcript before insert on public.lead_media
    for each row execute function private.lead_media_transcript();

-- Wakes the worker when there is something to do; once an hour without, so a key that was just set is known.
create or replace function private.media_kick()
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    url text;
    secret text;
begin
    if not exists (select 1 from public.lead_media m where m.transcript_status = 'pending' and m.deleted_at is null and m.transcript_next <= now()
                     and exists (select 1 from private.media_worker where has_key))
       and not exists (select 1 from private.media_trash where tries < 20)
       and exists (select 1 from private.media_worker where seen_at > now() - interval '1 hour') then
        return 'idle';
    end if;
    if to_regclass('vault.decrypted_secrets') is not null then
        execute 'select max(decrypted_secret) filter (where name = ''project_url''),
                        max(decrypted_secret) filter (where name = ''push_send_secret'')
                 from vault.decrypted_secrets where name in (''project_url'', ''push_send_secret'')'
            into url, secret;
    end if;
    if url is null or secret is null or to_regprocedure('net.http_post(text,jsonb,jsonb,jsonb,integer)') is null then
        return 'no_worker';
    end if;
    execute 'select net.http_post(url := $1, body := ''{}''::jsonb,
                 headers := jsonb_build_object(''content-type'', ''application/json'', ''x-worker-secret'', $2),
                 timeout_milliseconds := 5000)'
        using rtrim(url, '/') || '/functions/v1/media-worker', secret;
    return 'kicked';
end
$$;

create or replace function private.lead_media_kick()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform private.media_kick();
    return null;
end
$$;
create trigger lead_media_kick after insert on public.lead_media
    for each row when (new.transcript_status = 'pending') execute function private.lead_media_kick();

-- Every night: voice notes deleted more than 30 days ago go for good (their audio goes to media_trash), and
-- what waited a week for a transcript stops waiting.
create or replace function private.media_purge()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    n integer;
begin
    delete from public.lead_media where deleted_at < now() - interval '30 days';
    get diagnostics n = row_count;
    update public.lead_media set transcript_status = 'off' where transcript_status = 'pending' and created_at < now() - interval '7 days'
        and transcript_next < now() - interval '7 days';
    return n;
end
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('media-worker', '*/5 * * * *', 'select private.media_kick()');
        perform cron.schedule('media-purge', '40 21 * * *', 'select private.media_purge()');
    end if;
end
$$;

-- The worker's calls (service role only). A claim is a try: three tries, ten minutes apart, then it failed.
create or replace function public.media_worker_claim(p_has_key boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    m public.lead_media;
    notes jsonb := '[]';
    paths jsonb;
begin
    insert into private.media_worker (one, has_key) values (true, p_has_key)
    on conflict (one) do update set has_key = excluded.has_key, seen_at = now();
    with t as (
        select storage_path from private.media_trash where tries < 20 order by created_at limit 100 for update skip locked
    ), u as (
        update private.media_trash x set tries = tries + 1 from t where x.storage_path = t.storage_path returning x.storage_path
    )
    select coalesce(jsonb_agg(storage_path), '[]') into paths from u;
    if p_has_key then
        for m in select * from public.lead_media where transcript_status = 'pending' and deleted_at is null and transcript_next <= now()
                 order by transcript_next limit 5 for update skip locked loop
            if not private.module_enabled(m.institution_id, 'voice_notes') then
                update public.lead_media set transcript_status = 'off' where id = m.id;
            elsif m.transcript_tries >= 3 then
                update public.lead_media set transcript_status = 'failed' where id = m.id;
            elsif private.plan_usage(m.institution_id, 'voice_month') + ceil(m.duration_sec / 60.0)
                  > private.voice_minutes_max(m.institution_id) then
                update public.lead_media set transcript_status = 'limit' where id = m.id;
            else
                update public.lead_media set transcript_tries = transcript_tries + 1, transcript_next = now() + interval '10 minutes'
                where id = m.id;
                notes := notes || jsonb_build_object('id', m.id, 'path', m.storage_path, 'mime', m.mime);
            end if;
        end loop;
    end if;
    return jsonb_build_object('trash', paths, 'notes', notes);
end
$$;

-- p_text null: it did not work; p_again false: trying again would not help.
create or replace function public.media_worker_done(p_id uuid, p_text text, p_segments jsonb default null, p_seconds integer default null,
    p_error text default null, p_again boolean default true)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    m public.lead_media;
begin
    select * into m from public.lead_media where id = p_id and transcript_status = 'pending' for update;
    if m.id is null then
        return;
    end if;
    if p_text is null then
        update public.lead_media set transcript_error = left(p_error, 300),
            transcript_status = case when not p_again or transcript_tries >= 3 then 'failed' else 'pending' end
        where id = m.id;
        return;
    end if;
    update public.lead_media set transcript_status = 'done', transcript = left(p_text, 200000), segments = coalesce(p_segments, '[]'),
        transcript_error = null where id = m.id;
    insert into private.voice_seconds (tenant_id, month, seconds)
    values (m.institution_id, date_trunc('month', now() at time zone 'Asia/Dhaka')::date, greatest(coalesce(p_seconds, m.duration_sec), 1))
    on conflict (tenant_id, month) do update set seconds = private.voice_seconds.seconds + excluded.seconds;
end
$$;

create or replace function public.media_worker_trashed(p_paths text[])
returns void
language sql
security definer
set search_path = ''
as $$
    delete from private.media_trash where storage_path = any (p_paths)
$$;

-- "Try again" on a voice note without a transcript (it failed, the month was full, or the module was off then).
create or replace function public.voice_transcript_retry(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    m public.lead_media;
begin
    select * into m from public.lead_media where id = p_id and institution_id = public.current_institution_id() and deleted_at is null for update;
    if m.id is null then
        raise exception 'Voice note not found.' using errcode = 'P0002';
    end if;
    perform private.call_lead(m.lead_id);
    if not private.transcripts_on(m.institution_id) then
        raise exception 'Transcripts are turned off.' using errcode = '55000';
    end if;
    if m.transcript_status in ('off', 'failed', 'limit') then
        update public.lead_media set transcript_status = 'pending', transcript_tries = 0, transcript_next = now(), transcript_error = null
        where id = m.id;
        perform private.media_kick();
    end if;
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
        'transcripts', private.transcripts_on(inst),
        'max_minutes', coalesce((cfg ->> 'max_minutes')::int, 10),
        'notes', coalesce((
            select jsonb_agg(jsonb_build_object('id', m.id, 'path', m.storage_path, 'context', m.context, 'call_id', m.call_id,
                       'duration_sec', m.duration_sec, 'size_bytes', m.size_bytes, 'at', m.created_at, 'by', p.full_name,
                       'transcript', m.transcript_status, 'segments', coalesce(m.segments, '[]'),
                       'can_delete', public.can_write() and (m.uploaded_by = auth.uid() or public.has_permission('settings.manage')))
                   order by m.created_at desc)
            from (select * from public.lead_media where lead_id = l.id and kind = 'voice' and deleted_at is null
                  order by created_at desc limit 200) m
            left join public.profiles p on p.id = m.uploaded_by), '[]'));
end
$$; 

-- "Notes too" also finds words that were said.
create or replace function public.leads_said(p_words text)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
    select distinct m.lead_id from public.lead_media m join public.leads l on l.id = m.lead_id
    where public.is_active_member() and m.institution_id = public.current_institution_id() and m.deleted_at is null
      and length(p_words) >= 2 and m.transcript ilike '%' || p_words || '%'
      and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
$$;

create or replace function public.leads_list(p jsonb default '{}')
returns jsonb
language plpgsql
stable
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    q text := public.search_clean(p ->> 'q');
    digits text;
    w text := 'l.institution_id = $2';
    ord text;
    -- grouping (D308): the group a lead is in, and the order of the groups
    grp text := 'null::text';
    grp_ord text;
    lim integer := least(greatest(coalesce((p ->> 'limit')::int, 30), 1), 100);
    off integer := greatest(coalesce((p ->> 'offset')::int, 0), 0);
    closed text := coalesce(p ->> 'closed', 'auto');
    rows jsonb;
    total integer;
    today date := (now() at time zone tz)::date;
    -- ⚡ Activity filter (§6.4, D238)
    a jsonb := case when jsonb_typeof(p -> 'activity') = 'object' then p -> 'activity' end;
    a_kind text := a ->> 'kind';
    a_out text := a ->> 'outcome';
    a_not boolean := coalesce((a ->> 'not')::boolean, false);
    a_min integer := 1;
    a_from timestamptz;
    a_to timestamptz;
    ev text;
    actj text := 'left join lateral (select null::int as n, null::timestamptz as last_at, null::text as last_by,
        null::text as last_info) act on true';
begin
    if not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    w := w || ' and l.deleted_at is null and l.merged_into is null and l.banked_at is null';
    if a_kind not in ('call', 'note', 'stage', 'visit', 'handover', 'whatsapp', 'wa_open', 'fee', 'payment', 'papers') then
        a := null;
        a_kind := null;
    end if;
    if a is not null then
        a_min := least(greatest(coalesce((a ->> 'min')::int, 1), 1), 100);
        select x.lo, x.hi into a_from, a_to from public.activity_window(a, tz) x;
    end if;
    -- search: text fields, and numbers from 3 digits up; closed leads always included
    if q is not null then
        digits := regexp_replace(regexp_replace(q, '[^0-9]', '', 'g'), '^(00)?880', '0');
        w := w || ' and (l.name ilike ''%%'' || $3 || ''%%'' or l.guardian_name ilike ''%%'' || $3 || ''%%''
            or l.email ilike ''%%'' || $3 || ''%%'' or l.area ilike ''%%'' || $3 || ''%%''
            or l.whatsapp_username ilike ''%%'' || ltrim($3, ''@'') || ''%%''';
        if length(digits) >= 3 then
            w := w || ' or l.phone like ''%%'' || $4 || ''%%'' or l.alt_phone like ''%%'' || $4 || ''%%''
                or l.extra_phones_text like ''%%'' || $4 || ''%%'' or l.guardian_phone like ''%%'' || $4 || ''%%''
                or replace(l.whatsapp_number, ''+'', '''') like ''%%'' || ltrim($4, ''0'') || ''%%''';
        end if;
        if coalesce((p ->> 'notes_too')::boolean, false) and length(q) >= 2 then
            w := w || ' or l.notes ilike ''%%'' || $3 || ''%%'' or l.id in (select public.leads_said($3))';
        end if;
        w := w || ')';
    end if;
    -- closed leads are hidden unless searching, filtering by stage, or asked for
    if closed = 'only' then
        w := w || ' and l.closed_at is not null';
    elsif closed = 'auto' and q is null and p -> 'stage_ids' is null and p -> 'ids' is null
          and p -> 'admitted' is null and p -> 'lost_reason_ids' is null and p -> 'papers' is null
          and p -> 'batch_ids' is null and jsonb_typeof(p -> 'added') is distinct from 'string'
          and coalesce(p ->> 'fee', '') not in ('final', 'paid')
          and not (coalesce(a_kind, '') in ('payment', 'papers', 'stage') and not a_not) then
        w := w || ' and l.closed_at is null';
    end if;
    if jsonb_typeof(p -> 'stage_ids') = 'array' then
        w := w || ' and l.stage_id in (select (jsonb_array_elements_text($1 -> ''stage_ids''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'source_ids') = 'array' then
        w := w || ' and l.source_id in (select (jsonb_array_elements_text($1 -> ''source_ids''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'campaign_ids') = 'array' then
        w := w || ' and l.campaign_id in (select (jsonb_array_elements_text($1 -> ''campaign_ids''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'lead_type_ids') = 'array' then
        w := w || ' and l.lead_type_id in (select (jsonb_array_elements_text($1 -> ''lead_type_ids''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'course_ids') = 'array' then
        w := w || ' and l.course_ids && array(select (jsonb_array_elements_text($1 -> ''course_ids''))::uuid)';
    end if;
    -- D289: a branch by the lead's own branch or a class placed in it; a department by its classes
    if jsonb_typeof(p -> 'branch_ids') = 'array' then
        w := w || ' and (l.branch_id in (select (jsonb_array_elements_text($1 -> ''branch_ids''))::uuid)
            or l.course_ids && array(select c.id from public.courses c where c.institution_id = $2
                and c.branch_id in (select (jsonb_array_elements_text($1 -> ''branch_ids''))::uuid)))';
    end if;
    if jsonb_typeof(p -> 'department_ids') = 'array' then
        w := w || ' and l.course_ids && array(select c.id from public.courses c where c.institution_id = $2
            and c.department_id in (select (jsonb_array_elements_text($1 -> ''department_ids''))::uuid))';
    end if;
    if jsonb_typeof(p -> 'ids') = 'array' then
        w := w || ' and l.id in (select (jsonb_array_elements_text($1 -> ''ids''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'tag_ids') = 'array' then
        w := w || ' and exists (select 1 from public.lead_tags t where t.lead_id = l.id
            and t.tag_id in (select (jsonb_array_elements_text($1 -> ''tag_ids''))::uuid))';
    end if;
    if jsonb_typeof(p -> 'created_by') = 'array' then
        w := w || ' and l.created_by in (select (jsonb_array_elements_text($1 -> ''created_by''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'assigned_to') = 'array' then
        w := w || ' and (l.assigned_to in (select (x)::uuid from jsonb_array_elements_text($1 -> ''assigned_to'') x where x <> ''none'')
            or ($1 -> ''assigned_to'' ? ''none'' and l.assigned_to is null))';
    end if;
    if jsonb_typeof(p -> 'ratings') = 'array' then
        w := w || ' and (l.rating in (select jsonb_array_elements_text($1 -> ''ratings'')) or ($1 -> ''ratings'' ? ''none'' and l.rating is null))';
    end if;
    -- 🔮 AI levels (hot / warm / cold); the chance rows are only readable to people who may see the chance
    if jsonb_typeof(p -> 'ai_levels') = 'array' then
        w := w || ' and ch.level in (select jsonb_array_elements_text($1 -> ''ai_levels''))';
    end if;
    -- dates are local days of the institution, both ends counted
    -- leads following one course's pipeline (D308, the board's course picker)
    if jsonb_typeof(p -> 'pipeline_course') = 'string' then
        w := w || ' and coalesce(l.pipeline_course_id, l.course_ids[1]) = ($1 ->> ''pipeline_course'')::uuid';
    end if;
    -- in the same stage for at least this many days (D297, the board's "stuck" count)
    if jsonb_typeof(p -> 'stuck_days') = 'number' then
        w := w || format(' and coalesce((select max(h.changed_at) from public.lead_stage_history h where h.lead_id = l.id), l.created_at)
            < now() - make_interval(days => %s)', least(greatest((p ->> 'stuck_days')::int, 1), 365));
    end if;
    if jsonb_typeof(p -> 'next_call') = 'string' then
        w := w || case p ->> 'next_call'
            when 'overdue' then ' and l.next_follow_up_at < now()'
            when 'today' then ' and (l.next_follow_up_at at time zone $5)::date = $6'
            when 'tomorrow' then ' and (l.next_follow_up_at at time zone $5)::date = $6 + 1'
            when 'week' then ' and (l.next_follow_up_at at time zone $5)::date between $6 and $6 + 7'
            when 'not_set' then ' and l.next_follow_up_at is null'
            else '' end;
    elsif public.day_range(p -> 'next_call') is not null then
        w := w || format(' and (l.next_follow_up_at at time zone $5)::date <@ %L::daterange', public.day_range(p -> 'next_call'));
    end if;
    if jsonb_typeof(p -> 'added') = 'string' then
        w := w || case p ->> 'added'
            when 'today' then ' and (l.created_at at time zone $5)::date = $6'
            when '7d' then ' and (l.created_at at time zone $5)::date >= $6 - 6'
            when '30d' then ' and (l.created_at at time zone $5)::date >= $6 - 29'
            when 'month' then ' and date_trunc(''month'', l.created_at at time zone $5) = date_trunc(''month'', $6::timestamp)'
            else '' end;
    elsif public.day_range(p -> 'added') is not null then
        w := w || format(' and (l.created_at at time zone $5)::date <@ %L::daterange', public.day_range(p -> 'added'));
    end if;
    if jsonb_typeof(p -> 'last_contacted') = 'string' then
        w := w || case p ->> 'last_contacted'
            when 'never' then ' and l.last_contacted_at is null'
            when 'today' then ' and (l.last_contacted_at at time zone $5)::date = $6'
            when '7d' then ' and (l.last_contacted_at at time zone $5)::date >= $6 - 6'
            when 'no_7d' then ' and (l.last_contacted_at is null or (l.last_contacted_at at time zone $5)::date < $6 - 6)'
            when 'no_30d' then ' and (l.last_contacted_at is null or (l.last_contacted_at at time zone $5)::date < $6 - 29)'
            else '' end;
    elsif public.day_range(p -> 'last_contacted') is not null then
        w := w || format(' and (l.last_contacted_at at time zone $5)::date <@ %L::daterange', public.day_range(p -> 'last_contacted'));
    end if;
    w := w || case p ->> 'contact_by'
        when 'has_phone' then ' and l.phone is not null'
        when 'wa_only' then ' and l.phone is null'
        when 'wa_number' then ' and l.whatsapp_number is not null'
        when 'wa_username' then ' and l.whatsapp_username is not null'
        else '' end;
    -- D237: admitted (still admitted: not cancelled), Not Now reason, batch, papers, campus visit
    if jsonb_typeof(p -> 'admitted') = 'string' then
        w := w || ' and l.admitted_at is not null and l.cancelled_at is null' || case p ->> 'admitted'
            when 'this_month' then ' and date_trunc(''month'', l.admitted_at at time zone $5) = date_trunc(''month'', $6::timestamp)'
            when 'last_month' then ' and date_trunc(''month'', l.admitted_at at time zone $5) = date_trunc(''month'', $6::timestamp) - interval ''1 month'''
            when '30d' then ' and (l.admitted_at at time zone $5)::date >= $6 - 29'
            when 'year' then ' and date_trunc(''year'', l.admitted_at at time zone $5) = date_trunc(''year'', $6::timestamp)'
            else '' end;
    elsif public.day_range(p -> 'admitted') is not null then
        w := w || format(' and l.admitted_at is not null and l.cancelled_at is null
            and (l.admitted_at at time zone $5)::date <@ %L::daterange', public.day_range(p -> 'admitted'));
    end if;
    if jsonb_typeof(p -> 'lost_reason_ids') = 'array' then
        w := w || ' and l.lost_reason_id in (select (jsonb_array_elements_text($1 -> ''lost_reason_ids''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'batch_ids') = 'array' then
        w := w || ' and l.admitted_at is not null and l.cancelled_at is null
            and l.admitted_batch_id in (select (jsonb_array_elements_text($1 -> ''batch_ids''))::uuid)';
    end if;
    -- papers: open and admitted leads only (Not Now and cancelled left out)
    if jsonb_typeof(p -> 'papers') = 'string' and p ->> 'papers' in ('all', 'missing', 'none', 'originals', 'no_place') then
        w := w || ' and l.cancelled_at is null and (l.closed_at is null or l.admitted_at is not null)' || case p ->> 'papers'
            when 'all' then ' and pc.required > 0 and pc.missing = 0'
            when 'missing' then ' and pc.missing > 0 and pc.received > 0'
            when 'none' then ' and pc.required > 0 and pc.received = 0'
            when 'originals' then ' and exists (select 1 from public.lead_papers lp where lp.lead_id = l.id
                and lp.status = ''received'' and lp.copy_type = ''original'' and lp.returned_at is null)'
            else ' and exists (select 1 from public.lead_papers lp where lp.lead_id = l.id and lp.status = ''received''
                and lp.kept_at is null) and not exists (select 1 from public.lead_paper_folders pf where pf.lead_id = l.id)' end;
    end if;
    if jsonb_typeof(p -> 'visit') = 'string' then
        w := w || case p ->> 'visit'
            when 'planned' then ' and exists (select 1 from public.lead_visits lv where lv.lead_id = l.id and lv.status = ''planned''
                and lv.planned_at >= now())'
            when 'today' then ' and exists (select 1 from public.lead_visits lv where lv.lead_id = l.id and lv.status = ''planned''
                and (lv.planned_at at time zone $5)::date = $6)'
            when 'overdue' then ' and exists (select 1 from public.lead_visits lv where lv.lead_id = l.id and lv.status = ''planned''
                and lv.planned_at < now())'
            when 'visited' then ' and exists (select 1 from public.lead_visits lv where lv.lead_id = l.id and lv.status = ''visited'')'
            when 'missed' then ' and exists (select 1 from public.lead_visits lv where lv.lead_id = l.id and lv.status = ''missed'')
                and not exists (select 1 from public.lead_visits lv where lv.lead_id = l.id and lv.status = ''visited'')'
            when 'never' then ' and not exists (select 1 from public.lead_visits lv where lv.lead_id = l.id and lv.status <> ''cancelled'')'
            else '' end;
    elsif public.day_range(p -> 'visit') is not null then
        -- D239: "Visit planned for" one day or more
        w := w || format(' and exists (select 1 from public.lead_visits lv where lv.lead_id = l.id and lv.status <> ''cancelled''
            and (lv.planned_at at time zone $5)::date <@ %L::daterange)', public.day_range(p -> 'visit'));
    end if;
    -- D238: fee / payment (form and admission fee only, §2.5 boundary)
    if jsonb_typeof(p -> 'fee') = 'string' then
        w := w || case p ->> 'fee'
            when 'negotiating' then ' and l.fee_status = ''negotiating'''
            when 'discount_waiting' then ' and l.fee_status = ''discount_waiting'''
            when 'discount_given' then ' and l.fee_status = ''discount_given'''
            when 'final' then ' and l.fee_status = ''final'' and l.admitted_at is not null and l.cancelled_at is null'
            when 'none' then ' and l.fee_status is null'
            when 'paid' then ' and l.fee_paid > 0 and l.fee_due is not null and l.fee_due <= 0'
            else '' end;
    end if;
    -- D238: ⚡ activity. The events of one kind for the lead, then counted in the time window
    if a is not null then
        ev := case a_kind
            when 'call' then 'select c.called_at as at, c.user_id as by_user, c.outcome as info from public.call_logs c
                where c.lead_id = l.id and c.deleted_at is null and c.channel = ''phone'' and c.outcome <> ''message''' ||
                case a_out
                    when 'connected' then ' and c.direction = ''outgoing'' and c.outcome = ''connected'''
                    when 'no_answer' then ' and c.direction = ''outgoing'' and c.outcome = ''no_answer''
                        and c.called_at > coalesce((select max(c2.called_at) from public.call_logs c2 where c2.lead_id = l.id
                            and c2.deleted_at is null and c2.outcome = ''connected''), ''-infinity'')'
                    when 'busy' then ' and c.direction = ''outgoing'' and c.outcome = ''busy'''
                    when 'missed' then ' and (c.direction in (''missed'', ''rejected'') or c.outcome in (''missed'', ''rejected''))'
                    else ' and c.direction = ''outgoing''' end
            when 'note' then 'select na.created_at as at, na.user_id as by_user, left(na.details ->> ''text'', 80) as info
                from public.lead_activity na where na.lead_id = l.id and na.action = ''note_added''' ||
                case when length(btrim(coalesce(a ->> 'words', ''))) >= 2
                    then ' and na.details ->> ''text'' ilike ''%%'' || btrim($1 #>> ''{activity,words}'') || ''%%''' else '' end ||
                ' union all select c.called_at, c.user_id, left(c.notes, 80) from public.call_logs c
                where c.lead_id = l.id and c.deleted_at is null and btrim(coalesce(c.notes, '''')) <> ''''' ||
                case when length(btrim(coalesce(a ->> 'words', ''))) >= 2
                    then ' and c.notes ilike ''%%'' || btrim($1 #>> ''{activity,words}'') || ''%%''' else '' end
            when 'stage' then 'select h.changed_at as at, h.changed_by as by_user, h.to_stage_id::text as info
                from public.lead_stage_history h where h.lead_id = l.id and h.from_stage_id is not null' ||
                case when a ->> 'from' ~ '^[0-9a-f-]{36}$' then ' and h.from_stage_id = ($1 #>> ''{activity,from}'')::uuid' else '' end ||
                case when a ->> 'to' ~ '^[0-9a-f-]{36}$' then ' and h.to_stage_id = ($1 #>> ''{activity,to}'')::uuid' else '' end
            when 'visit' then 'select coalesce(lv.visited_at, lv.created_at) as at, coalesce(lv.updated_by, lv.created_by) as by_user,
                lv.status as info from public.lead_visits lv where lv.lead_id = l.id and lv.status <> ''cancelled'''
            when 'handover' then 'select ha.created_at as at, ha.user_id as by_user, ha.details ->> ''to'' as info
                from public.lead_activity ha where ha.lead_id = l.id and ha.action = ''assigned'' and ha.details ->> ''to'' is not null'
            when 'whatsapp' then 'select c.called_at as at, c.user_id as by_user, c.outcome as info from public.call_logs c
                where c.lead_id = l.id and c.deleted_at is null and c.channel = ''whatsapp''
                union all select wa.created_at, wa.user_id, ''shared'' from public.lead_activity wa
                where wa.lead_id = l.id and wa.action = ''shared_whatsapp'''
            -- D242: WhatsApp opens from the app; "replied" counts the lead's WhatsApp messages within 7 days of an open
            when 'wa_open' then case a_out
                when 'replied' then 'select c.called_at as at, o.user_id as by_user, ''replied'' as info from public.call_logs c
                    cross join lateral (select wo.user_id from public.wa_opens wo where wo.lead_id = l.id and wo.opened_at <= c.called_at
                        and wo.opened_at > c.called_at - interval ''7 days'' order by wo.opened_at desc limit 1) o
                    where c.lead_id = l.id and c.deleted_at is null and c.channel = ''whatsapp'' and c.direction = ''incoming''
                    and c.media = ''message'''
                else 'select wo.opened_at as at, wo.user_id as by_user, wo.result as info from public.wa_opens wo
                    where wo.lead_id = l.id' ||
                    case a_out
                        when 'sent' then ' and wo.result = ''sent'''
                        when 'unsent' then ' and wo.result in (''unknown'', ''nothing'') and not wo.estimated_sent'
                        else '' end
                end
            when 'fee' then 'select ne.created_at as at, ne.created_by as by_user, ne.kind as info
                from public.negotiation_events ne where ne.lead_id = l.id'
            when 'payment' then 'select fp.paid_at as at, fp.received_by as by_user, fp.amount::text as info
                from public.fee_payments fp where fp.lead_id = l.id and fp.kind = ''payment'' and fp.voided_at is null'
            else 'select lp.received_at as at, lp.received_by as by_user, lp.paper_id::text as info
                from public.lead_papers lp where lp.lead_id = l.id and lp.status = ''received'' and lp.received_at is not null'
            end;
        actj := format('left join lateral (select count(*)::int as n, max(e.at) as last_at,
                (select pr.full_name from public.profiles pr where pr.id = (array_agg(e.by_user order by e.at desc))[1]) as last_by,
                (array_agg(e.info order by e.at desc))[1] as last_info
            from (%s) e where e.at >= %L and e.at < %L%s) act on true', ev, a_from, a_to,
            case when a ->> 'by' ~ '^[0-9a-f-]{36}$' then ' and e.by_user = ($1 #>> ''{activity,by}'')::uuid' else '' end);
        w := w || case when a_not then format(' and act.n < %s', a_min) else format(' and act.n >= %s', a_min) end;
    end if;
    if coalesce((p ->> 'starred')::boolean, false) then
        w := w || ' and exists (select 1 from public.lead_stars s where s.lead_id = l.id and s.user_id = auth.uid())';
    end if;
    -- every sort ends with id, so pages are stable
    ord := case p ->> 'sort'
        when 'newest' then 'l.created_at desc, l.id'
        when 'oldest' then 'l.created_at, l.id'
        when 'name' then 'lower(l.name), l.created_at desc, l.id'
        when 'not_contacted_longest' then 'l.last_contacted_at nulls first, l.created_at, l.id'
        when 'recently_contacted' then 'l.last_contacted_at desc nulls last, l.id'
        when 'score' then 'l.score desc nulls last, l.next_follow_up_at nulls last, l.id'
        when 'ai_chance' then 'ch.chance desc nulls last, l.next_follow_up_at nulls last, l.id'
        when 'ai_call_first' then 'ch.level_rank desc nulls last, l.last_contacted_at nulls first, l.id'
        when 'ai_rising' then '(ch.chance - ch.prev_chance) desc nulls last, ch.chance desc nulls last, l.id'
        when 'ai_falling' then '(ch.chance - ch.prev_chance) nulls last, ch.chance nulls last, l.id'
        when 'ai_lowest' then 'ch.chance nulls last, l.id'
        when 'wa_last_open' then 'wt.last_at desc nulls last, l.id'
        else 'l.next_follow_up_at nulls last, l.created_at desc, l.id' end;
    if coalesce((p ->> 'recent')::boolean, false) then
        w := w || ' and v.viewed_at is not null';
        ord := 'v.viewed_at desc, l.id';
    end if;
    -- one group after another, each in the chosen sort; leads without a value come last
    case p ->> 'group'
        when 'stage' then
            grp := 'l.stage_id::text';
            grp_ord := '(select st.sort_order from public.pipeline_stages st where st.id = l.stage_id)';
        when 'course' then
            grp := 'coalesce(l.pipeline_course_id, l.course_ids[1])::text';
            grp_ord := '(select lower(co.name) from public.courses co where co.id = coalesce(l.pipeline_course_id, l.course_ids[1]))';
        when 'source' then
            grp := 'l.source_id::text';
            grp_ord := '(select lower(so.name) from public.lead_sources so where so.id = l.source_id)';
        when 'assigned_to' then
            grp := 'l.assigned_to::text';
            grp_ord := '(select lower(gp.full_name) from public.profiles gp where gp.id = l.assigned_to)';
        when 'rating' then
            grp := 'l.rating';
            grp_ord := 'array_position(array[''hot'', ''warm'', ''cold''], l.rating::text)';
        else null;
    end case;
    if grp_ord is not null then
        ord := '(' || grp || ') is null, ' || grp_ord || ' nulls last, ' || grp || ', ' || ord;
    end if;

    -- only the ids (D312: the SMS Center filters like this list), up to 20,000
    if coalesce((p ->> 'ids_only')::boolean, false) then
        execute format($q$
            select coalesce(jsonb_agg(x.id), '[]') from (select l.id
            from public.leads l
            left join public.lead_views v on v.lead_id = l.id and v.user_id = auth.uid()
            left join public.lead_chances ch on ch.lead_id = l.id and ch.chance is not null
            left join lateral (
                select count(*) filter (where coalesce(lp.status, '') <> 'not_needed')::int as required,
                       count(*) filter (where lp.status = 'received')::int as received,
                       count(*) filter (where lp.status is null)::int as missing
                from public.admission_papers ap
                left join public.lead_papers lp on lp.institution_id = l.institution_id and lp.lead_id = l.id and lp.paper_id = ap.id
                where ap.institution_id = l.institution_id and ap.is_active and ap.is_required
                  and (cardinality(ap.course_ids) = 0 or ap.course_ids && case when l.admitted_course_id is not null
                       then array[l.admitted_course_id] else l.course_ids end)) pc on true
            %s
            where %s
            order by l.created_at desc, l.id
            limit %s) x
            $q$, actj, w, least(greatest(coalesce((p ->> 'limit')::int, 5000), 1), 20001))
            using p, inst, q, coalesce(digits, ''), tz, today
            into rows;
        return jsonb_build_object('ids', rows);
    end if;

    execute format($q$
        select coalesce(jsonb_agg(r order by n), '[]'), max(total)::int from (
            select row_number() over (order by %2$s) as n, count(*) over () as total,
                jsonb_build_object('id', l.id, 'name', l.name, 'phone', l.phone, 'whatsapp_number', l.whatsapp_number,
                    'whatsapp_username', l.whatsapp_username, 'stage_id', l.stage_id, 'rating', l.rating, 'score', l.score,
                    'assigned_to', l.assigned_to, 'source_id', l.source_id, 'course_ids', l.course_ids,
                    'next_follow_up_at', l.next_follow_up_at, 'last_contacted_at', l.last_contacted_at,
                    'created_at', l.created_at, 'closed_at', l.closed_at, 'version', l.version,
                    'stage_since', coalesce((select max(h.changed_at) from public.lead_stage_history h where h.lead_id = l.id), l.created_at),
                    'ai_chance', ch.chance, 'ai_level', ch.level,
                    'papers', case when l.cancelled_at is null and (l.closed_at is null or l.admitted_at is not null)
                        and pc.required > 0 then jsonb_build_object('required', pc.required, 'received', pc.received) end,
                    'admitted_at', l.admitted_at,
                    'group_key', %6$s,
                    'group_n', %7$s,
                    'group_label', %8$s,
                    'wa', case when wt.today > 0 then jsonb_build_object('opens', wt.today, 'sent', wt.today_sent) end,
                    'last_touch', case when lt.at is not null then jsonb_build_object('kind', lt.kind, 'at', lt.at,
                        'by', (select pr.full_name from public.profiles pr where pr.id = lt.by_user), 'outcome', lt.outcome,
                        'direction', lt.direction, 'channel', lt.channel, 'duration_sec', lt.dur, 'text', lt.body) end,
                    'activity', case when act.n > 0 then jsonb_build_object('n', act.n, 'at', act.last_at,
                        'by', act.last_by, 'info', act.last_info) end,
                    'starred', exists (select 1 from public.lead_stars s where s.lead_id = l.id and s.user_id = auth.uid()),
                    'match', case when $3 is null then null
                        when l.name ilike '%%' || $3 || '%%' then 'name'
                        when length($4) >= 3 and (l.phone like '%%' || $4 || '%%') then 'phone'
                        when length($4) >= 3 and (l.alt_phone like '%%' || $4 || '%%' or l.extra_phones_text like '%%' || $4 || '%%')
                            then 'other_phone'
                        when l.guardian_name ilike '%%' || $3 || '%%' or l.guardian_phone like '%%' || $4 || '%%' then 'guardian'
                        when l.whatsapp_username ilike '%%' || ltrim($3, '@') || '%%' or l.whatsapp_number like '%%' || $4 || '%%'
                            then 'whatsapp'
                        when l.email ilike '%%' || $3 || '%%' then 'email'
                        when l.area ilike '%%' || $3 || '%%' then 'area'
                        else 'notes' end) as r
            from public.leads l
            left join public.lead_views v on v.lead_id = l.id and v.user_id = auth.uid()
            left join public.lead_chances ch on ch.lead_id = l.id and ch.chance is not null
            left join lateral (
                select count(*) filter (where coalesce(lp.status, '') <> 'not_needed')::int as required,
                       count(*) filter (where lp.status = 'received')::int as received,
                       count(*) filter (where lp.status is null)::int as missing
                from public.admission_papers ap
                left join public.lead_papers lp on lp.institution_id = l.institution_id and lp.lead_id = l.id and lp.paper_id = ap.id
                where ap.institution_id = l.institution_id and ap.is_active and ap.is_required
                  and (cardinality(ap.course_ids) = 0 or ap.course_ids && case when l.admitted_course_id is not null
                       then array[l.admitted_course_id] else l.course_ids end)) pc on true
            left join lateral (
                select count(*) filter (where wo.opened_at >= $6::timestamp at time zone $5)::int as today,
                       count(*) filter (where wo.opened_at >= $6::timestamp at time zone $5 and wo.result = 'sent')::int as today_sent,
                       max(wo.opened_at) as last_at
                from public.wa_opens wo where wo.lead_id = l.id) wt on true
            -- D277: the last call or note, shown on the card
            left join lateral (
                select x.* from (
                    (select 'call'::text as kind, c.called_at as at, c.user_id as by_user, c.outcome, c.direction, c.channel,
                            c.duration_sec as dur, left(nullif(btrim(c.notes), ''), 200) as body
                     from public.call_logs c where c.lead_id = l.id and c.deleted_at is null and c.outcome <> 'message'
                       and coalesce(c.media, '') <> 'message'
                     order by c.called_at desc limit 1)
                    union all
                    (select 'note', na.created_at, na.user_id, null, null, null, null::int, left(na.details ->> 'text', 200)
                     from public.lead_activity na where na.lead_id = l.id and na.action = 'note_added'
                     order by na.created_at desc limit 1)) x
                order by x.at desc limit 1) lt on true
            %5$s
            where %1$s
            order by %2$s
            offset %3$s limit %4$s) x
        $q$, w, ord, off, lim, actj, grp,
        case when grp_ord is null then 'null::int' else 'count(*) over (partition by ' || grp || ')' end,
        case when p ->> 'group' = 'assigned_to'
            then '(select gp.full_name from public.profiles gp where gp.id = l.assigned_to)' else 'null::text' end)
        using p, inst, q, coalesce(digits, ''), tz, today
        into rows, total;
    return jsonb_build_object('rows', rows, 'total', coalesce(total, 0), 'offset', off, 'limit', lim);
end
$$; 


revoke execute on function public.media_worker_claim(boolean) from public, anon, authenticated;
revoke execute on function public.media_worker_done(uuid, text, jsonb, integer, text, boolean) from public, anon, authenticated;
revoke execute on function public.media_worker_trashed(text[]) from public, anon, authenticated;
revoke execute on function public.leads_said(text) from public, anon;
revoke execute on function public.voice_transcript_retry(uuid) from public, anon;
grant execute on function public.media_worker_claim(boolean) to service_role;
grant execute on function public.media_worker_done(uuid, text, jsonb, integer, text, boolean) to service_role;
grant execute on function public.media_worker_trashed(text[]) to service_role;
grant execute on function public.leads_said(text) to authenticated;
grant execute on function public.voice_transcript_retry(uuid) to authenticated;
