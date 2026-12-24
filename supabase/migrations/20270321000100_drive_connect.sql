-- D371: each institution connects its own Google Drive (§2.45, §9.8). Only the scope drive.file is asked for: the platform sees
-- the folder and files it made itself and nothing else in the account. Off until the platform's Google keys are set.
-- Connecting works like Facebook leads (D325): the browser shows a six-digit code at the end, typed by the person who started.

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('files',
     '{"type": "object", "additionalProperties": false, "properties": {
        "on": {"type": "boolean"},
        "who": {"type": "object", "additionalProperties": false, "properties": {
            "mode": {"enum": ["all", "roles", "users"]},
            "roles": {"type": "array", "maxItems": 50, "items": {"type": "string", "maxLength": 60}},
            "user_ids": {"type": "array", "maxItems": 500, "items": {"type": "string", "maxLength": 36}}}}}}',
     '{"on": true, "who": {"mode": "roles", "roles": [], "user_ids": []}}',
     'Files on leads, kept in the institution''s own Google Drive: on or off, and who sees files that others added (§2.45).',
     'settings.manage');

insert into public.notification_kinds (key, group_key, switchable, sort, title_en, title_bn) values
    ('drive_disconnected', 'system', false, 251, 'Google Drive disconnected', 'গুগল ড্রাইভ বিচ্ছিন্ন');

-- lint: platform-table drive_connect
create table private.drive_connect (
    tenant_id uuid primary key references public.institutions (id) on delete cascade,
    state_hash text not null unique,
    started_by uuid not null references auth.users (id) on delete cascade,
    code_hash text,
    tries integer not null default 0,
    google jsonb,
    opened boolean not null default false,
    expires_at timestamptz not null default now() + interval '15 minutes'
);

-- One Drive per institution. The token stays here; no screen ever gets it.
-- lint: platform-table drives
create table private.drives (
    tenant_id uuid primary key references public.institutions (id) on delete cascade,
    -- Google's own number of the account: the address can change, this does not
    account text not null check (length(account) between 1 and 100),
    email text not null check (length(email) <= 320),
    token text not null,
    folder_id text,
    connected_by uuid references auth.users (id) on delete set null,
    connected_at timestamptz not null default now(),
    state text not null default 'working' check (state in ('working', 'ready', 'broken', 'full', 'removing')),
    checked_at timestamptz,
    error text,
    tries integer not null default 0,
    next_at timestamptz not null default now(),
    -- one worker at a time for one Drive, so the same folder is never made twice
    busy_until timestamptz
);
alter table private.drive_connect enable row level security;
alter table private.drives enable row level security;
revoke all on private.drive_connect, private.drives from public, anon, authenticated;

create or replace function private.drive_kick(p_force boolean default false)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    url text;
    secret text;
begin
    if not p_force and not exists (select 1 from private.drives where state in ('working', 'removing') and next_at <= now()) then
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
        using rtrim(url, '/') || '/functions/v1/drive/work', secret;
    return 'kicked';
end
$$;

do $$
begin
    if to_regnamespace('cron') is not null then
        perform cron.schedule('drive', '* * * * *', 'select private.drive_kick()');
    end if;
end
$$;

create or replace function private.drive_admin()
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
    return public.current_institution_id();
end
$$;

create or replace function public.drive_get()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    d private.drives;
begin
    if not public.has_permission('settings.manage') or not public.is_active_member() then
        raise exception 'You don''t have permission to see this setting.' using errcode = '42501';
    end if;
    select * into d from private.drives where tenant_id = inst;
    if d.tenant_id is null then
        return jsonb_build_object('state', 'none');
    end if;
    return jsonb_build_object('state', d.state, 'email', d.email, 'at', d.connected_at, 'error', d.error,
        'by', (select full_name from public.profiles where id = d.connected_by), 'checked_at', d.checked_at,
        'folder', case when d.folder_id is not null then 'https://drive.google.com/drive/folders/' || d.folder_id end);
end
$$;

create or replace function public.drive_connect_start()
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.drive_admin();
    state text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
    delete from private.drive_connect where expires_at < now() - interval '1 day';
    insert into private.drive_connect (tenant_id, state_hash, started_by) values (inst, private.sha256_hex(state), auth.uid())
    on conflict (tenant_id) do update set state_hash = excluded.state_hash, started_by = excluded.started_by, code_hash = null,
        tries = 0, google = null, opened = false, expires_at = now() + interval '15 minutes';
    return state;
end
$$;

create or replace function public.drive_connect_open(p_state text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
    update private.drive_connect set opened = true
    where state_hash = private.sha256_hex(coalesce(p_state, '')) and expires_at > now() and google is null and not opened;
    return found;
end
$$;

-- p_google: {account, email, token}
create or replace function public.drive_connect_back(p_state text, p_google jsonb)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    -- six digits from random bytes
    code text := lpad((('x' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 7))::bit(28)::int % 1000000)::text, 6, '0');
begin
    if coalesce(p_google ->> 'account', '') = '' or coalesce(p_google ->> 'email', '') = '' or coalesce(p_google ->> 'token', '') = '' then
        raise exception 'Google sent no account.' using errcode = '22023';
    end if;
    update private.drive_connect set google = p_google, code_hash = private.sha256_hex(state_hash || code),
        expires_at = now() + interval '15 minutes'
    where state_hash = private.sha256_hex(coalesce(p_state, '')) and expires_at > now() and google is null and opened;
    if not found then
        raise exception 'This link has expired.' using errcode = 'P0002';
    end if;
    return code;
end
$$;

-- true: connected; false: a wrong code
create or replace function public.drive_connect_code(p_code text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.drive_admin();
    k private.drive_connect;
begin
    select * into k from private.drive_connect where tenant_id = inst for update;
    if k.tenant_id is null or k.started_by <> auth.uid() or k.expires_at < now() or k.google is null or k.tries >= 5 then
        raise exception 'Start again: open Google and use the new code.' using errcode = '22023';
    end if;
    if k.code_hash is distinct from private.sha256_hex(k.state_hash || btrim(coalesce(p_code, ''))) then
        update private.drive_connect set tries = tries + 1 where tenant_id = inst;
        return false;
    end if;
    delete from private.drive_connect where tenant_id = inst;
    insert into private.drives (tenant_id, account, email, token, connected_by)
    values (inst, k.google ->> 'account', k.google ->> 'email', k.google ->> 'token', auth.uid())
    on conflict (tenant_id) do update set account = excluded.account, email = excluded.email, token = excluded.token,
        connected_by = excluded.connected_by, connected_at = now(), state = 'working', error = null, tries = 0, next_at = now(),
        busy_until = null, checked_at = null,
        -- another account cannot open the folder of the old one
        folder_id = case when private.drives.account = excluded.account then private.drives.folder_id end;
    perform private.audit(inst, 'drive.connected', 'drive', null, null, jsonb_build_object('email', k.google ->> 'email'));
    perform private.drive_kick(true);
    return true;
end
$$;

-- p_do: test (look again whether everything works) or remove
create or replace function public.drive_do(p_do text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.drive_admin();
    d private.drives;
begin
    select * into d from private.drives where tenant_id = inst for update;
    if d.tenant_id is null then
        raise exception 'Google Drive is not connected.' using errcode = 'P0002';
    end if;
    if p_do = 'remove' then
        update private.drives set state = 'removing', error = null, tries = 0, next_at = now() where tenant_id = inst;
        perform private.audit(inst, 'drive.disconnected', 'drive', null, jsonb_build_object('email', d.email), null);
    elsif p_do = 'test' then
        if d.state = 'removing' then
            raise exception 'Google Drive is being disconnected.' using errcode = '55000';
        end if;
        update private.drives set state = 'working', error = null, tries = 0, next_at = now() where tenant_id = inst;
    else
        raise exception 'Unknown action.' using errcode = '22023';
    end if;
    perform private.drive_kick(true);
end
$$;

create or replace function private.drive_broken(p_institution uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    d private.drives;
    who uuid;
begin
    select * into d from private.drives where tenant_id = p_institution;
    for who in
        select m.user_id from public.memberships m join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
        where m.institution_id = p_institution and m.status = 'active' and r.acts_as = 'admin'
    loop
        -- once for each time it was connected
        perform private.notify_i18n(p_institution, who, 'drive_disconnected', jsonb_build_object(
            'en', jsonb_build_object('title', '⚠ Google Drive was disconnected',
                'body', 'Connect it again in Settings → Google Drive. New files wait until then.'),
            'bn', jsonb_build_object('title', '⚠ গুগল ড্রাইভ বিচ্ছিন্ন হয়ে গেছে',
                'body', 'সেটিংস → গুগল ড্রাইভ থেকে আবার যুক্ত করুন। নতুন ফাইল ততক্ষণ অপেক্ষায় থাকবে।')),
            jsonb_build_object('route', '/drive'), 'drive-broken:' || p_institution || ':' || d.connected_at::text, true);
    end loop;
end
$$;

create or replace function public.drive_claim()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    out jsonb;
begin
    with due as (
        select tenant_id from private.drives
        where state in ('working', 'removing') and next_at <= now() and coalesce(busy_until, '-infinity') < now()
        order by next_at limit 10 for update skip locked
    ), took as (
        update private.drives d set tries = d.tries + 1, busy_until = now() + interval '3 minutes',
            next_at = now() + make_interval(mins => (2 ^ least(d.tries, 5))::int)
        from due where d.tenant_id = due.tenant_id returning d.*
    )
    select jsonb_agg(jsonb_build_object('id', t.tenant_id, 'do', case t.state when 'removing' then 'remove' else 'check' end,
        'token', t.token, 'folder', t.folder_id, 'folder_name', left(i.name, 80) || ' · Admission Tracker',
        -- taking the permission back at Google would also stop another institution on the same account
        'revoke', not exists (select 1 from private.drives o where o.account = t.account and o.tenant_id <> t.tenant_id)))
    into out from took t join public.institutions i on i.id = t.tenant_id;
    return coalesce(out, '[]');
end
$$;

-- p_problem: auth (the permission is gone), full (no space left) or null
create or replace function public.drive_done(p_id uuid, p_do text, p_folder text default null, p_email text default null,
    p_error text default null, p_problem text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    d private.drives;
begin
    select * into d from private.drives where tenant_id = p_id for update;
    if d.tenant_id is null then
        return;
    end if;
    if p_do = 'remove' then
        -- gone here even when Google did not listen: without this row nothing is read or written any more
        if d.state = 'removing' then
            delete from private.drives where tenant_id = p_id;
        end if;
        return;
    end if;
    update private.drives set busy_until = null where tenant_id = p_id;
    if d.state = 'removing' then
        return;
    end if;
    if p_problem = 'auth' then
        update private.drives set state = 'broken', error = left(p_error, 300) where tenant_id = p_id;
        perform private.drive_broken(p_id);
    elsif p_problem = 'full' then
        update private.drives set state = 'full', error = left(p_error, 300), checked_at = now() where tenant_id = p_id;
    elsif p_error is not null then
        update private.drives set error = left(p_error, 300) where tenant_id = p_id;
    else
        update private.drives set state = 'ready', error = null, tries = 0, checked_at = now(), folder_id = coalesce(p_folder, folder_id),
            email = coalesce(left(p_email, 320), email) where tenant_id = p_id;
    end if;
end
$$;

revoke execute on function private.drive_kick(boolean), private.drive_admin(), private.drive_broken(uuid) from public, anon, authenticated;
revoke execute on function public.drive_get(), public.drive_connect_start(), public.drive_connect_code(text), public.drive_do(text)
    from public, anon;
grant execute on function public.drive_get(), public.drive_connect_start(), public.drive_connect_code(text), public.drive_do(text)
    to authenticated;
revoke execute on function public.drive_connect_open(text), public.drive_connect_back(text, jsonb), public.drive_claim(),
    public.drive_done(uuid, text, text, text, text, text) from public, anon, authenticated;
grant execute on function public.drive_connect_open(text), public.drive_connect_back(text, jsonb), public.drive_claim(),
    public.drive_done(uuid, text, text, text, text, text) to service_role;
