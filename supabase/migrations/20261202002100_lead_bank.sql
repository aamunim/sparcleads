-- 2-J: the Lead Bank (§2.14): numbers kept aside, outside the lead list. Lists, numbers into the
-- bank (paste or file), into the leads (new numbers become leads, returned ones bring back their
-- hidden lead with its history), back to the bank from the leads with a rest, do not call, delete,
-- the peek history, the claim on new leads and the caller-card directory. Decisions D111–D114.

-- ---------------------------------------------------------------------------
-- Permission: bank.manage (Owner through '*', Admin by default) (D111)
-- ---------------------------------------------------------------------------

insert into public.permissions (key, group_key, label_en, label_bn, owner_only, platform_only) values
    ('bank.manage', 'leads', 'Lead Bank', 'লিড ব্যাংক', false, false)
on conflict (key) do nothing;

update public.roles set permissions = permissions || array['bank.manage']
where key = 'admin' and not ('bank.manage' = any (permissions));

-- New institutions: the Admin role gets it right after the defaults are seeded.
create or replace function private.roles_bank_default()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.key = 'admin' and new.is_system and not ('bank.manage' = any (new.permissions)) then
        new.permissions := new.permissions || array['bank.manage'];
    end if;
    return new;
end
$$;
create trigger roles_bank_default before insert on public.roles
    for each row execute function private.roles_bank_default();

-- ---------------------------------------------------------------------------
-- Tables (§2.14.1)
-- ---------------------------------------------------------------------------

create table public.lead_bank_lists (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 80),
    note text check (length(note) <= 500),
    created_by uuid references auth.users (id) on delete set null default auth.uid(),
    created_at timestamptz not null default now()
);
create unique index lead_bank_lists_name_key on public.lead_bank_lists (institution_id, lower(btrim(name)));

create table public.lead_bank (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    list_id uuid references public.lead_bank_lists (id) on delete set null,
    name text check (length(name) <= 120),
    phone text not null check (phone ~ '^01[3-9][0-9]{8}$'),
    whatsapp_number text check (whatsapp_number ~ '^(01[3-9][0-9]{8}|\+[1-9][0-9]{7,14})$'),
    area text check (length(area) <= 120),
    note text check (length(note) <= 1000),
    tags text[] not null default '{}',
    status text not null default 'new' check (status in ('new', 'returned', 'in_leads')),
    do_not_call boolean not null default false,
    lead_id uuid references public.leads (id) on delete set null,
    times_pulled integer not null default 0,
    last_pulled_at timestamptz,
    last_pulled_by uuid references auth.users (id) on delete set null,
    returned_at timestamptz,
    returned_by uuid references auth.users (id) on delete set null,
    return_reason text check (length(return_reason) <= 200),
    cooldown_until timestamptz,
    phone_hash text not null,
    created_by uuid references auth.users (id) on delete set null default auth.uid(),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);
create unique index lead_bank_phone_key on public.lead_bank (institution_id, phone);
create index lead_bank_status_idx on public.lead_bank (institution_id, status, created_at desc);
create index lead_bank_list_idx on public.lead_bank (institution_id, list_id);
create index lead_bank_lead_idx on public.lead_bank (lead_id) where lead_id is not null;
create index lead_bank_updated_idx on public.lead_bank (institution_id, updated_at);
create index lead_bank_name_trgm_idx on public.lead_bank using gin (name extensions.gin_trgm_ops);

alter table public.lead_bank_lists enable row level security;
alter table public.lead_bank enable row level security;
create policy lead_bank_lists_select on public.lead_bank_lists for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('bank.manage')));
create policy lead_bank_select on public.lead_bank for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('bank.manage')));
revoke all on public.lead_bank_lists, public.lead_bank from anon, authenticated;
grant select on public.lead_bank_lists, public.lead_bank to authenticated;

create or replace function private.lead_bank_touch()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    new.updated_at := now();
    new.phone_hash := private.sha256_hex(new.phone);
    return new;
end
$$;
create trigger lead_bank_touch before insert or update on public.lead_bank
    for each row execute function private.lead_bank_touch();

-- Deleting a returned number turns its hidden lead into a normal deleted lead (§2.14.2).
create or replace function private.lead_bank_after_delete()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if old.lead_id is not null then
        perform set_config('app.lead_system_write', 'on', true);
        update public.leads set banked_at = null where id = old.lead_id and banked_at is not null;
        perform set_config('app.lead_system_write', 'off', true);
    end if;
    return old;
end
$$;
create trigger lead_bank_after_delete after delete on public.lead_bank
    for each row execute function private.lead_bank_after_delete();

-- The claim (§2.14.6): a new lead with a bank number takes the number out of the bank.
create or replace function private.leads_claim_bank()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.phone is not null and new.banked_at is null and new.deleted_at is null then
        update public.lead_bank set status = 'in_leads'
        where institution_id = new.institution_id and phone = new.phone and status <> 'in_leads';
    end if;
    return new;
end
$$;
create trigger leads_claim_bank after insert on public.leads
    for each row execute function private.leads_claim_bank();

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

create or replace function private.bank_can()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() or not public.has_permission('bank.manage') then
        raise exception 'Only an admin can do this.' using errcode = '42501';
    end if;
    if not public.module_on('lead_bank') then
        raise exception 'The Lead Bank is switched off for this institution.' using errcode = '42501';
    end if;
    return inst;
end
$$;

-- Rest ends at the start of a calendar day in the institution's time zone (D112).
create or replace function private.bank_rest_until(p_institution_id uuid, p_days integer)
returns timestamptz
language sql
stable
security definer
set search_path = ''
as $$
    select case when coalesce(p_days, 0) <= 0 then null else
        ((now() at time zone coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka'))::date
          + p_days)::timestamp at time zone coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka')
    end
$$;

create or replace function private.bank_row_json(b public.lead_bank)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'id', b.id, 'name', b.name, 'phone', b.phone, 'whatsapp_number', b.whatsapp_number, 'area', b.area,
        'note', b.note, 'tags', to_jsonb(b.tags), 'status', b.status, 'do_not_call', b.do_not_call,
        'list_id', b.list_id, 'list', (select name from public.lead_bank_lists where id = b.list_id),
        'times_pulled', b.times_pulled, 'returned_at', b.returned_at, 'return_reason', b.return_reason,
        'resting_days', case when b.cooldown_until > now() then ceil(extract(epoch from b.cooldown_until - now()) / 86400)::int end,
        'lead_id', b.lead_id)
$$;

-- ---------------------------------------------------------------------------
-- Screen (§2.14.2)
-- ---------------------------------------------------------------------------

-- Tiles and lists with their counts for a tab.
create or replace function public.bank_summary(p_tab text default 'new')
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.bank_can();
begin
    return jsonb_build_object(
        'new', (select count(*) from public.lead_bank where institution_id = inst and status = 'new'),
        'returned', (select count(*) from public.lead_bank where institution_id = inst and status = 'returned'),
        'in_leads', (select count(*) from public.lead_bank where institution_id = inst and status = 'in_leads'),
        'resting', (select count(*) from public.lead_bank where institution_id = inst and status <> 'in_leads' and cooldown_until > now()),
        'lists', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name, 'count',
                    (select count(*) from public.lead_bank b where b.list_id = l.id and b.status = p_tab)) order by l.name)
                  from public.lead_bank_lists l where l.institution_id = inst), '[]'),
        'no_list', (select count(*) from public.lead_bank where institution_id = inst and list_id is null and status = p_tab));
end
$$;

-- One page (50) of a tab. p_list: a list id; p_no_list: only numbers without a list.
create or replace function public.bank_list(p_tab text default 'new', p_list_id uuid default null, p_no_list boolean default false,
    p_q text default null, p_resting boolean default false, p_dnc boolean default false, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.bank_can();
    q text := nullif(btrim(coalesce(p_q, '')), '');
    qphone text := nullif(regexp_replace(coalesce(p_q, ''), '\D', '', 'g'), '');
begin
    if p_tab not in ('new', 'returned') then
        raise exception 'Unknown tab.' using errcode = '22023';
    end if;
    return coalesce((select jsonb_agg(private.bank_row_json(b) order by coalesce(b.returned_at, b.created_at) desc, b.id)
        from (select * from public.lead_bank b
              where b.institution_id = inst and b.status = p_tab
                and (p_list_id is null or b.list_id = p_list_id)
                and (not p_no_list or b.list_id is null)
                and (p_resting or b.cooldown_until is null or b.cooldown_until <= now())
                and b.do_not_call = p_dnc
                and (q is null or b.name ilike '%' || q || '%' or b.area ilike '%' || q || '%'
                     or (qphone is not null and length(qphone) >= 4 and b.phone like '%' || right(qphone, 10) || '%'))
              order by coalesce(b.returned_at, b.created_at) desc, b.id
              offset greatest(coalesce(p_offset, 0), 0) limit 50) b), '[]');
end
$$;

-- Ids of every number matching the same filters (Mark all, up to 2,000).
create or replace function public.bank_ids(p_tab text default 'new', p_list_id uuid default null, p_no_list boolean default false,
    p_q text default null, p_resting boolean default false, p_dnc boolean default false)
returns uuid[]
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.bank_can();
    q text := nullif(btrim(coalesce(p_q, '')), '');
    qphone text := nullif(regexp_replace(coalesce(p_q, ''), '\D', '', 'g'), '');
begin
    return array(select b.id from public.lead_bank b
        where b.institution_id = inst and b.status = p_tab
          and (p_list_id is null or b.list_id = p_list_id)
          and (not p_no_list or b.list_id is null)
          and (p_resting or b.cooldown_until is null or b.cooldown_until <= now())
          and b.do_not_call = p_dnc
          and (q is null or b.name ilike '%' || q || '%' or b.area ilike '%' || q || '%'
               or (qphone is not null and length(qphone) >= 4 and b.phone like '%' || right(qphone, 10) || '%'))
        order by coalesce(b.returned_at, b.created_at) desc, b.id limit 2000);
end
$$;

-- Lists: create / rename (p_id null creates), delete (the numbers stay).
create or replace function public.bank_list_save(p_id uuid, p_name text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.bank_can();
    nm text := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g');
    v_id uuid;
begin
    if not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if length(nm) not between 1 and 80 then
        raise exception 'A list name is 1–80 characters.' using errcode = '22023';
    end if;
    if exists (select 1 from public.lead_bank_lists where institution_id = inst and lower(name) = lower(nm) and id is distinct from p_id) then
        raise exception 'A list called "%" already exists.', nm using errcode = '23505';
    end if;
    if p_id is null then
        if (select count(*) from public.lead_bank_lists where institution_id = inst) >= 200 then
            raise exception 'At most 200 lists.' using errcode = '54000';
        end if;
        insert into public.lead_bank_lists (institution_id, name) values (inst, nm) returning id into v_id;
    else
        update public.lead_bank_lists set name = nm where id = p_id and institution_id = inst returning id into v_id;
        if v_id is null then
            raise exception 'List not found.' using errcode = 'P0002';
        end if;
    end if;
    return v_id;
end
$$;

create or replace function public.bank_list_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.bank_can();
begin
    if not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    delete from public.lead_bank_lists where id = p_id and institution_id = inst;
end
$$;

-- ---------------------------------------------------------------------------
-- 📥 Numbers into the bank (§2.14.3): rows [{name, phone, whatsapp_number, area, note}], ≤ 5,000
-- ---------------------------------------------------------------------------

create or replace function public.bank_import(p_list_id uuid, p_rows jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.bank_can();
    r jsonb;
    v_phone text;
    v_wa text;
    added integer := 0;
    in_bank integer := 0;
    in_leads integer := 0;
    bad integer := 0;
    seen text[] := '{}';
begin
    if not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) > 5000 then
        raise exception 'Send at most 5,000 rows at a time.' using errcode = '54000';
    end if;
    if p_list_id is not null and not exists (select 1 from public.lead_bank_lists where id = p_list_id and institution_id = inst) then
        raise exception 'List not found.' using errcode = 'P0002';
    end if;
    for r in select * from jsonb_array_elements(p_rows) loop
        v_phone := public.bd_mobile(r ->> 'phone');
        if v_phone is null then
            bad := bad + 1;
            continue;
        end if;
        if v_phone = any (seen) or exists (select 1 from public.lead_bank where institution_id = inst and phone = v_phone) then
            in_bank := in_bank + 1;
            continue;
        end if;
        seen := seen || v_phone;
        if exists (select 1 from public.leads where institution_id = inst and deleted_at is null and merged_into is null
                   and (phone = v_phone or alt_phone = v_phone or v_phone = any (extra_phones))) then
            in_leads := in_leads + 1;
            continue;
        end if;
        v_wa := public.normalize_wa_number(nullif(btrim(coalesce(r ->> 'whatsapp_number', '')), ''));
        if v_wa is not null and v_wa !~ '^(01[3-9][0-9]{8}|\+[1-9][0-9]{7,14})$' then
            v_wa := null;
        end if;
        insert into public.lead_bank (institution_id, list_id, name, phone, whatsapp_number, area, note)
        values (inst, p_list_id, left(nullif(regexp_replace(btrim(coalesce(r ->> 'name', '')), '\s+', ' ', 'g'), ''), 120), v_phone, v_wa,
                left(nullif(btrim(coalesce(r ->> 'area', '')), ''), 120), left(nullif(btrim(coalesce(r ->> 'note', '')), ''), 1000));
        added := added + 1;
    end loop;
    return jsonb_build_object('added', added, 'in_bank', in_bank, 'in_leads', in_leads, 'bad', bad);
end
$$;

-- ---------------------------------------------------------------------------
-- ➡️ Into the leads (§2.14.4): ≤ 500 at a time
-- ---------------------------------------------------------------------------

create or replace function public.bank_pull(p_ids uuid[], p_course_id uuid default null, p_assignees uuid[] default '{}',
    p_stage_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.bank_can();
    b public.lead_bank;
    l public.leads;
    st public.pipeline_stages;
    people uuid[] := coalesce(p_assignees, '{}');
    turn integer := 0;
    v_to uuid;
    v_id uuid;
    created integer := 0;
    back integer := 0;
    skipped integer := 0;
    ids uuid[] := '{}';
    per_person jsonb := '{}';
    p uuid;
    n integer;
begin
    if not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if cardinality(coalesce(p_ids, '{}')) > 500 then
        raise exception 'At most 500 at a time.' using errcode = '54000';
    end if;
    foreach p in array people loop
        if not exists (select 1 from public.memberships where institution_id = inst and user_id = p and status = 'active') then
            raise exception 'One of the people chosen is not an active member.' using errcode = '22023';
        end if;
    end loop;
    if p_course_id is not null and not exists (select 1 from public.courses where id = p_course_id and institution_id = inst) then
        raise exception 'Unknown course.' using errcode = '22023';
    end if;
    if p_stage_id is not null then
        select * into st from public.pipeline_stages where id = p_stage_id and institution_id = inst;
        if st.id is null or st.kind <> 'open' or not st.is_active then
            raise exception 'Choose a normal stage.' using errcode = '22023';
        end if;
        if st.course_ids is not null and (p_course_id is null or not p_course_id = any (st.course_ids)) then
            raise exception 'This stage is not part of the course pipeline.' using errcode = '22023';
        end if;
    end if;
    if p_course_id is null and exists (select 1 from public.lead_bank where institution_id = inst and id = any (p_ids)
                                       and status = 'new' and not do_not_call and (cooldown_until is null or cooldown_until <= now()))
       and exists (select 1 from public.courses where institution_id = inst and is_active) then
        raise exception 'Choose a course for the new numbers.' using errcode = '22023';
    end if;

    perform set_config('app.handover_quiet', 'on', true);
    for b in select * from public.lead_bank where institution_id = inst and id = any (p_ids) order by created_at, id for update loop
        if b.status = 'in_leads' or b.do_not_call or b.cooldown_until > now() then
            skipped := skipped + 1;
            continue;
        end if;
        -- a live lead already has the number: leave it alone
        if exists (select 1 from public.leads x where x.institution_id = inst and x.deleted_at is null and x.merged_into is null
                   and (x.phone = b.phone or x.alt_phone = b.phone or b.phone = any (x.extra_phones))) then
            update public.lead_bank set status = 'in_leads' where id = b.id;
            skipped := skipped + 1;
            continue;
        end if;
        v_to := null;
        if cardinality(people) > 0 then
            v_to := people[(turn % cardinality(people)) + 1];
            turn := turn + 1;
        end if;
        select * into l from public.leads where id = b.lead_id and institution_id = inst and banked_at is not null;
        perform set_config('app.lead_system_write', 'on', true);
        if l.id is not null then
            -- a returned number: its own lead with all its history comes back
            if v_to is null and exists (select 1 from public.memberships where institution_id = inst
                                        and user_id = l.assigned_to and status = 'active') then
                v_to := l.assigned_to;
            end if;
            update public.leads set deleted_at = null, deleted_by = null, banked_at = null,
                stage_id = coalesce(p_stage_id, case when (select kind from public.pipeline_stages where id = l.stage_id) = 'open'
                                                    then l.stage_id end, stage_id),
                closed_at = null, lost_reason_id = null, lost_at = null, lost_by = null, lost_note = null
            where id = l.id;
            perform set_config('app.lead_system_write', 'off', true);
            -- the stage of a Not Now lead goes back to the first stage
            if (select kind from public.pipeline_stages s join public.leads x on x.stage_id = s.id where x.id = l.id) <> 'open' then
                perform set_config('app.lead_system_write', 'on', true);
                update public.leads set stage_id = (select id from public.pipeline_stages where institution_id = inst and is_active
                    and kind = 'open' and (course_ids is null or l.pipeline_course_id = any (course_ids))
                    order by (key = 'new') desc, sort_order limit 1) where id = l.id;
                perform set_config('app.lead_system_write', 'off', true);
            end if;
            if v_to is distinct from l.assigned_to then
                perform set_config('app.lead_reassign_bypass', 'on', true);
                update public.leads set assigned_to = v_to, assignment_method = case when v_to is null then null else 'manual' end
                where id = l.id;
                perform set_config('app.lead_reassign_bypass', 'off', true);
            end if;
            v_id := l.id;
            back := back + 1;
        else
            perform set_config('app.lead_system_write', 'off', true);
            -- a new number: a new lead with the course; nobody chosen = the usual rule for new leads
            v_id := private.lead_insert(inst, jsonb_strip_nulls(jsonb_build_object(
                'name', coalesce(b.name, 'No name'), 'phone', b.phone, 'whatsapp_number', b.whatsapp_number,
                'area', b.area, 'notes', b.note, 'stage_id', p_stage_id,
                'assigned_to', v_to, 'assignment_method', case when v_to is not null then 'manual' end)));
            if p_course_id is not null then
                perform private.lead_set_courses(inst, v_id, array[p_course_id], false);
            end if;
            created := created + 1;
        end if;
        update public.lead_bank set status = 'in_leads', lead_id = v_id, times_pulled = times_pulled + 1,
            last_pulled_at = now(), last_pulled_by = auth.uid()
        where id = b.id;
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, v_id, auth.uid(), 'bank_pulled', jsonb_build_object('back', l.id is not null,
            'list', (select name from public.lead_bank_lists where id = b.list_id)));
        ids := ids || v_id;
        select assigned_to into v_to from public.leads where id = v_id;
        if v_to is not null and v_to is distinct from auth.uid() then
            per_person := jsonb_set(per_person, array[v_to::text], coalesce(per_person -> v_to::text, '[]') || to_jsonb(v_id));
        end if;
    end loop;
    perform set_config('app.handover_quiet', 'off', true);

    -- one notice per person (§2.14.4)
    for p in select (jsonb_object_keys(per_person))::uuid loop
        n := jsonb_array_length(per_person -> p::text);
        perform private.notify_i18n(inst, p, 'assigned',
            jsonb_build_object('en', jsonb_build_object('title', '👥 ' || n || case when n = 1 then ' lead for you' else ' leads for you' end,
                                                        'body', 'From the Lead Bank. Tap to see them.'),
                               'bn', jsonb_build_object('title', '👥 আপনার জন্য ' || n || 'টি লিড', 'body', 'লিড ব্যাংক থেকে। দেখতে চাপুন।')),
            jsonb_build_object('lead_ids', per_person -> p::text), 'bank_pull:' || p || ':' || gen_random_uuid(), false);
    end loop;
    return jsonb_build_object('created', created, 'back', back, 'skipped', skipped, 'lead_ids', to_jsonb(ids));
end
$$;

-- ---------------------------------------------------------------------------
-- ↩️ Back to the bank (§2.14.5): ≤ 2,000 leads, a reason and a rest
-- ---------------------------------------------------------------------------

create or replace function public.bank_return(p_lead_ids uuid[], p_reason text, p_rest_days integer default 30)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.bank_can();
    l public.leads;
    b public.lead_bank;
    reason text := left(nullif(btrim(coalesce(p_reason, '')), ''), 200);
    sent integer := 0;
    skipped integer := 0;
begin
    if not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if cardinality(coalesce(p_lead_ids, '{}')) > 2000 then
        raise exception 'At most 2,000 leads at a time.' using errcode = '54000';
    end if;
    if coalesce(p_rest_days, 0) not in (0, 7, 30, 90) then
        raise exception 'Rest is 0, 7, 30 or 90 days.' using errcode = '22023';
    end if;
    for l in select * from public.leads where institution_id = inst and id = any (p_lead_ids)
               and deleted_at is null and merged_into is null and banked_at is null for update loop
        if l.phone is null or (select kind from public.pipeline_stages where id = l.stage_id) = 'won' then
            skipped := skipped + 1;
            continue;
        end if;
        -- the row tied to this lead, else the row with its number
        select * into b from public.lead_bank where institution_id = inst and lead_id = l.id;
        if b.id is null then
            select * into b from public.lead_bank where institution_id = inst and phone = l.phone;
        elsif b.phone <> l.phone then
            -- the number changed while it was a lead: drop any other row with the new number
            delete from public.lead_bank where institution_id = inst and phone = l.phone and id <> b.id;
        end if;
        if b.id is null then
            insert into public.lead_bank (institution_id, name, phone, whatsapp_number, area, status, lead_id)
            values (inst, left(l.name, 120), l.phone, l.whatsapp_number, l.area, 'returned', l.id)
            returning * into b;
        elsif b.lead_id is not null and b.lead_id <> l.id then
            -- an older hidden lead with the same number becomes a normal deleted lead
            perform set_config('app.lead_system_write', 'on', true);
            update public.leads set banked_at = null where id = b.lead_id and banked_at is not null;
            perform set_config('app.lead_system_write', 'off', true);
        end if;
        update public.lead_bank set status = 'returned', lead_id = l.id, phone = l.phone, name = left(l.name, 120),
            whatsapp_number = coalesce(l.whatsapp_number, whatsapp_number), area = coalesce(l.area, area),
            returned_at = now(), returned_by = auth.uid(), return_reason = reason,
            cooldown_until = private.bank_rest_until(inst, p_rest_days)
        where id = b.id;
        update public.follow_ups set status = 'cancelled', completed_at = now(), completed_by = auth.uid()
        where lead_id = l.id and status = 'pending';
        perform set_config('app.lead_system_write', 'on', true);
        update public.leads set deleted_at = now(), deleted_by = auth.uid(), banked_at = now() where id = l.id;
        perform set_config('app.lead_system_write', 'off', true);
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, l.id, auth.uid(), 'bank_returned', jsonb_build_object('reason', reason, 'rest_days', coalesce(p_rest_days, 0)));
        sent := sent + 1;
    end loop;
    skipped := skipped + cardinality(coalesce(p_lead_ids, '{}')) - sent - skipped;
    return jsonb_build_object('sent', sent, 'skipped', skipped);
end
$$;

-- ---------------------------------------------------------------------------
-- More (§2.14.2): move to a list, do not call, delete
-- ---------------------------------------------------------------------------

-- p_action: 'list' (p_list_id, null = no list), 'dnc_on', 'dnc_off'. Returns the rows changed.
create or replace function public.bank_set(p_ids uuid[], p_action text, p_list_id uuid default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.bank_can();
    n integer;
begin
    if not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if cardinality(coalesce(p_ids, '{}')) > 2000 then
        raise exception 'At most 2,000 at a time.' using errcode = '54000';
    end if;
    if p_action = 'list' then
        if p_list_id is not null and not exists (select 1 from public.lead_bank_lists where id = p_list_id and institution_id = inst) then
            raise exception 'List not found.' using errcode = 'P0002';
        end if;
        update public.lead_bank set list_id = p_list_id where institution_id = inst and id = any (p_ids);
    elsif p_action in ('dnc_on', 'dnc_off') then
        update public.lead_bank set do_not_call = (p_action = 'dnc_on')
        where institution_id = inst and id = any (p_ids) and status <> 'in_leads';
    else
        raise exception 'Unknown action.' using errcode = '22023';
    end if;
    get diagnostics n = row_count;
    return n;
end
$$;

-- Delete for good; returned numbers' hidden leads become normal deleted leads. Audited.
create or replace function public.bank_delete(p_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.bank_can();
    n integer;
begin
    if not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if cardinality(coalesce(p_ids, '{}')) > 2000 then
        raise exception 'At most 2,000 at a time.' using errcode = '54000';
    end if;
    delete from public.lead_bank where institution_id = inst and id = any (p_ids) and status <> 'in_leads';
    get diagnostics n = row_count;
    if n > 0 then
        insert into public.audit_log (institution_id, actor_id, action, object_kind, after)
        values (inst, auth.uid(), 'bank.delete', 'lead_bank', jsonb_build_object('count', n));
    end if;
    return n;
end
$$;

-- ---------------------------------------------------------------------------
-- Peek (§2.14.2): the row, and for a returned number its hidden lead with counts and the latest 50
-- ---------------------------------------------------------------------------

create or replace function public.bank_history(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.bank_can();
    b public.lead_bank;
    l public.leads;
begin
    select * into b from public.lead_bank where id = p_id and institution_id = inst;
    if b.id is null then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    select * into l from public.leads where id = b.lead_id and institution_id = inst;
    return private.bank_row_json(b) || jsonb_build_object('lead', case when l.id is null then null else jsonb_build_object(
        'id', l.id, 'stage', (select name from public.pipeline_stages where id = l.stage_id),
        'stage_kind', (select kind from public.pipeline_stages where id = l.stage_id),
        'lost_reason', (select name from public.lost_reasons where id = l.lost_reason_id),
        'calls', coalesce((select jsonb_agg(jsonb_build_object('at', c.called_at, 'outcome', c.outcome, 'note', c.notes,
                    'by', (select full_name from public.profiles where id = c.user_id)) order by c.called_at desc)
                  from (select * from public.call_logs where lead_id = l.id and deleted_at is null order by called_at desc limit 50) c), '[]'),
        'calls_count', (select count(*) from public.call_logs where lead_id = l.id and deleted_at is null),
        'activity', coalesce((select jsonb_agg(jsonb_build_object('at', a.created_at, 'action', a.action, 'details', a.details,
                    'by', (select full_name from public.profiles where id = a.user_id)) order by a.created_at desc)
                  from (select * from public.lead_activity where lead_id = l.id order by created_at desc, id desc limit 50) a), '[]'),
        'activity_count', (select count(*) from public.lead_activity where lead_id = l.id),
        'notes', l.notes) end);
end
$$;

-- ---------------------------------------------------------------------------
-- Caller card (§2.14.6): every active member gets the bank numbers (hash, name, list), by delta
-- ---------------------------------------------------------------------------

create or replace function public.bank_directory(p_since timestamptz default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() or not public.module_on('lead_bank') then
        return jsonb_build_object('rows', '[]'::jsonb, 'removed_before', null, 'at', now());
    end if;
    return jsonb_build_object(
        'rows', coalesce((select jsonb_agg(jsonb_build_object('phone_hash', b.phone_hash, 'name', b.name,
                    'list', (select name from public.lead_bank_lists where id = b.list_id), 'in_bank', b.status <> 'in_leads'))
                  from public.lead_bank b where b.institution_id = inst and (p_since is null or b.updated_at > p_since)), '[]'),
        'at', now());
end
$$;

-- ---------------------------------------------------------------------------
-- Access
-- ---------------------------------------------------------------------------

revoke execute on function public.bank_summary(text), public.bank_list(text, uuid, boolean, text, boolean, boolean, integer),
    public.bank_ids(text, uuid, boolean, text, boolean, boolean), public.bank_list_save(uuid, text), public.bank_list_delete(uuid),
    public.bank_import(uuid, jsonb), public.bank_pull(uuid[], uuid, uuid[], uuid), public.bank_return(uuid[], text, integer),
    public.bank_set(uuid[], text, uuid), public.bank_delete(uuid[]), public.bank_history(uuid), public.bank_directory(timestamptz)
    from public, anon;
grant execute on function public.bank_summary(text), public.bank_list(text, uuid, boolean, text, boolean, boolean, integer),
    public.bank_ids(text, uuid, boolean, text, boolean, boolean), public.bank_list_save(uuid, text), public.bank_list_delete(uuid),
    public.bank_import(uuid, jsonb), public.bank_pull(uuid[], uuid, uuid[], uuid), public.bank_return(uuid[], text, integer),
    public.bank_set(uuid[], text, uuid), public.bank_delete(uuid[]), public.bank_history(uuid), public.bank_directory(timestamptz)
    to authenticated;
