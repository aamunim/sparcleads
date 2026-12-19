-- WhatsApp opens tracking (§2.41 6.6; decisions D242). The app records each time it opens WhatsApp for
-- a lead; on return the user says what happened (sent / called / nothing), which writes, links or
-- takes back the WhatsApp row in call_logs. Opens are never contact by themselves. Leads only
-- (alumni are out of scope). Adds the WhatsApp opens kinds to the ⚡ Activity filter, today's opens
-- to the list rows, and the "last WhatsApp open" sort.

create table public.wa_opens (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    user_id uuid not null references auth.users (id) default auth.uid(),
    lead_id uuid not null references public.leads (id) on delete cascade,
    source text not null default 'other' check (source in ('lead_page', 'lead_list', 'board', 'template', 'other')),
    template_id uuid references public.message_templates (id) on delete set null,
    with_text boolean not null default false,
    edited boolean not null default false,
    opened_at timestamptz not null,
    returned_at timestamptz,
    away_sec integer check (away_sec between 0 and 86400),
    result text not null default 'unknown' check (result in ('unknown', 'sent', 'called', 'nothing')),
    call_log_id uuid references public.call_logs (id) on delete set null,
    client_id text not null check (client_id ~ '^[A-Za-z0-9_-]{8,64}$'),
    created_at timestamptz not null default now(),
    -- ≈ probably sent: no answer, the open had text and the user stayed away at least 10 s (reports only)
    estimated_sent boolean generated always as (result = 'unknown' and with_text and coalesce(away_sec, 0) >= 10) stored,
    unique (institution_id, user_id, client_id)
);
create index wa_opens_lead_idx on public.wa_opens (lead_id, opened_at desc);
create index wa_opens_user_idx on public.wa_opens (institution_id, user_id, opened_at desc);
create index wa_opens_call_idx on public.wa_opens (call_log_id) where call_log_id is not null;
alter table public.wa_opens enable row level security;
-- Read with the lead (the list counts are team-wide for a lead); written only through the calls below.
create policy wa_opens_select on public.wa_opens for select to authenticated
    using (institution_id = (select public.current_institution_id()) and exists (select 1 from public.leads l where l.id = lead_id));
revoke all on public.wa_opens from anon, authenticated;
grant select on public.wa_opens to authenticated;

-- Records one open. Idempotent on the client id; the phone's time is kept within [now − 2 days, now + 5 min].
create or replace function public.log_wa_open(p_client_id text, p_lead uuid, p_source text, p_template uuid default null,
    p_with_text boolean default false, p_opened_at timestamptz default null, p_edited boolean default false)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    v uuid;
begin
    if p_client_id is null or p_client_id !~ '^[A-Za-z0-9_-]{8,64}$' then
        raise exception 'Bad client id.' using errcode = '22023';
    end if;
    select id into v from public.wa_opens where institution_id = inst and user_id = auth.uid() and client_id = p_client_id;
    if v is not null then
        return v;
    end if;
    l := private.call_lead(p_lead);
    insert into public.wa_opens (institution_id, user_id, lead_id, source, template_id, with_text, edited, opened_at, client_id)
    values (inst, auth.uid(), l.id,
        case when p_source in ('lead_page', 'lead_list', 'board', 'template') then p_source else 'other' end,
        (select t.id from public.message_templates t where t.id = p_template and t.institution_id = inst
            and (t.is_shared or t.owner_id = auth.uid())),
        coalesce(p_with_text, false), coalesce(p_edited, false),
        least(greatest(coalesce(p_opened_at, now()), now() - interval '2 days'), now() + interval '5 minutes'), p_client_id)
    returning id into v;
    return v;
end
$$;

-- Takes back a row an answer had written: a hand-written row is soft-deleted (restorable), a synced
-- one is only unlinked. Returns the link to keep.
create or replace function private.wa_take_back(p_call uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    c public.call_logs;
begin
    select * into c from public.call_logs where id = p_call;
    if c.id is null then
        return null;
    end if;
    if c.source <> 'app' or c.device_call_id is not null then
        return null;
    end if;
    if c.deleted_at is null then
        perform set_config('app.call_admin', 'on', true);
        update public.call_logs set deleted_at = now(), deleted_by = auth.uid(), delete_reason = 'WhatsApp: nothing was sent'
        where id = c.id;
        perform set_config('app.call_admin', 'off', true);
        perform private.refresh_last_contacted(c.lead_id);
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (c.institution_id, c.lead_id, auth.uid(), 'call_deleted', jsonb_strip_nulls(jsonb_build_object(
            'call_id', c.id, 'outcome', c.outcome, 'direction', c.direction, 'channel', c.channel, 'media', c.media,
            'called_at', c.called_at, 'note', left(c.notes, 300), 'by', c.user_id, 'reason', 'WhatsApp: nothing was sent')));
    end if;
    return c.id;
end
$$;

-- Writes (or finds) the WhatsApp row an answer stands for: "sent" a message (the template row for a
-- template open), "called" a connected voice call at the open's time.
create or replace function private.wa_write(o public.wa_opens, p_result text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    v uuid;
    t public.message_templates;
    hi timestamptz := coalesce(o.returned_at, now()) + interval '15 minutes';
begin
    -- a row already written by hand or synced in the window, not claimed by another open
    select c.id into v from public.call_logs c
    where c.lead_id = o.lead_id and c.user_id = o.user_id and c.channel = 'whatsapp' and c.deleted_at is null
      and c.called_at between o.opened_at - interval '1 minute' and hi
      and (case when p_result = 'sent' then c.media = 'message' and c.direction = 'outgoing' else c.media in ('voice', 'video') end)
      and not exists (select 1 from public.wa_opens x where x.call_log_id = c.id and x.id <> o.id)
    order by abs(extract(epoch from c.called_at - o.opened_at)) limit 1;
    if v is not null then
        return v;
    end if;
    if p_result = 'sent' then
        select * into t from public.message_templates where id = o.template_id;
        insert into public.call_logs (institution_id, lead_id, user_id, called_at, outcome, notes, direction, source, channel, media, template_id)
        values (o.institution_id, o.lead_id, o.user_id, o.opened_at, 'message',
            case when t.id is not null then 'Template: ' || t.name || case when o.edited then ' (edited)' else '' end end,
            'outgoing', 'app', 'whatsapp', 'message', t.id)
        returning id into v;
        if t.id is not null then
            update public.message_templates set use_count = use_count + 1, last_used_at = now() where id = t.id;
        end if;
    else
        insert into public.call_logs (institution_id, lead_id, user_id, called_at, outcome, direction, source, channel, media)
        values (o.institution_id, o.lead_id, o.user_id, o.opened_at, 'connected', 'outgoing', 'app', 'whatsapp', 'voice')
        returning id into v;
    end if;
    return v;
end
$$;

-- The answer to "What happened on WhatsApp?" (or a fix later). p_ref is the open's client id or id.
-- Own opens only; leads.edit_all may fix anyone's. Idempotent; returns the linked call_logs id.
create or replace function public.set_wa_open_result(p_ref text, p_result text, p_away_sec integer default null,
    p_returned_at timestamptz default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    o public.wa_opens;
    c public.call_logs;
    link uuid;
begin
    if p_result is null or p_result not in ('unknown', 'sent', 'called', 'nothing') then
        raise exception 'Unknown result.' using errcode = '22023';
    end if;
    select * into o from public.wa_opens
    where institution_id = inst and (client_id = p_ref or id::text = p_ref)
      and (user_id = auth.uid() or public.has_permission('leads.edit_all'))
    order by (user_id = auth.uid()) desc limit 1
    for update;
    if o.id is null then
        raise exception 'WhatsApp open not found.' using errcode = 'P0002';
    end if;
    perform private.call_lead(o.lead_id);
    update public.wa_opens
    set away_sec = coalesce(least(greatest(p_away_sec, 0), 86400), away_sec),
        returned_at = coalesce(least(greatest(p_returned_at, opened_at), now() + interval '5 minutes'), returned_at)
    where id = o.id
    returning * into o;
    perform set_config('app.wa_open_write', 'on', true);
    link := o.call_log_id;
    if p_result = 'unknown' then
        -- no answer: a template open still records the template as sent, as the template sheet did
        if o.result = 'unknown' and o.template_id is not null and link is null then
            link := private.wa_write(o, 'sent');
            update public.wa_opens set call_log_id = link where id = o.id;
        end if;
    elsif p_result is distinct from o.result then
        if link is not null then
            select * into c from public.call_logs where id = link;
            if p_result = 'nothing' or (case when c.media = 'message' then 'sent' else 'called' end) <> p_result then
                link := private.wa_take_back(link);
                if p_result <> 'nothing' then
                    link := null;
                end if;
            elsif c.deleted_at is not null then
                -- nothing → sent / called: the taken-back row comes back
                perform set_config('app.call_admin', 'on', true);
                update public.call_logs set deleted_at = null, deleted_by = null, delete_reason = null where id = link;
                perform set_config('app.call_admin', 'off', true);
                perform private.refresh_last_contacted(o.lead_id);
                update public.lead_activity set details = details || jsonb_build_object('restored_at', now(), 'restored_by', auth.uid())
                where lead_id = o.lead_id and action = 'call_deleted' and details ->> 'call_id' = link::text and not details ? 'restored_at';
            end if;
        end if;
        if p_result in ('sent', 'called') and link is null then
            link := private.wa_write(o, p_result);
        end if;
        update public.wa_opens set result = p_result, call_log_id = link where id = o.id;
    end if;
    perform set_config('app.wa_open_write', 'off', true);
    return link;
end
$$;

-- A linked row deleted by hand makes the open "nothing" (the link stays); restored, it is sent / called again.
create or replace function private.wa_opens_follow_call()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if coalesce(current_setting('app.wa_open_write', true), '') = 'on' then
        return null;
    end if;
    if new.deleted_at is not null and old.deleted_at is null then
        update public.wa_opens set result = 'nothing' where call_log_id = new.id and result in ('sent', 'called');
    elsif new.deleted_at is null and old.deleted_at is not null then
        update public.wa_opens set result = case when new.media = 'message' then 'sent' else 'called' end
        where call_log_id = new.id and result = 'nothing';
    end if;
    return null;
end
$$;
create trigger call_logs_wa_opens after update of deleted_at on public.call_logs
    for each row when (new.channel = 'whatsapp') execute function private.wa_opens_follow_call();

-- The lead page card: totals (team-wide), per day per person (own, and others' for those who may see
-- their activity), and the opens still "not sure" that the caller may fix. Newest first, 60 days.
create or replace function public.lead_wa_summary(p_lead uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := private.inst_tz(inst);
    l public.leads;
    fix_all boolean := public.has_permission('leads.edit_all');
begin
    select * into l from public.leads where id = p_lead and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return (
        with o as (
            select * from public.wa_opens where lead_id = l.id and opened_at > now() - interval '60 days'
        )
        select jsonb_build_object(
            'opens', (select count(*) from o),
            'sent', (select count(*) from o where result = 'sent'),
            'called', (select count(*) from o where result = 'called'),
            'estimated', (select count(*) from o where estimated_sent),
            'replies', (select count(*) from public.call_logs c
                        where c.lead_id = l.id and c.deleted_at is null and c.channel = 'whatsapp' and c.direction = 'incoming'
                          and c.media = 'message'
                          and exists (select 1 from o where o.opened_at <= c.called_at and c.called_at < o.opened_at + interval '7 days')),
            'days', coalesce((
                select jsonb_agg(d order by d ->> 'day' desc, d ->> 'last_at' desc)
                from (
                    select jsonb_strip_nulls(jsonb_build_object(
                        'day', (o.opened_at at time zone tz)::date, 'user_id', o.user_id,
                        'user_name', (select p.full_name from public.profiles p where p.id = o.user_id),
                        'opens', count(*), 'sent', count(*) filter (where o.result = 'sent'),
                        'called', count(*) filter (where o.result = 'called'),
                        'estimated', count(*) filter (where o.estimated_sent),
                        'unknown', count(*) filter (where o.result = 'unknown'),
                        'sources', to_jsonb(array_agg(distinct o.source)),
                        'templates', (select jsonb_agg(distinct jsonb_build_object('id', t.id, 'name', t.name))
                                      from public.message_templates t where t.id = any (array_agg(o.template_id))),
                        'first_at', min(o.opened_at), 'last_at', max(o.opened_at))) as d
                    from o
                    where o.user_id = auth.uid() or public.can_see_activity(o.user_id)
                    group by (o.opened_at at time zone tz)::date, o.user_id) x), '[]'::jsonb),
            'unsure', coalesce((
                select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', o.id, 'at', o.opened_at, 'source', o.source,
                    'template', (select t.name from public.message_templates t where t.id = o.template_id),
                    'with_text', o.with_text, 'estimated', o.estimated_sent)) order by o.opened_at desc)
                from (select * from o where o.result = 'unknown' and (o.user_id = auth.uid() or fix_all)
                      order by o.opened_at desc limit 50) o), '[]'::jsonb))
    );
end
$$;

revoke execute on function private.wa_take_back(uuid), private.wa_write(public.wa_opens, text), private.wa_opens_follow_call()
    from public, anon, authenticated;
revoke execute on function public.log_wa_open(text, uuid, text, uuid, boolean, timestamptz, boolean),
    public.set_wa_open_result(text, text, integer, timestamptz), public.lead_wa_summary(uuid) from public, anon;
grant execute on function public.log_wa_open(text, uuid, text, uuid, boolean, timestamptz, boolean),
    public.set_wa_open_result(text, text, integer, timestamptz), public.lead_wa_summary(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Leads list: WhatsApp opens kinds in ⚡ Activity, today's opens on the row, sort by last open
-- ---------------------------------------------------------------------------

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
            w := w || ' or l.notes ilike ''%%'' || $3 || ''%%''';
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

    execute format($q$
        select coalesce(jsonb_agg(r order by n), '[]'), max(total)::int from (
            select row_number() over (order by %2$s) as n, count(*) over () as total,
                jsonb_build_object('id', l.id, 'name', l.name, 'phone', l.phone, 'whatsapp_number', l.whatsapp_number,
                    'whatsapp_username', l.whatsapp_username, 'stage_id', l.stage_id, 'rating', l.rating, 'score', l.score,
                    'assigned_to', l.assigned_to, 'source_id', l.source_id, 'course_ids', l.course_ids,
                    'next_follow_up_at', l.next_follow_up_at, 'last_contacted_at', l.last_contacted_at,
                    'created_at', l.created_at, 'closed_at', l.closed_at, 'version', l.version,
                    'ai_chance', ch.chance, 'ai_level', ch.level,
                    'papers', case when l.cancelled_at is null and (l.closed_at is null or l.admitted_at is not null)
                        and pc.required > 0 then jsonb_build_object('required', pc.required, 'received', pc.received) end,
                    'admitted_at', l.admitted_at,
                    'wa', case when wt.today > 0 then jsonb_build_object('opens', wt.today, 'sent', wt.today_sent) end,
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
            %5$s
            where %1$s
            order by %2$s
            offset %3$s limit %4$s) x
        $q$, w, ord, off, lim, actj)
        using p, inst, q, coalesce(digits, ''), tz, today
        into rows, total;
    return jsonb_build_object('rows', rows, 'total', coalesce(total, 0), 'offset', off, 'limit', lim);
end
$$;
