-- D326: Google Sheets (§2.13, §8.3). New rows of a sheet (Google Forms writes its answers to one) become leads, and leads can be
-- written to a sheet every hour or day. The institution shares the sheet with the platform's Google service account; nobody signs in
-- to Google in the app. Off until the platform's key is set.

-- The address to share a sheet with; the google-sheets function writes it here.
-- lint: platform-table sheets_account
create table private.sheets_account (
    singleton boolean primary key default true check (singleton),
    email text not null,
    seen_at timestamptz not null default now()
);

-- lint: platform-table sheet_links
create table private.sheet_links (
    id uuid primary key default gen_random_uuid(),
    tenant_id uuid not null references public.institutions (id) on delete cascade,
    direction text not null check (direction in ('in', 'out')),
    sheet_id text not null check (sheet_id ~ '^[A-Za-z0-9_-]{20,100}$'),
    title text,
    tabs text[] not null default '{}',
    tab text,
    -- in: the header row, and for each column the lead field its cells go to
    headers text[] not null default '{}',
    fields text[] not null default '{}',
    course_id uuid references public.courses (id) on delete set null,
    source_id uuid references public.lead_sources (id) on delete set null,
    skip_old boolean not null default true,
    -- out: which leads and which columns, seen with the rights of run_as
    filters jsonb not null default '{}',
    columns text[] not null default '{}',
    every text not null default 'day' check (every in ('hour', 'day')),
    run_as uuid not null references auth.users (id) on delete cascade,
    is_on boolean not null default false,
    todo text check (todo in ('open', 'run')),
    next_at timestamptz not null default now(),
    tries integer not null default 0,
    error text,
    last_run_at timestamptz,
    last_count integer,
    waiting integer not null default 0,
    created_at timestamptz not null default now(),
    unique (sheet_id, direction)
);
create index sheet_links_tenant on private.sheet_links (tenant_id);

-- Rows that were looked at, as a hash of the first cell and the number: sorting the sheet or changing a note brings nothing twice.
-- lint: platform-table sheet_rows
create table private.sheet_rows (
    link_id uuid not null references private.sheet_links (id) on delete cascade,
    hash text not null,
    tenant_id uuid not null references public.institutions (id) on delete cascade,
    created_at timestamptz not null default now(),
    primary key (link_id, hash)
);
create index sheet_rows_tenant on private.sheet_rows (tenant_id);

alter table private.sheets_account enable row level security;
alter table private.sheet_links enable row level security;
alter table private.sheet_rows enable row level security;
revoke all on private.sheets_account, private.sheet_links, private.sheet_rows from public, anon, authenticated;

create or replace function private.sheet_columns()
returns text[]
language sql
immutable
set search_path = ''
as $$
    -- the order of export_leads()
    select array['name', 'phone', 'whatsapp', 'whatsapp_username', 'alt_phone', 'email', 'area', 'guardian_name', 'guardian_phone',
        'guardian_relation', 'courses', 'stage', 'rating', 'source', 'campaign', 'referred_by', 'lead_type', 'tags', 'assigned_to',
        'created_at', 'created_by', 'next_follow_up', 'last_contact', 'visit', 'score', 'notes']
$$;

create or replace function private.sheet_due()
returns setof private.sheet_links
language sql
stable
security definer
set search_path = ''
as $$
    select k.* from private.sheet_links k join public.institutions i on i.id = k.tenant_id
    where k.next_at <= now() and (k.todo is not null or k.is_on) and i.status in ('active', 'trial')
$$;

create or replace function private.sheets_kick(p_force boolean default false)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    url text;
    secret text;
begin
    -- once an hour it is woken without work, so a key that was just set shows its address
    if not p_force and not exists (select 1 from private.sheet_due())
        and (extract(minute from now()) >= 5 or exists (select 1 from private.sheets_account where seen_at > now() - interval '1 day')) then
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
        using rtrim(url, '/') || '/functions/v1/google-sheets', secret;
    return 'kicked';
end
$$;

do $$
begin
    if to_regnamespace('cron') is not null then
        perform cron.schedule('google-sheets', '*/5 * * * *', 'select private.sheets_kick()');
    end if;
end
$$;

create or replace function private.sheet_admin(p_direction text)
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_permission('settings.manage') or not public.can_write() then
        raise exception 'You don''t have permission to change this setting.' using errcode = '42501';
    end if;
    if p_direction = 'out' and not public.has_permission('leads.export') then
        raise exception 'Your role cannot export leads.' using errcode = '42501';
    end if;
    return public.current_institution_id();
end
$$;

create or replace function public.sheets_get()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.has_permission('settings.manage') then
        raise exception 'You don''t have permission to see this setting.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'email', (select email from private.sheets_account),
        'can_export', public.has_permission('leads.export'),
        'columns', to_jsonb(private.sheet_columns()),
        'links', (select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 'direction', k.direction, 'sheet_id', k.sheet_id, 'title', k.title,
                'tabs', k.tabs, 'tab', k.tab, 'headers', k.headers, 'fields', k.fields, 'course_id', k.course_id, 'source_id', k.source_id,
                'skip_old', k.skip_old, 'filters', k.filters, 'columns', k.columns, 'every', k.every, 'on', k.is_on,
                'working', k.todo is not null and k.next_at <= now() + interval '10 minutes', 'error', k.error, 'last_run_at', k.last_run_at,
                'last_count', k.last_count, 'waiting', k.waiting,
                'run_as', (select nullif(btrim(full_name), '') from public.profiles where id = k.run_as),
                'leads_7d', (select count(*) from public.lead_activity a where a.institution_id = inst and a.action = 'api'
                    and a.details ->> 'link' = k.id::text and a.created_at > now() - interval '7 days')) order by k.created_at), '[]')
            from private.sheet_links k where k.tenant_id = inst),
        'courses', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name), '[]')
            from public.courses where institution_id = inst and is_active),
        'sources', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name) order by sort_order), '[]')
            from public.lead_sources where institution_id = inst and is_active),
        'stages', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name) order by sort_order), '[]')
            from public.pipeline_stages where institution_id = inst and is_active));
end
$$;

create or replace function public.sheet_add(p_url text, p_direction text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sheet_admin(p_direction);
    sid text := coalesce(substring(p_url from '/spreadsheets/d/([A-Za-z0-9_-]{20,100})'), substring(btrim(p_url) from '^([A-Za-z0-9_-]{20,100})$'));
    v_id uuid;
begin
    if sid is null then
        raise exception 'Paste the link of a Google Sheet.' using errcode = '22023';
    end if;
    if exists (select 1 from private.sheet_links where sheet_id = sid and tenant_id <> inst) then
        raise exception 'This sheet is connected to another institution.' using errcode = '22023';
    end if;
    if exists (select 1 from private.sheet_links where sheet_id = sid and direction = p_direction) then
        raise exception 'This sheet is on the list already.' using errcode = '22023';
    end if;
    if (select count(*) from private.sheet_links where tenant_id = inst) >= 10 then
        raise exception 'At most 10 sheets.' using errcode = '22023';
    end if;
    insert into private.sheet_links (tenant_id, direction, sheet_id, run_as, todo, columns)
    values (inst, p_direction, sid, auth.uid(), 'open',
        -- numbers and email addresses are off until someone picks them
        case when p_direction = 'out' then '{name,courses,stage,source,assigned_to,created_at}'::text[] else '{}' end)
    returning id into v_id;
    perform private.audit(inst, 'sheet.added', 'sheet', v_id::text, null, jsonb_build_object('direction', p_direction));
    perform private.sheets_kick(true);
    return v_id;
end
$$;

create or replace function public.sheet_save(p_id uuid, p jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sheet_admin((select direction from private.sheet_links where id = p_id));
    k private.sheet_links;
    v_fields text[];
    v_columns text[];
    v_on boolean := coalesce((p ->> 'on')::boolean, false);
    v_tab text := p ->> 'tab';
begin
    select * into k from private.sheet_links where id = p_id and tenant_id = inst for update;
    if k.id is null then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    if k.title is null then
        raise exception 'The sheet has not been opened yet.' using errcode = '22023';
    end if;
    if k.direction = 'in' then
        if v_tab is not null and v_tab is distinct from k.tab then
            if not v_tab = any (k.tabs) then
                raise exception 'Not found.' using errcode = 'P0002';
            end if;
            -- another tab has other columns: read them first
            update private.sheet_links set tab = v_tab, headers = '{}', fields = '{}', is_on = false, skip_old = true, todo = 'open',
                next_at = now(), tries = 0, error = null where id = k.id;
            delete from private.sheet_rows where link_id = k.id;
            perform private.sheets_kick(true);
            return;
        end if;
        select array_agg(x order by n) into v_fields from jsonb_array_elements_text(coalesce(p -> 'fields', to_jsonb(k.fields))) with ordinality e(x, n);
        if cardinality(v_fields) is distinct from cardinality(k.headers) or exists (select 1 from unnest(v_fields) x where x not in
                ('name', 'phone', 'alt_phone', 'email', 'area', 'guardian_name', 'guardian_phone', 'course', 'note', 'skip')) then
            raise exception 'Unknown field.' using errcode = '22023';
        end if;
        if v_on and not 'phone' = any (v_fields) then
            raise exception 'Choose the column with the phone number.' using errcode = '22023';
        end if;
        if (p ->> 'course_id') is not null and not exists (select 1 from public.courses where id = (p ->> 'course_id')::uuid and institution_id = inst)
            or (p ->> 'source_id') is not null and not exists (select 1 from public.lead_sources where id = (p ->> 'source_id')::uuid and institution_id = inst) then
            raise exception 'Not found.' using errcode = 'P0002';
        end if;
        update private.sheet_links set fields = v_fields, course_id = (p ->> 'course_id')::uuid, source_id = (p ->> 'source_id')::uuid,
            -- "also the rows that are there now" can be chosen until the first run
            skip_old = case when last_run_at is null then not coalesce((p ->> 'take_old')::boolean, false) else skip_old end,
            is_on = v_on, next_at = now(), tries = 0, error = null, run_as = auth.uid() where id = k.id;
    else
        select array_agg(c order by array_position(private.sheet_columns(), c)) into v_columns
        from (select distinct c from jsonb_array_elements_text(coalesce(p -> 'columns', '[]')) c where c = any (private.sheet_columns())) x;
        if v_columns is null then
            raise exception 'Choose at least one column.' using errcode = '22023';
        end if;
        if coalesce(p ->> 'every', 'day') not in ('hour', 'day') then
            raise exception 'Unknown value.' using errcode = '22023';
        end if;
        update private.sheet_links set columns = v_columns, every = coalesce(p ->> 'every', 'day'),
            filters = jsonb_strip_nulls(jsonb_build_object('stage_id', (p #>> '{filters,stage_id}')::uuid, 'source_id', (p #>> '{filters,source_id}')::uuid)),
            -- from now on it shows what the person who saved it may see
            is_on = v_on, run_as = auth.uid(), next_at = now(), tries = 0, error = null where id = k.id;
    end if;
    perform private.audit(inst, 'sheet.changed', 'sheet', k.id::text, null, p);
    if v_on then
        perform private.sheets_kick(true);
    end if;
end
$$;

-- "open": look at the sheet again; "run": now; "remove": forget it (the leads and the sheet stay).
create or replace function public.sheet_do(p_id uuid, p_do text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sheet_admin(null);
begin
    if p_do not in ('open', 'run', 'remove') then
        raise exception 'Unknown action.' using errcode = '22023';
    end if;
    if not exists (select 1 from private.sheet_links where id = p_id and tenant_id = inst) then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    if p_do = 'remove' then
        delete from private.sheet_links where id = p_id;
        perform private.audit(inst, 'sheet.removed', 'sheet', p_id::text, null, null);
        return;
    end if;
    update private.sheet_links set todo = p_do, next_at = now(), tries = 0, error = null where id = p_id and (p_do = 'open' or is_on);
    perform private.sheets_kick(true);
end
$$;

-- What a column most likely is, from its header.
create or replace function private.sheet_guess(p_header text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case
        when h = '' or h ~ '(timestamp|টাইমস্ট্যাম্প|^sl\.?$|^serial)' then 'skip'
        when h ~ '(guardian|parent|father|mother|অভিভাবক|বাবা|মা(য়ের|র)? |পিতা|মাতা)' and h ~ '(phone|mobile|contact|number|ফোন|মোবাইল|নম্বর)' then 'guardian_phone'
        when h ~ '(guardian|parent|father|mother|অভিভাবক|বাবা|পিতা|মাতা)' then 'guardian_name'
        when h ~ '(e-?mail|ইমেইল|ই-মেইল)' then 'email'
        when h ~ '(whatsapp|alternat|second|other|হোয়াটস|বিকল্প|অন্য)' and h ~ '(phone|mobile|number|whatsapp|ফোন|মোবাইল|নম্বর|হোয়াটস)' then 'alt_phone'
        when h ~ '(phone|mobile|contact n|contact$|cell|ফোন|মোবাইল|নম্বর|নাম্বার)' then 'phone'
        when h ~ '(course|program|class|group|department|কোর্স|প্রোগ্রাম|ক্লাস|শ্রেণি|বিভাগ)' then 'course'
        when h ~ '(area|address|district|city|এলাকা|ঠিকানা|জেলা)' then 'area'
        when h ~ '(name|নাম)' then 'name'
        else 'note' end
    from (select lower(btrim(coalesce(p_header, ''))) as h) x
$$;

create or replace function public.sheets_claim(p_email text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    out_ jsonb;
begin
    insert into private.sheets_account (email) values (left(p_email, 200))
    on conflict (singleton) do update set email = excluded.email, seen_at = now();
    with c as (
        update private.sheet_links set next_at = now() + interval '15 minutes', tries = tries + 1
        where id in (select d.id from private.sheet_due() d order by d.next_at limit 5)
        returning *)
    select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'direction', c.direction, 'sheet_id', c.sheet_id, 'tab', c.tab,
        'do', case when c.todo = 'open' then 'open' else 'run' end)), '[]') into out_ from c;
    return out_;
end
$$;

create or replace function private.sheet_set_headers(p_id uuid, p_headers jsonb)
returns private.sheet_links
language plpgsql
security definer
set search_path = ''
as $$
declare
    k private.sheet_links;
    h text[] := (select coalesce(array_agg(left(x, 200) order by n), '{}') from jsonb_array_elements_text(coalesce(p_headers, '[]')) with ordinality e(x, n));
begin
    select * into k from private.sheet_links where id = p_id for update;
    if h is distinct from k.headers then
        -- a column that moved keeps its choice
        update private.sheet_links set headers = h, fields = (select coalesce(array_agg(coalesce(
                k.fields[array_position(k.headers, x)], private.sheet_guess(x)) order by n), '{}') from unnest(h) with ordinality e(x, n))
        where id = p_id returning * into k;
    end if;
    return k;
end
$$;

create or replace function public.sheet_opened(p_id uuid, p_title text, p_tabs text[], p_tab text, p_headers jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    update private.sheet_links set title = left(coalesce(nullif(p_title, ''), 'Google Sheet'), 200), tabs = p_tabs, tab = p_tab,
        todo = null, tries = 0, error = null, next_at = now() where id = p_id;
    if found and p_headers is not null then
        perform private.sheet_set_headers(p_id, p_headers);
    end if;
end
$$;

-- Rows below the header. At most 100 new leads a call; the rest waits for the next one ("more").
create or replace function public.sheet_rows_in(p_id uuid, p_headers jsonb, p_rows jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    k private.sheet_links;
    r jsonb;
    i integer;
    cell text;
    f text;
    v jsonb;
    note text;
    v_course uuid;
    v_hash text;
    n_new integer := 0;
    n_again integer := 0;
    n_waiting integer := 0;
    x record;
begin
    k := private.sheet_set_headers(p_id, p_headers);
    if k.id is null or not k.is_on or k.direction <> 'in' then
        return jsonb_build_object('stop', true);
    end if;
    if not 'phone' = any (k.fields) then
        raise exception 'The column with the phone number is gone.' using errcode = '22023';
    end if;
    for r in select e from jsonb_array_elements(p_rows) with ordinality z(e, n) order by n loop
        v := '{}';
        note := '';
        v_course := null;
        for i in 1 .. cardinality(k.fields) loop
            cell := left(btrim(coalesce(r ->> (i - 1), '')), 500);
            f := k.fields[i];
            continue when cell = '' or f = 'skip';
            if f = 'course' then
                v_course := (select id from public.courses where institution_id = k.tenant_id and is_active and lower(name) = lower(cell) limit 1);
            end if;
            if f = 'note' or v ? f or f = 'course' and v_course is null then
                note := note || k.headers[i] || ': ' || cell || E'\n';
            elsif f <> 'course' then
                v := v || jsonb_build_object(f, cell);
            end if;
        end loop;
        -- a sheet often drops the first zero of a number
        if v ->> 'phone' ~ '^1[3-9][0-9]{8}$' then
            v := v || jsonb_build_object('phone', '0' || (v ->> 'phone'));
        end if;
        if v ->> 'phone' is null then
            -- someone may still be writing this row
            n_waiting := n_waiting + (v <> '{}' or note <> '')::int;
            continue;
        end if;
        v_hash := private.sha256_hex(coalesce(r ->> 0, '') || '|' || (v ->> 'phone'));
        continue when exists (select 1 from private.sheet_rows where link_id = k.id and hash = v_hash);
        if not k.skip_old then
            if n_new + n_again >= 100 then
                return jsonb_build_object('new', n_new, 'again', n_again, 'waiting', n_waiting, 'more', true);
            end if;
            select * into x from private.outside_lead_save(k.tenant_id, v, note,
                coalesce(k.source_id, (select id from public.lead_sources where institution_id = k.tenant_id and key = 'website')), null, null,
                coalesce(v_course, k.course_id), 'Google Sheets · ' || k.title, null);
            update public.lead_activity set details = details || jsonb_build_object('link', k.id)
            where id = (select a.id from public.lead_activity a where a.lead_id = x.lead_id and a.action = 'api' order by a.created_at desc, a.id desc limit 1);
            if x.again then
                n_again := n_again + 1;
            else
                n_new := n_new + 1;
            end if;
        end if;
        insert into private.sheet_rows (link_id, hash, tenant_id) values (k.id, v_hash, k.tenant_id);
    end loop;
    return jsonb_build_object('new', n_new, 'again', n_again, 'waiting', n_waiting, 'more', false);
end
$$;

-- Up to 1,000 rows to write, with the header first when p_offset = 0, as the person who saved the link may see them.
create or replace function public.sheet_rows_out(p_id uuid, p_offset integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    k private.sheet_links;
    sid uuid := gen_random_uuid();
    old text := current_setting('request.jwt.claims', true);
    v_rows jsonb;
begin
    select * into k from private.sheet_links where id = p_id and is_on and direction = 'out';
    if k.id is null then
        return null;
    end if;
    if not exists (select 1 from public.memberships where institution_id = k.tenant_id and user_id = k.run_as and status = 'active') then
        raise exception 'The person who set this up is no longer a member. Save it again.' using errcode = '42501';
    end if;
    insert into public.session_context (session_id, user_id, institution_id) values (sid, k.run_as, k.tenant_id);
    perform set_config('request.jwt.claims', jsonb_build_object('sub', k.run_as, 'session_id', sid, 'role', 'authenticated')::text, true);
    v_rows := public.export_leads(k.filters, p_offset, 1000);
    perform set_config('request.jwt.claims', coalesce(old, ''), true);
    delete from public.session_context where session_id = sid;
    return coalesce((select jsonb_agg((select jsonb_agg(coalesce(r ->> (array_position(private.sheet_columns(), c) - 1), '') order by n)
            from unnest(k.columns) with ordinality u(c, n)) order by o)
        from jsonb_array_elements(v_rows) with ordinality e(r, o)), '[]');
end
$$;

create or replace function public.sheet_columns_of(p_id uuid)
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
    select columns from private.sheet_links where id = p_id
$$;

create or replace function public.sheet_done(p_id uuid, p_count integer, p_waiting integer default 0, p_more boolean default false,
    p_error text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    k private.sheet_links;
    who uuid;
begin
    select * into k from private.sheet_links where id = p_id for update;
    if k.id is null then
        return;
    end if;
    if p_error is not null then
        update private.sheet_links set error = left(p_error, 300),
            next_at = now() + case when tries < 3 then interval '10 minutes' else interval '1 hour' end,
            todo = case when todo = 'open' and tries >= 3 then null else todo end where id = k.id;
        if k.is_on and k.tries = 5 then
            for who in
                select m.user_id from public.memberships m join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
                where m.institution_id = k.tenant_id and m.status = 'active' and r.acts_as = 'admin'
            loop
                perform private.notify_i18n(k.tenant_id, who, 'webhook_failing',
                    jsonb_build_object(
                        'en', jsonb_build_object('title', '⚠ Google Sheet does not work: ' || left(k.title, 60), 'body', left(p_error, 300)),
                        'bn', jsonb_build_object('title', '⚠ গুগল শিট কাজ করছে না: ' || left(k.title, 60), 'body', left(p_error, 300))),
                    jsonb_build_object('route', '/sheets'), 'sheet-broken:' || k.id || ':' || current_date, true);
            end loop;
        end if;
        return;
    end if;
    update private.sheet_links set todo = null, tries = 0, error = null, last_run_at = now(), last_count = p_count, waiting = coalesce(p_waiting, 0),
        -- the rows that were there on the first day are known now
        skip_old = false,
        next_at = case when p_more then now() when direction = 'in' then now() + interval '10 minutes'
            when every = 'hour' then now() + interval '1 hour' else now() + interval '1 day' end
    where id = k.id;
    if k.direction = 'out' then
        insert into public.export_logs (institution_id, user_id, row_count, columns, filters, device)
        values (k.tenant_id, k.run_as, greatest(coalesce(p_count, 0), 0), k.columns, k.filters, 'Google Sheets');
    end if;
end
$$;

revoke execute on function private.sheet_columns(), private.sheet_due(), private.sheets_kick(boolean), private.sheet_admin(text),
    private.sheet_guess(text), private.sheet_set_headers(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.sheets_get(), public.sheet_add(text, text), public.sheet_save(uuid, jsonb), public.sheet_do(uuid, text) from public, anon;
grant execute on function public.sheets_get(), public.sheet_add(text, text), public.sheet_save(uuid, jsonb), public.sheet_do(uuid, text) to authenticated;
revoke execute on function public.sheets_claim(text), public.sheet_opened(uuid, text, text[], text, jsonb), public.sheet_rows_in(uuid, jsonb, jsonb),
    public.sheet_rows_out(uuid, integer), public.sheet_columns_of(uuid), public.sheet_done(uuid, integer, integer, boolean, text)
    from public, anon, authenticated;
grant execute on function public.sheets_claim(text), public.sheet_opened(uuid, text, text[], text, jsonb), public.sheet_rows_in(uuid, jsonb, jsonb),
    public.sheet_rows_out(uuid, integer), public.sheet_columns_of(uuid), public.sheet_done(uuid, integer, integer, boolean, text)
    to service_role;
