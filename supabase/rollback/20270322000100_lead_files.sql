-- Undoes 20270322000100_lead_files.sql. Files that are already in somebody's Drive stay there; files on their way are lost.
drop trigger if exists leads_files_merge on public.leads;
insert into private.media_trash (storage_path) select storage_path from public.lead_files where storage_path is not null on conflict do nothing;
drop function if exists public.drive_trashed(uuid, text[]), public.drive_file_done(uuid, text, jsonb, text, text), public.drive_file_where(uuid),
    public.lead_file_open(uuid), public.lead_files_zip(uuid), public.lead_file_delete(uuid),
    public.lead_file_add(uuid, uuid, text, text, integer, text, uuid), public.lead_files_list(uuid);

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
begin
    if inst is null or not public.can_write() or not private.voice_on(inst) or cardinality(part) <> 3 or part[1] <> inst::text
       or part[2] !~ '^[0-9a-f-]{36}$' or part[3] !~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\.m4a$' then
        return false;
    end if;
    return exists (
        select 1 from public.leads l where l.id = private.media_lead(part[2]::uuid) and l.deleted_at is null
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at));
exception when invalid_text_representation then
    return false;
end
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
    return n;
end
$$;


drop function if exists private.drive_batch(uuid, text), private.drive_files_due(uuid), private.my_file(uuid), private.files_view_all(uuid),
    private.files_on(uuid), private.lead_folder_name(public.leads), private.leads_files_merge();
drop table if exists private.drive_folders, private.drive_trash, public.lead_files;
drop function if exists private.lead_files_gone();
delete from public.lead_activity where action in ('file_added', 'file_deleted', 'files_downloaded');
do $$
begin
    if to_regclass('storage.buckets') is not null then
        update storage.buckets set file_size_limit = 20971520, allowed_mime_types = array['audio/mp4'] where id = 'lead-media';
    end if;
end
$$;
