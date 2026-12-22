-- D316: on the self-service page the applicant fills in the rest of the form and sends papers; staff check
-- each paper (§6.4.4 2-3, §6.4.5).

update public.setting_definitions set
    schema = jsonb_set(jsonb_set(schema::jsonb, '{properties,form_on}', '{"type": "boolean"}'), '{properties,papers_on}', '{"type": "boolean"}'),
    default_value = default_value || '{"form_on": true, "papers_on": true}'
where key = 'self_service';

insert into public.notification_kinds (key, group_key, switchable, sort, title_en, title_bn, module_key) values
    ('self_service', 'admission', true, 131, 'Applicant self-service', 'আবেদনকারীর নিজের কাজ', 'self_service');

alter table public.form_layouts drop constraint form_layouts_form_key_check;
alter table public.form_layouts add constraint form_layouts_form_key_check check (form_key in ('add_lead', 'edit_lead',
    'admission', 'guardian', 'payment', 'public_apply', 'public_refer', 'test_marks', 'self_form'));

-- What the applicant has typed so far, and when it was sent. Sent answers go to the lead and lock the form.
create table public.self_forms (
    lead_id uuid primary key references public.leads (id) on delete cascade,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    draft jsonb not null default '{}' check (jsonb_typeof(draft) = 'object' and pg_column_size(draft) <= 32768),
    saved_at timestamptz,
    submitted_at timestamptz,
    reopened_at timestamptz,
    reopened_by uuid references auth.users (id) on delete set null
);
create index self_forms_inst_idx on public.self_forms (institution_id);
alter table public.self_forms enable row level security;
revoke all on public.self_forms from public, anon, authenticated;

-- Papers the applicant sent, in the private bucket applicant-papers as <institution>/<lead>/<random>.<type>.
create table public.lead_paper_files (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    paper_id uuid not null references public.admission_papers (id) on delete cascade,
    storage_path text not null unique,
    name text not null check (length(name) between 1 and 120),
    mime text not null check (mime in ('image/jpeg', 'image/png', 'image/webp', 'application/pdf')),
    size_bytes integer not null check (size_bytes between 1 and 4194304),
    status text not null default 'uploading' check (status in ('uploading', 'waiting', 'accepted', 'rejected')),
    reject_reason text check (length(reject_reason) <= 200),
    created_at timestamptz not null default now(),
    reviewed_at timestamptz,
    reviewed_by uuid references auth.users (id) on delete set null
);
create index lead_paper_files_lead_idx on public.lead_paper_files (lead_id, paper_id, created_at desc);
create index lead_paper_files_inst_idx on public.lead_paper_files (institution_id, created_at desc);
alter table public.lead_paper_files enable row level security;
revoke all on public.lead_paper_files from public, anon, authenticated;

-- Files whose row is gone (the lead was deleted for good, or the applicant took it back): the upload function removes them.
-- lint: platform-table paper_files_trash
create table private.paper_files_trash (
    storage_path text primary key,
    created_at timestamptz not null default now()
);
alter table private.paper_files_trash enable row level security;

create or replace function private.paper_file_gone()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into private.paper_files_trash (storage_path) values (old.storage_path) on conflict do nothing;
    return null;
end
$$;
create trigger lead_paper_files_gone after delete on public.lead_paper_files
    for each row execute function private.paper_file_gone();

-- The papers follow a merge to the lead that stays.
create or replace function private.leads_paper_files_merge()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.lead_paper_files set lead_id = new.merged_into where lead_id = new.id;
    return null;
end
$$;
create trigger leads_paper_files_merge after update of merged_into on public.leads
    for each row when (new.merged_into is not null and old.merged_into is null) execute function private.leads_paper_files_merge();

-- Members open a paper when they can see its lead.
create or replace function public.paper_file_ok(p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.is_active_member() and exists (
        select 1 from public.lead_paper_files f join public.leads l on l.id = f.lead_id
        where f.storage_path = p_name and f.institution_id = public.current_institution_id() and f.status <> 'uploading'
          and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at))
$$;

do $$
begin
    if to_regclass('storage.buckets') is not null then
        insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
        values ('applicant-papers', 'applicant-papers', false, 4194304,
            array['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
        on conflict (id) do nothing;
        execute $p$
            create policy applicant_papers_read on storage.objects for select to authenticated
            using (bucket_id = 'applicant-papers' and (select public.paper_file_ok(name)))
        $p$;
    end if;
end
$$;

-- The page names papers and files by a key that means nothing outside this link.
create or replace function private.self_paper_key(p_link uuid, p_id uuid)
returns text
language sql
immutable
set search_path = ''
as $$
    select left(private.sha256_hex(p_link::text || ':' || p_id::text), 20)
$$;

-- A notice to the lead's person, one of a kind per lead in ten minutes.
create or replace function private.self_notice(p_lead uuid, p_what text, p_en text, p_bn text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads;
begin
    select * into l from public.leads where id = p_lead;
    if l.assigned_to is null then
        return;
    end if;
    perform private.notify_i18n(l.institution_id, l.assigned_to, 'self_service',
        jsonb_build_object('en', jsonb_build_object('title', '🔗 ' || p_en, 'body', l.name),
                           'bn', jsonb_build_object('title', '🔗 ' || p_bn, 'body', l.name)),
        jsonb_build_object('lead_id', l.id),
        'self:' || p_what || ':' || l.id || ':' || floor(extract(epoch from now()) / 600)::bigint, false);
end
$$;

-- The lead of an unlocked browser, or null.
create or replace function private.self_open_lead(p_token text, p_session text)
returns public.leads
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    k public.self_service_links := private.self_link(p_token);
    l public.leads;
begin
    if k.id is null or not private.self_session_ok(k.id, p_session) then
        return null;
    end if;
    select * into l from public.leads where id = k.lead_id;
    return l;
end
$$;

-- ---------------------------------------------------------------------------
-- The form
-- ---------------------------------------------------------------------------

create or replace function private.self_form_hidden(p_institution_id uuid)
returns text[]
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(array_agg(x ->> 'key'), '{}')
    from public.form_layouts y, jsonb_array_elements(y.layout -> 'sections') s, jsonb_array_elements(coalesce(s -> 'fields', '[]')) x
    where y.institution_id = p_institution_id and y.form_key = 'self_form' and y.level_id is null and y.status = 'published'
      and coalesce((x ->> 'hidden')::boolean, false) and x ->> 'key' <> 'name'
$$;

create or replace function public.self_form(p_token text, p_session text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    l public.leads := private.self_open_lead(p_token, p_session);
    f public.self_forms;
    own jsonb;
    vals jsonb;
begin
    if l.id is null then
        return jsonb_build_object('ok', false, 'error', 'code');
    end if;
    if l.admitted_at is not null or not (private.self_cfg(l.institution_id) ->> 'form_on')::boolean then
        return jsonb_build_object('ok', false, 'error', 'closed');
    end if;
    select * into f from public.self_forms where lead_id = l.id;
    own := private.form_public_fields(l.institution_id, 'self_form');
    vals := jsonb_strip_nulls(jsonb_build_object('name', l.name, 'alt_phone', l.alt_phone, 'whatsapp', l.whatsapp_number, 'email', l.email,
        'area', l.area, 'workplace', l.workplace, 'guardian_name', l.guardian_name, 'guardian_relation', l.guardian_relation,
        'guardian_phone', l.guardian_phone));
    -- only what this form shows leaves the server
    select coalesce(jsonb_object_agg(v.key, v.value), '{}') into vals from jsonb_each(vals) v
    where not v.key = any (private.self_form_hidden(l.institution_id));
    return jsonb_build_object('ok', true,
        'submitted', f.submitted_at is not null,
        'saved_at', f.saved_at,
        'fields', (select jsonb_agg(jsonb_build_object('key', b.key,
                       'required', b.key = 'name' or exists (select 1 from public.form_layouts y, jsonb_array_elements(y.layout -> 'sections') s,
                           jsonb_array_elements(coalesce(s -> 'fields', '[]')) x
                           where y.institution_id = l.institution_id and y.form_key = 'self_form' and y.level_id is null
                             and y.status = 'published' and x ->> 'key' = b.key and coalesce((x ->> 'required')::boolean, false))) order by b.n)
                   from unnest(private.form_builtin_fields('self_form')) with ordinality b(key, n)
                   where not b.key = any (private.self_form_hidden(l.institution_id))),
        'custom_fields', own,
        -- the draft goes over what the lead already has
        'values', vals || case when f.submitted_at is null then coalesce(f.draft - 'custom', '{}') else '{}' end,
        'custom', (select coalesce(jsonb_object_agg(d ->> 'key', l.custom -> (d ->> 'key')) filter (where l.custom ? (d ->> 'key')), '{}')
                   from jsonb_array_elements(own) d)
                  || case when f.submitted_at is null then coalesce(f.draft -> 'custom', '{}') else '{}' end);
end
$$;

-- Saves the draft, or sends the form: then the answers go to the lead and the form locks.
create or replace function public.self_form_save(p_token text, p_session text, p_values jsonb, p_submit boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.self_open_lead(p_token, p_session);
    f public.self_forms;
    clean jsonb := '{}';
    own jsonb;
    mine jsonb;
    k text;
    v text;
    filled text[] := '{}';
begin
    if l.id is null then
        return jsonb_build_object('ok', false, 'error', 'code');
    end if;
    if l.admitted_at is not null or not (private.self_cfg(l.institution_id) ->> 'form_on')::boolean then
        return jsonb_build_object('ok', false, 'error', 'closed');
    end if;
    if p_values is null or jsonb_typeof(p_values) <> 'object' or pg_column_size(p_values) > 30000 then
        return jsonb_build_object('ok', false, 'error', 'invalid');
    end if;
    insert into public.self_forms (lead_id, institution_id) values (l.id, l.institution_id) on conflict do nothing;
    select * into f from public.self_forms where lead_id = l.id for update;
    if f.submitted_at is not null then
        return jsonb_build_object('ok', false, 'error', 'locked');
    end if;
    foreach k in array private.form_builtin_fields('self_form') loop
        continue when k = any (private.self_form_hidden(l.institution_id)) or jsonb_typeof(p_values -> k) is distinct from 'string';
        v := left(regexp_replace(btrim(p_values ->> k), '[[:cntrl:]]+', ' ', 'g'), case when k = 'name' then 80 else 200 end);
        clean := clean || jsonb_build_object(k, v);
    end loop;
    if jsonb_typeof(p_values -> 'custom') = 'object' then
        mine := p_values -> 'custom';
    end if;
    if not coalesce(p_submit, false) then
        update public.self_forms set draft = clean || jsonb_build_object('custom', coalesce(mine, '{}')), saved_at = now() where lead_id = l.id;
        return jsonb_build_object('ok', true, 'saved_at', now());
    end if;

    if coalesce(clean ->> 'name', '') = '' then
        return jsonb_build_object('ok', false, 'error', 'name');
    end if;
    if private.form_missing(l.institution_id, 'self_form', clean) is not null then
        return jsonb_build_object('ok', false, 'error', 'required');
    end if;
    foreach k in array array['alt_phone', 'guardian_phone'] loop
        if coalesce(clean ->> k, '') <> '' then
            if public.bd_mobile(clean ->> k) is null then
                return jsonb_build_object('ok', false, 'error', 'phone', 'field', k);
            end if;
            clean := clean || jsonb_build_object(k, public.bd_mobile(clean ->> k));
        end if;
    end loop;
    if coalesce(clean ->> 'email', '') <> '' and clean ->> 'email' !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
        return jsonb_build_object('ok', false, 'error', 'email', 'field', 'email');
    end if;
    own := coalesce(private.form_custom_values(l.institution_id, 'self_form', coalesce(mine, '{}')), '{}');
    if exists (select 1 from jsonb_array_elements(private.form_public_fields(l.institution_id, 'self_form')) d
               where (d ->> 'required')::boolean and private.form_shows(d -> 'show_if', own)
                 and (own -> (d ->> 'key') is null or own ->> (d ->> 'key') in ('', '[]'))) then
        return jsonb_build_object('ok', false, 'error', 'required');
    end if;
    -- an empty answer never wipes what the office has
    select coalesce(jsonb_object_agg(e.key, e.value), '{}') into clean from jsonb_each(clean) e where e.value #>> '{}' <> '';
    begin
        update public.leads x set
            name = coalesce(clean ->> 'name', x.name),
            alt_phone = coalesce(clean ->> 'alt_phone', x.alt_phone),
            whatsapp_number = coalesce(clean ->> 'whatsapp', x.whatsapp_number),
            email = coalesce(clean ->> 'email', x.email),
            area = coalesce(clean ->> 'area', x.area),
            workplace = coalesce(clean ->> 'workplace', x.workplace),
            guardian_name = coalesce(clean ->> 'guardian_name', x.guardian_name),
            guardian_relation = coalesce(clean ->> 'guardian_relation', x.guardian_relation),
            guardian_phone = coalesce(clean ->> 'guardian_phone', x.guardian_phone),
            custom = x.custom || own
        where x.id = l.id;
    exception when invalid_parameter_value or check_violation or unique_violation then
        return jsonb_build_object('ok', false, 'error', 'invalid');
    end;
    filled := array(select jsonb_object_keys(clean) union all select jsonb_object_keys(own));
    update public.self_forms set draft = '{}', saved_at = now(), submitted_at = now() where lead_id = l.id;
    insert into public.lead_activity (institution_id, lead_id, action, details)
    values (l.institution_id, l.id, 'self_form_submitted', jsonb_build_object('fields', to_jsonb(filled)));
    perform private.self_notice(l.id, 'form', 'An applicant completed the form', 'আবেদনকারী ফর্ম পূরণ করেছেন');
    return jsonb_build_object('ok', true, 'submitted', true);
end
$$;

-- Staff let the applicant change a form that was already sent.
create or replace function public.self_form_reopen(p_lead uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.self_staff_lead(p_lead);
begin
    update public.self_forms set submitted_at = null, reopened_at = now(), reopened_by = auth.uid()
    where lead_id = l.id and submitted_at is not null;
    if found then
        insert into public.lead_activity (institution_id, lead_id, user_id, action)
        values (l.institution_id, l.id, auth.uid(), 'self_form_reopened');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Papers: the Edge Function self-upload calls these with the service key
-- ---------------------------------------------------------------------------

create or replace function public.self_upload_begin(p_token text, p_session text, p_paper text, p_name text, p_mime text, p_size integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.self_open_lead(p_token, p_session);
    link uuid;
    p public.admission_papers;
    fid uuid := gen_random_uuid();
    path text;
begin
    if l.id is null then
        return jsonb_build_object('ok', false, 'error', 'code');
    end if;
    if l.admitted_at is not null or not (private.self_cfg(l.institution_id) ->> 'papers_on')::boolean then
        return jsonb_build_object('ok', false, 'error', 'closed');
    end if;
    if p_mime is null or p_mime not in ('image/jpeg', 'image/png', 'image/webp', 'application/pdf') then
        return jsonb_build_object('ok', false, 'error', 'type');
    end if;
    if p_size is null or p_size not between 1 and 4194304 then
        return jsonb_build_object('ok', false, 'error', 'size');
    end if;
    select k.id into link from public.self_service_links k where k.token_hash = private.sha256_hex(p_token);
    select x.* into p from public.admission_papers x
    where x.institution_id = l.institution_id and x.is_active and private.self_paper_key(link, x.id) = p_paper
      and (cardinality(x.course_ids) = 0 or x.course_ids && private.paper_courses(l.id));
    if p.id is null then
        return jsonb_build_object('ok', false, 'error', 'paper');
    end if;
    if exists (select 1 from public.lead_papers where lead_id = l.id and paper_id = p.id) then
        return jsonb_build_object('ok', false, 'error', 'done');
    end if;
    -- one at a time per lead, so that the limits hold
    perform 1 from public.leads where id = l.id for update;
    -- an upload that never finished does not count
    delete from public.lead_paper_files where lead_id = l.id and status = 'uploading' and created_at < now() - interval '10 minutes';
    if (select count(*) from public.lead_paper_files where lead_id = l.id and paper_id = p.id and status in ('uploading', 'waiting')) >= 3 then
        return jsonb_build_object('ok', false, 'error', 'paper_full');
    end if;
    if (select count(*) from public.lead_paper_files where lead_id = l.id) >= 30
       or (select count(*) from public.lead_paper_files where lead_id = l.id and created_at > now() - interval '1 day') >= 20 then
        return jsonb_build_object('ok', false, 'error', 'too_many');
    end if;
    path := l.institution_id || '/' || l.id || '/' || fid || case p_mime when 'image/jpeg' then '.jpg' when 'image/png' then '.png'
        when 'image/webp' then '.webp' else '.pdf' end;
    insert into public.lead_paper_files (id, institution_id, lead_id, paper_id, storage_path, name, mime, size_bytes)
    values (fid, l.institution_id, l.id, p.id, path,
        coalesce(nullif(left(btrim(regexp_replace(coalesce(p_name, ''), '[[:cntrl:]/\\"<>]+', ' ', 'g')), 120), ''), 'file'), p_mime, p_size);
    return jsonb_build_object('ok', true, 'id', fid, 'path', path);
end
$$;

-- After the upload: the file waits for a check, or its row goes. Gives back files to remove from the bucket.
create or replace function public.self_upload_done(p_id uuid, p_ok boolean)
returns text[]
language plpgsql
security definer
set search_path = ''
as $$
declare
    f public.lead_paper_files;
    paper public.admission_papers;
begin
    if p_ok then
        update public.lead_paper_files set status = 'waiting' where id = p_id and status = 'uploading' returning * into f;
        if f.id is not null then
            select * into paper from public.admission_papers where id = f.paper_id;
            insert into public.lead_activity (institution_id, lead_id, action, details)
            values (f.institution_id, f.lead_id, 'self_paper_uploaded', jsonb_build_object('paper_id', f.paper_id, 'paper', paper.name));
            perform private.self_notice(f.lead_id, 'paper', 'An applicant sent papers to check', 'আবেদনকারী কাগজ পাঠিয়েছেন, দেখে নিন');
        end if;
    else
        delete from public.lead_paper_files where id = p_id and status = 'uploading';
    end if;
    return array(select storage_path from private.paper_files_trash order by created_at limit 20);
end
$$;

create or replace function public.self_upload_trashed(p_paths text[])
returns void
language sql
security definer
set search_path = ''
as $$
    delete from private.paper_files_trash where storage_path = any (p_paths)
$$;

-- The applicant takes back a file nobody has checked yet.
create or replace function public.self_file_remove(p_token text, p_session text, p_file text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.self_open_lead(p_token, p_session);
    link uuid;
begin
    if l.id is null then
        return jsonb_build_object('ok', false, 'error', 'code');
    end if;
    select k.id into link from public.self_service_links k where k.token_hash = private.sha256_hex(p_token);
    delete from public.lead_paper_files f where f.lead_id = l.id and f.status = 'waiting' and private.self_paper_key(link, f.id) = p_file;
    return jsonb_build_object('ok', found, 'error', case when not found then 'gone' end);
end
$$;

-- Staff check a paper. Accepted: the paper is ticked as a photocopy (when it was not yet). Sent back: the applicant sees why.
create or replace function public.paper_file_review(p_id uuid, p_accept boolean, p_reason text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    f public.lead_paper_files;
    l public.leads;
    why text := nullif(left(btrim(coalesce(p_reason, '')), 200), '');
    paper text;
begin
    if not public.can_write() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    select * into f from public.lead_paper_files where id = p_id and institution_id = public.current_institution_id();
    if f.id is null then
        raise exception 'The applicant took this file back.' using errcode = 'P0002';
    end if;
    l := private.pipeline_lead(f.lead_id);
    select * into f from public.lead_paper_files where id = p_id for update;
    if f.status is distinct from 'waiting' then
        raise exception 'This file was already checked.' using errcode = '22023';
    end if;
    if not p_accept and why is null then
        raise exception 'Say what is wrong, so that the applicant can fix it.' using errcode = '22023';
    end if;
    update public.lead_paper_files set status = case when p_accept then 'accepted' else 'rejected' end,
        reject_reason = case when not p_accept then why end, reviewed_at = now(), reviewed_by = auth.uid()
    where id = f.id;
    if p_accept then
        if exists (select 1 from public.lead_papers where lead_id = l.id and paper_id = f.paper_id) then
            return jsonb_build_object('missing', private.papers_missing(l.id));
        end if;
        return public.set_lead_paper(l.id, f.paper_id, '{"status": "received", "copy_type": "photocopy"}');
    end if;
    select name into paper from public.admission_papers where id = f.paper_id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (l.institution_id, l.id, auth.uid(), 'paper_file_rejected', jsonb_build_object('paper', paper, 'reason', why));
    return jsonb_build_object('missing', private.papers_missing(l.id));
end
$$;

create or replace function public.forms_overview()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.is_active_member() or not public.has_permission('config.forms') then
        raise exception 'You don''t have permission to change forms.' using errcode = '42501';
    end if;
    return (
        select jsonb_agg(jsonb_build_object(
                'form_key', k.key,
                'version', coalesce(l.version, 0),
                'updated_at', l.updated_at,
                'by', p.full_name,
                'hidden', coalesce((select count(*) from jsonb_array_elements(l.layout -> 'sections') s,
                    jsonb_array_elements(coalesce(s -> 'fields', '[]')) x where coalesce((x ->> 'hidden')::boolean, false)), 0),
                'required', coalesce((select count(*) from jsonb_array_elements(l.layout -> 'sections') s,
                    jsonb_array_elements(coalesce(s -> 'fields', '[]')) x where coalesce((x ->> 'required')::boolean, false)), 0),
                'protection', case when k.key in ('public_apply', 'public_refer') then private.form_protection(inst, k.key) end)
            order by k.n)
        from unnest(array['add_lead', 'edit_lead', 'admission', 'guardian', 'payment', 'public_apply', 'public_refer', 'self_form']) with ordinality k(key, n)
        left join public.form_layouts l on l.institution_id = inst and l.form_key = k.key and l.level_id is null
            and l.status = 'published'
        left join public.profiles p on p.id = l.updated_by);
end
$$;

create or replace function private.form_builtin_fields(p_form_key text)
returns text[]
language sql
immutable
set search_path = ''
as $$
    select case
        when p_form_key in ('add_lead', 'edit_lead') then array['name', 'phone', 'branch', 'department', 'course', 'source',
            'rating', 'referred_by', 'alt_phone', 'email', 'area', 'workplace', 'guardian', 'notes']
        when p_form_key = 'public_apply' then array['name', 'phone', 'branch', 'course', 'education', 'call_time', 'area', 'note']
        when p_form_key = 'public_refer' then array['name', 'phone', 'course', 'education', 'call_time', 'area', 'note']
        when p_form_key = 'admission' then array['course', 'admitted_at', 'note']
        when p_form_key = 'guardian' then array['relation', 'name', 'phone', 'whatsapp', 'occupation', 'nid']
        when p_form_key = 'payment' then array['amount', 'method', 'paid_at', 'note']
        when p_form_key = 'self_form' then array['name', 'alt_phone', 'whatsapp', 'email', 'area', 'workplace',
            'guardian_name', 'guardian_relation', 'guardian_phone']
        else array[]::text[]
    end
$$;

create or replace function public.form_settings(p_form_key text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.form_layouts;
begin
    if not public.is_active_member() or not public.has_permission('config.forms') then
        raise exception 'You don''t have permission to change forms.' using errcode = '42501';
    end if;
    if p_form_key not in ('add_lead', 'edit_lead', 'admission', 'guardian', 'payment', 'public_apply', 'public_refer', 'self_form') then
        raise exception 'This form cannot be changed here yet.' using errcode = '22023';
    end if;
    select * into l from public.form_layouts
    where institution_id = inst and form_key = p_form_key and level_id is null and status = 'published';
    return jsonb_build_object(
        'form_key', p_form_key,
        'version', coalesce(l.version, 0),
        'updated_at', l.updated_at,
        'by', (select full_name from public.profiles where id = l.updated_by),
        'layout', l.layout,
        'protection', case when p_form_key in ('public_apply', 'public_refer') then private.form_protection(inst, p_form_key) end,
        'system_fields', to_jsonb(private.form_system_fields(p_form_key)),
        'builtin_fields', to_jsonb(private.form_builtin_fields(p_form_key)),
        'show_only', to_jsonb(private.form_show_only_fields(p_form_key)),
        'sms_ready', private.sms_provider_ready(inst),
        'captcha_ready', false,
        'slug', (select slug from public.institutions where id = inst));
end
$$;

create or replace function public.self_info(p_token text, p_session text default null, p_user_agent text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    k public.self_service_links := private.self_link(p_token);
    l public.leads;
    cfg jsonb;
    unlocked boolean;
    brand jsonb;
    cur public.pipeline_stages;
    course uuid;
    papers jsonb;
    pay jsonb;
    offer jsonb;
    can_upload boolean;
    form public.self_forms;
    out jsonb;
begin
    if k.id is null then
        return jsonb_build_object('active', false);
    end if;
    select * into l from public.leads where id = k.lead_id;
    cfg := private.self_cfg(k.institution_id);
    unlocked := private.self_session_ok(k.id, p_session);
    -- link previews only look; they are not counted as opens
    if coalesce(p_user_agent, '') !~* '(whatsapp|facebookexternalhit|bot|preview|slack|telegram)' then
        update public.self_service_links set opens = opens + 1, last_opened_at = now() where id = k.id;
        if k.last_opened_at is null
           or (k.last_opened_at at time zone 'Asia/Dhaka')::date < (now() at time zone 'Asia/Dhaka')::date then
            insert into public.lead_activity (institution_id, lead_id, action, details)
            values (k.institution_id, l.id, 'self_opened', '{}');
        end if;
    end if;
    brand := coalesce(private.setting(k.institution_id, 'branding'), '{}');
    select * into cur from public.pipeline_stages where id = l.stage_id;
    course := coalesce(l.admitted_course_id, l.pipeline_course_id, l.course_ids[1]);
    out := jsonb_strip_nulls(jsonb_build_object(
        'active', true,
        'unlocked', unlocked,
        'need_code', coalesce((cfg ->> 'require_otp_all')::boolean, false) and not unlocked,
        'institution', (select name from public.institutions where id = k.institution_id),
        'short_name', nullif(brand ->> 'short_name', ''),
        'phone', nullif(brand ->> 'phone', ''),
        'address', nullif(brand ->> 'address', ''),
        'first_name', split_part(btrim(l.name), ' ', 1),
        'counsellor', (select nullif(split_part(btrim(p.full_name), ' ', 1), '') from public.profiles p where p.id = l.assigned_to),
        'expires_at', k.expires_at,
        'targets', (select coalesce(jsonb_agg(jsonb_build_object('key', t.key, 'masked', private.mask_phone(t.phone))), '[]')
                    from private.self_targets(l.id) t)));
    if coalesce((cfg ->> 'require_otp_all')::boolean, false) and not unlocked then
        return out;
    end if;
    out := out || jsonb_strip_nulls(jsonb_build_object(
        'course', (select jsonb_build_object('name', c.name, 'name_bn', c.name_bn) from public.courses c where c.id = course),
        'year', (select y.name from public.academic_years y where y.id = l.academic_year_id),
        'admitted', l.admitted_at is not null and l.cancelled_at is null,
        'student_ref', case when unlocked and l.admitted_at is not null then l.student_ref end,
        'steps', (select coalesce(jsonb_agg(jsonb_build_object('name', s.name, 'name_bn', s.name_bn,
                      'state', case when l.admitted_at is not null or s.sort_order < cur.sort_order then 'done'
                                    when s.id = cur.id then 'current' else 'todo' end) order by s.sort_order), '[]')
                  from public.pipeline_stages s
                  where s.institution_id = k.institution_id and s.is_active and s.kind in ('open', 'won')
                    and (s.course_ids is null or cardinality(s.course_ids) = 0 or l.pipeline_course_id = any (s.course_ids)))));
    can_upload := unlocked and l.admitted_at is null and (cfg ->> 'papers_on')::boolean;
    -- what is still to do; the papers and the payment need an unlocked browser
    select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('name', p.name, 'name_bn', p.name_bn,
               'about', p.description,
               'key', case when can_upload and lp.status is null then private.self_paper_key(k.id, p.id) end,
               'reason', case when lp.status is null and f.waiting = 0 then f.reason end,
               'files', case when unlocked and lp.status is null then f.files end,
               'state', coalesce(lp.status, case when f.waiting > 0 then 'waiting' when f.reason is not null then 'rejected'
                   when p.is_required then 'missing' else 'optional' end))) order by p.sort_order, p.name), '[]')
    into papers
    from public.admission_papers p
    left join public.lead_papers lp on lp.paper_id = p.id and lp.lead_id = l.id 
    left join lateral (
        select count(*) filter (where x.status = 'waiting') as waiting,
            (array_agg(x.reject_reason order by x.created_at desc) filter (where x.status = 'rejected'))[1] as reason,
            jsonb_agg(jsonb_build_object('key', private.self_paper_key(k.id, x.id), 'name', x.name) order by x.created_at)
                filter (where x.status = 'waiting') as files
        from public.lead_paper_files x where x.lead_id = l.id and x.paper_id = p.id) f on true
    where p.institution_id = k.institution_id and p.is_active
      and (cardinality(p.course_ids) = 0 or p.course_ids && l.course_ids or course = any (p.course_ids));
    select jsonb_build_object('head', x.head, 'amount', x.amount, 'expires_at', x.expires_at,
               'token', case when unlocked then x.token end)
    into pay
    from public.payment_links x where x.lead_id = l.id and x.status = 'open' and x.expires_at > now()
    order by x.created_at desc limit 1;
    select jsonb_build_object('result', e ->> 'status', 'confirm_by', m.offer_until)
    into offer
    from public.merit_lists m cross join lateral jsonb_array_elements(m.list) e
    where m.institution_id = k.institution_id and m.is_current and e ->> 'lead_id' = l.id::text
      and e ->> 'status' in ('selected', 'waitlist')
    order by m.published_at desc limit 1;
    select * into form from public.self_forms where lead_id = l.id;
    return out || jsonb_strip_nulls(jsonb_build_object(
        'form', case when l.admitted_at is null and (cfg ->> 'form_on')::boolean then
            case when form.submitted_at is not null then 'submitted' when form.saved_at is not null then 'draft' else 'todo' end end,
        'papers_missing', (select count(*) from jsonb_array_elements(papers) e where e ->> 'state' in ('missing', 'rejected')),
        'papers', case when unlocked then papers end,
        'payment', pay,
        'offer', case when l.admitted_at is null then offer end));
end
$$;

create or replace function public.self_link_status(p_lead uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    k public.self_service_links;
begin
    select * into l from public.leads where id = p_lead and institution_id = inst and deleted_at is null;
    if l.id is null or not public.is_active_member() then
        raise exception 'This lead is not available.' using errcode = 'P0002';
    end if;
    select * into k from public.self_service_links where lead_id = l.id and revoked_at is null and expires_at > now();
    return jsonb_build_object(
        'on', private.module_enabled(inst, 'self_service'),
        'can_send', public.can_write() and public.can_edit_lead(inst, l.assigned_to),
        'active', k.id is not null,
        'created_at', k.created_at,
        'expires_at', k.expires_at,
        'last_opened_at', k.last_opened_at,
        'opens', coalesce(k.opens, 0),
        'form', (select case when f.submitted_at is not null then 'submitted' else 'draft' end from public.self_forms f
                 where f.lead_id = l.id and f.saved_at is not null),
        'form_at', (select coalesce(f.submitted_at, f.saved_at) from public.self_forms f where f.lead_id = l.id),
        'files_waiting', (select count(*) from public.lead_paper_files f where f.lead_id = l.id and f.status = 'waiting'),
        'sessions', (select coalesce(jsonb_agg(jsonb_build_object('at', s.otp_verified_at, 'phone', s.phone_used,
                         'device', s.user_agent, 'active', s.ended_at is null and s.expires_at > now()) order by s.otp_verified_at desc), '[]')
                     from (select s.* from public.self_service_sessions s join public.self_service_links x on x.id = s.link_id
                           where x.lead_id = l.id order by s.otp_verified_at desc limit 20) s));
end
$$;

create or replace function public.lead_papers(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    courses uuid[];
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    courses := private.paper_courses(l.id);
    return (
        with x as (
            select p.*, lp.status, lp.copy_type, lp.kept_at, lp.note, lp.received_at, lp.returned_at,
                rb.full_name as received_name, tb.full_name as returned_name, f.files,
                p.is_active and (cardinality(p.course_ids) = 0 or p.course_ids && courses) as applies
            from public.admission_papers p
            left join public.lead_papers lp on lp.lead_id = l.id and lp.paper_id = p.id
            left join public.profiles rb on rb.id = lp.received_by
            left join public.profiles tb on tb.id = lp.returned_by
            left join lateral (select jsonb_agg(jsonb_build_object('id', y.id, 'name', y.name, 'mime', y.mime, 'size', y.size_bytes,
                    'path', y.storage_path, 'status', y.status, 'reason', y.reject_reason, 'at', y.created_at,
                    'by', (select pr.full_name from public.profiles pr where pr.id = y.reviewed_by)) order by y.created_at desc) as files
                from public.lead_paper_files y where y.lead_id = l.id and y.paper_id = p.id and y.status <> 'uploading') f on true
            where p.institution_id = inst
        )
        select jsonb_build_object(
            'kept_at', (select kept_at from public.lead_paper_folders where lead_id = l.id),
            'required', count(*) filter (where x.applies and x.is_required and coalesce(x.status, '') <> 'not_needed'),
            'received', count(*) filter (where x.applies and x.is_required and x.status = 'received'),
            'missing', count(*) filter (where x.applies and x.is_required and x.status is null),
            'files_waiting', (select count(*) from public.lead_paper_files y where y.lead_id = l.id and y.status = 'waiting'),
            'can_edit', public.can_write() and public.can_edit_lead(inst, l.assigned_to),
            'papers', coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'name_bn', x.name_bn,
                    'description', x.description, 'is_required', x.is_required, 'applies', x.applies,
                    'status', x.status, 'copy_type', x.copy_type, 'kept_at', x.kept_at, 'note', x.note,
                    'received_at', x.received_at, 'received_by', x.received_name,
                    'returned_at', x.returned_at, 'returned_by', x.returned_name, 'files', coalesce(x.files, '[]'))
                order by (not x.applies), x.sort_order, x.name)
                filter (where x.applies or x.status is not null or x.files is not null), '[]'))
        from x);
end
$$;

revoke all on function private.paper_file_gone(), private.leads_paper_files_merge(), private.self_paper_key(uuid, uuid),
    private.self_notice(uuid, text, text, text), private.self_open_lead(text, text), private.self_form_hidden(uuid)
    from public, anon, authenticated;
revoke all on function public.paper_file_ok(text), public.self_form_reopen(uuid), public.paper_file_review(uuid, boolean, text)
    from public, anon;
grant execute on function public.paper_file_ok(text), public.self_form_reopen(uuid), public.paper_file_review(uuid, boolean, text)
    to authenticated;
revoke all on function public.self_form(text, text), public.self_form_save(text, text, jsonb, boolean),
    public.self_file_remove(text, text, text) from public;
grant execute on function public.self_form(text, text), public.self_form_save(text, text, jsonb, boolean),
    public.self_file_remove(text, text, text) to anon, authenticated;
revoke all on function public.self_upload_begin(text, text, text, text, text, integer), public.self_upload_done(uuid, boolean),
    public.self_upload_trashed(text[]) from public, anon, authenticated;
grant execute on function public.self_upload_begin(text, text, text, text, text, integer), public.self_upload_done(uuid, boolean),
    public.self_upload_trashed(text[]) to service_role;
