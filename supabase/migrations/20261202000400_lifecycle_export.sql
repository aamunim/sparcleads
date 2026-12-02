-- 1-G3: institution lifecycle and data export (spec §1.27 and its additions): status dates, the
-- hourly `subscription-lifecycle` cron, closing / cancel / platform restore, export jobs with the
-- private `exports` bucket, tenant deletion with a certificate. Decisions D39–D41.

-- ---------------------------------------------------------------------------
-- Status: add `deleting`, and the dates the lifecycle runs on
-- ---------------------------------------------------------------------------

alter table public.institutions drop constraint institutions_status_check;
alter table public.institutions add constraint institutions_status_check check (status in (
    'trial', 'active', 'past_due', 'grace', 'read_only', 'pending_deletion', 'deleting', 'deleted', 'suspended', 'closing'));
alter table public.institutions
    add column status_changed_at timestamptz not null default now(),
    add column paid_until timestamptz,
    add column closing_at timestamptz,
    add column status_before_closing text;

-- Lengths per platform (per plan later, §8.5): days in grace (trial / paid), read-only, pending deletion.
insert into public.platform_config (key, value) values
    ('grace_days', '14'),
    ('trial_grace_days', '7'),
    ('read_only_days', '30'),
    ('pending_deletion_days', '7')
on conflict (key) do nothing;

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('export_keep_days', '{"type": "integer", "minimum": 1, "maximum": 30}', '7',
     'Days an export stays downloadable (§1.27).', 'settings.manage');

-- One place changes a status: audit row and, for members, a fresh bootstrap (§1.27 additions).
create or replace function private.set_institution_status(p_institution_id uuid, p_status text, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    was text;
begin
    select status into was from public.institutions where id = p_institution_id for update;
    if was is null or was = p_status then
        return;
    end if;
    update public.institutions set status = p_status, status_changed_at = now() where id = p_institution_id;
    if p_status <> 'deleted' then
        perform private.audit(p_institution_id, 'institution.status_changed', 'institution', p_institution_id::text,
            jsonb_build_object('status', was), jsonb_build_object('status', p_status, 'reason', p_reason));
    end if;
end
$$;

-- Billing notices to the account owner and Owners (kind `billing`, never muted).
create or replace function private.billing_notice(p_institution_id uuid, p_dedupe text, p_texts jsonb)
returns void
language sql
security definer
set search_path = ''
as $$
    select private.notify_i18n(p_institution_id, m.user_id, 'billing', p_texts, '{}', p_dedupe || ':' || p_institution_id, true)
    from public.memberships m
    where m.institution_id = p_institution_id and m.status = 'active' and m.role_key = 'owner'
$$;

-- ---------------------------------------------------------------------------
-- Cron `subscription-lifecycle` (5 * * * *): moves statuses on their dates (§1.27.5)
-- ---------------------------------------------------------------------------

create or replace function private.subscription_lifecycle()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    r record;
    n integer := 0;
    grace integer := private.platform_number('grace_days', 14);
    trial_grace integer := private.platform_number('trial_grace_days', 7);
    read_only_days integer := private.platform_number('read_only_days', 30);
    pending_days integer := private.platform_number('pending_deletion_days', 7);
begin
    -- trial ended, or the paid period ended unpaid → grace
    for r in select id, status from public.institutions
             where (status = 'trial' and trial_ends_at <= now())
                or (status in ('active', 'past_due') and paid_until <= now())
    loop
        perform private.set_institution_status(r.id, 'grace', case when r.status = 'trial' then 'trial_ended' else 'unpaid' end);
        perform private.billing_notice(r.id, 'grace-start',
            '{"en": {"title": "Your plan has ended", "body": "Renew soon to keep working without interruption."},
              "bn": {"title": "আপনার প্ল্যানের মেয়াদ শেষ", "body": "কাজ চালু রাখতে দ্রুত নবায়ন করুন।"}}');
        n := n + 1;
    end loop;
    -- grace over → read-only (trial grace is shorter)
    for r in select i.id from public.institutions i
             where i.status = 'grace'
               and i.status_changed_at <= now() - make_interval(days => case when i.paid_until is null then trial_grace else grace end)
    loop
        perform private.set_institution_status(r.id, 'read_only', 'grace_ended');
        perform private.billing_notice(r.id, 'read-only-start',
            '{"en": {"title": "Your institution is read-only", "body": "Members can view and export. Renew to make changes again."},
              "bn": {"title": "আপনার প্রতিষ্ঠান এখন শুধু দেখা যাবে", "body": "সদস্যরা দেখতে ও এক্সপোর্ট করতে পারবেন। আবার পরিবর্তন করতে নবায়ন করুন।"}}');
        n := n + 1;
    end loop;
    -- read-only over, or a requested closing date reached → pending deletion
    for r in select id from public.institutions
             where (status = 'read_only' and status_changed_at <= now() - make_interval(days => read_only_days))
                or (status = 'closing' and closing_at <= now())
    loop
        perform private.set_institution_status(r.id, 'pending_deletion', 'scheduled');
        perform private.billing_notice(r.id, 'pending-deletion-start', jsonb_build_object(
            'en', jsonb_build_object('title', 'Your data will be deleted on ' ||
                  to_char((now() + make_interval(days => pending_days)) at time zone 'Asia/Dhaka', 'DD Mon') || '. Export it now.'),
            'bn', jsonb_build_object('title', to_char((now() + make_interval(days => pending_days)) at time zone 'Asia/Dhaka', 'DD-MM-YYYY')
                  || ' তারিখে আপনার ডেটা মুছে ফেলা হবে। এখনই এক্সপোর্ট করুন।')));
        n := n + 1;
    end loop;
    -- pending deletion over → delete (no export running)
    for r in select i.id from public.institutions i
             where i.status = 'pending_deletion' and i.status_changed_at <= now() - make_interval(days => pending_days)
               and not exists (select 1 from public.export_jobs j where j.institution_id = i.id and j.status in ('queued', 'running'))
    loop
        perform private.tenant_delete(r.id, null);
        n := n + 1;
    end loop;
    return n;
end
$$;

-- ---------------------------------------------------------------------------
-- Closing by the account owner (§1.27.7), cancel, and restore by the platform
-- ---------------------------------------------------------------------------

create or replace function public.request_closing(p_name_confirm text, p_now boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst public.institutions;
    pending_days integer := private.platform_number('pending_deletion_days', 7);
    close_at timestamptz;
begin
    select * into inst from public.institutions where id = public.current_institution_id();
    if not public.has_permission('institution.close') then
        raise exception 'Only the account owner can close the institution.' using errcode = '42501';
    end if;
    if coalesce(auth.jwt() ->> 'aal', 'aal1') <> 'aal2'
       and not exists (select 1 from public.mfa_session_grants where session_id = private.current_session_id()) then
        raise exception 'Confirm with two-step sign-in first.' using errcode = '42501';
    end if;
    if lower(btrim(coalesce(p_name_confirm, ''))) not in (lower(inst.name), lower(coalesce(inst.name_bn, inst.name))) then
        raise exception 'Type the institution''s name exactly to confirm.' using errcode = '22023';
    end if;
    if inst.status not in ('trial', 'active', 'past_due', 'grace', 'read_only') then
        raise exception 'This institution cannot be closed now.' using errcode = '22023';
    end if;
    close_at := case when p_now or inst.paid_until is null then now() else greatest(inst.paid_until, now()) end;
    update public.institutions set closing_at = close_at, status_before_closing = inst.status where id = inst.id;
    perform private.set_institution_status(inst.id, 'closing', 'owner_request');
    perform private.audit(inst.id, 'institution.closing_requested', 'institution', inst.id::text, null,
        jsonb_build_object('closing_at', close_at, 'deletion_after', close_at + make_interval(days => pending_days)));
    perform private.billing_notice(inst.id, 'closing', jsonb_build_object(
        'en', jsonb_build_object('title', inst.name || ' will close', 'body', 'You can cancel closing until then.'),
        'bn', jsonb_build_object('title', coalesce(inst.name_bn, inst.name) || ' বন্ধ হবে', 'body', 'ততদিন বন্ধ করা বাতিল করতে পারবেন।')));
    return jsonb_build_object('closing_at', close_at, 'deletion_after', close_at + make_interval(days => pending_days));
end
$$;

create or replace function public.cancel_closing()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst public.institutions;
begin
    select * into inst from public.institutions where id = public.current_institution_id();
    if not public.has_permission('institution.close') then
        raise exception 'Only the account owner can cancel closing.' using errcode = '42501';
    end if;
    if inst.status <> 'closing' then
        raise exception 'This institution is not closing.' using errcode = '22023';
    end if;
    perform private.set_institution_status(inst.id, coalesce(inst.status_before_closing, 'active'), 'closing_cancelled');
    update public.institutions set closing_at = null, status_before_closing = null where id = inst.id;
    perform private.audit(inst.id, 'institution.closing_cancelled', 'institution', inst.id::text, null, null);
end
$$;

-- The platform restores past_due / grace / read_only / pending_deletion to active (§1.27.6); billing
-- restores by payment in Stage 8.
create or replace function public.platform_restore_institution(p_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    was text;
begin
    if not public.has_platform_permission('platform.institutions') then
        raise exception 'Platform access only.' using errcode = '42501';
    end if;
    select status into was from public.institutions where id = p_id;
    if was not in ('past_due', 'grace', 'read_only', 'pending_deletion', 'closing') then
        raise exception 'This institution cannot be restored from %.', was using errcode = '22023';
    end if;
    update public.institutions set closing_at = null, status_before_closing = null where id = p_id;
    perform private.set_institution_status(p_id, 'active', 'platform_restore');
    perform private.platform_audit_write('institution.restore', p_id, p_reason, jsonb_build_object('status', was),
        jsonb_build_object('status', 'active'));
    -- scheduled sends whose time passed while read-only are cancelled when messaging arrives (Stage 5)
end
$$;

-- ---------------------------------------------------------------------------
-- Tenant deletion (§1.27.8) with a certificate. Kept: platform audit, billing (Stage 8), certificate.
-- ---------------------------------------------------------------------------

-- lint: platform-table deletion_certificates
create table public.deletion_certificates (
    id uuid primary key default gen_random_uuid(),
    deleted_institution_id uuid not null,
    institution_name text not null,
    account_owner jsonb,
    requested_by uuid,
    lifecycle jsonb not null,
    row_counts jsonb not null,
    storage_objects integer not null default 0,
    started_at timestamptz not null,
    finished_at timestamptz not null default now(),
    manifest_sha256 text not null
);
alter table public.deletion_certificates enable row level security;
-- lint: platform-policy deletion_certificates_platform
create policy deletion_certificates_platform on public.deletion_certificates for select to authenticated
    using ((select public.has_platform_permission('platform.institutions.read')));
revoke all on public.deletion_certificates from anon, authenticated;
grant select on public.deletion_certificates to authenticated;

-- Deletes every row of the institution in every tenant table, in batches, and leaves the institution
-- row as `deleted`. Storage files are removed by the platform function (D41).
create or replace function private.tenant_delete(p_institution_id uuid, p_requested_by uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst public.institutions;
    started timestamptz := now();
    counts jsonb := '{}';
    t text;
    n bigint;
    remaining text[];
    pass integer := 0;
    cert uuid;
begin
    select * into inst from public.institutions where id = p_institution_id;
    if inst.id is null or inst.status = 'deleted' then
        return null;
    end if;
    perform private.set_institution_status(p_institution_id, 'deleting', 'tenant_delete');
    -- guards and audit triggers stand aside while the whole institution goes
    perform set_config('app.tenant_delete', 'on', true);
    select array_agg(c.table_name::text order by c.table_name) into remaining
    from information_schema.columns c join information_schema.tables tb
        on tb.table_schema = c.table_schema and tb.table_name = c.table_name and tb.table_type = 'BASE TABLE'
    where c.table_schema = 'public' and c.column_name = 'institution_id';
    -- tables are retried until foreign keys allow them (children first)
    while cardinality(remaining) > 0 and pass < 20 loop
        pass := pass + 1;
        foreach t in array remaining loop
            begin
                execute format('with d as (delete from public.%I where institution_id = $1 returning 1) select count(*) from d', t)
                    using p_institution_id into n;
                counts := counts || jsonb_build_object(t, coalesce((counts ->> t)::bigint, 0) + n);
                remaining := array_remove(remaining, t);
            exception when foreign_key_violation then
                null;
            end;
        end loop;
    end loop;
    if cardinality(remaining) > 0 then
        raise exception 'Could not delete %: still referenced.', remaining;
    end if;
    perform set_config('app.tenant_delete', 'off', true);
    -- people with no other institution are left without one; their accounts stay (D41)
    update public.profiles set last_institution_id = null where last_institution_id = p_institution_id;
    insert into public.deletion_certificates (deleted_institution_id, institution_name, account_owner, requested_by,
        lifecycle, row_counts, started_at, manifest_sha256)
    values (p_institution_id, inst.name,
        (select jsonb_build_object('name', p.full_name, 'contact', private.mask_target('email', lower(u.email)))
         from auth.users u left join public.profiles p on p.id = u.id where u.id = inst.account_owner_id),
        p_requested_by,
        jsonb_build_object('created_at', inst.created_at, 'last_status', inst.status, 'status_changed_at', inst.status_changed_at,
                           'closing_at', inst.closing_at),
        counts, started, encode(extensions.digest(counts::text, 'sha256'), 'hex'))
    returning id into cert;
    perform private.set_institution_status(p_institution_id, 'deleted', 'tenant_delete');
    update public.institutions set account_owner_id = null where id = p_institution_id;
    perform private.platform_audit_write('institution.deleted', p_institution_id, null, null,
        jsonb_build_object('certificate_id', cert, 'rows', counts));
    return cert;
end
$$;

-- Deleting a whole institution passes the role guard and writes no audit lines (they go too).
create or replace function private.audit_row()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    rec jsonb := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
begin
    if current_setting('app.tenant_delete', true) = 'on' then
        return null;
    end if;
    -- rows removed together with their institution leave no audit line
    if not exists (select 1 from public.institutions i where i.id = (rec ->> 'institution_id')::uuid) then
        return null;
    end if;
    perform private.audit(
        (rec ->> 'institution_id')::uuid,
        tg_table_name || '.' || lower(tg_op),
        tg_table_name,
        rec ->> 'id',
        case when tg_op = 'INSERT' then null else to_jsonb(old) end,
        case when tg_op = 'DELETE' then null else to_jsonb(new) end);
    return null;
end
$$;

create or replace function private.roles_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if current_setting('app.tenant_delete', true) = 'on' then
        return coalesce(new, old);
    end if;
    if tg_op = 'DELETE' then
        if old.is_system then
            raise exception 'A built-in role cannot be deleted.' using errcode = '42501';
        end if;
        return old;
    end if;
    if old.is_system and (new.key <> old.key or new.is_system <> old.is_system) then
        raise exception 'A built-in role cannot be renamed.' using errcode = '42501';
    end if;
    if old.key = 'owner' and new.permissions <> old.permissions then
        raise exception 'The Owner role always has every permission.' using errcode = '42501';
    end if;
    if new.institution_id <> old.institution_id then
        raise exception 'A role cannot move to another institution.' using errcode = '42501';
    end if;
    return new;
end
$$;

-- ---------------------------------------------------------------------------
-- Export jobs (§1.27.3–1.27.4): requested here, built by the Edge Function `export-worker`
-- ---------------------------------------------------------------------------

create table public.export_jobs (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    requested_by uuid not null references auth.users (id),
    scope jsonb not null default '{}' check (jsonb_typeof(scope) = 'object'),
    format text not null default 'csv' check (format in ('csv', 'xlsx')),
    status text not null default 'queued' check (status in ('queued', 'running', 'ready', 'failed', 'cancelled', 'expired')),
    progress integer not null default 0 check (progress between 0 and 100),
    parts jsonb not null default '[]',
    row_counts jsonb not null default '{}',
    error text check (error is null or length(error) <= 500),
    created_at timestamptz not null default now(),
    started_at timestamptz,
    ready_at timestamptz,
    expires_at timestamptz,
    download_count integer not null default 0
);
create index export_jobs_list_idx on public.export_jobs (institution_id, created_at desc);
create index export_jobs_queue_idx on public.export_jobs (created_at) where status in ('queued', 'running');
alter table public.export_jobs enable row level security;
create policy export_jobs_select on public.export_jobs for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('institution.export')));
revoke all on public.export_jobs from anon, authenticated;
grant select on public.export_jobs to authenticated;

create or replace function public.export_start(p_scope jsonb default '{}', p_format text default 'csv')
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_id uuid;
begin
    if not public.has_permission('institution.export') then
        raise exception 'Only the account owner can export the institution.' using errcode = '42501';
    end if;
    if coalesce(auth.jwt() ->> 'aal', 'aal1') <> 'aal2'
       and not exists (select 1 from public.mfa_session_grants where session_id = private.current_session_id()) then
        raise exception 'Confirm with two-step sign-in first.' using errcode = '42501';
    end if;
    if exists (select 1 from public.export_jobs where institution_id = inst and status in ('queued', 'running')) then
        raise exception 'An export is already being prepared.' using errcode = '55000';
    end if;
    if (select count(*) from public.export_jobs where institution_id = inst and created_at > now() - interval '1 day') >= 3 then
        raise exception 'At most 3 exports a day. Try again tomorrow.' using errcode = '54000';
    end if;
    insert into public.export_jobs (institution_id, requested_by, scope, format)
    values (inst, auth.uid(), coalesce(p_scope, '{}'), p_format)
    returning export_jobs.id into v_id;
    perform private.audit(inst, 'export.started', 'export', v_id::text, null, jsonb_build_object('format', p_format, 'scope', p_scope));
    return v_id;
end
$$;

create or replace function public.export_cancel(p_job_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not public.has_permission('institution.export') then
        raise exception 'Only the account owner can export the institution.' using errcode = '42501';
    end if;
    update public.export_jobs set status = 'cancelled'
    where id = p_job_id and institution_id = public.current_institution_id() and status in ('queued', 'running');
    if not found then
        raise exception 'This export is not running.' using errcode = '22023';
    end if;
end
$$;

-- Each download is counted and audited; the app then signs the file URL (15 minutes) itself.
create or replace function public.export_mark_downloaded(p_job_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not public.has_permission('institution.export') then
        raise exception 'Only the account owner can export the institution.' using errcode = '42501';
    end if;
    update public.export_jobs set download_count = download_count + 1
    where id = p_job_id and institution_id = public.current_institution_id() and status = 'ready';
    if not found then
        raise exception 'This export is not ready or has expired.' using errcode = '22023';
    end if;
    perform private.audit(public.current_institution_id(), 'export.downloaded', 'export', p_job_id::text, null, null);
end
$$;

-- For the worker (service role): the tenant tables to export, and one keyset page of one table.
create or replace function public.export_tables()
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
    select array_agg(c.table_name::text order by c.table_name)
    from information_schema.columns c join information_schema.tables tb
        on tb.table_schema = c.table_schema and tb.table_name = c.table_name and tb.table_type = 'BASE TABLE'
    where c.table_schema = 'public' and c.column_name = 'institution_id'
      and c.table_name not in ('session_context', 'export_jobs')
$$;

-- Rows of one table for one institution, ordered by their text key; the worker passes the last key.
create or replace function public.export_page(p_job_id uuid, p_table text, p_after text default null, p_limit integer default 5000)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    job public.export_jobs;
    rows jsonb;
begin
    select * into job from public.export_jobs where id = p_job_id and status = 'running';
    if job.id is null then
        raise exception 'This export is not running.' using errcode = '22023';
    end if;
    if not (p_table = any (public.export_tables())) then
        raise exception 'Unknown table %.', p_table using errcode = '22023';
    end if;
    -- always filtered by the job's institution (§1.27 additions)
    execute format(
        'select coalesce(jsonb_agg(r order by k), ''[]'') from (
             select to_jsonb(t) as r, (to_jsonb(t) - ''institution_id'')::text as k
             from public.%I t where t.institution_id = $1 and ($2 is null or (to_jsonb(t) - ''institution_id'')::text > $2)
             order by (to_jsonb(t) - ''institution_id'')::text limit $3) s', p_table)
        using job.institution_id, p_after, least(greatest(p_limit, 1), 5000)
        into rows;
    return rows;
end
$$;

-- Worker bookkeeping (service role): claim the next job, report progress or the result.
create or replace function public.export_claim()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    job public.export_jobs;
begin
    select * into job from public.export_jobs
    where status = 'queued' or (status = 'running' and started_at < now() - interval '15 minutes')
    order by created_at limit 1 for update skip locked;
    if job.id is null then
        return null;
    end if;
    update public.export_jobs set status = 'running', started_at = now() where id = job.id;
    return jsonb_build_object('id', job.id, 'institution_id', job.institution_id, 'format', job.format, 'scope', job.scope,
        'slug', (select slug from public.institutions where id = job.institution_id), 'done_tables', job.row_counts);
end
$$;

create or replace function public.export_report(p_job_id uuid, p_status text, p_progress integer, p_parts jsonb,
    p_row_counts jsonb, p_error text default null)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    job public.export_jobs;
    keep integer;
begin
    select * into job from public.export_jobs where id = p_job_id for update;
    if job.id is null or job.status <> 'running' then
        return coalesce(job.status, 'missing'); -- cancelled meanwhile: the worker removes its files
    end if;
    keep := coalesce((private.setting(job.institution_id, 'export_keep_days'))::text::int, 7);
    update public.export_jobs set
        status = p_status, progress = coalesce(p_progress, progress), parts = coalesce(p_parts, parts),
        row_counts = coalesce(p_row_counts, row_counts), error = left(p_error, 500),
        ready_at = case when p_status = 'ready' then now() end,
        expires_at = case when p_status = 'ready' then now() + make_interval(days => keep) end
    where id = p_job_id;
    if p_status = 'ready' then
        perform private.notify_i18n(job.institution_id, job.requested_by, 'export', jsonb_build_object(
            'en', jsonb_build_object('title', 'Your data export is ready', 'body', 'Download it within ' || keep || ' days.'),
            'bn', jsonb_build_object('title', 'আপনার ডেটা এক্সপোর্ট তৈরি', 'body', keep || ' দিনের মধ্যে ডাউনলোড করুন।')),
            jsonb_build_object('export_id', p_job_id), 'export:' || p_job_id, true);
    end if;
    return p_status;
end
$$;

-- Cron `export-tick` (* * * * *): expire old exports; wake the worker when something waits. Idle: no writes.
create or replace function private.export_tick()
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    url text;
    secret text;
begin
    update public.export_jobs set status = 'expired' where status = 'ready' and expires_at <= now();
    if not exists (select 1 from public.export_jobs where status = 'queued'
                   or (status = 'running' and started_at < now() - interval '15 minutes')) then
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
                 headers := jsonb_build_object(''content-type'', ''application/json'', ''x-push-secret'', $2),
                 timeout_milliseconds := 60000)'
        using rtrim(url, '/') || '/functions/v1/export-worker', secret;
    return 'woken';
end
$$;

-- The private bucket: exports/<institution_id>/<job_id>/…; the account owner reads, nobody writes.
do $$
begin
    if to_regclass('storage.buckets') is not null then
        insert into storage.buckets (id, name, public) values ('exports', 'exports', false) on conflict (id) do nothing;
        execute $p$
            create policy exports_read on storage.objects for select to authenticated
            using (bucket_id = 'exports'
                and (storage.foldername(name))[1] = (select public.current_institution_id())::text
                and (select public.has_permission('institution.export')))
        $p$;
    end if;
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('subscription-lifecycle', '5 * * * *', 'select private.subscription_lifecycle()');
        perform cron.schedule('export-tick', '* * * * *', 'select private.export_tick()');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.request_closing(text, boolean), public.cancel_closing(),
    public.platform_restore_institution(uuid, text), public.export_start(jsonb, text), public.export_cancel(uuid),
    public.export_mark_downloaded(uuid), public.export_tables(), public.export_page(uuid, text, text, integer),
    public.export_claim(), public.export_report(uuid, text, integer, jsonb, jsonb, text)
    from public, anon, authenticated;
grant execute on function public.request_closing(text, boolean), public.cancel_closing(),
    public.platform_restore_institution(uuid, text), public.export_start(jsonb, text), public.export_cancel(uuid),
    public.export_mark_downloaded(uuid)
    to authenticated;
grant execute on function public.export_tables(), public.export_page(uuid, text, text, integer), public.export_claim(),
    public.export_report(uuid, text, integer, jsonb, jsonb, text)
    to service_role;
revoke execute on all functions in schema private from public, anon, authenticated;
