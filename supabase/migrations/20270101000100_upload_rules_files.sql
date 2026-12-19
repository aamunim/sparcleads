-- Upload pipeline, part 1 (§2.48, §9.6, D251): upload rules (defaults and per paper, passport
-- options) and lead files kept in a private storage bucket. The app shrinks pictures to the rule
-- before upload; PDFs over their limit are refused until server compression arrives (D253).
-- Files live in Supabase Storage for now; Google Drive (§2.45) can take over later.

-- ---------------------------------------------------------------------------
-- Rules
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('upload_rules',
     '{"type": "object", "additionalProperties": false, "properties": {
        "img_max_side": {"type": "integer", "minimum": 320, "maximum": 6000},
        "img_max_kb": {"type": "integer", "minimum": 20, "maximum": 20480},
        "pdf_max_kb": {"type": "integer", "minimum": 50, "maximum": 51200},
        "auto_tick": {"type": "boolean"}}}',
     '{"img_max_side": 1600, "img_max_kb": 500, "pdf_max_kb": 2048, "auto_tick": false}',
     'Upload limits for papers without their own rule and for other files (§2.48).', 'settings.manage')
on conflict (key) do nothing;

alter table public.admission_papers
    add column upload_accept text not null default 'any' check (upload_accept in ('any', 'image', 'pdf')),
    add column img_width integer check (img_width between 16 and 4000),
    add column img_height integer check (img_height between 16 and 4000),
    add column img_max_kb integer check (img_max_kb between 20 and 20480),
    add column pdf_max_kb integer check (pdf_max_kb between 50 and 51200),
    add column passport boolean not null default false,
    add column passport_bg text not null default '#CFE6FA' check (passport_bg ~ '^#[0-9A-Fa-f]{6}$'),
    add column passport_face_pct integer not null default 55 check (passport_face_pct between 30 and 80),
    add constraint admission_papers_size_pair check ((img_width is null) = (img_height is null)),
    add constraint admission_papers_passport_size check (not passport or img_width is not null);

-- Admins (settings.manage) and the Admission Officer edit upload rules.
create or replace function private.can_edit_upload_rules()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.can_write() and (public.has_permission('settings.manage') or public.can_officer())
$$;

create or replace function private.upload_defaults(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select d.default_value || coalesce(s.value, '{}')
    from public.setting_definitions d
    left join public.app_settings s on s.institution_id = p_institution_id and s.key = d.key
    where d.key = 'upload_rules'
$$;

-- The defaults and every paper's rule. Every member reads them (the app applies them before upload).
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

create or replace function public.set_upload_defaults(
    p_img_max_side integer, p_img_max_kb integer, p_pdf_max_kb integer, p_auto_tick boolean default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    before jsonb;
    after jsonb;
begin
    if inst is null or not private.can_edit_upload_rules() then
        raise exception 'Only admins and the Admission Officer change upload rules.' using errcode = '42501';
    end if;
    if p_img_max_side not between 320 and 6000 or p_img_max_kb not between 20 and 20480
       or p_pdf_max_kb not between 50 and 51200 then
        raise exception 'A limit is out of range.' using errcode = '22023';
    end if;
    before := private.upload_defaults(inst);
    after := jsonb_build_object('img_max_side', p_img_max_side, 'img_max_kb', p_img_max_kb, 'pdf_max_kb', p_pdf_max_kb,
        'auto_tick', coalesce(p_auto_tick, (before ->> 'auto_tick')::boolean, false));
    insert into public.app_settings (institution_id, key, value, version, updated_by, updated_at)
    values (inst, 'upload_rules', after, 1, auth.uid(), now())
    on conflict (institution_id, key) do update
        set value = excluded.value, version = public.app_settings.version + 1,
            updated_by = excluded.updated_by, updated_at = excluded.updated_at;
    perform private.config_version(inst, 'upload_rules', 'defaults', before, after);
    return after;
end
$$;

-- A paper's own rule; nulls mean "use the default". Width and height go together.
create or replace function public.set_paper_upload_rule(
    p_paper uuid, p_accept text, p_img_width integer, p_img_height integer, p_img_max_kb integer, p_pdf_max_kb integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    p public.admission_papers;
begin
    if inst is null or not private.can_edit_upload_rules() then
        raise exception 'Only admins and the Admission Officer change upload rules.' using errcode = '42501';
    end if;
    select * into p from public.admission_papers where id = p_paper and institution_id = inst for update;
    if p.id is null then
        raise exception 'Paper not found.' using errcode = 'P0002';
    end if;
    if coalesce(p_accept, 'any') not in ('any', 'image', 'pdf') then
        raise exception 'Unknown file kind.' using errcode = '22023';
    end if;
    if (p_img_width is null) <> (p_img_height is null) then
        raise exception 'Give both width and height, or neither.' using errcode = '22023';
    end if;
    if p.passport and p_img_width is null then
        raise exception 'A passport paper needs an exact size. Turn passport off first.' using errcode = '22023';
    end if;
    update public.admission_papers set upload_accept = coalesce(p_accept, 'any'), img_width = p_img_width,
        img_height = p_img_height, img_max_kb = p_img_max_kb, pdf_max_kb = p_pdf_max_kb, updated_at = now()
    where id = p.id;
    perform private.config_version(inst, 'upload_rules', p.id::text,
        jsonb_build_object('accept', p.upload_accept, 'img_width', p.img_width, 'img_height', p.img_height,
            'img_max_kb', p.img_max_kb, 'pdf_max_kb', p.pdf_max_kb),
        jsonb_build_object('accept', coalesce(p_accept, 'any'), 'img_width', p_img_width, 'img_height', p_img_height,
            'img_max_kb', p_img_max_kb, 'pdf_max_kb', p_pdf_max_kb));
end
$$;

-- Passport options; on needs an exact width × height first.
create or replace function public.set_paper_passport(p_paper uuid, p_passport boolean, p_bg text, p_face_pct integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    p public.admission_papers;
begin
    if inst is null or not private.can_edit_upload_rules() then
        raise exception 'Only admins and the Admission Officer change upload rules.' using errcode = '42501';
    end if;
    select * into p from public.admission_papers where id = p_paper and institution_id = inst for update;
    if p.id is null then
        raise exception 'Paper not found.' using errcode = 'P0002';
    end if;
    if coalesce(p_passport, false) and p.img_width is null then
        raise exception 'Give the paper an exact width and height first.' using errcode = '22023';
    end if;
    update public.admission_papers set passport = coalesce(p_passport, false),
        passport_bg = upper(coalesce(p_bg, passport_bg)), passport_face_pct = coalesce(p_face_pct, passport_face_pct),
        updated_at = now()
    where id = p.id;
end
$$;

-- ---------------------------------------------------------------------------
-- Lead files
-- ---------------------------------------------------------------------------

create table public.lead_files (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    paper_id uuid references public.admission_papers (id) on delete set null,
    name text not null check (length(btrim(name)) between 1 and 120),
    mime text not null check (mime in ('image/jpeg', 'image/png', 'image/webp', 'application/pdf')),
    size_bytes integer not null check (size_bytes between 1 and 26214400),
    original_bytes integer check (original_bytes > 0),
    width integer check (width > 0),
    height integer check (height > 0),
    storage_path text not null unique,
    created_by uuid references auth.users (id) on delete set null default auth.uid(),
    created_at timestamptz not null default now(),
    deleted_at timestamptz,
    deleted_by uuid references auth.users (id) on delete set null
);
create index lead_files_lead_idx on public.lead_files (lead_id, created_at desc) where deleted_at is null;
create index lead_files_inst_idx on public.lead_files (institution_id, created_at desc);
alter table public.lead_files enable row level security;
create policy lead_files_select on public.lead_files for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and deleted_at is null and exists (select 1 from public.leads l where l.id = lead_id));
revoke all on public.lead_files from anon, authenticated;
grant select on public.lead_files to authenticated;

-- May I read (or write) the object at <institution>/<lead>/<file>?
create or replace function public.lead_file_path_ok(p_name text, p_write boolean)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((
        select public.is_active_member()
           and (not p_write or (public.can_write() and public.can_edit_lead(l.institution_id, l.assigned_to)))
        from public.leads l
        where l.institution_id = public.current_institution_id()
          and l.institution_id::text = split_part(p_name, '/', 1)
          and l.id::text = split_part(p_name, '/', 2)
          and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at,
                                  l.merged_into, l.banked_at)), false)
$$;

do $$
begin
    if to_regclass('storage.buckets') is not null then
        insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
        values ('lead-files', 'lead-files', false, 26214400,
            array['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
        on conflict (id) do nothing;
        execute $p$
            create policy lead_files_write on storage.objects for insert to authenticated
            with check (bucket_id = 'lead-files' and (select public.lead_file_path_ok(name, true)))
        $p$;
        execute $p$
            create policy lead_files_read on storage.objects for select to authenticated
            using (bucket_id = 'lead-files' and (select public.lead_file_path_ok(name, false)))
        $p$;
    end if;
end
$$;

-- The rule that applies to a paper (or the defaults for other files).
create or replace function private.upload_rule_for(p_institution_id uuid, p_paper uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select private.upload_defaults(p_institution_id) || coalesce((
        select jsonb_strip_nulls(jsonb_build_object('accept', p.upload_accept, 'img_width', p.img_width,
            'img_height', p.img_height, 'img_max_kb', p.img_max_kb, 'pdf_max_kb', p.pdf_max_kb))
        from public.admission_papers p where p.id = p_paper and p.institution_id = p_institution_id), '{"accept": "any"}')
$$;

-- Record a file the app just put in storage. Returns {id, over: bool} or {error, limit_kb}.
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
        return jsonb_build_object('error', 'pdf_too_big', 'limit_kb', limit_kb);
    end if;
    insert into public.lead_files (institution_id, lead_id, paper_id, name, mime, size_bytes, original_bytes,
        width, height, storage_path)
    values (inst, l.id, p_paper, left(btrim(p_name), 120), p_mime, p_size, p_original_bytes, p_width, p_height, p_path)
    returning id into v_id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'file_added',
        jsonb_build_object('file_id', v_id, 'name', left(btrim(p_name), 120), 'paper_id', p_paper, 'paper', paper_name));
    if p_paper is not null and coalesce((private.upload_defaults(inst) ->> 'auto_tick')::boolean, false)
       and not exists (select 1 from public.lead_papers where lead_id = l.id and paper_id = p_paper) then
        perform public.set_lead_paper(l.id, p_paper, '{"status": "received", "copy_type": "photocopy"}');
    end if;
    return jsonb_build_object('id', v_id, 'over', not is_pdf and p_size > limit_kb * 1024, 'limit_kb', limit_kb);
end
$$;

-- A lead's files, newest first.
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
        'files', coalesce((
            select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'mime', f.mime, 'size_bytes', f.size_bytes,
                    'original_bytes', f.original_bytes, 'width', f.width, 'height', f.height, 'path', f.storage_path,
                    'paper_id', f.paper_id, 'paper', p.name, 'paper_bn', p.name_bn,
                    'by', pr.full_name, 'created_at', f.created_at)
                order by f.created_at desc)
            from public.lead_files f
            left join public.admission_papers p on p.id = f.paper_id
            left join public.profiles pr on pr.id = f.created_by
            where f.lead_id = l.id and f.deleted_at is null), '[]'));
end
$$;

-- Remove a file from the lead (the stored object stays for the export / restore window).
create or replace function public.lead_file_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    f public.lead_files;
    l public.leads;
begin
    if not public.can_write() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    select * into f from public.lead_files where id = p_id and institution_id = inst and deleted_at is null for update;
    if f.id is null then
        raise exception 'File not found.' using errcode = 'P0002';
    end if;
    l := private.pipeline_lead(f.lead_id);
    update public.lead_files set deleted_at = now(), deleted_by = auth.uid() where id = f.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'file_deleted', jsonb_build_object('file_id', f.id, 'name', f.name));
end
$$;

revoke all on function private.can_edit_upload_rules(), private.upload_defaults(uuid), private.upload_rule_for(uuid, uuid)
    from public, anon, authenticated;
revoke all on function public.upload_rules(), public.set_upload_defaults(integer, integer, integer, boolean),
    public.set_paper_upload_rule(uuid, text, integer, integer, integer, integer),
    public.set_paper_passport(uuid, boolean, text, integer), public.lead_file_path_ok(text, boolean),
    public.lead_file_add(uuid, uuid, text, text, integer, integer, integer, text, integer),
    public.lead_files_list(uuid), public.lead_file_delete(uuid) from public, anon;
grant execute on function public.upload_rules(), public.set_upload_defaults(integer, integer, integer, boolean),
    public.set_paper_upload_rule(uuid, text, integer, integer, integer, integer),
    public.set_paper_passport(uuid, boolean, text, integer), public.lead_file_path_ok(text, boolean),
    public.lead_file_add(uuid, uuid, text, text, integer, integer, integer, text, integer),
    public.lead_files_list(uuid), public.lead_file_delete(uuid) to authenticated;
