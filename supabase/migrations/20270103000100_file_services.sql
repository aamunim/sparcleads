-- File services (D253, §2.48): the institution's own iLovePDF and remove.bg accounts, and PDFs over their
-- limit shrunk on the server. Keys never leave the server: admins save them, the worker (`file-worker`,
-- woken by pg_net like ai-worker) tests them and uses them.

-- ---------------------------------------------------------------------------
-- Accounts
-- ---------------------------------------------------------------------------

create table public.file_service_status (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    service text not null check (service in ('ilovepdf', 'removebg')),
    key_hint text check (length(key_hint) <= 30),
    key_set_at timestamptz,
    key_set_by uuid references auth.users (id) on delete set null,
    test_state text not null default 'none' check (test_state in ('none', 'pending', 'working', 'ok', 'failed')),
    test_requested_at timestamptz,
    test_started_at timestamptz,
    test_at timestamptz,
    last_ok_at timestamptz,
    -- key_refused | no_credit | error
    last_problem text check (last_problem in ('key_refused', 'no_credit', 'error')),
    last_error text check (length(last_error) <= 500),
    -- what the account says is left (remove.bg credits, iLovePDF files), when it says
    credits integer,
    unique (institution_id, service)
);
alter table public.file_service_status enable row level security;
revoke all on public.file_service_status from anon, authenticated;

-- lint: platform-table file_service_keys
create table private.file_service_keys (
    status_id uuid primary key references public.file_service_status (id) on delete cascade,
    api_key text not null check (length(api_key) between 10 and 300)
);
alter table private.file_service_keys enable row level security;
revoke all on private.file_service_keys from public, anon, authenticated;

-- PDFs waiting for (or failed in) server shrinking
alter table public.lead_files
    add column process_state text check (process_state in ('compress', 'working', 'failed')),
    add column process_error text check (length(process_error) <= 300),
    add column process_started_at timestamptz,
    add column process_tries integer not null default 0;
create index lead_files_process_idx on public.lead_files (process_state) where process_state is not null;

create or replace function private.file_services_admin()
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
        raise exception 'Only admins can change the file services.' using errcode = '42501';
    end if;
    return inst;
end
$$;

-- Ready: a key is saved and it was not refused (or out of credit) at the last test or use.
create or replace function private.file_service_ready(p_institution_id uuid, p_service text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1 from public.file_service_status s join private.file_service_keys k on k.status_id = s.id
        where s.institution_id = p_institution_id and s.service = p_service
          and coalesce(s.last_problem, '') not in ('key_refused', 'no_credit'))
$$;

create or replace function private.file_service_json(p_institution_id uuid, p_service text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('service', p_service, 'key_hint', s.key_hint, 'key_set_at', s.key_set_at,
        'test_state', coalesce(s.test_state, 'none'), 'test_at', s.test_at, 'last_ok_at', s.last_ok_at,
        'last_problem', s.last_problem, 'last_error', s.last_error, 'credits', s.credits,
        'ready', private.file_service_ready(p_institution_id, p_service))
    from (select 1) one
    left join public.file_service_status s on s.institution_id = p_institution_id and s.service = p_service
$$;

-- Is there work for the worker?
create or replace function private.file_has_work()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from public.file_service_status where test_state = 'pending')
        or exists (select 1 from public.lead_files where process_state = 'compress' and deleted_at is null)
$$;

-- POSTs to the Edge Function `file-worker` with the internal function secret (as ai_kick does).
create or replace function private.file_kick(p_force boolean default false)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    url text;
    secret text;
begin
    if not p_force and not private.file_has_work() then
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
                 headers := jsonb_build_object(''content-type'', ''application/json'', ''x-file-secret'', $2),
                 timeout_milliseconds := 5000)'
        using rtrim(url, '/') || '/functions/v1/file-worker', secret;
    return 'kicked';
end
$$;

-- Cron `file-tick` (every minute): give back stuck work (three tries per PDF), then wake the worker.
create or replace function private.file_tick()
returns text
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.file_service_status set test_state = 'pending'
    where test_state = 'working' and test_started_at < now() - interval '5 minutes';
    update public.lead_files set
        process_state = case when process_tries >= 3 then 'failed' else 'compress' end,
        process_error = case when process_tries >= 3 then 'The PDF service did not answer.' else process_error end
    where process_state = 'working' and process_started_at < now() - interval '10 minutes';
    return private.file_kick(false);
end
$$;

do $$
begin
    if to_regclass('cron.job') is not null then
        perform cron.schedule('file-tick', '* * * * *', 'select private.file_tick()');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Admin RPCs
-- ---------------------------------------------------------------------------

create or replace function public.file_services()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.file_services_admin();
begin
    return jsonb_build_object('services', jsonb_build_array(
        private.file_service_json(inst, 'ilovepdf'), private.file_service_json(inst, 'removebg')));
end
$$;

-- Saves a key and asks the worker to try it. iLovePDF takes the project's public key; remove.bg its API key.
create or replace function public.file_service_key_set(p_service text, p_key text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.file_services_admin();
    v text := btrim(coalesce(p_key, ''));
    sid uuid;
begin
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    if p_service = 'ilovepdf' then
        if v !~ '^project_public_[A-Za-z0-9_]{20,250}$' then
            raise exception 'This does not look like an iLovePDF public key. It starts with project_public_.'
                using errcode = '22023';
        end if;
    elsif p_service = 'removebg' then
        if v !~ '^[A-Za-z0-9]{16,64}$' then
            raise exception 'This does not look like a remove.bg API key.' using errcode = '22023';
        end if;
    else
        raise exception 'Unknown file service.' using errcode = '22023';
    end if;
    insert into public.file_service_status (institution_id, service, key_hint, key_set_at, key_set_by, test_state, test_requested_at)
    values (inst, p_service, '••••' || right(v, 4), now(), auth.uid(), 'pending', now())
    on conflict (institution_id, service) do update set key_hint = excluded.key_hint, key_set_at = now(),
        key_set_by = auth.uid(), test_state = 'pending', test_requested_at = now(), test_started_at = null,
        last_ok_at = null, last_problem = null, last_error = null, credits = null
    returning id into sid;
    insert into private.file_service_keys (status_id, api_key) values (sid, v)
    on conflict (status_id) do update set api_key = excluded.api_key;
    perform private.audit(inst, 'file_service.key_set', 'file_service_keys', p_service, null,
        jsonb_build_object('service', p_service));
    perform private.file_kick(true);
    return private.file_service_json(inst, p_service);
end
$$;

create or replace function public.file_service_key_remove(p_service text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.file_services_admin();
begin
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    delete from private.file_service_keys k using public.file_service_status s
    where k.status_id = s.id and s.institution_id = inst and s.service = p_service;
    update public.file_service_status set key_hint = null, key_set_at = null, test_state = 'none', test_at = null,
        last_ok_at = null, last_problem = null, last_error = null, credits = null
    where institution_id = inst and service = p_service;
    perform private.audit(inst, 'file_service.key_removed', 'file_service_keys', p_service, null,
        jsonb_build_object('service', p_service));
    return private.file_service_json(inst, p_service);
end
$$;

create or replace function public.file_service_test(p_service text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.file_services_admin();
begin
    if not exists (select 1 from private.file_service_keys k join public.file_service_status s on s.id = k.status_id
                   where s.institution_id = inst and s.service = p_service) then
        raise exception 'Save a key first.' using errcode = '22023';
    end if;
    update public.file_service_status set test_state = 'pending', test_requested_at = now(), test_started_at = null
    where institution_id = inst and service = p_service;
    perform private.file_kick(true);
    return private.file_service_json(inst, p_service);
end
$$;

-- ---------------------------------------------------------------------------
-- Upload rules and lead files learn about shrinking
-- ---------------------------------------------------------------------------

-- Every member reads the rules; `pdf_compress` says a PDF over its limit is shrunk on the server.
create or replace function public.upload_rules()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'can_edit', private.can_edit_upload_rules(),
        'pdf_compress', private.file_service_ready(inst, 'ilovepdf'),
        'defaults', private.upload_defaults(inst),
        'papers', coalesce((
            select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'name_bn', p.name_bn,
                    'accept', p.upload_accept, 'img_width', p.img_width, 'img_height', p.img_height,
                    'img_max_kb', p.img_max_kb, 'pdf_max_kb', p.pdf_max_kb, 'passport', p.passport,
                    'passport_bg', p.passport_bg, 'passport_face_pct', p.passport_face_pct)
                order by p.sort_order, p.name)
            from public.admission_papers p where p.institution_id = inst and p.is_active), '[]'));
end
$$;

-- Record a file the app just put in storage. Returns {id, over, limit_kb, compressing} or {error, limit_kb}.
-- A PDF over its limit is kept and shrunk by the worker when iLovePDF is ready; otherwise it is refused.
create or replace function public.lead_file_add(
    p_lead uuid, p_paper uuid, p_name text, p_mime text, p_size integer, p_width integer, p_height integer,
    p_path text, p_original_bytes integer default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    rule jsonb;
    is_pdf boolean := p_mime = 'application/pdf';
    limit_kb integer;
    shrink boolean := false;
    v_id uuid;
    paper_name text;
begin
    if not public.can_write() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    l := private.pipeline_lead(p_lead);
    if p_path is null or split_part(p_path, '/', 1) <> inst::text or split_part(p_path, '/', 2) <> l.id::text then
        raise exception 'The file is not in this lead''s folder.' using errcode = '22023';
    end if;
    if p_paper is not null then
        select name into paper_name from public.admission_papers where id = p_paper and institution_id = inst;
        if paper_name is null then
            raise exception 'Paper not found.' using errcode = 'P0002';
        end if;
    end if;
    rule := private.upload_rule_for(inst, p_paper);
    if rule ->> 'accept' = 'image' and is_pdf then
        return jsonb_build_object('error', 'only_image');
    end if;
    if rule ->> 'accept' = 'pdf' and not is_pdf then
        return jsonb_build_object('error', 'only_pdf');
    end if;
    limit_kb := ((rule ->> case when is_pdf then 'pdf_max_kb' else 'img_max_kb' end))::integer;
    if is_pdf and p_size > limit_kb * 1024 then
        if not private.file_service_ready(inst, 'ilovepdf') then
            return jsonb_build_object('error', 'pdf_too_big', 'limit_kb', limit_kb);
        end if;
        shrink := true;
    end if;
    insert into public.lead_files (institution_id, lead_id, paper_id, name, mime, size_bytes, original_bytes,
        width, height, storage_path, process_state)
    values (inst, l.id, p_paper, left(btrim(p_name), 120), p_mime, p_size, p_original_bytes, p_width, p_height, p_path,
        case when shrink then 'compress' end)
    returning id into v_id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'file_added',
        jsonb_build_object('file_id', v_id, 'name', left(btrim(p_name), 120), 'paper_id', p_paper, 'paper', paper_name));
    if p_paper is not null and coalesce((private.upload_defaults(inst) ->> 'auto_tick')::boolean, false)
       and not exists (select 1 from public.lead_papers where lead_id = l.id and paper_id = p_paper) then
        perform public.set_lead_paper(l.id, p_paper, '{"status": "received", "copy_type": "photocopy"}');
    end if;
    if shrink then
        perform private.file_kick(true);
    end if;
    return jsonb_build_object('id', v_id, 'over', not is_pdf and p_size > limit_kb * 1024, 'limit_kb', limit_kb,
        'compressing', shrink);
end
$$;

-- A lead's files, newest first, with the storage folder and any shrinking in progress.
create or replace function public.lead_files_list(p_lead uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    select * into l from public.leads where id = p_lead and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object(
        'can_edit', public.can_write() and public.can_edit_lead(inst, l.assigned_to),
        'folder', inst::text || '/' || l.id::text,
        'files', coalesce((
            select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'mime', f.mime, 'size_bytes', f.size_bytes,
                    'original_bytes', f.original_bytes, 'width', f.width, 'height', f.height, 'path', f.storage_path,
                    'paper_id', f.paper_id, 'paper', p.name, 'paper_bn', p.name_bn,
                    'by', pr.full_name, 'created_at', f.created_at,
                    'process_state', f.process_state, 'process_error', f.process_error)
                order by f.created_at desc)
            from public.lead_files f
            left join public.admission_papers p on p.id = f.paper_id
            left join public.profiles pr on pr.id = f.created_by
            where f.lead_id = l.id and f.deleted_at is null), '[]'));
end
$$;

-- ---------------------------------------------------------------------------
-- Worker (service role)
-- ---------------------------------------------------------------------------

-- Key tests and PDFs waiting, each with the key it needs (the worker never stores it).
create or replace function public.file_worker_claim(p_limit integer default 5)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    n integer := least(greatest(coalesce(p_limit, 5), 1), 20);
    tests jsonb;
    pdfs jsonb;
begin
    with due as (
        select s.id from public.file_service_status s
        where s.test_state = 'pending'
        order by s.test_requested_at
        limit n
        for update skip locked
    ), claimed as (
        update public.file_service_status s set test_state = 'working', test_started_at = now()
        from due where s.id = due.id
        returning s.id, s.institution_id, s.service
    )
    select coalesce(jsonb_agg(jsonb_build_object('institution_id', c.institution_id, 'service', c.service, 'key', k.api_key)), '[]')
    into tests
    from claimed c join private.file_service_keys k on k.status_id = c.id;

    with due as (
        select f.id from public.lead_files f
        where f.process_state = 'compress' and f.deleted_at is null
          and private.file_service_ready(f.institution_id, 'ilovepdf')
        order by f.created_at
        limit n
        for update skip locked
    ), claimed as (
        update public.lead_files f set process_state = 'working', process_started_at = now(), process_tries = f.process_tries + 1
        from due where f.id = due.id
        returning f.id, f.institution_id, f.paper_id, f.name, f.storage_path, f.size_bytes
    )
    select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'institution_id', c.institution_id, 'name', c.name,
            'path', c.storage_path, 'size', c.size_bytes,
            'limit_kb', (private.upload_rule_for(c.institution_id, c.paper_id) ->> 'pdf_max_kb')::integer,
            'key', k.api_key)), '[]')
    into pdfs
    from claimed c
    join public.file_service_status s on s.institution_id = c.institution_id and s.service = 'ilovepdf'
    join private.file_service_keys k on k.status_id = s.id;

    return jsonb_build_object('tests', tests, 'pdfs', pdfs);
end
$$;

create or replace function public.file_worker_test_done(p_institution_id uuid, p_service text, p_ok boolean,
    p_problem text default null, p_error text default null, p_credits integer default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.file_service_status set
        test_state = case when p_ok then 'ok' else 'failed' end,
        test_at = now(),
        last_ok_at = case when p_ok then now() else last_ok_at end,
        last_problem = case when p_ok then null else coalesce(p_problem, 'error') end,
        last_error = case when p_ok then null else left(p_error, 500) end,
        credits = coalesce(p_credits, credits)
    where institution_id = p_institution_id and service = p_service;
end
$$;

-- A problem met while using a key (refused / out of credit stops it until the key is changed or tested).
create or replace function public.file_worker_problem(p_institution_id uuid, p_service text, p_problem text,
    p_error text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.file_service_status set last_problem = coalesce(p_problem, 'error'), last_error = left(p_error, 500)
    where institution_id = p_institution_id and service = p_service;
end
$$;

-- A PDF's result: the smaller copy's path and size, or why it failed (the stored original stays).
create or replace function public.file_worker_pdf_done(p_id uuid, p_ok boolean, p_path text default null,
    p_size integer default null, p_error text default null, p_credits integer default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    f public.lead_files;
begin
    select * into f from public.lead_files where id = p_id for update;
    if f.id is null then
        return;
    end if;
    if p_ok then
        if p_path is null or split_part(p_path, '/', 1) <> f.institution_id::text
           or split_part(p_path, '/', 2) <> f.lead_id::text then
            raise exception 'The file is not in this lead''s folder.' using errcode = '22023';
        end if;
        update public.lead_files set storage_path = p_path, size_bytes = p_size,
            original_bytes = coalesce(original_bytes, size_bytes), process_state = null, process_error = null
        where id = f.id;
    else
        update public.lead_files set
            process_state = case when process_tries >= 3 then 'failed' else 'compress' end,
            process_error = left(p_error, 300)
        where id = f.id;
    end if;
    if p_credits is not null then
        update public.file_service_status set credits = p_credits
        where institution_id = f.institution_id and service = 'ilovepdf';
    end if;
end
$$;

revoke all on function private.file_services_admin(), private.file_service_ready(uuid, text),
    private.file_service_json(uuid, text), private.file_has_work(), private.file_kick(boolean), private.file_tick()
    from public, anon, authenticated;
revoke all on function public.file_services(), public.file_service_key_set(text, text),
    public.file_service_key_remove(text), public.file_service_test(text),
    public.file_worker_claim(integer), public.file_worker_test_done(uuid, text, boolean, text, text, integer),
    public.file_worker_problem(uuid, text, text, text),
    public.file_worker_pdf_done(uuid, boolean, text, integer, text, integer)
    from public, anon, authenticated;
grant execute on function public.file_services(), public.file_service_key_set(text, text),
    public.file_service_key_remove(text), public.file_service_test(text) to authenticated;
grant execute on function public.file_worker_claim(integer),
    public.file_worker_test_done(uuid, text, boolean, text, text, integer),
    public.file_worker_problem(uuid, text, text, text),
    public.file_worker_pdf_done(uuid, boolean, text, integer, text, integer) to service_role;
