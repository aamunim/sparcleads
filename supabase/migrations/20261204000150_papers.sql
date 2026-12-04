-- 3-C: papers (documents) tracking (§3.7): the list of papers an institution asks for, the ticks on
-- each lead, where the file is kept, originals handed back. Decision D136.

create table public.admission_papers (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 60),
    name_bn text check (length(name_bn) <= 60),
    description text check (length(description) <= 300),
    is_required boolean not null default true,
    course_ids uuid[] not null default '{}',
    sort_order integer not null default 0,
    is_active boolean not null default true,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);
create unique index admission_papers_name_key on public.admission_papers (institution_id, lower(btrim(name)));
alter table public.admission_papers enable row level security;
create policy admission_papers_select on public.admission_papers for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
revoke all on public.admission_papers from anon, authenticated;
grant select on public.admission_papers to authenticated;

create table public.lead_papers (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    paper_id uuid not null references public.admission_papers (id) on delete cascade,
    status text not null check (status in ('received', 'not_needed')),
    copy_type text not null default 'photocopy' check (copy_type in ('original', 'photocopy')),
    kept_at text check (length(kept_at) <= 120),
    note text check (length(note) <= 500),
    received_at timestamptz not null default now(),
    received_by uuid references auth.users (id) on delete set null default auth.uid(),
    returned_at timestamptz,
    returned_by uuid references auth.users (id) on delete set null,
    updated_at timestamptz not null default now()
);
create unique index lead_papers_key on public.lead_papers (institution_id, lead_id, paper_id);
create index lead_papers_paper_idx on public.lead_papers (paper_id);
alter table public.lead_papers enable row level security;
create policy lead_papers_select on public.lead_papers for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id));
revoke all on public.lead_papers from anon, authenticated;
grant select on public.lead_papers to authenticated;

-- One "kept at" place for a student's whole file.
create table public.lead_paper_folders (
    lead_id uuid primary key references public.leads (id) on delete cascade,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    kept_at text not null check (length(btrim(kept_at)) between 1 and 120),
    updated_by uuid references auth.users (id) on delete set null default auth.uid(),
    updated_at timestamptz not null default now()
);
create index lead_paper_folders_inst_idx on public.lead_paper_folders (institution_id, updated_at desc);
alter table public.lead_paper_folders enable row level security;
create policy lead_paper_folders_select on public.lead_paper_folders for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id));
revoke all on public.lead_paper_folders from anon, authenticated;
grant select on public.lead_paper_folders to authenticated;

-- The starting list (§3.7 5.1), once per institution.
create or replace function private.seed_admission_papers(p_institution_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
    insert into public.admission_papers (institution_id, name, name_bn, is_required, sort_order)
    select p_institution_id, v.name, v.name_bn, v.req, v.n
    from (values ('SSC certificate', 'এসএসসি সনদ', true, 10),
                 ('HSC certificate / marksheet', 'এইচএসসি সনদ / নম্বরপত্র', true, 20),
                 ('Birth certificate or NID', 'জন্ম নিবন্ধন বা এনআইডি', true, 30),
                 ('Passport size photos (4)', 'পাসপোর্ট সাইজ ছবি (৪টি)', true, 40),
                 ('Testimonial', 'প্রশংসাপত্র', false, 50)) v (name, name_bn, req, n)
    where not exists (select 1 from public.admission_papers where institution_id = p_institution_id)
$$;

create or replace function private.institutions_seed_papers()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform private.seed_admission_papers(new.id);
    return new;
end
$$;
create trigger institutions_seed_papers after insert on public.institutions
    for each row execute function private.institutions_seed_papers();
select private.seed_admission_papers(id) from public.institutions;

-- The courses that decide a lead's papers: the admitted course (or the one being admitted), else the
-- interested courses.
create or replace function private.paper_courses(p_lead_id uuid, p_course_id uuid default null)
returns uuid[]
language sql
stable
security definer
set search_path = ''
as $$
    select case when p_course_id is not null then array[p_course_id]
                when l.admitted_course_id is not null then array[l.admitted_course_id]
                else l.course_ids end
    from public.leads l where l.id = p_lead_id
$$;

-- Required papers that apply and are neither received nor marked not needed.
create or replace function private.papers_missing(p_lead_id uuid, p_course_id uuid default null)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select count(*)::int
    from public.leads l
    join public.admission_papers p on p.institution_id = l.institution_id
    where l.id = p_lead_id and p.is_active and p.is_required
      and (cardinality(p.course_ids) = 0 or p.course_ids && private.paper_courses(l.id, p_course_id))
      and not exists (select 1 from public.lead_papers lp where lp.lead_id = l.id and lp.paper_id = p.id)
$$;

-- The papers card (§3.7 5.2).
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
                rb.full_name as received_name, tb.full_name as returned_name,
                p.is_active and (cardinality(p.course_ids) = 0 or p.course_ids && courses) as applies
            from public.admission_papers p
            left join public.lead_papers lp on lp.lead_id = l.id and lp.paper_id = p.id
            left join public.profiles rb on rb.id = lp.received_by
            left join public.profiles tb on tb.id = lp.returned_by
            where p.institution_id = inst
        )
        select jsonb_build_object(
            'kept_at', (select kept_at from public.lead_paper_folders where lead_id = l.id),
            'required', count(*) filter (where x.applies and x.is_required and coalesce(x.status, '') <> 'not_needed'),
            'received', count(*) filter (where x.applies and x.is_required and x.status = 'received'),
            'missing', count(*) filter (where x.applies and x.is_required and x.status is null),
            'can_edit', public.can_write() and public.can_edit_lead(inst, l.assigned_to),
            'papers', coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'name_bn', x.name_bn,
                    'description', x.description, 'is_required', x.is_required, 'applies', x.applies,
                    'status', x.status, 'copy_type', x.copy_type, 'kept_at', x.kept_at, 'note', x.note,
                    'received_at', x.received_at, 'received_by', x.received_name,
                    'returned_at', x.returned_at, 'returned_by', x.returned_name)
                order by (not x.applies), x.sort_order, x.name)
                filter (where x.applies or x.status is not null), '[]'))
        from x);
end
$$;

-- Tick, untick or mark a paper not needed, with its details. Answers the missing count and, when the
-- last required paper came in on an open lead, the Ready stage to offer.
create or replace function public.set_lead_paper(p_lead_id uuid, p_paper_id uuid, p_row jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    p public.admission_papers;
    old public.lead_papers;
    v_status text := nullif(p_row ->> 'status', '');
    v_copy text := coalesce(nullif(p_row ->> 'copy_type', ''), 'photocopy');
    v_kept text := nullif(left(btrim(coalesce(p_row ->> 'kept_at', '')), 120), '');
    v_note text := nullif(left(btrim(coalesce(p_row ->> 'note', '')), 500), '');
    missing integer;
    ready public.pipeline_stages;
    kind text;
begin
    if not public.can_write() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    l := private.pipeline_lead(p_lead_id);
    select * into p from public.admission_papers where id = p_paper_id and institution_id = inst;
    if p.id is null then
        raise exception 'Paper not found.' using errcode = 'P0002';
    end if;
    if v_status is not null and v_status not in ('received', 'not_needed') then
        raise exception 'Unknown status.' using errcode = '22023';
    end if;
    if v_copy not in ('original', 'photocopy') then
        raise exception 'Unknown copy type.' using errcode = '22023';
    end if;
    select * into old from public.lead_papers where lead_id = l.id and paper_id = p.id for update;
    if v_status is null then
        delete from public.lead_papers where id = old.id;
    elsif old.id is null then
        insert into public.lead_papers (institution_id, lead_id, paper_id, status, copy_type, kept_at, note)
        values (inst, l.id, p.id, v_status, v_copy, v_kept, v_note);
    else
        update public.lead_papers set status = v_status, copy_type = v_copy, kept_at = v_kept, note = v_note,
            received_at = case when status <> v_status then now() else received_at end,
            received_by = case when status <> v_status then auth.uid() else received_by end,
            returned_at = case when v_copy = 'original' and v_status = 'received' then returned_at end,
            returned_by = case when v_copy = 'original' and v_status = 'received' then returned_by end,
            updated_at = now()
        where id = old.id;
    end if;
    if v_status is distinct from old.status then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, l.id, auth.uid(),
            case v_status when 'received' then 'paper_received' when 'not_needed' then 'paper_not_needed' else 'paper_unticked' end,
            jsonb_build_object('paper_id', p.id, 'paper', p.name, 'copy_type', case when v_status = 'received' then v_copy end));
    end if;
    missing := private.papers_missing(l.id);
    select st.kind into kind from public.pipeline_stages st where st.id = l.stage_id;
    if missing = 0 and v_status is not null and old.status is null and kind = 'open' then
        select st.* into ready from public.pipeline_stages st
        where st.institution_id = inst and st.key = 'ready' and st.is_active and st.kind = 'open' and st.id <> l.stage_id;
    end if;
    return jsonb_build_object('missing', missing,
        'ready', case when ready.id is not null then jsonb_build_object('id', ready.id, 'name', ready.name, 'name_bn', ready.name_bn,
            'needs_more', ready.ask_date or ready.note_required) end);
end
$$;

-- An original handed back to the student, or with us again.
create or replace function public.set_paper_returned(p_lead_id uuid, p_paper_id uuid, p_returned boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    lp public.lead_papers;
begin
    if not public.can_write() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    l := private.pipeline_lead(p_lead_id);
    select * into lp from public.lead_papers where lead_id = l.id and paper_id = p_paper_id for update;
    if lp.id is null or lp.status <> 'received' or lp.copy_type <> 'original' then
        raise exception 'Only a received original can be handed back.' using errcode = '55000';
    end if;
    if p_returned = (lp.returned_at is not null) then
        return;
    end if;
    update public.lead_papers set returned_at = case when p_returned then now() end,
        returned_by = case when p_returned then auth.uid() end, updated_at = now()
    where id = lp.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), case when p_returned then 'paper_returned' else 'paper_back_with_us' end,
        jsonb_build_object('paper_id', p_paper_id, 'paper', (select name from public.admission_papers where id = p_paper_id)));
end
$$;

-- Where the whole file is kept; null removes the place.
create or replace function public.set_paper_folder(p_lead_id uuid, p_kept_at text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    v text := nullif(left(btrim(coalesce(p_kept_at, '')), 120), '');
begin
    if not public.can_write() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    l := private.pipeline_lead(p_lead_id);
    if v is null then
        delete from public.lead_paper_folders where lead_id = l.id;
    else
        insert into public.lead_paper_folders (lead_id, institution_id, kept_at) values (l.id, inst, v)
        on conflict (lead_id) do update set kept_at = excluded.kept_at, updated_by = auth.uid(), updated_at = now();
    end if;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), case when v is null then 'paper_folder_removed' else 'paper_folder_set' end,
        jsonb_build_object('kept_at', v));
end
$$;

-- "Used before:" places, most used first.
create or replace function public.paper_place_suggestions()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(jsonb_agg(kept_at order by n desc, last desc), '[]')
    from (select kept_at, count(*) as n, max(updated_at) as last from public.lead_paper_folders
          where institution_id = public.current_institution_id() and public.is_active_member()
          group by kept_at order by count(*) desc, max(updated_at) desc limit 12) s
$$;

-- Settings → Required papers (§3.7 5.3).
create or replace function public.admission_paper_save(p_id uuid, p_row jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_name text := btrim(coalesce(p_row ->> 'name', ''));
    v_courses uuid[];
    v_id uuid;
begin
    if inst is null or not public.can_write() or not public.has_permission('settings.manage') then
        raise exception 'Only admins can change the required papers.' using errcode = '42501';
    end if;
    if v_name = '' or length(v_name) > 60 then
        raise exception 'Please enter a name (up to 60 letters).' using errcode = '22023';
    end if;
    select coalesce(array_agg(x::uuid), '{}') into v_courses from jsonb_array_elements_text(coalesce(p_row -> 'course_ids', '[]')) x;
    if exists (select 1 from unnest(v_courses) c where not exists (select 1 from public.courses where id = c and institution_id = inst)) then
        raise exception 'Unknown course.' using errcode = '22023';
    end if;
    if coalesce((p_row ->> 'some_courses')::boolean, false) and cardinality(v_courses) = 0 then
        raise exception 'Choose at least one course.' using errcode = '22023';
    end if;
    begin
        if p_id is null then
            insert into public.admission_papers (institution_id, name, name_bn, description, is_required, course_ids, sort_order, is_active)
            values (inst, v_name, nullif(btrim(p_row ->> 'name_bn'), ''), nullif(btrim(p_row ->> 'description'), ''),
                coalesce((p_row ->> 'is_required')::boolean, true), v_courses,
                coalesce((select max(sort_order) + 10 from public.admission_papers where institution_id = inst), 10),
                coalesce((p_row ->> 'is_active')::boolean, true))
            returning id into v_id;
        else
            update public.admission_papers set name = v_name, name_bn = nullif(btrim(p_row ->> 'name_bn'), ''),
                description = nullif(btrim(p_row ->> 'description'), ''),
                is_required = coalesce((p_row ->> 'is_required')::boolean, is_required), course_ids = v_courses,
                is_active = coalesce((p_row ->> 'is_active')::boolean, is_active), updated_at = now()
            where id = p_id and institution_id = inst
            returning id into v_id;
            if v_id is null then
                raise exception 'Paper not found.' using errcode = 'P0002';
            end if;
        end if;
    exception when unique_violation then
        raise exception 'A paper with this name already exists.' using errcode = '23505';
    end;
    perform private.audit(inst, 'admission_paper.saved', 'admission_paper', v_id::text, null, p_row);
    return v_id;
end
$$;

-- Remove a paper nobody has ticked; one in use is switched off instead.
create or replace function public.admission_paper_delete(p_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.can_write() or not public.has_permission('settings.manage') then
        raise exception 'Only admins can change the required papers.' using errcode = '42501';
    end if;
    if not exists (select 1 from public.admission_papers where id = p_id and institution_id = inst) then
        raise exception 'Paper not found.' using errcode = 'P0002';
    end if;
    perform private.audit(inst, 'admission_paper.removed', 'admission_paper', p_id::text, null, null);
    if exists (select 1 from public.lead_papers where paper_id = p_id) then
        update public.admission_papers set is_active = false, updated_at = now() where id = p_id;
        return 'switched_off';
    end if;
    delete from public.admission_papers where id = p_id;
    return 'deleted';
end
$$;

create or replace function public.admission_papers_reorder(p_ids uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.can_write() or not public.has_permission('settings.manage') then
        raise exception 'Only admins can change the required papers.' using errcode = '42501';
    end if;
    update public.admission_papers p set sort_order = o.n * 10, updated_at = now()
    from unnest(p_ids) with ordinality o (id, n)
    where p.id = o.id and p.institution_id = inst;
end
$$;

revoke execute on function public.lead_papers(uuid), public.set_lead_paper(uuid, uuid, jsonb),
    public.set_paper_returned(uuid, uuid, boolean), public.set_paper_folder(uuid, text), public.paper_place_suggestions(),
    public.admission_paper_save(uuid, jsonb), public.admission_paper_delete(uuid), public.admission_papers_reorder(uuid[])
    from public, anon;
grant execute on function public.lead_papers(uuid), public.set_lead_paper(uuid, uuid, jsonb),
    public.set_paper_returned(uuid, uuid, boolean), public.set_paper_folder(uuid, text), public.paper_place_suggestions(),
    public.admission_paper_save(uuid, jsonb), public.admission_paper_delete(uuid), public.admission_papers_reorder(uuid[])
    to authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
