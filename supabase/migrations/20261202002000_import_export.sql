-- 2-I: importing leads from a file and exporting them (§2.13). Import runs in chunks of up to 200
-- rows into one batch, with the duplicate rule (skip / fill empty details / create), the course and
-- source rules, assignment (none / one person / share equally), per-row errors and Undo within 24
-- hours. Export reads the visible leads page by page and is logged before the file is shared.
-- Decisions D107–D110.

-- ---------------------------------------------------------------------------
-- Import batches
-- ---------------------------------------------------------------------------

create table public.import_batches (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    file_name text not null check (length(file_name) between 1 and 200),
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    options jsonb not null default '{}',
    created_count integer not null default 0,
    updated_count integer not null default 0,
    skipped_count integer not null default 0,
    error_count integer not null default 0,
    rows_done integer not null default 0,
    share_next integer not null default 0,
    undone_at timestamptz,
    undone_by uuid references auth.users (id) on delete set null,
    removed_count integer,
    kept_count integer
);
create index import_batches_inst_idx on public.import_batches (institution_id, created_at desc);
create index leads_import_batch_idx on public.leads (import_batch_id) where import_batch_id is not null;

alter table public.import_batches enable row level security;
create policy import_batches_select on public.import_batches for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('import.run')));
revoke all on public.import_batches from anon, authenticated;
grant select on public.import_batches to authenticated;

-- A lead of the institution with this number or username (phone, alt, extra or WhatsApp).
create or replace function private.import_find(p_institution_id uuid, p_phone text, p_wa text, p_user text)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
    select l.id from public.leads l
    where l.institution_id = p_institution_id and l.deleted_at is null and l.merged_into is null
      and ((p_phone is not null and (l.phone_hash = private.sha256_hex(p_phone) or l.alt_phone_hash = private.sha256_hex(p_phone)
                                     or private.sha256_hex(p_phone) = any (l.extra_phone_hashes) or l.whatsapp_number = p_phone))
           or (p_wa is not null and (l.whatsapp_number = p_wa or l.phone = p_wa or l.alt_phone = p_wa))
           or (p_user is not null and l.whatsapp_username = p_user))
    order by l.created_at
    limit 1
$$;

-- One chunk of an import. p_batch_id null starts a batch (p_file_name, p_options); later chunks
-- continue it. p_first_row is the file row number of p_rows[0], for the error list.
-- Options: course_id (for every row, or the fallback), source_id, on_duplicate skip | update | create,
-- assign none | one | share, user_ids.
create or replace function public.import_leads(
    p_batch_id uuid, p_file_name text, p_options jsonb, p_rows jsonb, p_first_row integer default 2)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    b public.import_batches;
    opt jsonb;
    users uuid[];
    r jsonb;
    n integer := 0;
    rownum integer;
    v_name text;
    v_phone text;
    v_wa text;
    v_user text;
    v_alt text;
    v_course uuid;
    v_source uuid;
    v_existing uuid;
    v_id uuid;
    v_to uuid;
    created integer := 0;
    updated integer := 0;
    skipped integer := 0;
    errors jsonb := '[]';
    raw text;
begin
    if not public.can_write() or not public.has_permission('import.run') then
        raise exception 'Your role cannot import leads.' using errcode = '42501';
    end if;
    if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 200 then
        raise exception 'Send at most 200 rows at a time.' using errcode = '22023';
    end if;
    if p_batch_id is null then
        opt := coalesce(p_options, '{}');
        if coalesce(opt ->> 'on_duplicate', 'skip') not in ('skip', 'update', 'create')
           or coalesce(opt ->> 'assign', 'none') not in ('none', 'one', 'share') then
            raise exception 'Unknown import option.' using errcode = '22023';
        end if;
        users := array(select jsonb_array_elements_text(coalesce(opt -> 'user_ids', '[]'))::uuid);
        if opt ->> 'assign' = 'one' and cardinality(users) <> 1 then
            raise exception 'Choose who gets the leads.' using errcode = '22023';
        end if;
        if opt ->> 'assign' = 'share' and cardinality(users) < 2 then
            raise exception 'Choose at least two people to share the leads.' using errcode = '22023';
        end if;
        if exists (select 1 from unnest(users) u where not exists (
                select 1 from public.memberships m where m.institution_id = inst and m.user_id = u and m.status = 'active')) then
            raise exception 'You cannot give leads to this person.' using errcode = '42501';
        end if;
        if (opt ->> 'course_id' is not null and not exists (select 1 from public.courses where id = (opt ->> 'course_id')::uuid
                and institution_id = inst))
           or (opt ->> 'source_id' is not null and not exists (select 1 from public.lead_sources where id = (opt ->> 'source_id')::uuid
                and institution_id = inst)) then
            raise exception 'Unknown reference.' using errcode = '22023';
        end if;
        insert into public.import_batches (institution_id, file_name, created_by, options)
        values (inst, left(coalesce(nullif(btrim(p_file_name), ''), 'import'), 200), auth.uid(), opt)
        returning * into b;
    else
        select * into b from public.import_batches where id = p_batch_id and institution_id = inst for update;
        if b.id is null or b.created_by is distinct from auth.uid() then
            raise exception 'Import not found.' using errcode = 'P0002';
        end if;
        if b.undone_at is not null then
            raise exception 'This import was undone.' using errcode = '55000';
        end if;
        opt := b.options;
        users := array(select jsonb_array_elements_text(coalesce(opt -> 'user_ids', '[]'))::uuid);
    end if;

    for r in select value from jsonb_array_elements(p_rows) loop
        rownum := p_first_row + n;
        n := n + 1;
        begin
            v_name := left(nullif(btrim(r ->> 'name'), ''), 120);
            raw := nullif(btrim(r ->> 'phone'), '');
            v_phone := case when raw is not null then public.bd_mobile(raw) end;
            v_alt := (public.bd_mobiles(raw))[2];
            raw := nullif(btrim(r ->> 'whatsapp_number'), '');
            v_wa := case when raw is null then null when raw ~ '^\+[1-9][0-9]{7,14}$' then raw else public.bd_mobile(raw) end;
            v_user := lower(ltrim(nullif(btrim(r ->> 'whatsapp_username'), ''), '@'));
            if v_name is null then
                errors := errors || jsonb_build_array(jsonb_build_object('row', rownum, 'reason', 'Name is missing'));
                continue;
            end if;
            if nullif(btrim(r ->> 'phone'), '') is not null and v_phone is null then
                errors := errors || jsonb_build_array(jsonb_build_object('row', rownum, 'reason', 'Invalid mobile number: ' || btrim(r ->> 'phone')));
                continue;
            end if;
            if nullif(btrim(r ->> 'whatsapp_number'), '') is not null and v_wa is null then
                errors := errors || jsonb_build_array(jsonb_build_object('row', rownum,
                    'reason', 'Invalid WhatsApp number: ' || btrim(r ->> 'whatsapp_number')));
                continue;
            end if;
            if v_user is not null and v_user !~ '^(?=.*[a-z])[a-z0-9._]{3,35}$' then
                errors := errors || jsonb_build_array(jsonb_build_object('row', rownum, 'reason', 'Invalid WhatsApp username: ' || v_user));
                continue;
            end if;
            if v_phone is null and v_wa is null and v_user is null then
                errors := errors || jsonb_build_array(jsonb_build_object('row', rownum, 'reason', 'Phone, WhatsApp number or username is missing'));
                continue;
            end if;
            -- the course by name or short code, else the chosen one
            v_course := null;
            if nullif(btrim(r ->> 'course'), '') is not null then
                select id into v_course from public.courses
                where institution_id = inst and is_active
                  and (lower(name) = lower(btrim(r ->> 'course')) or lower(coalesce(name_bn, '')) = lower(btrim(r ->> 'course'))
                       or lower(coalesce(short_code, '')) = lower(btrim(r ->> 'course')))
                limit 1;
            end if;
            v_course := coalesce(v_course, (opt ->> 'course_id')::uuid);
            if v_course is null and exists (select 1 from public.courses where institution_id = inst and is_active) then
                errors := errors || jsonb_build_array(jsonb_build_object('row', rownum, 'reason', 'Course is missing'));
                continue;
            end if;
            v_source := null;
            if nullif(btrim(r ->> 'source'), '') is not null then
                select id into v_source from public.lead_sources
                where institution_id = inst and (lower(name) = lower(btrim(r ->> 'source')) or lower(coalesce(name_bn, '')) = lower(btrim(r ->> 'source')))
                limit 1;
            end if;
            v_source := coalesce(v_source, (opt ->> 'source_id')::uuid);

            v_existing := case when coalesce(opt ->> 'on_duplicate', 'skip') = 'create' then null
                               else private.import_find(inst, v_phone, v_wa, v_user) end;
            if v_existing is not null and coalesce(opt ->> 'on_duplicate', 'skip') = 'skip' then
                skipped := skipped + 1;
                continue;
            end if;
            if v_existing is not null then
                -- fill empty details only
                perform set_config('app.lead_system_write', 'on', true);
                update public.leads set
                    phone = coalesce(phone, v_phone),
                    alt_phone = coalesce(alt_phone, nullif(btrim(r ->> 'alt_phone'), ''), v_alt),
                    whatsapp_number = coalesce(whatsapp_number, v_wa),
                    whatsapp_username = coalesce(whatsapp_username, v_user),
                    email = coalesce(email, nullif(btrim(r ->> 'email'), '')),
                    area = coalesce(area, left(nullif(btrim(r ->> 'area'), ''), 120)),
                    guardian_name = coalesce(guardian_name, left(nullif(btrim(r ->> 'guardian_name'), ''), 120)),
                    guardian_phone = coalesce(guardian_phone, public.bd_mobile(nullif(btrim(r ->> 'guardian_phone'), ''))),
                    guardian_relation = coalesce(guardian_relation, left(nullif(btrim(r ->> 'guardian_relation'), ''), 40)),
                    notes = coalesce(notes, left(nullif(btrim(r ->> 'notes'), ''), 5000))
                where id = v_existing;
                perform set_config('app.lead_system_write', 'off', true);
                updated := updated + 1;
                continue;
            end if;
            v_to := case coalesce(opt ->> 'assign', 'none')
                        when 'one' then users[1]
                        when 'share' then users[1 + ((b.share_next + created) % cardinality(users))] end;
            perform set_config('app.lead_reassign_bypass', 'on', true);
            v_id := private.lead_insert(inst, jsonb_strip_nulls(jsonb_build_object(
                'name', v_name, 'phone', v_phone,
                'alt_phone', coalesce(nullif(btrim(r ->> 'alt_phone'), ''), v_alt),
                'whatsapp_number', v_wa, 'whatsapp_username', v_user,
                'email', nullif(btrim(r ->> 'email'), ''), 'area', left(nullif(btrim(r ->> 'area'), ''), 120),
                'guardian_name', left(nullif(btrim(r ->> 'guardian_name'), ''), 120),
                'guardian_phone', public.bd_mobile(nullif(btrim(r ->> 'guardian_phone'), '')),
                'guardian_relation', left(nullif(btrim(r ->> 'guardian_relation'), ''), 40),
                'notes', left(nullif(btrim(r ->> 'notes'), ''), 5000),
                'source_id', v_source, 'assigned_to', v_to,
                'assignment_method', case when v_to is not null then 'import' end,
                'import_batch_id', b.id)));
            perform set_config('app.lead_reassign_bypass', 'off', true);
            if v_course is not null then
                perform private.lead_set_courses(inst, v_id, array[v_course], false);
            end if;
            created := created + 1;
        exception when others then
            perform set_config('app.lead_reassign_bypass', 'off', true);
            perform set_config('app.lead_system_write', 'off', true);
            errors := errors || jsonb_build_array(jsonb_build_object('row', rownum, 'reason', sqlerrm));
        end;
    end loop;

    update public.import_batches set
        created_count = created_count + created, updated_count = updated_count + updated,
        skipped_count = skipped_count + skipped, error_count = error_count + jsonb_array_length(errors),
        rows_done = rows_done + n, share_next = share_next + created
    where id = b.id;
    return jsonb_build_object('batch_id', b.id, 'created', created, 'updated', updated, 'skipped', skipped, 'errors', errors);
end
$$;

-- The last 20 imports, with Undo while it is allowed.
create or replace function public.import_history()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_permission('import.run') then
        raise exception 'Your role cannot import leads.' using errcode = '42501';
    end if;
    return coalesce((
        select jsonb_agg(jsonb_build_object(
            'id', b.id, 'file_name', b.file_name, 'created_at', b.created_at, 'created', b.created_count,
            'updated', b.updated_count, 'skipped', b.skipped_count, 'errors', b.error_count,
            'undone_at', b.undone_at, 'removed', b.removed_count, 'kept', b.kept_count,
            'by', (select nullif(btrim(full_name), '') from public.profiles where id = b.created_by),
            'can_undo', b.undone_at is null and b.created_at > now() - interval '24 hours'
                        and (b.created_by = auth.uid() or public.has_permission('settings.manage')))
            order by b.created_at desc)
        from (select * from public.import_batches where institution_id = public.current_institution_id()
              order by created_at desc limit 20) b), '[]');
end
$$;

-- Undo within 24 hours: new leads of the batch are hidden, except those already worked on
-- (admitted, merged, or called by someone). Leads that "Update existing" filled are not touched.
create or replace function public.undo_import(p_batch_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    b public.import_batches;
    removed integer;
    kept integer;
begin
    select * into b from public.import_batches where id = p_batch_id and institution_id = inst for update;
    if b.id is null or not public.has_permission('import.run') then
        raise exception 'Import not found.' using errcode = 'P0002';
    end if;
    if b.created_by is distinct from auth.uid() and not public.has_permission('settings.manage') then
        raise exception 'Only the person who imported, or an admin, can undo it.' using errcode = '42501';
    end if;
    if b.undone_at is not null then
        raise exception 'This import was already undone.' using errcode = '55000';
    end if;
    if b.created_at < now() - interval '24 hours' then
        raise exception 'An import can be undone within 24 hours only.' using errcode = '55000';
    end if;
    select count(*) into kept from public.leads l
    where l.import_batch_id = b.id and l.deleted_at is null
      and (l.merged_into is not null
           or exists (select 1 from public.pipeline_stages s where s.id = l.stage_id and s.kind = 'won')
           or exists (select 1 from public.call_logs c where c.lead_id = l.id and c.deleted_at is null)
           or exists (select 1 from public.leads m where m.merged_into = l.id));
    perform set_config('app.lead_system_write', 'on', true);
    update public.leads l set deleted_at = now()
    where l.import_batch_id = b.id and l.deleted_at is null and l.merged_into is null
      and not exists (select 1 from public.pipeline_stages s where s.id = l.stage_id and s.kind = 'won')
      and not exists (select 1 from public.call_logs c where c.lead_id = l.id and c.deleted_at is null)
      and not exists (select 1 from public.leads m where m.merged_into = l.id);
    get diagnostics removed = row_count;
    perform set_config('app.lead_system_write', 'off', true);
    update public.import_batches set undone_at = now(), undone_by = auth.uid(), removed_count = removed, kept_count = kept
    where id = b.id;
    return jsonb_build_object('removed', removed, 'kept', kept);
end
$$;

-- ---------------------------------------------------------------------------
-- Export
-- ---------------------------------------------------------------------------

create table public.export_logs (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    user_id uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    row_count integer not null check (row_count >= 0),
    columns text[] not null default '{}',
    filters jsonb not null default '{}',
    device text check (length(device) <= 120)
);
create index export_logs_inst_idx on public.export_logs (institution_id, created_at desc);
alter table public.export_logs enable row level security;
create policy export_logs_select on public.export_logs for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('settings.manage')));
revoke all on public.export_logs from anon, authenticated;
grant select on public.export_logs to authenticated;

-- Filters: stage_id, source_id, assigned_to, from / to (local dates, YYYY-MM-DD, inclusive).
create or replace function private.export_ids(p_filters jsonb)
returns setof uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    f jsonb := coalesce(p_filters, '{}');
begin
    if not public.has_permission('leads.export') then
        raise exception 'Your role cannot export leads.' using errcode = '42501';
    end if;
    if (f ->> 'from' is not null and f ->> 'from' !~ '^\d{4}-\d{2}-\d{2}$') or (f ->> 'to' is not null and f ->> 'to' !~ '^\d{4}-\d{2}-\d{2}$') then
        raise exception 'Dates must look like 2026-01-31.' using errcode = '22023';
    end if;
    return query
    select l.id from public.leads l
    where l.institution_id = inst and l.deleted_at is null and l.merged_into is null
      and (f ->> 'stage_id' is null or l.stage_id = (f ->> 'stage_id')::uuid)
      and (f ->> 'source_id' is null or l.source_id = (f ->> 'source_id')::uuid)
      and (f ->> 'assigned_to' is null or l.assigned_to = (f ->> 'assigned_to')::uuid)
      and (f ->> 'from' is null or l.created_at >= ((f ->> 'from')::date::timestamp at time zone tz))
      and (f ->> 'to' is null or l.created_at < (((f ->> 'to')::date + 1)::timestamp at time zone tz))
      and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
    order by l.created_at desc, l.id;
end
$$;

create or replace function public.export_count(p_filters jsonb default '{}')
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select count(*)::integer from private.export_ids(p_filters)
$$;

-- One page of rows (at most 1,000), newest first, as text cells in the column order of §2.13.2
-- (fee columns join with the admission step). Times in the institution time zone.
create or replace function public.export_leads(p_filters jsonb default '{}', p_offset integer default 0, p_limit integer default 1000)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    fmt text := 'DD Mon YYYY, HH12:MI AM';
begin
    return coalesce((
        select jsonb_agg(jsonb_build_array(
            l.name, l.phone, l.whatsapp_number, l.whatsapp_username, l.alt_phone, l.email, l.area,
            l.guardian_name, l.guardian_phone, l.guardian_relation,
            (select string_agg(c.name, ', ' order by lc.added_at) from public.lead_courses lc join public.courses c on c.id = lc.course_id
             where lc.lead_id = l.id),
            st.name, l.rating, src.name, cmp.name, l.referred_by, lt.name,
            (select string_agg(t.name, ', ' order by t.name) from public.lead_tags x join public.tags t on t.id = x.tag_id where x.lead_id = l.id),
            (select nullif(btrim(full_name), '') from public.profiles where id = l.assigned_to),
            to_char(l.created_at at time zone tz, fmt),
            (select nullif(btrim(full_name), '') from public.profiles where id = l.created_by),
            to_char(l.next_follow_up_at at time zone tz, fmt),
            to_char(l.last_contacted_at at time zone tz, fmt),
            case l.visit_status when 'planned' then 'Planned · ' || to_char(l.visit_at at time zone tz, fmt)
                                when 'visited' then 'Visited' when 'missed' then 'Didn''t come' end,
            l.score, l.notes) order by o.n)
        from (select e.id, e.n from private.export_ids(p_filters) with ordinality as e(id, n)
              order by e.n
              offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 1000), 1), 1000)) o
        join public.leads l on l.id = o.id
        join public.pipeline_stages st on st.id = l.stage_id
        left join public.lead_sources src on src.id = l.source_id
        left join public.campaigns cmp on cmp.id = l.campaign_id
        left join public.lead_types lt on lt.id = l.lead_type_id), '[]');
end
$$;

-- Written before the file is shared. More than 1,000 rows tells the account owner.
create or replace function public.log_export(p_row_count integer, p_filters jsonb, p_columns text[], p_device text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    owner uuid := (select account_owner_id from public.institutions where id = inst);
    who text := coalesce((select nullif(btrim(full_name), '') from public.profiles where id = auth.uid()), 'Someone');
begin
    if not public.has_permission('leads.export') then
        raise exception 'Your role cannot export leads.' using errcode = '42501';
    end if;
    insert into public.export_logs (institution_id, user_id, row_count, columns, filters, device)
    values (inst, auth.uid(), greatest(coalesce(p_row_count, 0), 0), coalesce(p_columns, '{}'), coalesce(p_filters, '{}'), left(p_device, 120));
    if p_row_count > 1000 and owner is not null and owner <> auth.uid() then
        perform private.notify_i18n(inst, owner, 'security',
            jsonb_build_object(
                'en', jsonb_build_object('title', '📤 ' || who || ' exported ' || p_row_count || ' leads', 'body', ''),
                'bn', jsonb_build_object('title', '📤 ' || who || ' ' || p_row_count || 'টি লিড এক্সপোর্ট করেছেন', 'body', '')),
            '{}', null, false);
    end if;
end
$$;

revoke execute on function public.import_leads(uuid, text, jsonb, jsonb, integer), public.import_history(), public.undo_import(uuid),
    public.export_count(jsonb), public.export_leads(jsonb, integer, integer), public.log_export(integer, jsonb, text[], text)
    from public, anon;
grant execute on function public.import_leads(uuid, text, jsonb, jsonb, integer), public.import_history(), public.undo_import(uuid),
    public.export_count(jsonb), public.export_leads(jsonb, integer, integer), public.log_export(integer, jsonb, text[], text)
    to authenticated;
revoke execute on function private.import_find(uuid, text, text, text), private.export_ids(jsonb) from public, anon, authenticated;
