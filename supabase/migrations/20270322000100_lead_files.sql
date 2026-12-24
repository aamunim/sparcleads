-- D372: files on a lead (§2.45), kept in the institution's own Google Drive (D371). A file waits in the private bucket
-- `lead-media` as <institution>/<lead>/files/<id>.<ext> until the function `drive` has moved it; after that only Drive has it.

create table public.lead_files (
    id uuid primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    -- the lead it was added on, when a merge moved it
    merged_from uuid,
    paper_id uuid references public.admission_papers (id) on delete set null,
    name text not null check (length(name) between 1 and 200),
    mime text not null check (mime ~ '^(image|audio)/[a-z0-9.+-]{1,60}$' or mime = 'application/pdf'),
    size_bytes integer not null check (size_bytes between 1 and 36700160),
    storage_path text unique,
    drive_file_id text check (length(drive_file_id) <= 200),
    drive_account text,
    error text,
    tries integer not null default 0,
    next_at timestamptz not null default now(),
    uploaded_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    deleted_at timestamptz,
    deleted_by uuid references auth.users (id) on delete set null
);
create index lead_files_lead_idx on public.lead_files (lead_id, created_at desc) where deleted_at is null;
create index lead_files_waiting_idx on public.lead_files (institution_id, next_at) where storage_path is not null and deleted_at is null;
create index lead_files_paper_idx on public.lead_files (paper_id) where paper_id is not null;
create index lead_files_deleted_idx on public.lead_files (deleted_at) where deleted_at is not null;
alter table public.lead_files enable row level security;
revoke all on public.lead_files from public, anon, authenticated;

-- The folders of a lead in Drive, so they are made once.
-- lint: platform-table drive_folders
create table private.drive_folders (
    lead_id uuid not null references public.leads (id) on delete cascade,
    account text not null,
    kind text not null check (kind in ('lead', 'papers')),
    tenant_id uuid not null references public.institutions (id) on delete cascade,
    folder_id text not null,
    primary key (lead_id, account, kind)
);
-- Files to put in the bin of Drive. No foreign key: the lead or the institution may be going away right now.
-- lint: platform-table drive_trash
create table private.drive_trash (
    tenant_id uuid not null,
    account text not null,
    file_id text not null,
    tries integer not null default 0,
    next_at timestamptz not null default now(),
    created_at timestamptz not null default now(),
    primary key (tenant_id, file_id)
);
alter table private.drive_folders enable row level security;
alter table private.drive_trash enable row level security;
revoke all on private.drive_folders, private.drive_trash from public, anon, authenticated;

-- Whatever way a file goes (deleted by a person, or with its lead), its copy goes too: from Storage, or into the bin of Drive.
create or replace function private.lead_files_gone()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if tg_op = 'UPDATE' and new.storage_path is null and new.deleted_at is null then
        -- moved to Drive
        insert into private.media_trash (storage_path) values (old.storage_path) on conflict do nothing;
        return null;
    end if;
    if old.storage_path is not null then
        insert into private.media_trash (storage_path) values (old.storage_path) on conflict do nothing;
    end if;
    if old.drive_file_id is not null and old.deleted_at is null then
        insert into private.drive_trash (tenant_id, account, file_id) values (old.institution_id, old.drive_account, old.drive_file_id)
        on conflict do nothing;
    end if;
    return null;
end
$$;
create trigger lead_files_deleted after delete on public.lead_files
    for each row execute function private.lead_files_gone();
create trigger lead_files_binned after update of deleted_at on public.lead_files
    for each row when (old.deleted_at is null and new.deleted_at is not null) execute function private.lead_files_gone();
create trigger lead_files_moved after update of storage_path on public.lead_files
    for each row when (old.storage_path is not null and new.storage_path is null and new.deleted_at is null)
    execute function private.lead_files_gone();

create or replace function private.leads_files_merge()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.merged_into is not null then
        update public.lead_files set lead_id = new.merged_into, merged_from = new.id where lead_id = new.id;
    else
        update public.lead_files set lead_id = new.id, merged_from = null where merged_from = new.id and lead_id = old.merged_into;
    end if;
    return null;
end
$$;
create trigger leads_files_merge after update of merged_into on public.leads
    for each row when (new.merged_into is distinct from old.merged_into) execute function private.leads_files_merge();

-- On, and a Drive is connected (also one that is full or needs a new sign-in: files wait then).
create or replace function private.files_on(p_institution uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((private.setting(p_institution, 'files') ->> 'on')::boolean, true)
       and exists (select 1 from private.drives where tenant_id = p_institution and state <> 'removing')
$$;

create or replace function private.files_view_all(p_institution uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.has_permission('settings.manage')
        or private.who_rule_allows(p_institution, auth.uid(),
               coalesce(private.setting(p_institution, 'files') -> 'who', '{"mode": "roles", "roles": []}'))
$$;

-- The file, when the person may open it: not deleted, the lead is visible, and added by them or they see everybody's.
create or replace function private.my_file(p_id uuid)
returns public.lead_files
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    f public.lead_files;
begin
    select x.* into f from public.lead_files x join public.leads l on l.id = x.lead_id
    where x.id = p_id and x.institution_id = inst and x.deleted_at is null and public.is_active_member()
      and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
      and (x.uploaded_by = auth.uid() or private.files_view_all(inst));
    if f.id is null then
        raise exception 'File not found, or you may not open it.' using errcode = 'P0002';
    end if;
    return f;
end
$$;

-- Storage: also files on their way to Drive, next to the voice notes.
create or replace function public.lead_media_add_ok(p_name text)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    part text[] := string_to_array(p_name, '/');
    ok boolean;
begin
    if inst is null or not public.can_write() or cardinality(part) not in (3, 4) or part[1] <> inst::text or part[2] !~ '^[0-9a-f-]{36}$' then
        return false;
    end if;
    if cardinality(part) = 3 then
        ok := part[3] ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\.m4a$' and private.voice_on(inst);
    else
        ok := part[3] = 'files' and part[4] ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\.[a-z0-9]{1,5}$' and private.files_on(inst);
    end if;
    return ok and exists (
        select 1 from public.leads l where l.id = private.media_lead(part[2]::uuid) and l.deleted_at is null
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at));
exception when invalid_text_representation then
    return false;
end
$$;

do $$
begin
    if to_regclass('storage.buckets') is not null then
        update storage.buckets set file_size_limit = 36700160,
            allowed_mime_types = array['audio/*', 'image/*', 'application/pdf'] where id = 'lead-media';
    end if;
end
$$;

-- "S-1024 Rima" for a student, "Rima – 1111" for a lead: never the whole number, the list of folders is easy to see in Drive.
create or replace function private.lead_folder_name(l public.leads)
returns text
language sql
immutable
set search_path = ''
as $$
    select left(regexp_replace(case
        when coalesce(l.student_ref, '') <> '' then l.student_ref || ' ' || l.name
        when length(coalesce(l.phone, '')) >= 4 then l.name || ' – ' || right(l.phone, 4)
        else l.name end, '[/\\:*?"<>|[:cntrl:]]+', ' ', 'g'), 120)
$$;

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
    d private.drives;
    everyone boolean;
    admin boolean := public.has_permission('settings.manage');
    courses uuid[];
begin
    select * into l from public.leads where id = p_lead and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    if not private.files_on(inst) then
        return jsonb_build_object('on', false);
    end if;
    select * into d from private.drives where tenant_id = inst;
    everyone := private.files_view_all(inst);
    courses := private.paper_courses(l.id);
    return jsonb_build_object(
        'on', true,
        'drive', d.state,
        'folder', inst || '/' || l.id || '/files',
        'can_add', public.can_write() and l.deleted_at is null,
        'papers', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'name_bn', p.name_bn,
                'has_file', exists (select 1 from public.lead_files f where f.lead_id = l.id and f.paper_id = p.id and f.deleted_at is null))
                order by p.sort_order, p.name)
            from public.admission_papers p
            where p.institution_id = inst and p.is_active and (cardinality(p.course_ids) = 0 or p.course_ids && courses)), '[]'),
        'files', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'mime', f.mime, 'size_bytes', f.size_bytes,
                'paper', p.name, 'paper_bn', p.name_bn, 'at', f.created_at, 'by', pr.full_name,
                'state', case when f.storage_path is not null then case when f.tries >= 8 then 'failed' else 'waiting' end
                              when f.drive_account <> d.account then 'elsewhere' else 'saved' end,
                'can_delete', public.can_write() and (f.uploaded_by = auth.uid() or admin)) order by f.created_at desc)
            from (select * from public.lead_files where lead_id = l.id and deleted_at is null and (uploaded_by = auth.uid() or everyone)
                  order by created_at desc limit 200) f
            left join public.admission_papers p on p.id = f.paper_id
            left join public.profiles pr on pr.id = f.uploaded_by), '[]'));
end
$$;

-- Tells the server that a file has arrived in Storage. The same id again changes nothing.
create or replace function public.lead_file_add(p_id uuid, p_lead uuid, p_name text, p_mime text, p_size integer, p_ext text,
    p_paper uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    f public.lead_files;
    p public.admission_papers;
    path text := inst || '/' || p_lead || '/files/' || p_id || '.' || p_ext;
    ticked boolean := false;
begin
    select * into f from public.lead_files where id = p_id;
    if f.id is not null then
        if f.institution_id is distinct from inst or f.uploaded_by is distinct from auth.uid() then
            raise exception 'Lead not found.' using errcode = 'P0002';
        end if;
        return jsonb_build_object('id', p_id, 'paper_ticked', false);
    end if;
    l := private.call_lead(coalesce(private.media_lead(p_lead), p_lead));
    if not private.files_on(inst) then
        raise exception 'Files are turned off, or Google Drive is not connected.' using errcode = '55000';
    end if;
    if coalesce(p_ext, '') !~ '^[a-z0-9]{1,5}$' or not private.media_uploaded(path) then
        raise exception 'The file has not arrived yet.' using errcode = 'P0002', detail = 'media_missing';
    end if;
    if p_paper is not null then
        select * into p from public.admission_papers where id = p_paper and institution_id = inst;
        if p.id is null then
            raise exception 'Paper not found.' using errcode = 'P0002';
        end if;
    end if;
    insert into public.lead_files (id, institution_id, lead_id, paper_id, name, mime, size_bytes, storage_path, uploaded_by)
    values (p_id, inst, l.id, p.id, left(coalesce(nullif(btrim(p_name), ''), 'file'), 200), lower(p_mime), p_size, path, auth.uid());
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'file_added', jsonb_build_object('file_id', p_id, 'name', left(p_name, 200), 'paper', p.name));
    -- a paper with its file is a paper that was received (a copy), when this person may change the lead
    if p.id is not null and public.can_edit_lead(inst, l.assigned_to)
       and not exists (select 1 from public.lead_papers where lead_id = l.id and paper_id = p.id) then
        perform public.set_lead_paper(l.id, p.id, '{"status": "received", "copy_type": "photocopy"}');
        ticked := true;
    end if;
    perform private.drive_kick(true);
    return jsonb_build_object('id', p_id, 'paper_ticked', ticked);
end
$$;

create or replace function public.lead_file_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    f public.lead_files;
begin
    f := private.my_file(p_id);
    perform private.call_lead(f.lead_id);
    if f.uploaded_by is distinct from auth.uid() and not public.has_permission('settings.manage') then
        raise exception 'Only the person who added it, or an admin, can remove it.' using errcode = '42501';
    end if;
    update public.lead_files set deleted_at = now(), deleted_by = auth.uid(), storage_path = null where id = f.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (f.institution_id, f.lead_id, auth.uid(), 'file_deleted', jsonb_build_object('file_id', f.id, 'name', f.name));
    perform private.drive_kick(true);
end
$$;

-- Everything of a lead this person may open, for one ZIP made on the phone.
create or replace function public.lead_files_zip(p_lead uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    d private.drives;
    out jsonb;
    n integer;
    bytes bigint;
begin
    select * into l from public.leads where id = p_lead and institution_id = inst;
    if l.id is null or not public.is_active_member() or not private.files_on(inst)
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    select * into d from private.drives where tenant_id = inst;
    select jsonb_agg(to_jsonb(x) - 'size' order by x.folder, x.name), count(*), sum(x.size) into out, n, bytes from (
        select f.id, 'file' as kind, f.name, case when f.paper_id is not null then 'Papers' else 'Others' end as folder, null as path,
            f.size_bytes as size
        from public.lead_files f where f.lead_id = l.id and f.deleted_at is null
          and (f.uploaded_by = auth.uid() or private.files_view_all(inst)) and (f.storage_path is not null or f.drive_account = d.account)
        union all
        select m.id, 'voice', to_char(m.created_at at time zone coalesce(i.time_zone, 'Asia/Dhaka'), 'YYYY-MM-DD HH24.MI') || '.m4a', 'Voice notes',
            m.storage_path, m.size_bytes
        from public.lead_media m join public.institutions i on i.id = m.institution_id where m.lead_id = l.id and m.deleted_at is null) x;
    if n = 0 then
        raise exception 'There are no files.' using errcode = 'P0002';
    end if;
    if n > 60 or bytes > 62914560 then
        raise exception 'Too many files (%) for one ZIP. The most is 60 files and 60 MB.', n using errcode = '22023';
    end if;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'files_downloaded', jsonb_build_object('count', n));
    return jsonb_build_object('name', private.lead_folder_name(l), 'files', out);
end
$$;

-- For the function `drive`, asked with the person's own sign-in: may they open it?
create or replace function public.lead_file_open(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    f public.lead_files;
begin
    f := private.my_file(p_id);
    return jsonb_build_object('id', f.id, 'mime', f.mime);
end
$$;

-- Then, as the service: where it is. Asked again just before reading, so a file is never read with another institution's token.
create or replace function public.drive_file_where(p_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('path', f.storage_path, 'file', f.drive_file_id, 'tenant', f.institution_id,
        'token', case when f.storage_path is null and d.account = f.drive_account and d.state not in ('broken', 'removing') then d.token end)
    from public.lead_files f left join private.drives d on d.tenant_id = f.institution_id
    where f.id = p_id and f.deleted_at is null
$$;

create or replace function private.drive_files_due(p_institution uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from public.lead_files where institution_id = p_institution and storage_path is not null and deleted_at is null
                     and tries < 8 and next_at <= now())
        or exists (select 1 from private.drive_trash t join private.drives d on d.tenant_id = t.tenant_id and d.account = t.account
                   where t.tenant_id = p_institution and t.tries < 8 and t.next_at <= now())
$$;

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
    if not p_force and not exists (
        select 1 from private.drives d where (d.state in ('working', 'removing') and d.next_at <= now())
            or (d.state in ('ready', 'full') and private.drive_files_due(d.tenant_id))) then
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

-- The files of one Drive for one round: at most five, and about 40 MB.
create or replace function private.drive_batch(p_institution uuid, p_account text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    files jsonb;
    bin jsonb;
begin
    with due as (
        select id, sum(size_bytes) over (order by next_at, id) - size_bytes as before from (
            select id, next_at, size_bytes from public.lead_files
            where institution_id = p_institution and storage_path is not null and deleted_at is null and tries < 8 and next_at <= now()
            order by next_at, id limit 5) x
    ), took as (
        update public.lead_files f set tries = f.tries + 1, next_at = now() + make_interval(mins => (5 * 2 ^ least(f.tries, 4))::int)
        from due where f.id = due.id and due.before < 41943040 returning f.*
    )
    select jsonb_agg(jsonb_build_object('id', t.id, 'path', t.storage_path, 'name', t.name, 'mime', t.mime, 'size', t.size_bytes,
        'again', t.tries > 1, 'paper', p.name, 'lead', t.lead_id, 'lead_name', private.lead_folder_name(l),
        'lead_folder', (select folder_id from private.drive_folders where lead_id = t.lead_id and account = p_account and kind = 'lead'),
        'papers_folder', (select folder_id from private.drive_folders where lead_id = t.lead_id and account = p_account and kind = 'papers')))
    into files from took t join public.leads l on l.id = t.lead_id left join public.admission_papers p on p.id = t.paper_id;
    with took as (
        update private.drive_trash t set tries = t.tries + 1, next_at = now() + make_interval(mins => (5 * 2 ^ least(t.tries, 4))::int)
        where t.tenant_id = p_institution and t.file_id in (select file_id from private.drive_trash
            where tenant_id = p_institution and account = p_account and tries < 8 and next_at <= now() order by next_at limit 20)
        returning t.file_id
    )
    select jsonb_agg(file_id) into bin from took;
    return jsonb_build_object('files', coalesce(files, '[]'), 'bin', coalesce(bin, '[]'));
end
$$;

create or replace function public.drive_claim()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    out jsonb := '[]';
    d private.drives;
    what text;
begin
    for d in select * from private.drives x
        where coalesce(x.busy_until, '-infinity') < now()
          and ((x.state in ('working', 'removing') and x.next_at <= now())
               or (x.state in ('ready', 'full') and private.drive_files_due(x.tenant_id)))
        order by x.next_at limit 5 for update skip locked
    loop
        what := case d.state when 'removing' then 'remove' when 'working' then 'check' else 'files' end;
        if what = 'files' then
            update private.drives set busy_until = now() + interval '5 minutes' where tenant_id = d.tenant_id;
        else
            update private.drives set tries = tries + 1, busy_until = now() + interval '3 minutes',
                next_at = now() + make_interval(mins => (2 ^ least(tries, 5))::int) where tenant_id = d.tenant_id;
        end if;
        out := out || (select jsonb_build_array(jsonb_build_object('id', d.tenant_id, 'do', what,
            'token', d.token, 'folder', d.folder_id, 'folder_name', left(i.name, 80) || ' · Admission Tracker',
            -- taking the permission back at Google would also stop another institution on the same account
            'revoke', not exists (select 1 from private.drives o where o.account = d.account and o.tenant_id <> d.tenant_id))
            || case when what = 'files' then private.drive_batch(d.tenant_id, d.account) else '{}' end)
            from public.institutions i where i.id = d.tenant_id);
    end loop;
    return out;
end
$$;

-- One file is in Drive, or did not get there. p_folders: the lead's folders that were used ({lead, papers}).
create or replace function public.drive_file_done(p_id uuid, p_file text default null, p_folders jsonb default null,
    p_error text default null, p_problem text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    f public.lead_files;
    d private.drives;
begin
    select * into f from public.lead_files where id = p_id for update;
    if f.id is null then
        return;
    end if;
    select * into d from private.drives where tenant_id = f.institution_id;
    if d.tenant_id is null then
        return;
    end if;
    insert into private.drive_folders (lead_id, account, kind, tenant_id, folder_id)
    select f.lead_id, d.account, x.key, f.institution_id, x.value from jsonb_each_text(coalesce(p_folders, '{}')) x
    where x.key in ('lead', 'papers') and x.value <> ''
    on conflict (lead_id, account, kind) do update set folder_id = excluded.folder_id;
    if p_file is not null then
        if f.deleted_at is not null then
            -- removed while it was on its way
            insert into private.drive_trash (tenant_id, account, file_id) values (f.institution_id, d.account, p_file) on conflict do nothing;
        elsif f.storage_path is not null then
            update public.lead_files set drive_file_id = p_file, drive_account = d.account, storage_path = null, error = null where id = f.id;
        end if;
        if d.state = 'full' then
            update private.drives set state = 'ready', error = null where tenant_id = d.tenant_id;
        end if;
        return;
    end if;
    if p_problem in ('auth', 'full') then
        -- not the file's fault: it waits as long as it takes
        update public.lead_files set tries = 0, next_at = now() + interval '30 minutes', error = left(p_error, 300) where id = f.id;
    elsif p_problem = 'gone' then
        -- somebody removed a folder in Drive: forget the folders, look at the main one again, then try once more
        delete from private.drive_folders where lead_id = f.lead_id;
        update public.lead_files set next_at = now(), error = left(p_error, 300) where id = f.id;
        update private.drives set state = 'working', next_at = now(), tries = 0 where tenant_id = d.tenant_id and state in ('ready', 'full');
    else
        update public.lead_files set error = left(p_error, 300) where id = f.id;
    end if;
end
$$;

create or replace function public.drive_trashed(p_id uuid, p_files text[])
returns void
language sql
security definer
set search_path = ''
as $$
    delete from private.drive_trash where tenant_id = p_id and file_id = any (p_files)
$$;

-- p_do = files: the round is over. Files that waited for a new sign-in or for space go on at once after a good check.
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
    elsif p_do = 'check' then
        update private.drives set state = 'ready', error = null, tries = 0, checked_at = now(), folder_id = coalesce(p_folder, folder_id),
            email = coalesce(left(p_email, 320), email) where tenant_id = p_id;
        update public.lead_files set next_at = now(), tries = case when tries >= 8 then 1 else tries end
        where institution_id = p_id and storage_path is not null and deleted_at is null;
    end if;
end
$$;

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
    delete from public.lead_files where deleted_at < now() - interval '30 days';
    delete from private.drive_trash where created_at < now() - interval '90 days';
    return n;
end
$$;

revoke execute on function private.lead_files_gone(), private.leads_files_merge(), private.files_on(uuid), private.files_view_all(uuid),
    private.my_file(uuid), private.lead_folder_name(public.leads), private.drive_files_due(uuid), private.drive_batch(uuid, text)
    from public, anon, authenticated;
revoke execute on function public.lead_files_list(uuid), public.lead_file_add(uuid, uuid, text, text, integer, text, uuid),
    public.lead_file_delete(uuid), public.lead_files_zip(uuid), public.lead_file_open(uuid) from public, anon;
grant execute on function public.lead_files_list(uuid), public.lead_file_add(uuid, uuid, text, text, integer, text, uuid),
    public.lead_file_delete(uuid), public.lead_files_zip(uuid), public.lead_file_open(uuid) to authenticated;
revoke execute on function public.drive_file_where(uuid), public.drive_file_done(uuid, text, jsonb, text, text),
    public.drive_trashed(uuid, text[]) from public, anon, authenticated;
grant execute on function public.drive_file_where(uuid), public.drive_file_done(uuid, text, jsonb, text, text),
    public.drive_trashed(uuid, text[]) to service_role;
