-- 7-F: the Supervisor chat (§7.3 7.8) for Super Admins (role "owner"). A question is saved with an
-- assistant reply waiting; ai-worker claims the reply, asks the AI which reads it needs (up to 3 from a
-- fixed list), reads them here for the asker, asks again for a Bangla answer with links and actions, and
-- saves it. Only links and actions about real leads and people are kept. Actions run only when the Super
-- Admin says yes, once each. Chats are kept 90 days. D209.

create table public.supervisor_chats (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    title text not null default '' check (length(title) <= 80),
    pinned boolean not null default false,
    -- a short summary of older turns, kept by the worker
    memory text check (length(memory) <= 2000),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);
create index supervisor_chats_user_idx on public.supervisor_chats (institution_id, user_id, pinned desc, updated_at desc);

create table public.supervisor_chat_messages (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    chat_id uuid not null references public.supervisor_chats (id) on delete cascade,
    role text not null check (role in ('user', 'assistant')),
    body text not null default '' check (length(body) <= 12000),
    -- assistant: {sources: [..], links: [{type, id, name}], actions: [{type, .., state, result}]}
    data jsonb not null default '{}',
    -- assistant replies: pending → working → done / failed
    status text not null default 'done' check (status in ('pending', 'working', 'done', 'failed')),
    tries integer not null default 0,
    error text check (length(error) <= 500),
    provider text,
    model text,
    started_at timestamptz,
    created_at timestamptz not null default now()
);
create index supervisor_chat_messages_chat_idx on public.supervisor_chat_messages (chat_id, created_at);
create index supervisor_chat_messages_todo_idx on public.supervisor_chat_messages (status, created_at)
    where status in ('pending', 'working');

alter table public.supervisor_chats enable row level security;
alter table public.supervisor_chat_messages enable row level security;
revoke all on public.supervisor_chats, public.supervisor_chat_messages from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Who may chat, and the limit
-- ---------------------------------------------------------------------------

create or replace function private.sup_chat_ready(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select private.sup_ai_ready(p_institution_id, 'chat')
$$;

create or replace function private.sup_chat_daily(p_institution_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select greatest(least(coalesce((private.sup_ai_cfg(p_institution_id) ->> 'chat_daily')::int, 50), 500), 1)
$$;

-- The caller is a Super Admin of the current institution and the chat is on.
create or replace function private.sup_chat_require()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_require();
begin
    if public.current_role_key() is distinct from 'owner' then
        raise exception 'শুধু Super Admin চ্যাট করতে পারেন।' using errcode = '42501';
    end if;
    return inst;
end
$$;

create or replace function private.sup_chat_mine(p_chat uuid)
returns public.supervisor_chats
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_chat_require();
    c public.supervisor_chats;
begin
    select * into c from public.supervisor_chats where id = p_chat and institution_id = inst and user_id = auth.uid();
    if not found then
        raise exception 'চ্যাটটি পাওয়া যায়নি।' using errcode = 'P0002';
    end if;
    return c;
end
$$;

-- ---------------------------------------------------------------------------
-- Chats and messages (Super Admins)
-- ---------------------------------------------------------------------------

create or replace function public.supervisor_chat_list()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_require();
    owner_ boolean := public.current_role_key() is not distinct from 'owner';
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
begin
    return jsonb_build_object(
        'owner', owner_,
        'ready', owner_ and private.sup_chat_ready(inst),
        'used', coalesce((select n from public.supervisor_ai_uses where institution_id = inst and user_id = auth.uid()
                          and day = (now() at time zone tz)::date and kind = 'chat'), 0),
        'daily', private.sup_chat_daily(inst),
        'chats', case when owner_ then (
            select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'title', c.title, 'pinned', c.pinned, 'updated_at', c.updated_at,
                'last', (select left(m.body, 120) from public.supervisor_chat_messages m where m.chat_id = c.id and m.body <> ''
                         order by m.created_at desc limit 1))
                order by c.pinned desc, c.updated_at desc), '[]')
            from (select * from public.supervisor_chats where institution_id = inst and user_id = auth.uid()
                  order by pinned desc, updated_at desc limit 100) c) else '[]' end);
end
$$;

create or replace function public.supervisor_chat_get(p_chat uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    c public.supervisor_chats := private.sup_chat_mine(p_chat);
begin
    return jsonb_build_object('id', c.id, 'title', c.title, 'pinned', c.pinned,
        'messages', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'role', m.role, 'body', m.body, 'data', m.data,
                                                                  'status', m.status, 'error', m.error, 'provider', m.provider,
                                                                  'created_at', m.created_at) order by m.created_at), '[]')
                     from public.supervisor_chat_messages m where m.chat_id = c.id));
end
$$;

-- Rename, pin or delete a chat.
create or replace function public.supervisor_chat_edit(p_chat uuid, p_title text default null, p_pinned boolean default null,
    p_delete boolean default false)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    c public.supervisor_chats := private.sup_chat_mine(p_chat);
begin
    if coalesce(p_delete, false) then
        delete from public.supervisor_chats where id = c.id;
        return;
    end if;
    update public.supervisor_chats set
        title = coalesce(left(nullif(btrim(p_title), ''), 80), title),
        pinned = coalesce(p_pinned, pinned)
    where id = c.id;
end
$$;

-- Ask in a chat (a new one when [chat] is null). Every send counts against the day's limit, retries too. A
-- retry of the last question after a failed answer reuses it instead of saving a copy.
create or replace function public.supervisor_chat_send(p_chat uuid, p_text text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_chat_require();
    q text := left(btrim(coalesce(p_text, '')), 2000);
    cid uuid := p_chat;
    last_user public.supervisor_chat_messages;
    last_reply public.supervisor_chat_messages;
    mid uuid;
begin
    if not private.sup_chat_ready(inst) then
        raise exception 'AI চ্যাট বন্ধ বা কোনো AI সেট করা নেই।' using errcode = '22023';
    end if;
    if length(q) < 2 then
        raise exception 'প্রশ্ন লিখুন।' using errcode = '22023';
    end if;
    if cid is not null then
        perform private.sup_chat_mine(cid);
        if exists (select 1 from public.supervisor_chat_messages where chat_id = cid and status in ('pending', 'working')) then
            raise exception 'আগের উত্তর এখনো আসছে।' using errcode = '55000';
        end if;
    end if;
    if not private.sup_use(inst, 'chat', private.sup_chat_daily(inst)) then
        raise exception 'আজকের চ্যাটের সীমা শেষ।' using errcode = '54000';
    end if;
    if cid is null then
        insert into public.supervisor_chats (institution_id, user_id, title)
        values (inst, auth.uid(), left(regexp_replace(q, '\s+', ' ', 'g'), 60))
        returning id into cid;
    end if;
    select * into last_reply from public.supervisor_chat_messages where chat_id = cid order by created_at desc limit 1;
    select * into last_user from public.supervisor_chat_messages where chat_id = cid and role = 'user' order by created_at desc limit 1;
    if last_reply.role = 'assistant' and last_reply.status = 'failed' and last_user.body = q then
        update public.supervisor_chat_messages set status = 'pending', tries = 0, error = null, started_at = null,
            created_at = clock_timestamp() where id = last_reply.id;
        mid := last_reply.id;
    else
        -- clock time keeps the order right even within one transaction
        insert into public.supervisor_chat_messages (institution_id, chat_id, role, body, created_at)
        values (inst, cid, 'user', q, clock_timestamp());
        insert into public.supervisor_chat_messages (institution_id, chat_id, role, status, created_at)
        values (inst, cid, 'assistant', 'pending', clock_timestamp())
        returning id into mid;
    end if;
    update public.supervisor_chats set updated_at = now() where id = cid;
    perform private.ai_kick(true);
    return jsonb_build_object('chat_id', cid, 'message_id', mid);
end
$$;

-- Yes or no to an action of an answer, once. Runs as the Super Admin.
create or replace function public.supervisor_chat_act(p_message uuid, p_index integer, p_yes boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_chat_require();
    m public.supervisor_chat_messages;
    a jsonb;
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    due timestamptz;
    ids uuid[];
    res jsonb;
begin
    select msg.* into m from public.supervisor_chat_messages msg join public.supervisor_chats c on c.id = msg.chat_id
    where msg.id = p_message and c.institution_id = inst and c.user_id = auth.uid() and msg.role = 'assistant'
    for update of msg;
    if not found then
        raise exception 'উত্তরটি পাওয়া যায়নি।' using errcode = 'P0002';
    end if;
    a := m.data -> 'actions' -> p_index;
    if a is null or p_index < 0 then
        raise exception 'কাজটি পাওয়া যায়নি।' using errcode = 'P0002';
    end if;
    if a ? 'state' then
        raise exception 'এই কাজটি আগেই ঠিক করা হয়েছে।' using errcode = '55000';
    end if;
    if not coalesce(p_yes, false) then
        res := jsonb_build_object('state', 'no');
    elsif a ->> 'type' = 'follow_up' then
        due := (a ->> 'due_at')::timestamptz;
        if due < now() - interval '5 minutes' then
            raise exception 'সময়টি পার হয়ে গেছে, নতুন সময় দিন।' using errcode = '22023';
        end if;
        if not exists (select 1 from public.leads where id = (a ->> 'lead_id')::uuid and institution_id = inst and deleted_at is null) then
            raise exception 'লিডটি আর নেই।' using errcode = 'P0002';
        end if;
        perform public.schedule_follow_up((a ->> 'lead_id')::uuid, due, nullif(a ->> 'note', ''));
        res := jsonb_build_object('state', 'yes');
    elsif a ->> 'type' = 'hand_over' then
        ids := array(select l.id from public.leads l
                     where l.id in (select x::uuid from jsonb_array_elements_text(a -> 'lead_ids') x)
                       and l.institution_id = inst and l.deleted_at is null);
        if cardinality(ids) = 0 then
            raise exception 'লিডগুলো আর নেই।' using errcode = 'P0002';
        end if;
        perform public.hand_over_leads(ids, (a ->> 'to')::uuid, nullif(a ->> 'note', ''));
        res := jsonb_build_object('state', 'yes', 'count', cardinality(ids));
    elsif a ->> 'type' = 'message' then
        if exists (select 1 from public.notification_prefs where institution_id = inst and user_id = (a ->> 'to')::uuid
                   and 'supervisor' = any (muted)) then
            raise exception 'উনি সুপারভাইজারের বার্তা বন্ধ রেখেছেন।' using errcode = '55000';
        end if;
        if not exists (select 1 from public.memberships where institution_id = inst and user_id = (a ->> 'to')::uuid and status = 'active') then
            raise exception 'মানুষটি আর দলে নেই।' using errcode = 'P0002';
        end if;
        perform private.notify_i18n(inst, (a ->> 'to')::uuid, 'supervisor',
            jsonb_build_object('en', jsonb_build_object('title', '🧑‍💼 ' || coalesce(private.sup_first_name(auth.uid()), ''), 'body', a ->> 'text'),
                               'bn', jsonb_build_object('title', '🧑‍💼 ' || coalesce(private.sup_first_name(auth.uid()), ''), 'body', a ->> 'text')),
            jsonb_build_object('route', '/supervisor', 'tab', 'today'), 'sup:chat:' || m.id || ':' || p_index, false);
        res := jsonb_build_object('state', 'yes');
    else
        raise exception 'কাজটি চেনা যায়নি।' using errcode = '22023';
    end if;
    update public.supervisor_chat_messages set data = jsonb_set(data, array['actions', p_index::text], a || res || jsonb_build_object('at', now()))
    where id = m.id;
    return res;
end
$$;

-- ---------------------------------------------------------------------------
-- The reads the AI may ask for (as the asker; phones masked)
-- ---------------------------------------------------------------------------

create or replace function private.sup_chat_read_one(p_institution_id uuid, p_viewer uuid, p_kind text, p_query text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    people uuid[] := private.sup_people(p_institution_id, p_viewer);
    tz text := coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka');
    today date := (now() at time zone tz)::date;
    day_start timestamptz := today::timestamp at time zone tz;
    m date := date_trunc('month', today)::date;
    m_from timestamptz := m::timestamp at time zone tz;
    q text := left(btrim(coalesce(p_query, '')), 80);
begin
    case p_kind
    when 'overview' then
        return jsonb_build_object('today', private.sup_report_input(p_institution_id, people, day_start, now()),
            'last_30_days', private.sup_report_input(p_institution_id, people, now() - interval '30 days', now()) - 'people',
            'all_time', (select jsonb_build_object('leads', count(*), 'admitted', count(*) filter (where admitted_at is not null and cancelled_at is null),
                                                   'open', count(*) filter (where private.sup_open_lead(l)))
                         from public.leads l where l.institution_id = p_institution_id and l.deleted_at is null
                           and (l.assigned_to = any (people) or private.is_admin_member(p_institution_id, p_viewer))));
    when 'team' then
        return private.sup_report_input(p_institution_id, people, now() - interval '7 days', now());
    when 'person' then
        return (select coalesce(jsonb_agg(jsonb_build_object('id', u.user_id, 'name', private.person_name(u.user_id),
                    'last_30_days', private.sup_report_input(p_institution_id, array[u.user_id], now() - interval '30 days', now()) -> 'people',
                    'open_findings', (select coalesce(jsonb_agg(jsonb_build_object('rule', f.rule, 'severity', f.severity, 'info', f.info)), '[]')
                                      from (select * from public.supervisor_findings f where f.institution_id = p_institution_id
                                            and f.status = 'open' and f.user_id = u.user_id order by f.created_at desc limit 10) f))), '[]')
                from (select mb.user_id from public.memberships mb
                      where mb.institution_id = p_institution_id and mb.status = 'active' and mb.user_id = any (people)
                        and private.person_name(mb.user_id) ilike '%' || q || '%' limit 3) u);
    when 'lead' then
        return (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name, 'student_id', l.student_ref,
                    'stage', (select s.name from public.pipeline_stages s where s.id = l.stage_id), 'score', l.score,
                    'with', private.sup_first_name(l.assigned_to), 'with_id', l.assigned_to,
                    'created', to_char(l.created_at at time zone tz, 'YYYY-MM-DD'),
                    'last_contacted', to_char(l.last_contacted_at at time zone tz, 'YYYY-MM-DD HH24:MI'),
                    'next_follow_up', to_char(l.next_follow_up_at at time zone tz, 'YYYY-MM-DD HH24:MI'),
                    'call_attempts', l.call_attempts, 'admitted', l.admitted_at is not null and l.cancelled_at is null,
                    'not_now', l.lost_at is not null, 'fee_due', l.fee_due,
                    'notes', (select coalesce(jsonb_agg(jsonb_build_object('at', to_char(c.called_at at time zone tz, 'YYYY-MM-DD'),
                                                                          'outcome', c.outcome, 'note', left(public.ai_mask(c.notes), 300))
                                                       order by c.called_at desc), '[]')
                              from (select * from public.call_logs c where c.lead_id = l.id and c.deleted_at is null
                                    order by c.called_at desc limit 5) c),
                    'read', (select coalesce(jsonb_agg(jsonb_build_object('promise_on', n.promise_on, 'promise', n.promise_text,
                                                                         'objections', n.objections, 'interest', n.interest)
                                                      order by n.note_at desc), '[]')
                             from (select * from public.note_insights n where n.lead_id = l.id and n.status = 'done'
                                   order by n.note_at desc limit 3) n))), '[]')
                from (select * from public.leads l where l.institution_id = p_institution_id and l.deleted_at is null and length(q) >= 2
                        and (l.name ilike '%' || q || '%' or l.student_ref = q)
                        and (l.assigned_to = any (people) or private.is_admin_member(p_institution_id, p_viewer))
                      order by l.updated_at desc limit 5) l);
    when 'pipeline' then
        return jsonb_build_object('by_stage', (select coalesce(jsonb_object_agg(coalesce(s.name, '—'), x.n), '{}') from (
                    select l.stage_id, count(*) as n from public.leads l where l.institution_id = p_institution_id
                    and private.sup_open_lead(l) and (l.assigned_to = any (people) or private.is_admin_member(p_institution_id, p_viewer))
                    group by l.stage_id) x left join public.pipeline_stages s on s.id = x.stage_id),
            'by_course', (select coalesce(jsonb_object_agg(coalesce(c.name, '—'), x.n), '{}') from (
                    select l.pipeline_course_id, count(*) as n from public.leads l where l.institution_id = p_institution_id
                    and private.sup_open_lead(l) and (l.assigned_to = any (people) or private.is_admin_member(p_institution_id, p_viewer))
                    group by l.pipeline_course_id) x left join public.courses c on c.id = x.pipeline_course_id));
    when 'forecast' then
        return jsonb_build_object('month', m, 'days_left', greatest((m + interval '1 month')::date - today, 0),
            'courses', (select coalesce(jsonb_agg(jsonb_build_object('course', c.name, 'target', t.target,
                            'admitted', (select count(*) from public.leads l where l.institution_id = p_institution_id and l.cancelled_at is null
                                         and l.admitted_at >= m_from and coalesce(l.admitted_course_id, l.pipeline_course_id) = c.id))), '[]')
                        from public.courses c left join public.admission_targets t on t.institution_id = p_institution_id
                             and t.month = m and t.course_id = c.id
                        where c.institution_id = p_institution_id and coalesce(c.is_active, true)));
    when 'objections' then
        return jsonb_build_object('counts', (select coalesce(jsonb_object_agg(k, n), '{}') from (
                    select k, count(*) as n from public.note_insights ni, unnest(ni.objections) k
                    where ni.institution_id = p_institution_id and ni.note_at > now() - interval '30 days' and ni.user_id = any (people)
                    group by k) o),
            'playbook', coalesce(private.setting(p_institution_id, 'supervisor_playbook') -> 'items', '[]'));
    when 'not_now' then
        return (select coalesce(jsonb_object_agg(coalesce(r.name, '—'), x.n), '{}') from (
                    select l.lost_reason_id, count(*) as n from public.leads l where l.institution_id = p_institution_id
                    and l.lost_at > now() - interval '30 days' and (l.lost_by = any (people) or l.assigned_to = any (people))
                    group by l.lost_reason_id) x left join public.lost_reasons r on r.id = x.lost_reason_id);
    when 'fees' then
        return jsonb_build_object(
            'collected_30_days', (select coalesce(sum(p.amount), 0) from public.fee_payments p where p.institution_id = p_institution_id
                                  and p.voided_at is null and p.paid_at > now() - interval '30 days'),
            'due_total', (select coalesce(sum(l.fee_due), 0) from public.leads l where l.institution_id = p_institution_id
                          and l.admitted_at is not null and l.cancelled_at is null and l.deleted_at is null),
            'students_with_due', (select count(*) from public.leads l where l.institution_id = p_institution_id and l.fee_due > 0
                                  and l.admitted_at is not null and l.cancelled_at is null and l.deleted_at is null));
    when 'bank' then
        return (select jsonb_build_object('waiting', count(*) filter (where b.status = 'available'), 'total', count(*),
                                          'pulled_30_days', count(*) filter (where b.last_pulled_at > now() - interval '30 days'))
                from public.lead_bank b where b.institution_id = p_institution_id);
    when 'findings' then
        return (select coalesce(jsonb_agg(jsonb_build_object('rule', f.rule, 'severity', f.severity,
                    'person', private.sup_first_name(f.user_id), 'person_id', f.user_id, 'lead_id', f.lead_id, 'info', f.info)), '[]')
                from (select * from public.supervisor_findings f where f.institution_id = p_institution_id and f.status = 'open'
                      and (f.user_id is null or f.user_id = any (people))
                      order by array_position(array['urgent', 'today', 'improve'], f.severity), f.created_at desc limit 25) f);
    when 'reports' then
        return (select coalesce(jsonb_agg(jsonb_build_object('kind', r.kind, 'period', r.period, 'data', r.data)), '[]')
                from (select * from public.supervisor_reports r where r.institution_id = p_institution_id and r.kind in ('daily', 'weekly')
                      and r.reader is null order by r.created_at desc limit 3) r);
    when 'activity' then
        return (select coalesce(jsonb_agg(jsonb_build_object('day', d, 'calls', (select count(*) from public.call_logs c
                    where c.institution_id = p_institution_id and c.deleted_at is null and c.user_id = any (people)
                      and (c.called_at at time zone tz)::date = d),
                    'admitted', (select count(*) from public.leads l where l.institution_id = p_institution_id and l.cancelled_at is null
                      and (l.admitted_at at time zone tz)::date = d)) order by d), '[]')
                from generate_series(today - 6, today, interval '1 day') g(d0), lateral (select g.d0::date as d) x);
    else
        return null;
    end case;
end
$$;

-- ---------------------------------------------------------------------------
-- Worker (service role)
-- ---------------------------------------------------------------------------

-- Up to [limit] waiting replies, each with its context: the last 12 messages, people, courses, stages.
create or replace function public.sup_chat_claim(p_limit integer default 3)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    r record;
    out_ jsonb := '[]';
    n integer := 0;
    cfg jsonb;
    plan jsonb;
    keys jsonb;
    tz text;
begin
    update public.supervisor_chat_messages set status = case when tries >= 2 then 'failed' else 'pending' end,
        error = case when tries >= 2 then 'AI সময়মতো উত্তর দেয়নি।' else error end
    where status = 'working' and started_at < now() - interval '10 minutes';
    for r in
        select m.id, m.institution_id, m.chat_id, c.user_id, c.memory
        from public.supervisor_chat_messages m join public.supervisor_chats c on c.id = m.chat_id
        where m.status = 'pending' and m.role = 'assistant'
        order by m.created_at
        limit 50
        for update of m skip locked
    loop
        exit when n >= least(greatest(coalesce(p_limit, 3), 1), 5);
        continue when not private.sup_chat_ready(r.institution_id);
        cfg := private.sup_ai_cfg(r.institution_id);
        plan := private.sup_ai_plan(r.institution_id);
        tz := coalesce((select time_zone from public.institutions where id = r.institution_id), 'Asia/Dhaka');
        select coalesce(jsonb_object_agg(s.provider, k.api_key), '{}') into keys
        from public.ai_provider_status s join private.ai_keys k on k.status_id = s.id
        where s.institution_id = r.institution_id and plan -> 'providers' ? s.provider;
        update public.supervisor_chat_messages set status = 'working', started_at = now(), tries = tries + 1 where id = r.id;
        out_ := out_ || jsonb_build_array(jsonb_build_object(
            'id', r.id, 'institution_id', r.institution_id, 'chat_id', r.chat_id,
            'mode', plan ->> 'mode', 'providers', plan -> 'providers', 'keys', keys,
            'model', cfg ->> 'model', 'effort', cfg ->> 'effort', 'gemini_model', private.ai_gemini_model(r.institution_id),
            'context', jsonb_build_object(
                'now', to_char(now() at time zone tz, 'YYYY-MM-DD HH24:MI'), 'weekday', to_char(now() at time zone tz, 'FMDay'),
                'asker', private.sup_first_name(r.user_id), 'memory', r.memory,
                'history', (select coalesce(jsonb_agg(jsonb_build_object('role', h.role, 'text', left(public.ai_mask(h.body), 1500))
                                                      order by h.created_at), '[]')
                            from (select * from public.supervisor_chat_messages h where h.chat_id = r.chat_id and h.id <> r.id
                                  and h.body <> '' order by h.created_at desc limit 12) h),
                'people', (select coalesce(jsonb_agg(jsonb_build_object('id', mb.user_id, 'name', private.sup_first_name(mb.user_id))), '[]')
                           from public.memberships mb where mb.institution_id = r.institution_id and mb.status = 'active'),
                'courses', (select coalesce(jsonb_agg(c.name order by c.sort_order, c.name), '[]') from public.courses c
                            where c.institution_id = r.institution_id and coalesce(c.is_active, true)),
                'stages', (select coalesce(jsonb_agg(s.name order by s.sort_order), '[]') from public.pipeline_stages s
                           where s.institution_id = r.institution_id and coalesce(s.is_active, true)))));
        n := n + 1;
    end loop;
    return out_;
end
$$;

-- The reads the AI asked for (up to 3), as the asker.
create or replace function public.sup_chat_read(p_message uuid, p_reads jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    r record;
    e jsonb;
    out_ jsonb := '[]';
    kinds text[] := array['overview', 'team', 'person', 'lead', 'pipeline', 'forecast', 'objections', 'not_now', 'fees', 'bank',
                          'findings', 'reports', 'activity'];
begin
    select m.institution_id, c.user_id into r from public.supervisor_chat_messages m join public.supervisor_chats c on c.id = m.chat_id
    where m.id = p_message and m.status = 'working';
    if not found then
        raise exception 'Not working.' using errcode = 'P0002';
    end if;
    for e in select * from jsonb_array_elements(case when jsonb_typeof(p_reads) = 'array' then p_reads else '[]' end) loop
        continue when not coalesce((e ->> 'kind') = any (kinds), false);
        exit when jsonb_array_length(out_) >= 3;
        out_ := out_ || jsonb_build_array(jsonb_build_object('kind', e ->> 'kind', 'query', e ->> 'query',
            'data', private.sup_chat_read_one(r.institution_id, r.user_id, e ->> 'kind', e ->> 'query')));
    end loop;
    return out_;
end
$$;

-- The answer: only links and actions about real leads and people are kept, with names from the database.
-- A time without a zone is the institution's time.
create or replace function public.sup_chat_save(p_message uuid, p_provider text, p_model text, p_answer jsonb, p_sources jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    m public.supervisor_chat_messages;
    inst uuid;
    tz text;
    e jsonb;
    links jsonb := '[]';
    acts jsonb := '[]';
    nm text;
    due timestamptz;
    ids jsonb;
begin
    select * into m from public.supervisor_chat_messages where id = p_message and status = 'working' for update;
    if not found then
        raise exception 'Not working.' using errcode = 'P0002';
    end if;
    if jsonb_typeof(p_answer) <> 'object' or length(btrim(coalesce(p_answer ->> 'answer', ''))) = 0 then
        raise exception 'Bad answer.' using errcode = '22023';
    end if;
    inst := m.institution_id;
    tz := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    for e in select * from jsonb_array_elements(coalesce(p_answer -> 'links', '[]')) loop
        exit when jsonb_array_length(links) >= 8;
        nm := null;
        begin
            if e ->> 'type' = 'lead' then
                select l.name into nm from public.leads l where l.id = (e ->> 'id')::uuid and l.institution_id = inst and l.deleted_at is null;
            elsif e ->> 'type' = 'person' then
                select private.person_name(mb.user_id) into nm from public.memberships mb
                where mb.user_id = (e ->> 'id')::uuid and mb.institution_id = inst and mb.status = 'active';
            end if;
        exception when others then
            nm := null;
        end;
        continue when nm is null or links @> jsonb_build_array(jsonb_build_object('id', e ->> 'id'));
        links := links || jsonb_build_array(jsonb_build_object('type', e ->> 'type', 'id', e ->> 'id', 'name', nm));
    end loop;
    for e in select * from jsonb_array_elements(coalesce(p_answer -> 'actions', '[]')) loop
        exit when jsonb_array_length(acts) >= 5;
        begin
            if e ->> 'type' = 'follow_up' then
                select l.name into nm from public.leads l where l.id = (e ->> 'lead_id')::uuid and l.institution_id = inst and l.deleted_at is null;
                continue when nm is null;
                due := case when (e ->> 'due_at') ~ '(Z|[+-]\d\d(:?\d\d)?)$' then (e ->> 'due_at')::timestamptz
                            else ((e ->> 'due_at')::timestamp at time zone tz) end;
                continue when due is null;
                acts := acts || jsonb_build_array(jsonb_build_object('type', 'follow_up', 'lead_id', e ->> 'lead_id', 'lead_name', nm,
                    'due_at', due, 'note', left(coalesce(e ->> 'note', ''), 300)));
            elsif e ->> 'type' = 'hand_over' then
                select jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name)) into ids from public.leads l
                where l.institution_id = inst and l.deleted_at is null
                  and l.id in (select x::uuid from jsonb_array_elements_text(coalesce(e -> 'lead_ids', '[]')) x limit 50);
                select private.person_name(mb.user_id) into nm from public.memberships mb
                where mb.user_id = (e ->> 'to')::uuid and mb.institution_id = inst and mb.status = 'active';
                continue when ids is null or nm is null;
                acts := acts || jsonb_build_array(jsonb_build_object('type', 'hand_over',
                    'lead_ids', (select jsonb_agg(x -> 'id') from jsonb_array_elements(ids) x),
                    'lead_names', (select jsonb_agg(x -> 'name') from jsonb_array_elements(ids) x),
                    'to', e ->> 'to', 'to_name', nm, 'note', left(coalesce(e ->> 'note', ''), 300)));
            elsif e ->> 'type' = 'message' then
                select private.person_name(mb.user_id) into nm from public.memberships mb
                where mb.user_id = (e ->> 'to')::uuid and mb.institution_id = inst and mb.status = 'active';
                continue when nm is null or length(btrim(coalesce(e ->> 'text', ''))) = 0;
                acts := acts || jsonb_build_array(jsonb_build_object('type', 'message', 'to', e ->> 'to', 'to_name', nm,
                    'text', left(btrim(e ->> 'text'), 500)));
            end if;
        exception when others then
            continue;
        end;
    end loop;
    update public.supervisor_chat_messages set status = 'done', error = null, provider = p_provider, model = p_model,
        body = left(btrim(p_answer ->> 'answer'), 12000),
        data = jsonb_build_object('sources', coalesce((select jsonb_agg(s) from jsonb_array_elements_text(
                                      case when jsonb_typeof(p_sources) = 'array' then p_sources else '[]' end) s), '[]'),
                                  'links', links, 'actions', acts)
    where id = m.id;
    update public.supervisor_chats set updated_at = now(),
        memory = coalesce(left(nullif(btrim(p_answer ->> 'memory'), ''), 2000), memory)
    where id = m.chat_id;
end
$$;

create or replace function public.sup_chat_fail(p_message uuid, p_error text, p_retry boolean default true)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.supervisor_chat_messages set
        status = case when coalesce(p_retry, true) and tries < 2 then 'pending' else 'failed' end,
        error = left(p_error, 500)
    where id = p_message and status = 'working';
end
$$;

-- A provider is busy or out of credit: wait without using a try.
create or replace function public.sup_chat_release(p_message uuid, p_error text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.supervisor_chat_messages set status = case when tries >= 2 then 'failed' else 'pending' end,
        tries = greatest(tries - 1, 0), error = coalesce(left(p_error, 500), error)
    where id = p_message and status = 'working';
end
$$;

-- ai_has_work as in 7-E, with waiting chat replies.
create or replace function private.ai_has_work()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from public.ai_provider_status where test_state = 'pending')
        or exists (select 1 from public.lead_chances c where c.status = 'pending' and c.due_at <= now()
                   and private.ai_chance_ready(c.institution_id)
                   and (c.queue_kind in ('check', 'group_now') or (private.ai_chance_plan(c.institution_id) ->> 'budget_ok')::boolean
                        or (private.ai_chance_plan(c.institution_id) ->> 'free')::boolean))
        or exists (select 1 from public.admission_credits c where c.status = 'pending' and c.due_at <= now()
                   and private.ai_credit_ready(c.institution_id)
                   and (c.queue_kind = 'redo' or (private.ai_credit_plan(c.institution_id) ->> 'budget_ok')::boolean
                        or (private.ai_credit_plan(c.institution_id) ->> 'free')::boolean))
        or exists (select 1 from public.supervisor_ai_jobs j where j.status = 'pending' and j.due_at <= now()
                   and private.sup_ai_ready(j.institution_id))
        or exists (select 1 from public.supervisor_chat_messages m where m.status = 'pending' and private.sup_chat_ready(m.institution_id))
$$;

-- Chats untouched for 90 days go.
do $$
begin
    if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
        create extension if not exists pg_cron;
        perform cron.schedule('supervisor-chat-cleanup', '23 3 * * *',
            $cron$delete from public.supervisor_chats where updated_at < now() - interval '90 days'$cron$);
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.supervisor_chat_list(), public.supervisor_chat_get(uuid),
    public.supervisor_chat_edit(uuid, text, boolean, boolean), public.supervisor_chat_send(uuid, text),
    public.supervisor_chat_act(uuid, integer, boolean) from public, anon;
grant execute on function public.supervisor_chat_list(), public.supervisor_chat_get(uuid),
    public.supervisor_chat_edit(uuid, text, boolean, boolean), public.supervisor_chat_send(uuid, text),
    public.supervisor_chat_act(uuid, integer, boolean) to authenticated;
revoke execute on function public.sup_chat_claim(integer), public.sup_chat_read(uuid, jsonb),
    public.sup_chat_save(uuid, text, text, jsonb, jsonb), public.sup_chat_fail(uuid, text, boolean),
    public.sup_chat_release(uuid, text) from public, anon, authenticated;
grant execute on function public.sup_chat_claim(integer), public.sup_chat_read(uuid, jsonb),
    public.sup_chat_save(uuid, text, text, jsonb, jsonb), public.sup_chat_fail(uuid, text, boolean),
    public.sup_chat_release(uuid, text) to service_role;
revoke all on function private.sup_chat_ready(uuid), private.sup_chat_daily(uuid), private.sup_chat_require(),
    private.sup_chat_mine(uuid), private.sup_chat_read_one(uuid, uuid, text, text) from public, anon, authenticated;
