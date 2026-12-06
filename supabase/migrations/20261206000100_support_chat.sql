-- 8-A: Contact developer (§8.1): one chat per person with platform support, topics (🐞 problem, 💡 idea,
-- ❓ question) with their own status, pictures in a private bucket, reactions, seen marks, and crash
-- reports counted by signature. Support is platform staff with platform.support or platform.inbox (two-step
-- sign-in), answering from the platform console. D210.

insert into public.notification_kinds (key, group_key, switchable, sort, title_en, title_bn) values
    ('feedback', 'system', true, 220, 'Replies from support', 'সাপোর্টের উত্তর')
on conflict (key) do nothing;

-- lint: platform-table feedback
create table public.feedback (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users (id) on delete cascade,
    -- where the person was working when they opened it (for context only)
    from_institution uuid references public.institutions (id) on delete set null,
    kind text not null check (kind in ('bug', 'idea', 'question')),
    message text not null check (length(message) between 1 and 4000),
    info jsonb not null default '{}',
    status text not null default 'new' check (status in ('new', 'seen', 'working', 'done', 'wont')),
    reply text check (length(reply) <= 4000),
    replied_at timestamptz,
    solved_at timestamptz,
    solved_by uuid references auth.users (id) on delete set null,
    files jsonb not null default '[]',
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);
create index feedback_user_idx on public.feedback (user_id, created_at desc);
create index feedback_open_idx on public.feedback (status, updated_at desc) where status in ('new', 'seen', 'working');

-- lint: platform-table feedback_messages
create table public.feedback_messages (
    id uuid primary key default gen_random_uuid(),
    -- the person whose chat this is
    chat_user uuid not null references auth.users (id) on delete cascade,
    author uuid references auth.users (id) on delete set null,
    from_institution uuid references public.institutions (id) on delete set null,
    kind text not null default 'text' check (kind in ('text', 'topic', 'status')),
    body text not null default '' check (length(body) <= 4000),
    topic_id uuid references public.feedback (id) on delete set null,
    reply_to uuid references public.feedback_messages (id) on delete set null,
    -- [{path, type: image|voice}]
    files jsonb not null default '[]',
    -- {emoji: [user ids]}
    reactions jsonb not null default '{}',
    deleted boolean not null default false,
    created_at timestamptz not null default now()
);
create index feedback_messages_chat_idx on public.feedback_messages (chat_user, created_at);
create index feedback_messages_topic_idx on public.feedback_messages (topic_id, created_at);

-- lint: platform-table feedback_reads
create table public.feedback_reads (
    reader uuid not null references auth.users (id) on delete cascade,
    chat_user uuid not null references auth.users (id) on delete cascade,
    read_up_to timestamptz not null default now(),
    primary key (reader, chat_user)
);

-- lint: platform-table crash_reports
create table public.crash_reports (
    id uuid primary key default gen_random_uuid(),
    signature text not null unique,
    name text not null check (length(name) <= 200),
    message text check (length(message) <= 1000),
    stack text check (length(stack) <= 8000),
    screen text check (length(screen) <= 200),
    versions text[] not null default '{}',
    count integer not null default 1,
    users uuid[] not null default '{}',
    first_seen timestamptz not null default now(),
    last_seen timestamptz not null default now(),
    last_by uuid references auth.users (id) on delete set null,
    status text not null default 'open' check (status in ('open', 'solved')),
    solved_version text,
    -- the versions seen when it was marked solved
    solved_versions text[],
    solved_at timestamptz,
    notified_at timestamptz
);
create index crash_reports_recent_idx on public.crash_reports (status, last_seen desc);

alter table public.feedback enable row level security;
alter table public.feedback_messages enable row level security;
alter table public.feedback_reads enable row level security;
alter table public.crash_reports enable row level security;
revoke all on public.feedback, public.feedback_messages, public.feedback_reads, public.crash_reports from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

create or replace function private.is_support()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.has_platform_permission('platform.support') or public.has_platform_permission('platform.inbox')
$$;

-- Realtime delivers my chat's rows to me, and every chat to support.
-- lint: platform-policy feedback_messages_select
create policy feedback_messages_select on public.feedback_messages for select to authenticated
    using (chat_user = (select auth.uid()) or (select private.is_support()));
-- lint: platform-policy feedback_select
create policy feedback_select on public.feedback for select to authenticated
    using (user_id = (select auth.uid()) or (select private.is_support()));
grant select on public.feedback_messages, public.feedback to authenticated;

-- The chat a call is about: support names a person; a person always gets their own.
create or replace function private.chat_of(p_chat_user uuid)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if auth.uid() is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    if private.is_support() and p_chat_user is not null then
        return p_chat_user;
    end if;
    if p_chat_user is not null and p_chat_user <> auth.uid() then
        raise exception 'This chat is not yours.' using errcode = '42501';
    end if;
    return auth.uid();
end
$$;

-- Pictures (up to 3) and one voice note, each under the sender's folder of the feedback bucket.
create or replace function private.chat_files(p_files jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    out_ jsonb := '[]';
    e jsonb;
    imgs integer := 0;
    voices integer := 0;
begin
    for e in select * from jsonb_array_elements(case when jsonb_typeof(p_files) = 'array' then p_files else '[]' end) loop
        continue when coalesce(e ->> 'path', '') !~ ('^' || auth.uid()::text || '/[A-Za-z0-9._-]{1,120}$');
        if e ->> 'type' = 'voice' then
            voices := voices + 1;
            continue when voices > 1;
        else
            imgs := imgs + 1;
            continue when imgs > 3;
        end if;
        out_ := out_ || jsonb_build_array(jsonb_build_object('path', e ->> 'path',
            'type', case when e ->> 'type' = 'voice' then 'voice' else 'image' end));
    end loop;
    return out_;
end
$$;

-- The person's institution for a notice: where they last wrote from, else any active membership.
create or replace function private.chat_institution(p_user uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(
        (select m.from_institution from public.feedback_messages m join public.memberships ms
                on ms.institution_id = m.from_institution and ms.user_id = p_user and ms.status = 'active'
         where m.chat_user = p_user and m.author = p_user and m.from_institution is not null
         order by m.created_at desc limit 1),
        (select institution_id from public.memberships where user_id = p_user and status = 'active' order by joined_at desc nulls last limit 1))
$$;

create or replace function private.chat_status_line(p_status text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case p_status when 'new' then '🆕 Open again' when 'seen' then '👀 Seen' when 'working' then '🔧 Working on it'
                         when 'done' then '✅ Solved' else '❌ Won''t do' end
$$;

-- ---------------------------------------------------------------------------
-- The chat
-- ---------------------------------------------------------------------------

-- A message, or a new topic when [topic_kind] is given (the person only). A word from the person in a closed
-- topic opens it again. The other side is told.
create or replace function public.chat_send(p_chat_user uuid default null, p_body text default '', p_files jsonb default '[]',
    p_reply_to uuid default null, p_topic_kind text default null, p_info jsonb default '{}')
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    cu uuid := private.chat_of(p_chat_user);
    me uuid := auth.uid();
    staff boolean := cu <> me;
    body text := left(btrim(coalesce(p_body, '')), 4000);
    files jsonb := private.chat_files(p_files);
    inst uuid := case when cu = me then public.current_institution_id() end;
    topic uuid;
    parent public.feedback_messages;
    t public.feedback;
    mid uuid;
begin
    if body = '' and jsonb_array_length(files) = 0 then
        raise exception 'Write something.' using errcode = '22023';
    end if;
    if p_reply_to is not null then
        select * into parent from public.feedback_messages where id = p_reply_to and chat_user = cu and not deleted;
        if not found then
            raise exception 'That message is gone.' using errcode = 'P0002';
        end if;
        topic := parent.topic_id;
    end if;
    if p_topic_kind is not null then
        if staff or p_topic_kind not in ('bug', 'idea', 'question') then
            raise exception 'Only the person can open a topic.' using errcode = '22023';
        end if;
        if body = '' then
            raise exception 'Say what it is about.' using errcode = '22023';
        end if;
        insert into public.feedback (user_id, from_institution, kind, message, info, files)
        values (me, inst, p_topic_kind, body,
                case when jsonb_typeof(p_info) = 'object' then p_info else '{}' end, files)
        returning id into topic;
        insert into public.feedback_messages (chat_user, author, from_institution, kind, body, topic_id, files, created_at)
        values (cu, me, inst, 'topic', body, topic, files, clock_timestamp())
        returning id into mid;
    else
        insert into public.feedback_messages (chat_user, author, from_institution, kind, body, topic_id, reply_to, files, created_at)
        values (cu, me, inst, 'text', body, topic, p_reply_to, files, clock_timestamp())
        returning id into mid;
        if topic is not null then
            select * into t from public.feedback where id = topic for update;
            if not staff and t.status in ('done', 'wont') then
                update public.feedback set status = 'new', solved_at = null, solved_by = null, updated_at = now() where id = topic;
                insert into public.feedback_messages (chat_user, author, kind, body, topic_id, created_at)
                values (cu, me, 'status', private.chat_status_line('new'), topic, clock_timestamp());
            elsif staff then
                update public.feedback set reply = body, replied_at = now(), updated_at = now(),
                    status = case when status = 'new' then 'seen' else status end
                where id = topic;
            else
                update public.feedback set updated_at = now() where id = topic;
            end if;
        end if;
    end if;
    -- my own message means I have read up to here
    insert into public.feedback_reads (reader, chat_user, read_up_to) values (me, cu, clock_timestamp())
    on conflict (reader, chat_user) do update set read_up_to = excluded.read_up_to;
    if staff then
        perform private.notify_i18n(private.chat_institution(cu), cu, 'feedback',
            jsonb_build_object('en', jsonb_build_object('title', '💬 Support replied', 'body', left(coalesce(nullif(body, ''), '📷'), 160)),
                               'bn', jsonb_build_object('title', '💬 সাপোর্ট উত্তর দিয়েছে', 'body', left(coalesce(nullif(body, ''), '📷'), 160))),
            jsonb_build_object('route', '/feedback'), 'feedback:' || mid, false)
        where private.chat_institution(cu) is not null;
    end if;
    return mid;
end
$$;

create or replace function public.chat_react(p_message uuid, p_emoji text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    m public.feedback_messages;
    me text := auth.uid()::text;
    list jsonb;
begin
    if p_emoji not in ('👍', '❤️', '😂', '😮', '😢', '🙏') then
        raise exception 'Not a reaction.' using errcode = '22023';
    end if;
    select * into m from public.feedback_messages where id = p_message and not deleted for update;
    if not found or m.chat_user <> private.chat_of(case when private.is_support() then m.chat_user end) then
        raise exception 'That message is gone.' using errcode = 'P0002';
    end if;
    list := coalesce(m.reactions -> p_emoji, '[]');
    list := case when list ? me then (select coalesce(jsonb_agg(x), '[]') from jsonb_array_elements_text(list) x where x <> me)
                 else list || to_jsonb(me) end;
    update public.feedback_messages set reactions = case when jsonb_array_length(list) = 0 then reactions - p_emoji
                                                         else jsonb_set(reactions, array[p_emoji], list) end
    where id = m.id returning reactions into list;
    -- all reactions of the message: {emoji: [user ids]}
    return list;
end
$$;

-- My own message within 5 minutes. A topic card takes its topic with it; replies stay as plain messages.
create or replace function public.chat_delete(p_message uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    m public.feedback_messages;
begin
    select * into m from public.feedback_messages where id = p_message and author = auth.uid() and not deleted for update;
    if not found then
        raise exception 'You can delete only your own messages.' using errcode = '42501';
    end if;
    if m.created_at < now() - interval '5 minutes' then
        raise exception 'Messages can be deleted only within 5 minutes.' using errcode = '55000';
    end if;
    update public.feedback_messages set deleted = true, body = '', files = '[]', reactions = '{}' where id = m.id;
    if m.kind = 'topic' and m.topic_id is not null then
        update public.feedback_messages set topic_id = null where topic_id = m.topic_id and id <> m.id;
        delete from public.feedback where id = m.topic_id;
    end if;
end
$$;

create or replace function public.chat_mark_read(p_chat_user uuid default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    cu uuid := private.chat_of(p_chat_user);
begin
    insert into public.feedback_reads (reader, chat_user, read_up_to) values (auth.uid(), cu, clock_timestamp())
    on conflict (reader, chat_user) do update set read_up_to = greatest(public.feedback_reads.read_up_to, excluded.read_up_to);
end
$$;

-- Support sets any status; the person may mark a topic solved or open it again.
create or replace function public.chat_topic_status(p_topic uuid, p_status text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    t public.feedback;
    staff boolean := private.is_support();
begin
    select * into t from public.feedback where id = p_topic for update;
    if not found or (not staff and t.user_id <> auth.uid()) then
        raise exception 'That topic is gone.' using errcode = 'P0002';
    end if;
    if p_status not in ('new', 'seen', 'working', 'done', 'wont') or (not staff and p_status not in ('done', 'new')) then
        raise exception 'You cannot set that.' using errcode = '42501';
    end if;
    if t.status = p_status then
        return;
    end if;
    update public.feedback set status = p_status, updated_at = now(),
        solved_at = case when p_status in ('done', 'wont') then now() end,
        solved_by = case when p_status in ('done', 'wont') then auth.uid() end
    where id = t.id;
    insert into public.feedback_messages (chat_user, author, kind, body, topic_id, created_at)
    values (t.user_id, auth.uid(), 'status', private.chat_status_line(p_status), t.id, clock_timestamp());
    if staff and t.user_id <> auth.uid() and p_status in ('working', 'done', 'wont') then
        perform private.notify_i18n(private.chat_institution(t.user_id), t.user_id, 'feedback',
            jsonb_build_object('en', jsonb_build_object('title', private.chat_status_line(p_status), 'body', left(t.message, 160)),
                               'bn', jsonb_build_object('title', case p_status when 'working' then '🔧 কাজ চলছে' when 'done' then '✅ সমাধান হয়েছে'
                                                                 else '❌ করা হবে না' end, 'body', left(t.message, 160))),
            jsonb_build_object('route', '/feedback'), 'feedback:status:' || t.id || ':' || p_status, false)
        where private.chat_institution(t.user_id) is not null;
    end if;
end
$$;

-- One chat: messages (newest [limit] before [before]), the topics, and how far the other side has read.
create or replace function public.chat_get(p_chat_user uuid default null, p_before timestamptz default null, p_limit integer default 100)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    cu uuid := private.chat_of(p_chat_user);
begin
    return jsonb_build_object(
        'chat_user', cu,
        'name', private.person_name(cu),
        'me', auth.uid(),
        'support', private.is_support(),
        -- the other side's seen mark: support's for the person, the person's for support
        'seen_up_to', case when cu = auth.uid()
                           then (select max(r.read_up_to) from public.feedback_reads r where r.chat_user = cu and r.reader <> cu)
                           else (select r.read_up_to from public.feedback_reads r where r.chat_user = cu and r.reader = cu) end,
        'messages', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'mine', m.author = auth.uid(),
                         'from_support', m.author is distinct from cu, 'kind', m.kind, 'body', m.body, 'topic_id', m.topic_id,
                         'reply_to', m.reply_to, 'files', m.files, 'reactions', m.reactions, 'deleted', m.deleted,
                         'created_at', m.created_at) order by m.created_at), '[]')
                     from (select * from public.feedback_messages m where m.chat_user = cu
                             and (p_before is null or m.created_at < p_before)
                           order by m.created_at desc limit least(greatest(coalesce(p_limit, 100), 1), 300)) m),
        'topics', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'kind', f.kind, 'message', left(f.message, 200),
                       'status', f.status, 'created_at', f.created_at, 'updated_at', f.updated_at) order by f.created_at desc), '[]')
                   from public.feedback f where f.user_id = cu),
        'person', case when private.is_support() then (select jsonb_build_object('phone', p.phone, 'email', u.email,
                           'info', (select f.info from public.feedback f where f.user_id = cu order by f.created_at desc limit 1),
                           'institutions', (select coalesce(jsonb_agg(jsonb_build_object('name', i.name, 'role', ms.role_key)), '[]')
                                            from public.memberships ms join public.institutions i on i.id = ms.institution_id
                                            where ms.user_id = cu and ms.status = 'active'))
                       from auth.users u left join public.profiles p on p.id = u.id where u.id = cu) end);
end
$$;

-- How many messages from support I have not read.
create or replace function public.chat_unread()
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select count(*)::int from public.feedback_messages m
    where m.chat_user = auth.uid() and m.author is distinct from auth.uid() and not m.deleted and m.kind <> 'status'
      and m.created_at > coalesce((select read_up_to from public.feedback_reads where reader = auth.uid() and chat_user = auth.uid()),
                                  '-infinity')
$$;

-- Support: one row per person, newest first, with unread and open topics.
create or replace function public.chat_inbox(p_search text default null, p_limit integer default 100)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not private.is_support() then
        raise exception 'Support only.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(x order by x ->> 'last_at' desc), '[]') from (
        select jsonb_build_object('chat_user', c.chat_user, 'name', private.person_name(c.chat_user),
            'institution', (select i.name from public.institutions i where i.id = private.chat_institution(c.chat_user)),
            'last_at', c.last_at,
            'last', (select left(m.body, 140) from public.feedback_messages m where m.chat_user = c.chat_user and not m.deleted
                     order by m.created_at desc limit 1),
            'unread', (select count(*) from public.feedback_messages m where m.chat_user = c.chat_user and m.author = c.chat_user
                       and not m.deleted and m.created_at > coalesce((select r.read_up_to from public.feedback_reads r
                                                                    where r.reader = auth.uid() and r.chat_user = c.chat_user), '-infinity')),
            'open_topics', (select count(*) from public.feedback f where f.user_id = c.chat_user and f.status in ('new', 'seen', 'working'))) as x
        from (select chat_user, max(created_at) as last_at from public.feedback_messages group by chat_user
              order by max(created_at) desc limit least(greatest(coalesce(p_limit, 100), 1), 500)) c
        where p_search is null or private.person_name(c.chat_user) ilike '%' || p_search || '%') y);
end
$$;

-- Support: every open topic, oldest change first.
create or replace function public.chat_open_topics()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not private.is_support() then
        raise exception 'Support only.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'chat_user', f.user_id, 'name', private.person_name(f.user_id),
                'kind', f.kind, 'message', left(f.message, 300), 'status', f.status, 'created_at', f.created_at,
                'updated_at', f.updated_at) order by array_position(array['new', 'seen', 'working'], f.status), f.updated_at), '[]')
            from public.feedback f where f.status in ('new', 'seen', 'working'));
end
$$;

-- Support: file paths of topics closed 90+ days ago, for support's app to remove; then they are forgotten.
create or replace function public.feedback_old_files()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not private.is_support() then
        raise exception 'Support only.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'files', m.files)), '[]')
            from public.feedback_messages m join public.feedback f on f.id = m.topic_id
            where f.status in ('done', 'wont') and f.solved_at < now() - interval '90 days' and jsonb_array_length(m.files) > 0);
end
$$;

create or replace function public.feedback_files_removed(p_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    n integer;
begin
    if not private.is_support() then
        raise exception 'Support only.' using errcode = '42501';
    end if;
    update public.feedback_messages set files = '[]' where id = any (p_ids);
    get diagnostics n = row_count;
    return n;
end
$$;

-- ---------------------------------------------------------------------------
-- Crash reports
-- ---------------------------------------------------------------------------

-- Repeats count on one row (signature = name + message + where it happened). The same person's same crash within a
-- minute is not counted again. A solved crash opens again on a version not seen when it was solved.
create or replace function public.report_crash(p_name text, p_message text, p_stack text, p_screen text default null,
    p_version text default null, p_location text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    sig text := md5(left(coalesce(p_name, ''), 200) || '|' || left(coalesce(p_message, ''), 300) || '|' || left(coalesce(p_location, ''), 300));
    c public.crash_reports;
    v text := left(nullif(btrim(coalesce(p_version, '')), ''), 40);
    came_back boolean := false;
begin
    if auth.uid() is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    select * into c from public.crash_reports where signature = sig for update;
    if not found then
        insert into public.crash_reports (signature, name, message, stack, screen, versions, users, last_by)
        values (sig, left(coalesce(nullif(p_name, ''), 'Error'), 200), left(p_message, 1000), left(p_stack, 8000), left(p_screen, 200),
                case when v is null then '{}' else array[v] end, array[auth.uid()], auth.uid())
        returning * into c;
        came_back := true;
    else
        if c.last_by = auth.uid() and c.last_seen > now() - interval '1 minute' then
            return c.id;
        end if;
        came_back := c.status = 'solved' and v is not null and not (v = any (coalesce(c.solved_versions, '{}')));
        update public.crash_reports set count = count + 1, last_seen = now(), last_by = auth.uid(),
            stack = coalesce(left(p_stack, 8000), stack), screen = coalesce(left(p_screen, 200), screen),
            versions = case when v is null or v = any (versions) then versions else versions || v end,
            users = case when auth.uid() = any (users) or cardinality(users) >= 200 then users else users || auth.uid() end,
            status = case when came_back then 'open' else status end
        where id = c.id returning * into c;
    end if;
    -- support hears about a new crash or one that came back at once, otherwise at most hourly
    if came_back or c.notified_at is null or c.notified_at < now() - interval '1 hour' then
        update public.crash_reports set notified_at = now() where id = c.id;
    end if;
    return c.id;
end
$$;

create or replace function public.crash_inbox(p_show_solved boolean default false)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not private.is_support() then
        raise exception 'Support only.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'message', c.message, 'stack', c.stack,
                'screen', c.screen, 'versions', c.versions, 'count', c.count, 'people', cardinality(c.users),
                'first_seen', c.first_seen, 'last_seen', c.last_seen, 'status', c.status, 'solved_version', c.solved_version)
                order by c.status, c.last_seen desc), '[]')
            from public.crash_reports c where coalesce(p_show_solved, false) or c.status = 'open');
end
$$;

create or replace function public.solve_crash(p_id uuid, p_solved boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not private.is_support() then
        raise exception 'Support only.' using errcode = '42501';
    end if;
    update public.crash_reports set
        status = case when p_solved then 'solved' else 'open' end,
        solved_at = case when p_solved then now() end,
        solved_versions = case when p_solved then versions end,
        solved_version = case when p_solved then versions[cardinality(versions)] end
    where id = p_id;
end
$$;

-- ---------------------------------------------------------------------------
-- The private `feedback` bucket: each sender writes under their own folder; a file can be read by its sender,
-- by the person whose chat it is in, and by support.
-- ---------------------------------------------------------------------------

create or replace function private.feedback_can_read(p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select split_part(p_name, '/', 1) = auth.uid()::text
        or private.is_support()
        or exists (select 1 from public.feedback_messages m
                   where m.chat_user = auth.uid() and m.files @> jsonb_build_array(jsonb_build_object('path', p_name)))
$$;

do $$
begin
    if to_regclass('storage.buckets') is not null then
        insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
        values ('feedback', 'feedback', false, 5242880,
                array['image/png', 'image/jpeg', 'image/webp', 'audio/mp4', 'audio/aac', 'audio/mpeg', 'audio/ogg', 'audio/webm'])
        on conflict (id) do nothing;
        execute $p$
            create policy feedback_write on storage.objects for insert to authenticated
            with check (bucket_id = 'feedback' and (storage.foldername(name))[1] = (select auth.uid())::text)
        $p$;
        execute $p$
            create policy feedback_read on storage.objects for select to authenticated
            using (bucket_id = 'feedback' and (select private.feedback_can_read(name)))
        $p$;
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Realtime and grants
-- ---------------------------------------------------------------------------

do $$
begin
    if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
        alter publication supabase_realtime add table public.feedback_messages, public.feedback;
    end if;
end
$$;

revoke execute on function public.chat_send(uuid, text, jsonb, uuid, text, jsonb), public.chat_react(uuid, text),
    public.chat_delete(uuid), public.chat_mark_read(uuid), public.chat_topic_status(uuid, text),
    public.chat_get(uuid, timestamptz, integer), public.chat_unread(), public.chat_inbox(text, integer), public.chat_open_topics(),
    public.feedback_old_files(), public.feedback_files_removed(uuid[]),
    public.report_crash(text, text, text, text, text, text), public.crash_inbox(boolean), public.solve_crash(uuid, boolean)
    from public, anon;
grant execute on function public.chat_send(uuid, text, jsonb, uuid, text, jsonb), public.chat_react(uuid, text),
    public.chat_delete(uuid), public.chat_mark_read(uuid), public.chat_topic_status(uuid, text),
    public.chat_get(uuid, timestamptz, integer), public.chat_unread(), public.chat_inbox(text, integer), public.chat_open_topics(),
    public.feedback_old_files(), public.feedback_files_removed(uuid[]),
    public.report_crash(text, text, text, text, text, text), public.crash_inbox(boolean), public.solve_crash(uuid, boolean)
    to authenticated;
revoke all on function private.is_support(), private.chat_of(uuid), private.chat_files(jsonb), private.chat_institution(uuid),
    private.chat_status_line(text) from public, anon, authenticated;
grant execute on function private.is_support(), private.feedback_can_read(text) to authenticated;
