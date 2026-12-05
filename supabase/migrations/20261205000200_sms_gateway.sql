-- 5-B: SMS through the institution's own SMS company (§5.2 8.1–8.3, §5.5): settings, providers with a key kept
-- on the server, sender IDs, batches and messages, the per-minute queue sent with pg_net, a test SMS and the
-- balance. D180–D183.

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('sms',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"},
        "send": {"type": "object", "additionalProperties": false, "properties": {
            "all": {"type": "boolean"},
            "roles": {"type": "array", "items": {"type": "string"}, "maxItems": 50},
            "user_ids": {"type": "array", "items": {"type": "string"}, "maxItems": 500}}},
        "per_minute": {"type": "integer", "minimum": 1, "maximum": 500},
        "max_per_send": {"type": "integer", "minimum": 1, "maximum": 20000},
        "low_balance": {"type": "integer", "minimum": 0, "maximum": 1000000}}}',
     '{"enabled": false, "send": {"all": false, "roles": ["admin"], "user_ids": []}, "per_minute": 60, "max_per_send": 5000, "low_balance": 500}',
     'SMS Center (§5.2): on/off, who may send, speed and the low-balance warning.', 'settings.manage');

-- ---------------------------------------------------------------------------
-- Providers and sender IDs (server only; the app reads them through RPCs)
-- ---------------------------------------------------------------------------

create table public.sms_providers (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 60),
    send_url text not null check (send_url ~ '^https?://' and length(send_url) <= 1000),
    method text not null default 'GET' check (method in ('GET', 'POST')),
    balance_url text check (balance_url ~ '^https?://' and length(balance_url) <= 1000),
    number_format text not null default '880' check (number_format in ('0', '880', '+880')),
    success_match text check (length(success_match) <= 200),
    is_active boolean not null default false,
    key_hint text check (length(key_hint) <= 20),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);
create unique index sms_providers_one_active on public.sms_providers (institution_id) where is_active;
create index sms_providers_inst_idx on public.sms_providers (institution_id);
alter table public.sms_providers enable row level security;
revoke all on public.sms_providers from anon, authenticated;

-- The API key never leaves the server: a private table, no API access at all (the provider row carries the institution).
-- lint: platform-table sms_provider_keys
create table private.sms_provider_keys (
    provider_id uuid primary key references public.sms_providers (id) on delete cascade,
    api_key text not null check (length(api_key) between 1 and 500)
);
alter table private.sms_provider_keys enable row level security;
revoke all on private.sms_provider_keys from public, anon, authenticated;

create table public.sms_senders (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    provider_id uuid not null references public.sms_providers (id) on delete cascade,
    sender_id text not null check (length(btrim(sender_id)) between 1 and 20),
    kind text not null default 'masking' check (kind in ('masking', 'non_masking')),
    label text check (length(label) <= 60),
    is_active boolean not null default true,
    is_default boolean not null default false,
    created_at timestamptz not null default now()
);
create unique index sms_senders_key on public.sms_senders (institution_id, provider_id, lower(sender_id));
create unique index sms_senders_one_default on public.sms_senders (institution_id, provider_id, kind) where is_default;
create index sms_senders_provider_idx on public.sms_senders (provider_id);
alter table public.sms_senders enable row level security;
revoke all on public.sms_senders from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Batches and messages (server only)
-- ---------------------------------------------------------------------------

create table public.sms_batches (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    audience text not null check (audience in ('leads', 'test')),
    group_key text check (group_key in ('active', 'not_now', 'admitted')),
    name text check (length(name) <= 80),
    filter_label text check (length(filter_label) <= 200),
    message text not null check (length(message) between 1 and 1000),
    sender_ref uuid references public.sms_senders (id) on delete set null,
    sender_text text not null,
    sender_kind text not null,
    provider_id uuid references public.sms_providers (id) on delete set null,
    total integer not null default 0,
    status text not null default 'sending' check (status in ('sending', 'done', 'cancelled')),
    scheduled_at timestamptz,
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    done_at timestamptz
);
create index sms_batches_inst_idx on public.sms_batches (institution_id, created_at desc);
alter table public.sms_batches enable row level security;
revoke all on public.sms_batches from anon, authenticated;

create table public.sms_messages (
    id bigint generated always as identity primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    batch_id uuid not null references public.sms_batches (id) on delete cascade,
    lead_id uuid references public.leads (id) on delete set null,
    name text check (length(name) <= 120),
    phone text not null check (phone ~ '^01[3-9][0-9]{8}$'),
    body text not null check (length(body) between 1 and 1600),
    parts integer not null default 1,
    status text not null default 'queued' check (status in ('queued', 'sending', 'sent', 'failed', 'cancelled')),
    request_id bigint,
    http_status integer,
    response text check (length(response) <= 1000),
    error text check (length(error) <= 300),
    tries integer not null default 0,
    created_at timestamptz not null default now(),
    sent_at timestamptz,
    done_at timestamptz
);
create index sms_messages_batch_idx on public.sms_messages (batch_id, status);
create index sms_messages_open_idx on public.sms_messages (institution_id, status) where status in ('queued', 'sending');
create index sms_messages_lead_idx on public.sms_messages (lead_id) where lead_id is not null;
alter table public.sms_messages enable row level security;
revoke all on public.sms_messages from anon, authenticated;

create table public.sms_balance_cache (
    institution_id uuid primary key references public.institutions (id) on delete cascade,
    request_id bigint,
    asked_at timestamptz,
    raw text check (length(raw) <= 1000),
    balance numeric,
    read_at timestamptz,
    warned_on date
);
alter table public.sms_balance_cache enable row level security;
revoke all on public.sms_balance_cache from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Web requests through pg_net, in one place (tests put a stand-in here)
-- ---------------------------------------------------------------------------

create or replace function private.web_ready()
returns boolean
language sql
stable
set search_path = ''
as $$
    select to_regprocedure('net.http_get(text,jsonb,jsonb,integer)') is not null
$$;

-- Starts a request; null when this server can't make web requests.
create or replace function private.web_request(p_method text, p_url text, p_timeout_ms integer)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
    rid bigint;
begin
    if not private.web_ready() then
        return null;
    end if;
    if p_method = 'POST' then
        execute 'select net.http_post(url := $1, body := ''{}''::jsonb, timeout_milliseconds := $2)' into rid using p_url, p_timeout_ms;
    else
        execute 'select net.http_get(url := $1, timeout_milliseconds := $2)' into rid using p_url, p_timeout_ms;
    end if;
    return rid;
end
$$;

-- The answer to a request, once it has come.
create or replace function private.web_answer(p_id bigint)
returns table (status_code integer, content text, error_msg text, timed_out boolean)
language plpgsql
security definer
set search_path = ''
as $$
begin
    if to_regclass('net._http_response') is null then
        return;
    end if;
    return query execute 'select status_code, content, error_msg, timed_out from net._http_response where id = $1' using p_id;
end
$$;

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

-- SMS parts (§5.2 8.3): Unicode (anything outside 0x01–0x7E) 70 / 67; GSM 160 / 153 with ^{}\[]~| counted twice.
create or replace function public.sms_parts(p_text text)
returns integer
language sql
immutable
set search_path = ''
as $$
    with t as (select coalesce(p_text, '') as s)
    select case
        when s = '' then 0
        when s ~ '[^\x01-\x7E]' then case when char_length(s) <= 70 then 1 else ceil(char_length(s) / 67.0)::int end
        else (select case when n <= 160 then 1 else ceil(n / 153.0)::int end
              from (select char_length(s) + char_length(regexp_replace(s, '[^\^{}\\\[\]~|]', '', 'g')) as n) z)
    end
    from t
$$;

create or replace function private.url_encode(p text)
returns text
language sql
immutable
set search_path = ''
as $$
    select coalesce(string_agg(case
            when b between 48 and 57 or b between 65 and 90 or b between 97 and 122 or b in (45, 46, 95, 126) then chr(b)
            else '%' || upper(lpad(to_hex(b), 2, '0')) end, '' order by i), '')
    from (select convert_to(coalesce(p, ''), 'UTF8') as bs) x,
         lateral generate_series(0, length(x.bs) - 1) i,
         lateral (select get_byte(x.bs, i) as b) y
$$;

create or replace function private.sms_number(p_phone text, p_format text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case p_format when '0' then p_phone when '+880' then '+88' || p_phone else '88' || p_phone end
$$;

create or replace function private.sms_cfg(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(private.setting(p_institution_id, 'sms'), '{}')
$$;

create or replace function private.sms_ready(p_institution_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
    select p.id from public.sms_providers p join private.sms_provider_keys k on k.provider_id = p.id
    where p.institution_id = p_institution_id and p.is_active
$$;

-- Whether the caller may send SMS (§5.2 8.1).
create or replace function public.sms_can_send()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    with c as (select private.sms_cfg(public.current_institution_id()) as v)
    select coalesce(public.is_active_member()
        and private.module_enabled(public.current_institution_id(), 'sms')
        and (select coalesce((v ->> 'enabled')::boolean, false) from c)
        and private.sms_ready(public.current_institution_id()) is not null
        and (public.has_permission('settings.manage')
             or (select coalesce((v -> 'send' ->> 'all')::boolean, false) from c)
             or (select coalesce(v -> 'send' -> 'roles', '["admin"]') ? public.current_role_key() from c)
             or (select coalesce(v -> 'send' -> 'user_ids', '[]') ? auth.uid()::text from c)), false)
$$;

create or replace function private.sms_admin()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() or not public.has_permission('settings.manage') then
        raise exception 'Only admins can change SMS settings.' using errcode = '42501';
    end if;
    return inst;
end
$$;

-- ---------------------------------------------------------------------------
-- Admin: providers and senders
-- ---------------------------------------------------------------------------

create or replace function public.sms_admin_get()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sms_admin();
begin
    return jsonb_build_object(
        'settings', private.sms_cfg(inst),
        'module_on', private.module_enabled(inst, 'sms'),
        'pg_net', private.web_ready(),
        'providers', coalesce((
            select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'send_url', p.send_url, 'method', p.method,
                    'balance_url', p.balance_url, 'number_format', p.number_format, 'success_match', p.success_match,
                    'is_active', p.is_active, 'key_set', exists (select 1 from private.sms_provider_keys k where k.provider_id = p.id),
                    'key_hint', p.key_hint,
                    'senders', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'sender_id', s.sender_id, 'kind', s.kind,
                            'label', s.label, 'is_active', s.is_active, 'is_default', s.is_default) order by s.kind, s.sender_id)
                        from public.sms_senders s where s.provider_id = p.id), '[]')) order by p.is_active desc, p.name)
            from public.sms_providers p where p.institution_id = inst), '[]'));
end
$$;

create or replace function public.sms_provider_save(p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sms_admin();
    v_name text := btrim(coalesce(p ->> 'name', ''));
    v_url text := btrim(coalesce(p ->> 'send_url', ''));
    v_balance text := nullif(btrim(coalesce(p ->> 'balance_url', '')), '');
    v_match text := nullif(btrim(coalesce(p ->> 'success_match', '')), '');
    v_key text := nullif(btrim(coalesce(p ->> 'api_key', '')), '');
    v_active boolean := coalesce((p ->> 'is_active')::boolean, false);
    rid uuid;
begin
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    if v_name = '' then
        raise exception 'Give the SMS company a name.' using errcode = '22023';
    end if;
    if v_url !~ '^https?://' or position('{number}' in v_url) = 0 or position('{message}' in v_url) = 0 then
        raise exception 'The send address must start with http:// or https:// and contain {number} and {message}.' using errcode = '22023';
    end if;
    if v_balance is not null and v_balance !~ '^https?://' then
        raise exception 'The balance address must start with http:// or https://.' using errcode = '22023';
    end if;
    if v_match is not null then
        begin
            perform '' ~ v_match;
        exception when others then
            raise exception 'The "sent" pattern is not a valid regular expression.' using errcode = '22023';
        end;
    end if;
    if v_active then
        update public.sms_providers set is_active = false, updated_at = now()
        where institution_id = inst and is_active and id is distinct from p_id;
    end if;
    if p_id is null then
        insert into public.sms_providers (institution_id, name, send_url, method, balance_url, number_format, success_match, is_active)
        values (inst, v_name, v_url, coalesce(p ->> 'method', 'GET'), v_balance, coalesce(p ->> 'number_format', '880'), v_match, v_active)
        returning id into rid;
    else
        update public.sms_providers set name = v_name, send_url = v_url, method = coalesce(p ->> 'method', method), balance_url = v_balance,
            number_format = coalesce(p ->> 'number_format', number_format), success_match = v_match, is_active = v_active, updated_at = now()
        where id = p_id and institution_id = inst
        returning id into rid;
        if rid is null then
            raise exception 'SMS company not found.' using errcode = 'P0002';
        end if;
    end if;
    -- an empty key keeps the stored one
    if v_key is not null then
        insert into private.sms_provider_keys (provider_id, api_key) values (rid, v_key)
        on conflict (provider_id) do update set api_key = excluded.api_key;
        update public.sms_providers set key_hint = left(v_key, 3) || '…' || right(v_key, 4) where id = rid;
    end if;
    perform private.audit(inst, 'sms.provider_saved', 'sms_providers', rid::text, null, jsonb_build_object('name', v_name, 'active', v_active,
        'key_changed', v_key is not null));
    return rid;
end
$$;

create or replace function public.sms_provider_remove_key(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sms_admin();
begin
    delete from private.sms_provider_keys k using public.sms_providers p
    where k.provider_id = p.id and p.id = p_id and p.institution_id = inst;
    update public.sms_providers set key_hint = null, updated_at = now() where id = p_id and institution_id = inst;
    perform private.audit(inst, 'sms.provider_key_removed', 'sms_providers', p_id::text, null, null);
end
$$;

create or replace function public.sms_provider_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sms_admin();
begin
    delete from public.sms_providers where id = p_id and institution_id = inst;
    if not found then
        raise exception 'SMS company not found.' using errcode = 'P0002';
    end if;
    perform private.audit(inst, 'sms.provider_deleted', 'sms_providers', p_id::text, null, null);
end
$$;

create or replace function public.sms_sender_save(p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sms_admin();
    v_provider uuid := (p ->> 'provider_id')::uuid;
    v_sender text := btrim(coalesce(p ->> 'sender_id', ''));
    v_kind text := coalesce(p ->> 'kind', 'masking');
    v_default boolean := coalesce((p ->> 'is_default')::boolean, false);
    rid uuid;
begin
    if not exists (select 1 from public.sms_providers where id = v_provider and institution_id = inst) then
        raise exception 'SMS company not found.' using errcode = 'P0002';
    end if;
    if v_kind = 'masking' and v_sender !~ '^[A-Za-z0-9 .&-]{1,11}$' then
        raise exception 'A masking sender ID is a name of up to 11 letters.' using errcode = '22023';
    end if;
    if v_kind = 'non_masking' and v_sender !~ '^\+?[0-9]{5,15}$' then
        raise exception 'A non-masking sender ID is a number.' using errcode = '22023';
    end if;
    if v_default then
        update public.sms_senders set is_default = false
        where institution_id = inst and provider_id = v_provider and kind = v_kind and is_default and id is distinct from p_id;
    end if;
    if p_id is null then
        insert into public.sms_senders (institution_id, provider_id, sender_id, kind, label, is_active, is_default)
        values (inst, v_provider, v_sender, v_kind, nullif(btrim(p ->> 'label'), ''), coalesce((p ->> 'is_active')::boolean, true), v_default)
        returning id into rid;
    else
        update public.sms_senders set sender_id = v_sender, kind = v_kind, label = nullif(btrim(p ->> 'label'), ''),
            is_active = coalesce((p ->> 'is_active')::boolean, true), is_default = v_default
        where id = p_id and institution_id = inst and provider_id = v_provider
        returning id into rid;
        if rid is null then
            raise exception 'Sender ID not found.' using errcode = 'P0002';
        end if;
    end if;
    return rid;
end
$$;

create or replace function public.sms_sender_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sms_admin();
begin
    delete from public.sms_senders where id = p_id and institution_id = inst;
end
$$;

-- The senders the caller may send from: active, of the provider in use; the default masking one first.
create or replace function public.sms_senders_list()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'sender_id', s.sender_id, 'kind', s.kind, 'label', s.label,
            'is_default', s.is_default) order by s.is_default desc, s.kind = 'masking' desc, s.sender_id), '[]')
    from public.sms_senders s
    where public.sms_can_send() and s.institution_id = public.current_institution_id() and s.is_active
      and s.provider_id = private.sms_ready(public.current_institution_id())
$$;

-- ---------------------------------------------------------------------------
-- The queue (§5.2 8.3)
-- ---------------------------------------------------------------------------

-- What went wrong, in words, from the SMS company's answer.
create or replace function private.sms_problem(p_status integer, p_body text, p_error text, p_timed_out boolean, p_match text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case
        when p_error is not null and p_error <> '' then left(p_error, 300)
        when coalesce(p_timed_out, false) then 'No answer from the SMS company (timed out).'
        when p_status = 404 then 'The SMS company says this address was not found. Check the send address.'
        when p_status in (401, 403) then 'The SMS company did not accept the API key (or this server''s IP). Check the key.'
        when p_status >= 500 then 'The SMS company had a problem. Try again later.'
        when coalesce(p_body, '') ~* '^\s*<(!doctype|html)' then 'The SMS company sent a web page, not an API answer. Check the send address.'
        when p_status is null or p_status < 200 or p_status >= 300 then left('HTTP ' || coalesce(p_status::text, '?') || ': ' || coalesce(p_body, ''), 300)
        when p_match is not null and coalesce(p_body, '') !~ p_match then left('The SMS company''s answer does not say sent: ' || coalesce(p_body, ''), 300)
    end
$$;

-- Read the answers of messages being sent; anything sending for more than 15 minutes has failed.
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

-- Send one queued message to the SMS company in use (URL values encoded, the number in the company's format).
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
begin
    select s.id, s.institution_id, s.phone, s.body, b.sender_text into m
    from public.sms_messages s join public.sms_batches b on b.id = s.batch_id
    where s.id = p_message and s.status = 'queued';
    if m.id is null then
        return;
    end if;
    select p.* into prov from public.sms_providers p where p.id = private.sms_ready(m.institution_id);
    if prov.id is null then
        return;
    end if;
    select api_key into v_key from private.sms_provider_keys where provider_id = prov.id;
    url := replace(replace(replace(replace(prov.send_url,
        '{api_key}', private.url_encode(v_key)),
        '{sender_id}', private.url_encode(m.sender_text)),
        '{number}', private.url_encode(private.sms_number(m.phone, prov.number_format))),
        '{message}', private.url_encode(m.body));
    rid := private.web_request(prov.method, url, 20000);
    if rid is null then
        update public.sms_messages set status = 'failed', tries = tries + 1, done_at = now(),
            error = 'This server can''t make web requests (pg_net is off).'
        where id = m.id;
        return;
    end if;
    update public.sms_messages set status = 'sending', request_id = rid, tries = tries + 1, done_at = now() where id = m.id;
end
$$;

-- Send up to per_minute queued messages of one institution, while SMS is on.
create or replace function private.sms_send_some(p_institution_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    cfg jsonb := private.sms_cfg(p_institution_id);
    mid bigint;
    n integer := 0;
begin
    if not coalesce((cfg ->> 'enabled')::boolean, false) or private.sms_ready(p_institution_id) is null then
        return 0;
    end if;
    for mid in
        select s.id from public.sms_messages s join public.sms_batches b on b.id = s.batch_id
        where s.institution_id = p_institution_id and s.status = 'queued' and b.status = 'sending'
          and (b.scheduled_at is null or b.scheduled_at <= now())
        order by s.id
        limit coalesce((cfg ->> 'per_minute')::int, 60)
        for update of s skip locked
    loop
        perform private.sms_dispatch(mid);
        n := n + 1;
    end loop;
    return n;
end
$$;

create or replace function private.sms_close_batches()
returns void
language sql
security definer
set search_path = ''
as $$
    update public.sms_batches b set status = 'done', done_at = now()
    where b.status = 'sending'
      and not exists (select 1 from public.sms_messages s where s.batch_id = b.id and s.status in ('queued', 'sending'))
$$;

-- Every minute (cron sms-tick). Returns at once when nothing is open.
create or replace function private.sms_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    i uuid;
    n integer := 0;
begin
    if not exists (select 1 from public.sms_messages where status in ('queued', 'sending')) then
        return 0;
    end if;
    perform private.sms_read_answers();
    for i in select distinct institution_id from public.sms_messages where status = 'queued' loop
        n := n + private.sms_send_some(i);
    end loop;
    perform private.sms_close_batches();
    return n;
end
$$;

-- The screens call this while waiting, instead of waiting for the minute.
create or replace function public.sms_check_now()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    perform private.sms_read_answers();
    perform private.sms_close_batches();
end
$$;

-- Lead timeline when an SMS to a lead is sent (§5.2 8.3).
create or replace function private.sms_messages_on_sent()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.status = 'sent' and old.status is distinct from 'sent' and new.lead_id is not null then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        select new.institution_id, new.lead_id, b.created_by, 'sms_sent',
            jsonb_build_object('body', left(new.body, 500), 'sender', b.sender_text, 'batch_id', b.id, 'name', b.name)
        from public.sms_batches b where b.id = new.batch_id;
    end if;
    return new;
end
$$;
create trigger sms_messages_on_sent after update of status on public.sms_messages
    for each row execute function private.sms_messages_on_sent();

-- A test SMS to one number (§5.2 8.1), sent at once.
create or replace function public.sms_send_test(p_phone text, p_message text, p_sender uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sms_admin();
    prov uuid := private.sms_ready(inst);
    s public.sms_senders;
    v_phone text := public.bd_mobile(p_phone);
    bid uuid;
    mid bigint;
begin
    if prov is null then
        raise exception 'Choose an SMS company in use and save its API key first.' using errcode = '22023';
    end if;
    select * into s from public.sms_senders where id = p_sender and institution_id = inst and provider_id = prov and is_active;
    if s.id is null then
        raise exception 'Choose an active sender ID of the SMS company in use.' using errcode = '22023';
    end if;
    if v_phone is null then
        raise exception 'Type a Bangladesh mobile number (01…).' using errcode = '22023';
    end if;
    if length(coalesce(btrim(p_message), '')) not between 1 and 1000 then
        raise exception 'Write a message of up to 1000 letters.' using errcode = '22023';
    end if;
    insert into public.sms_batches (institution_id, audience, name, message, sender_ref, sender_text, sender_kind, provider_id, total, created_by)
    values (inst, 'test', 'Test', btrim(p_message), s.id, s.sender_id, s.kind, prov, 1, auth.uid())
    returning id into bid;
    insert into public.sms_messages (institution_id, batch_id, phone, body, parts)
    values (inst, bid, v_phone, btrim(p_message), public.sms_parts(btrim(p_message)))
    returning id into mid;
    -- a test goes even while SMS is switched off for everyone
    perform private.sms_dispatch(mid);
    return jsonb_build_object('batch_id', bid, 'message_id', mid);
end
$$;

-- The state of one test message (the test screen polls this).
create or replace function public.sms_test_result(p_message bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sms_admin();
    r public.sms_messages;
begin
    perform private.sms_read_answers();
    select * into r from public.sms_messages where id = p_message and institution_id = inst;
    if r.id is null then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object('status', r.status, 'http_status', r.http_status, 'response', r.response, 'error', r.error);
end
$$;

-- ---------------------------------------------------------------------------
-- Balance (§5.2 8.5, mockup review 2)
-- ---------------------------------------------------------------------------

-- Ask the SMS company for the balance; two askers within 10 s share one request unless forced.
create or replace function public.sms_balance_ask(p_force boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    prov public.sms_providers;
    v_key text;
    c public.sms_balance_cache;
    rid bigint;
begin
    if not (public.sms_can_send() or public.has_permission('settings.manage')) then
        raise exception 'You can''t send SMS. (Settings → SMS)' using errcode = '42501';
    end if;
    select p.* into prov from public.sms_providers p where p.id = private.sms_ready(inst);
    if prov.id is null or prov.balance_url is null then
        return jsonb_build_object('available', false, 'provider', prov.name);
    end if;
    select * into c from public.sms_balance_cache where institution_id = inst;
    if not coalesce(p_force, false) and c.asked_at > now() - interval '10 seconds' then
        return public.sms_balance_get();
    end if;
    select api_key into v_key from private.sms_provider_keys where provider_id = prov.id;
    rid := private.web_request('GET', replace(prov.balance_url, '{api_key}', private.url_encode(v_key)), 15000);
    insert into public.sms_balance_cache (institution_id, request_id, asked_at) values (inst, rid, now())
    on conflict (institution_id) do update set request_id = excluded.request_id, asked_at = excluded.asked_at;
    return public.sms_balance_get();
end
$$;

-- The last known balance; reads a waiting answer. Only the number is taken (JSON "balance", else the first number).
create or replace function public.sms_balance_get()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    c public.sms_balance_cache;
    r record;
    num numeric;
    low integer := coalesce((private.sms_cfg(public.current_institution_id()) ->> 'low_balance')::int, 500);
    prov public.sms_providers;
begin
    if not (public.sms_can_send() or public.has_permission('settings.manage')) then
        raise exception 'You can''t send SMS. (Settings → SMS)' using errcode = '42501';
    end if;
    select p.* into prov from public.sms_providers p where p.id = private.sms_ready(inst);
    if prov.id is null or prov.balance_url is null then
        return jsonb_build_object('available', false, 'provider', prov.name);
    end if;
    select * into c from public.sms_balance_cache where institution_id = inst;
    if c.request_id is not null and (c.read_at is null or c.read_at < c.asked_at) then
        select * into r from private.web_answer(c.request_id) a;
        if found then
            begin
                num := coalesce((select (e.value #>> '{}')::numeric from jsonb_each(r.content::jsonb) e where lower(e.key) = 'balance'), null);
            exception when others then
                num := null;
            end;
            if num is null then
                num := (regexp_match(coalesce(r.content, ''), '([0-9]+(\.[0-9]+)?)'))[1]::numeric;
            end if;
            update public.sms_balance_cache set raw = left(r.content, 1000), balance = num, read_at = now()
            where institution_id = inst
            returning * into c;
        end if;
    end if;
    return jsonb_build_object('available', true, 'provider', prov.name, 'balance', c.balance, 'raw', c.raw, 'read_at', c.read_at,
        'waiting', c.request_id is not null and (c.read_at is null or c.read_at < c.asked_at), 'low', low,
        'is_low', c.balance is not null and c.balance < low);
end
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('sms-tick', '* * * * *', 'select private.sms_tick()');
    end if;
end
$$;

revoke all on function private.url_encode(text), private.sms_number(text, text), private.sms_cfg(uuid), private.sms_ready(uuid),
    private.sms_admin(), private.sms_problem(integer, text, text, boolean, text), private.sms_read_answers(),
    private.sms_send_some(uuid), private.sms_dispatch(bigint), private.sms_close_batches(), private.sms_tick(),
    private.sms_messages_on_sent() from public, anon, authenticated;
revoke all on function public.sms_parts(text), public.sms_can_send(), public.sms_admin_get(), public.sms_provider_save(uuid, jsonb),
    public.sms_provider_remove_key(uuid), public.sms_provider_delete(uuid), public.sms_sender_save(uuid, jsonb),
    public.sms_sender_delete(uuid), public.sms_senders_list(), public.sms_check_now(), public.sms_send_test(text, text, uuid),
    public.sms_test_result(bigint), public.sms_balance_ask(boolean), public.sms_balance_get() from public, anon;
grant execute on function public.sms_parts(text), public.sms_can_send(), public.sms_admin_get(), public.sms_provider_save(uuid, jsonb),
    public.sms_provider_remove_key(uuid), public.sms_provider_delete(uuid), public.sms_sender_save(uuid, jsonb),
    public.sms_sender_delete(uuid), public.sms_senders_list(), public.sms_check_now(), public.sms_send_test(text, text, uuid),
    public.sms_test_result(bigint), public.sms_balance_ask(boolean), public.sms_balance_get() to authenticated;
