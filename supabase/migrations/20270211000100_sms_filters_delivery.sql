-- D312: the SMS Center takes every filter of the Leads list, and SMS companies can report what was delivered (§5.2).
-- Reports come to the reply link of Settings → Messaging rules with /report before the token (Edge Function sms-inbound).

alter table public.sms_messages add column provider_ref text check (length(provider_ref) <= 100);
alter table public.sms_messages add column delivery text check (delivery in ('delivered', 'undelivered'));
alter table public.sms_messages add column delivery_note text check (length(delivery_note) <= 100);
alter table public.sms_messages add column delivered_at timestamptz;
create index sms_messages_ref_idx on public.sms_messages (institution_id, provider_ref) where provider_ref is not null;
alter table public.inbound_channels add column last_report_at timestamptz;

-- The company's own number for an SMS, read from its answer to the send: a known key anywhere in JSON, else "ID: x" in text.
create or replace function private.sms_ref(p_answer text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
    j jsonb;
    k text;
    v jsonb;
begin
    if coalesce(btrim(p_answer), '') = '' then
        return null;
    end if;
    begin
        j := p_answer::jsonb;
    exception when others then
        j := null;
    end;
    if jsonb_typeof(j) in ('object', 'array') then
        foreach k in array array['message_id', 'messageId', 'MessageId', 'messageid', 'msg_id', 'msgid', 'sms_id', 'smsid', 'smsId',
                                 'request_id', 'requestId', 'shoot_id', 'uid', 'reference', 'id'] loop
            select x into v from jsonb_path_query(j, format('strict $.**.%I ? (@.type() == "string" || @.type() == "number")', k)::jsonpath,
                '{}', true) x limit 1;
            if v is not null and btrim(v #>> '{}') <> '' then
                return left(btrim(v #>> '{}'), 100);
            end if;
        end loop;
        return null;
    end if;
    return left((regexp_match(p_answer, '\m(?:message[ _-]?id|msg[ _-]?id|sms[ _-]?id|id|ref(?:erence)?)\M[^A-Za-z0-9]{1,5}([A-Za-z0-9_-]{3,100})', 'i'))[1], 100);
end
$$;

-- What a company's status word means; null = still on its way, or a word we do not know. 1 and 2 are the usual
-- delivery codes (delivered / not delivered), 16 is "rejected".
create or replace function private.sms_delivery_state(p_status text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case
        when s in ('2', '16') or s ~ '(undeliv|not[ _-]*deliv|non[ _-]*deliv|fail|reject|expire|error|invalid|block|absent)' then 'undelivered'
        when s = '1' or s ~ '(deliv|dlvrd|success)' then 'delivered'
    end
    from (select lower(btrim(coalesce(p_status, ''))) as s) x
$$;

-- One delivery report, from the Edge Function sms-inbound. Finds the SMS by the company's number for it (or ours) among
-- the last 7 days, and by the phone too when it is given. A delivered SMS stays delivered.
create or replace function public.sms_delivery_report(p_token text, p_ref text, p_status text, p_phone text default null)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid;
    state text := private.sms_delivery_state(p_status);
    ref text := nullif(btrim(coalesce(p_ref, '')), '');
    num text := public.bd_mobile(p_phone);
    n integer;
begin
    select institution_id into inst from public.inbound_channels where token = p_token and channel = 'sms';
    if inst is null then
        raise exception 'Unknown link.' using errcode = '42501';
    end if;
    update public.inbound_channels set last_report_at = now() where institution_id = inst and channel = 'sms';
    if ref is null or state is null then
        return false;
    end if;
    update public.sms_messages m set delivery = state, delivery_note = left(btrim(p_status), 100),
        delivered_at = case when state = 'delivered' then now() end
    where m.institution_id = inst and m.provider_ref = left(ref, 100) and m.created_at > now() - interval '7 days'
      and m.status in ('sending', 'sent') and (num is null or m.phone = num) and m.delivery is distinct from 'delivered';
    get diagnostics n = row_count;
    return n > 0;
end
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

create or replace function private.sms_lead_rows(p_institution_id uuid, p jsonb)
returns table (
    lead_id uuid, name text, phone text, alt_used boolean, raw_phone text, alt_phone text, visible boolean,
    in_group boolean, got_before boolean, created_at timestamptz, stopped text,
    course text, stage text, student_ref text, fee_due numeric, owner text, owner_phone text)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    grp text := coalesce(p ->> 'group', 'active');
    ids uuid[];
    lim integer := coalesce((private.sms_cfg(p_institution_id) ->> 'max_per_send')::int, 5000);
    q text := nullif(btrim(p ->> 'q'), '');
    stages uuid[];
    courses uuid[];
    mine boolean := coalesce((p ->> 'mine')::boolean, false);
    excl uuid[];
    flt jsonb := case when jsonb_typeof(p -> 'filter') = 'object' and p -> 'filter' <> '{}' then p -> 'filter' end;
    fids uuid[];
begin
    if grp not in ('active', 'not_now', 'admitted') then
        raise exception 'Choose Active, Not Now or Admitted.' using errcode = '22023';
    end if;
    if jsonb_typeof(p -> 'ids') = 'array' then
        ids := (select array_agg(distinct (e #>> '{}')::uuid) from jsonb_array_elements(p -> 'ids') e);
        if coalesce(cardinality(ids), 0) = 0 then
            return;
        end if;
    end if;
    if jsonb_typeof(p -> 'stage_ids') = 'array' then
        stages := (select array_agg((e #>> '{}')::uuid) from jsonb_array_elements(p -> 'stage_ids') e);
    end if;
    if jsonb_typeof(p -> 'course_ids') = 'array' then
        courses := (select array_agg((e #>> '{}')::uuid) from jsonb_array_elements(p -> 'course_ids') e);
    end if;
    if jsonb_typeof(p -> 'exclude') = 'array' then
        excl := (select array_agg((e #>> '{}')::uuid) from jsonb_array_elements(p -> 'exclude') e);
    end if;
    -- the filters of the Leads list (D312). This runs with the server's rights, so an AI level counts only for people
    -- who may see it; whose leads they are is checked below as always
    if ids is null and flt is not null then
        if not public.ai_chance_can_view() then
            flt := flt - 'ai_levels';
        end if;
        fids := array(select (e #>> '{}')::uuid from jsonb_array_elements(
            public.leads_list(flt || jsonb_build_object('ids_only', true, 'closed', 'all', 'limit', 20001)) -> 'ids') e);
    end if;
    return query
    with base as (
        select l.*, st.kind as stage_kind, st.name as stage_name,
            public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) as vis,
            public.bd_mobile(l.phone) as m1, public.bd_mobile(l.alt_phone) as m2
        from public.leads l
        left join public.pipeline_stages st on st.id = l.stage_id
        where l.institution_id = p_institution_id and l.deleted_at is null and l.merged_into is null
          and (ids is null or l.id = any (ids))
          and (fids is null or l.id = any (fids))
          and (excl is null or not (l.id = any (excl)))
          and (ids is not null or (
                (q is null or l.name ilike '%' || q || '%' or l.phone like '%' || q || '%' or l.alt_phone like '%' || q || '%')
            and (stages is null or l.stage_id = any (stages))
            and (courses is null or l.course_ids && courses or l.admitted_course_id = any (courses))
            and (not mine or l.assigned_to = auth.uid())
            and case grp
                when 'admitted' then l.admitted_at is not null and l.cancelled_at is null
                when 'not_now' then st.kind = 'lost'
                else coalesce(st.kind, 'open') = 'open' and l.closed_at is null end))
        order by l.created_at desc
        limit lim + 1
    )
    select b.id, b.name, coalesce(b.m1, b.m2), b.m1 is null and b.m2 is not null, b.phone, b.alt_phone, b.vis,
        case grp
            when 'admitted' then b.admitted_at is not null and b.cancelled_at is null
            when 'not_now' then b.stage_kind = 'lost'
            else coalesce(b.stage_kind, 'open') = 'open' and b.closed_at is null end,
        exists (select 1 from public.sms_messages s where s.lead_id = b.id and s.status = 'sent'),
        b.created_at,
        case when coalesce(b.m1, b.m2) is null then null else private.sms_gate_peek(p_institution_id, coalesce(b.m1, b.m2)) end,
        c.name, b.stage_name, b.student_ref,
        case when b.admitted_at is not null then b.fee_due end,
        o.full_name, coalesce(o.phone, o.whatsapp_number)
    from base b
    left join public.courses c on c.id = coalesce(b.admitted_course_id, b.pipeline_course_id, b.course_ids[1])
    left join public.profiles o on o.id = b.assigned_to;
end
$$;

create or replace function private.sms_dispatch(p_message bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    m record;
    prov public.sms_providers;
    v_key text;
    url text;
    rid bigint;
    gate jsonb;
begin
    select s.id, s.institution_id, s.phone, s.body, s.ledger_id, b.sender_text into m
    from public.sms_messages s join public.sms_batches b on b.id = s.batch_id
    where s.id = p_message and s.status = 'queued';
    if m.id is null then
        return;
    end if;
    select p.* into prov from public.sms_providers p where p.id = private.sms_ready(m.institution_id);
    if prov.id is null then
        return;
    end if;
    -- a STOP that arrived after queuing still stops it (§1.25.6)
    if m.ledger_id is not null then
        gate := private.message_recheck(m.ledger_id);
        if not coalesce((gate ->> 'allow')::boolean, false) then
            update public.sms_messages set status = 'cancelled', done_at = now(),
                error = 'Not sent: this number asked for no SMS.'
            where id = m.id;
            return;
        end if;
    end if;
    select api_key into v_key from private.sms_provider_keys where provider_id = prov.id;
    url := replace(replace(replace(replace(prov.send_url,
        '{api_key}', private.url_encode(v_key)),
        '{sender_id}', private.url_encode(m.sender_text)),
        '{number}', private.url_encode(private.sms_number(m.phone, prov.number_format))),
        '{message}', private.url_encode(m.body));
    -- our own number for this SMS, for companies that send it back in the delivery report (D312)
    url := replace(url, '{ref}', m.id::text);
    rid := private.web_request(prov.method, url, 20000);
    if rid is null then
        update public.sms_messages set status = 'failed', tries = tries + 1, done_at = now(),
            error = 'This server can''t make web requests (pg_net is off).'
        where id = m.id;
        return;
    end if;
    update public.sms_messages set status = 'sending', request_id = rid,
        provider_ref = case when position('{ref}' in prov.send_url) > 0 then m.id::text end, tries = tries + 1, done_at = now() where id = m.id;
end
$$;

create or replace function private.sms_read_answers()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    m record;
    r record;
    problem text;
    n integer := 0;
begin
    for m in select s.id, s.request_id, p.success_match from public.sms_messages s
             left join public.sms_batches b on b.id = s.batch_id left join public.sms_providers p on p.id = b.provider_id
             where s.status = 'sending' and s.request_id is not null loop
        select * into r from private.web_answer(m.request_id) a;
        if not found then
            continue;
        end if;
        problem := private.sms_problem(r.status_code, r.content, r.error_msg, r.timed_out, m.success_match);
        update public.sms_messages set status = case when problem is null then 'sent' else 'failed' end,
            http_status = r.status_code, response = left(regexp_replace(coalesce(r.content, ''), '\s+', ' ', 'g'), 1000),
            provider_ref = coalesce(provider_ref, private.sms_ref(r.content)),
            error = problem, sent_at = case when problem is null then now() end, done_at = now()
        where id = m.id;
        n := n + 1;
    end loop;
    -- done_at holds the time it was handed to the SMS company
    update public.sms_messages set status = 'failed', error = 'No answer from the SMS company.', done_at = now()
    where status = 'sending' and done_at < now() - interval '15 minutes';
    return n;
end
$$;

create or replace function private.sms_batch_json(b public.sms_batches)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'id', b.id, 'audience', b.audience, 'group', b.group_key, 'name', b.name, 'filter_label', b.filter_label,
        'message', b.message, 'sender', b.sender_text, 'sender_kind', b.sender_kind, 'total', b.total, 'status', b.status,
        'scheduled_at', b.scheduled_at, 'created_at', b.created_at, 'done_at', b.done_at,
        'by', private.person_name(b.created_by),
        'sent', count(*) filter (where m.status = 'sent'),
        'failed', count(*) filter (where m.status = 'failed'),
        'waiting', count(*) filter (where m.status in ('queued', 'sending')),
        'cancelled', count(*) filter (where m.status = 'cancelled'),
        'delivered', count(*) filter (where m.delivery = 'delivered'),
        'undelivered', count(*) filter (where m.delivery = 'undelivered'),
        'parts_sent', coalesce(sum(m.parts) filter (where m.status = 'sent'), 0))
    from public.sms_messages m where m.batch_id = b.id
$$;

create or replace function public.sms_batch_detail(p_batch uuid, p_status text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    b public.sms_batches;
begin
    if not private.sms_can_see_batch(p_batch) then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    select * into b from public.sms_batches where id = p_batch;
    return private.sms_batch_json(b) || jsonb_build_object('rows', (
        select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'lead_id', m.lead_id, 'name', m.name, 'phone', m.phone,
                'status', m.status, 'parts', m.parts, 'error', m.error, 'at', coalesce(m.done_at, m.created_at),
                'not_before', m.not_before, 'delivery', m.delivery, 'delivery_note', m.delivery_note, 'delivered_at', m.delivered_at) order by m.id), '[]')
        from (select * from public.sms_messages m where m.batch_id = p_batch
              and (p_status is null
                   or (p_status = 'waiting' and m.status in ('queued', 'sending'))
                   or m.status = p_status or m.delivery = p_status)
              order by m.id limit 1000) m));
end
$$;

create or replace function public.inbound_link(p_channel text, p_rotate boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    ic public.inbound_channels;
begin
    if not public.has_permission('config.messaging') or (p_rotate and not public.can_write()) then
        raise exception 'You don''t have permission to change messaging rules.' using errcode = '42501';
    end if;
    if p_channel not in ('sms', 'whatsapp') then
        raise exception 'Unknown channel.' using errcode = '22023';
    end if;
    insert into public.inbound_channels (institution_id, channel) values (inst, p_channel) on conflict do nothing;
    if p_rotate then
        update public.inbound_channels set token = private.short_token(32), created_at = now()
        where institution_id = inst and channel = p_channel;
        perform private.audit(inst, 'messaging.inbound_link_rotated', 'inbound_channel', p_channel, null, null);
    end if;
    select * into ic from public.inbound_channels where institution_id = inst and channel = p_channel;
    return jsonb_build_object('token', ic.token, 'created_at', ic.created_at, 'last_received_at', ic.last_received_at,
        'last_report_at', ic.last_report_at);
end
$$;

revoke all on function private.sms_ref(text), private.sms_delivery_state(text) from public, anon, authenticated;
revoke all on function public.sms_delivery_report(text, text, text, text) from public, anon, authenticated;
grant execute on function public.sms_delivery_report(text, text, text, text) to service_role;
