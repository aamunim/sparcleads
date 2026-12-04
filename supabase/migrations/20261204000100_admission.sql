-- 3-A: academic years (§3.2 0.10.1), batch sections (§3.6 4.6), admitting a lead and cancelling an
-- admission (§3.3), and student IDs with patterns, ranges and counters (§3.5). Decisions D131–D134.

-- ---------------------------------------------------------------------------
-- Permissions (§0.10.6); Owner through '*', Admin by default
-- ---------------------------------------------------------------------------

insert into public.permissions (key, group_key, label_en, label_bn, owner_only, platform_only) values
    ('year.manage', 'admission', 'Academic years', 'শিক্ষাবর্ষ', false, false),
    ('year.close', 'admission', 'Close an admission year', 'ভর্তির বছর বন্ধ করা', false, false),
    ('year.reopen', 'admission', 'Reopen a closed year', 'বন্ধ বছর আবার খোলা', false, false),
    ('seats.manage', 'admission', 'Seats and sections', 'আসন ও সেকশন', false, false),
    ('admission.cancel', 'admission', 'Cancel an admission', 'ভর্তি বাতিল', false, false)
on conflict (key) do nothing;

update public.roles set permissions = permissions
    || array(select p from unnest(array['year.manage', 'year.close', 'seats.manage', 'admission.cancel']) p
             where not (p = any (permissions)))
where key = 'admin';

create or replace function private.roles_admission_default()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.key = 'admin' and new.is_system then
        new.permissions := new.permissions
            || array(select p from unnest(array['year.manage', 'year.close', 'seats.manage', 'admission.cancel']) p
                     where not (p = any (new.permissions)));
    end if;
    return new;
end
$$;
create trigger roles_admission_default before insert on public.roles
    for each row execute function private.roles_admission_default();

-- ---------------------------------------------------------------------------
-- Settings → Admission rules (§3.3 1.8)
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('admission',
     '{"type": "object", "additionalProperties": false, "properties": {
        "mark": {"type": "object"},
        "cancel": {"type": "object"},
        "batch_required": {"type": "boolean"},
        "allow_overbooking": {"type": "boolean"},
        "student_id": {"type": "object", "additionalProperties": false, "properties": {
            "mode": {"enum": ["auto", "manual", "off"]},
            "pattern": {"type": "string", "maxLength": 40, "pattern": "\\{0+\\}"},
            "year_from": {"enum": ["admission", "batch"]}}},
        "closed_in_list": {"enum": ["hide", "show"]},
        "papers_on_admit": {"enum": ["block", "warn", "allow"]}}}',
     '{"mark": {"mode": "all"}, "cancel": {"mode": "roles", "roles": ["admin"]}, "batch_required": false,
       "allow_overbooking": false, "student_id": {"mode": "auto", "pattern": "{YY}{000}", "year_from": "admission"},
       "closed_in_list": "hide", "papers_on_admit": "warn"}',
     'Who may admit and cancel, batches, papers and student IDs (§3.3 1.8).', 'settings.manage');

-- ---------------------------------------------------------------------------
-- Academic years (§3.2 0.10.1). For now one list per institution (D131).
-- ---------------------------------------------------------------------------

create table public.academic_years (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    level_id uuid references public.institution_levels (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 40),
    start_date date not null,
    end_date date not null,
    admission_opens date,
    admission_closes date,
    status text not null default 'open' check (status in ('planning', 'open', 'closed', 'archived')),
    is_current boolean not null default false,
    created_by uuid references auth.users (id) on delete set null default auth.uid(),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    check (end_date > start_date and end_date <= start_date + 800),
    check (admission_closes is null or admission_opens is null or admission_closes >= admission_opens)
);
create unique index academic_years_name_key on public.academic_years
    (institution_id, coalesce(level_id, '00000000-0000-0000-0000-000000000000'), lower(btrim(name)));
create unique index academic_years_current_key on public.academic_years
    (institution_id, coalesce(level_id, '00000000-0000-0000-0000-000000000000')) where is_current;

alter table public.academic_years enable row level security;
create policy academic_years_select on public.academic_years for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
revoke all on public.academic_years from anon, authenticated;
grant select on public.academic_years to authenticated;

-- The first year of an institution, from its type (D132): colleges, polytechnics and universities
-- run a July–June session ("2026–27"); schools and kindergartens a calendar year, the next one from
-- October (admission season); coaching the calendar year.
create or replace function private.first_academic_year(p_institution_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    tz text := coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka');
    today date := (now() at time zone tz)::date;
    kind text := (select institution_type from public.institution_levels where institution_id = p_institution_id
                  order by sort, created_at limit 1);
    y integer := extract(year from today)::int;
    v_name text;
    v_start date;
    v_end date;
begin
    if exists (select 1 from public.academic_years where institution_id = p_institution_id) then
        return;
    end if;
    if kind in ('college', 'polytechnic', 'university') then
        if extract(month from today) < 7 then
            y := y - 1;
        end if;
        v_name := y || '–' || lpad(((y + 1) % 100)::text, 2, '0');
        v_start := make_date(y, 7, 1);
        v_end := make_date(y + 1, 6, 30);
    else
        if kind in ('kg', 'primary', 'high_school') and extract(month from today) >= 10 then
            y := y + 1;
        end if;
        v_name := y::text;
        v_start := make_date(y, 1, 1);
        v_end := make_date(y, 12, 31);
    end if;
    insert into public.academic_years (institution_id, name, start_date, end_date, status, is_current, created_by)
    values (p_institution_id, v_name, v_start, v_end, 'open', true, null);
end
$$;

create or replace function private.institutions_first_year()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform private.first_academic_year(new.id);
    return new;
end
$$;
create trigger institutions_first_year after insert on public.institutions
    for each row execute function private.institutions_first_year();

select private.first_academic_year(id) from public.institutions;

create or replace function private.current_year(p_institution_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
    select id from public.academic_years
    where institution_id = p_institution_id and is_current
    order by level_id nulls first limit 1
$$;

-- Every lead belongs to the year it wants to join; new leads take the current year.
alter table public.leads add column academic_year_id uuid references public.academic_years (id) on delete set null;
update public.leads l set academic_year_id = private.current_year(l.institution_id) where academic_year_id is null;
create index leads_year_idx on public.leads (institution_id, academic_year_id);

create or replace function private.leads_default_year()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.academic_year_id is null then
        new.academic_year_id := private.current_year(new.institution_id);
    elsif not exists (select 1 from public.academic_years y where y.id = new.academic_year_id and y.institution_id = new.institution_id) then
        raise exception 'Unknown academic year.' using errcode = '22023';
    end if;
    return new;
end
$$;
create trigger leads_1_default_year before insert on public.leads
    for each row execute function private.leads_default_year();

create or replace function public.academic_years_list()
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
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object('id', y.id, 'name', y.name, 'start_date', y.start_date,
            'end_date', y.end_date, 'admission_opens', y.admission_opens, 'admission_closes', y.admission_closes,
            'status', y.status, 'is_current', y.is_current,
            'leads', (select count(*) from public.leads l where l.academic_year_id = y.id and l.deleted_at is null and l.merged_into is null),
            'admitted', (select count(*) from public.leads l where l.academic_year_id = y.id and l.admitted_at is not null
                         and l.deleted_at is null and l.merged_into is null))
        order by y.start_date desc, y.name)
        from public.academic_years y where y.institution_id = inst), '[]');
end
$$;

-- Add or change a year. Closing needs year.close; reopening a closed year needs year.reopen.
create or replace function public.academic_year_save(p_id uuid, p_row jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_name text := btrim(coalesce(p_row ->> 'name', ''));
    v_start date;
    v_end date;
    v_opens date;
    v_closes date;
    v_status text := coalesce(p_row ->> 'status', 'open');
    old public.academic_years;
    v_id uuid;
begin
    if inst is null or not public.can_write() or not public.has_permission('year.manage') then
        raise exception 'Only an admin can change academic years.' using errcode = '42501';
    end if;
    if v_name = '' or length(v_name) > 40 then
        raise exception 'Please enter a name, e.g. 2026–27.' using errcode = '22023';
    end if;
    begin
        v_start := (p_row ->> 'start_date')::date;
        v_end := (p_row ->> 'end_date')::date;
        v_opens := (p_row ->> 'admission_opens')::date;
        v_closes := (p_row ->> 'admission_closes')::date;
    exception when others then
        raise exception 'Dates must look like 2026-07-01.' using errcode = '22023';
    end;
    if v_start is null or v_end is null then
        raise exception 'Please choose the start and end dates.' using errcode = '22023';
    end if;
    if v_end <= v_start then
        raise exception 'The end date must be after the start date.' using errcode = '22023';
    end if;
    if v_end > v_start + 800 then
        raise exception 'A year can be at most two years long.' using errcode = '22023';
    end if;
    if v_opens is not null and v_closes is not null and v_closes < v_opens then
        raise exception 'Admission must close after it opens.' using errcode = '22023';
    end if;
    if v_status not in ('planning', 'open', 'closed', 'archived') then
        raise exception 'Unknown status.' using errcode = '22023';
    end if;
    if p_id is not null then
        select * into old from public.academic_years where id = p_id and institution_id = inst for update;
        if old.id is null then
            raise exception 'Year not found.' using errcode = 'P0002';
        end if;
    end if;
    if v_status in ('closed', 'archived') and coalesce(old.status, 'open') not in ('closed', 'archived')
       and not public.has_permission('year.close') then
        raise exception 'You can''t close an admission year.' using errcode = '42501';
    end if;
    if old.status in ('closed', 'archived') and v_status in ('planning', 'open') and not public.has_permission('year.reopen') then
        raise exception 'Only someone who may reopen years can open a closed year.' using errcode = '42501';
    end if;
    begin
        if old.id is null then
            insert into public.academic_years (institution_id, name, start_date, end_date, admission_opens, admission_closes, status)
            values (inst, v_name, v_start, v_end, v_opens, v_closes, v_status)
            returning id into v_id;
        else
            update public.academic_years set name = v_name, start_date = v_start, end_date = v_end, admission_opens = v_opens,
                admission_closes = v_closes, status = v_status, updated_at = now()
            where id = old.id
            returning id into v_id;
        end if;
    exception when unique_violation then
        raise exception 'A year with this name already exists.' using errcode = '23505';
    end;
    perform private.audit(inst, 'academic_year.saved', 'academic_year', v_id::text,
        case when old.id is null then null else to_jsonb(old) end,
        (select to_jsonb(y) from public.academic_years y where y.id = v_id));
    return v_id;
end
$$;

-- Make a year the current one: new leads join it and lists show it first.
create or replace function public.academic_year_set_current(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    y public.academic_years;
begin
    if inst is null or not public.can_write() or not public.has_permission('year.manage') then
        raise exception 'Only an admin can change academic years.' using errcode = '42501';
    end if;
    select * into y from public.academic_years where id = p_id and institution_id = inst;
    if y.id is null then
        raise exception 'Year not found.' using errcode = 'P0002';
    end if;
    if y.status in ('closed', 'archived') then
        raise exception 'A closed year can''t be the current one.' using errcode = '55000';
    end if;
    update public.academic_years set is_current = false, updated_at = now()
    where institution_id = inst and is_current and coalesce(level_id, '00000000-0000-0000-0000-000000000000')
        = coalesce(y.level_id, '00000000-0000-0000-0000-000000000000') and id <> y.id;
    update public.academic_years set is_current = true, updated_at = now() where id = y.id;
    perform private.audit(inst, 'academic_year.made_current', 'academic_year', y.id::text, null, jsonb_build_object('name', y.name));
end
$$;

-- Move a lead that is not admitted to another year (defer to the next intake, §3.2 0.10.4).
create or replace function public.set_lead_year(p_lead_id uuid, p_year_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    y public.academic_years;
begin
    l := private.pipeline_lead(p_lead_id);
    if l.admitted_at is not null then
        raise exception 'An admitted student stays in their year.' using errcode = '55000';
    end if;
    select * into y from public.academic_years where id = p_year_id and institution_id = inst;
    if y.id is null then
        raise exception 'Year not found.' using errcode = 'P0002';
    end if;
    if y.status in ('closed', 'archived') then
        raise exception 'This year is closed.' using errcode = '55000';
    end if;
    if l.academic_year_id is not distinct from y.id then
        return;
    end if;
    update public.leads set academic_year_id = y.id where id = l.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'year_changed', jsonb_build_object('from', l.academic_year_id, 'to', y.id, 'name', y.name));
end
$$;

-- ---------------------------------------------------------------------------
-- Batch sections (§3.6 4.6)
-- ---------------------------------------------------------------------------

create table public.batch_sections (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    batch_id uuid not null references public.batches (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 40),
    sort_order integer not null default 0,
    is_active boolean not null default true,
    created_at timestamptz not null default now()
);
create unique index batch_sections_name_key on public.batch_sections (institution_id, batch_id, lower(btrim(name)));

alter table public.batch_sections enable row level security;
create policy batch_sections_select on public.batch_sections for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
revoke all on public.batch_sections from anon, authenticated;
grant select on public.batch_sections to authenticated;

-- Add, rename or switch off a section; a section in use is switched off, never removed.
create or replace function public.batch_section_save(p_id uuid, p_batch_id uuid, p_name text, p_active boolean default true)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_name text := btrim(coalesce(p_name, ''));
    b public.batches;
    v_id uuid;
begin
    if inst is null or not public.can_write()
       or not (public.has_permission('settings.manage') or public.has_permission('seats.manage')) then
        raise exception 'Only an admin can change sections.' using errcode = '42501';
    end if;
    if v_name = '' or length(v_name) > 40 then
        raise exception 'Please enter a section name, e.g. A.' using errcode = '22023';
    end if;
    select * into b from public.batches where id = p_batch_id and institution_id = inst;
    if b.id is null then
        raise exception 'Batch not found.' using errcode = 'P0002';
    end if;
    begin
        if p_id is null then
            insert into public.batch_sections (institution_id, batch_id, name, sort_order)
            values (inst, b.id, v_name, coalesce((select max(sort_order) + 10 from public.batch_sections where batch_id = b.id), 10))
            returning id into v_id;
        else
            update public.batch_sections set name = v_name, is_active = coalesce(p_active, true)
            where id = p_id and batch_id = b.id and institution_id = inst
            returning id into v_id;
            if v_id is null then
                raise exception 'Section not found.' using errcode = 'P0002';
            end if;
        end if;
    exception when unique_violation then
        raise exception 'This batch already has a section with this name.' using errcode = '23505';
    end;
    perform private.audit(inst, 'batch_section.saved', 'batch_section', v_id::text, null,
        jsonb_build_object('batch_id', b.id, 'name', v_name, 'is_active', coalesce(p_active, true)));
    return v_id;
end
$$;

-- ---------------------------------------------------------------------------
-- Admission columns on the lead (§3.3 1.5, §3.3 1.7)
-- ---------------------------------------------------------------------------

alter table public.leads
    add column admitted_at timestamptz,
    add column admitted_by uuid references auth.users (id),
    add column admitted_course_id uuid references public.courses (id) on delete set null,
    add column admitted_batch_id uuid references public.batches (id) on delete set null,
    add column admitted_section_id uuid references public.batch_sections (id) on delete set null,
    add column student_ref text check (length(btrim(student_ref)) between 1 and 40),
    add column admission_note text check (length(admission_note) <= 1000),
    add column cancelled_at timestamptz,
    add column cancelled_by uuid references auth.users (id),
    add column cancel_reason text check (length(cancel_reason) <= 200),
    add column cancel_note text check (length(cancel_note) <= 1000);

create unique index leads_student_ref_key on public.leads (institution_id, lower(btrim(student_ref)))
    where student_ref is not null and merged_into is null;
create index leads_admitted_batch_idx on public.leads (admitted_batch_id) where admitted_at is not null;
create index leads_admitted_idx on public.leads (institution_id, admitted_at) where admitted_at is not null;

-- Admission columns change only through Mark admitted / Cancel admission (§3.6 4.5 guard).
create or replace function private.leads_guard_admission()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if auth.uid() is null or current_setting('app.pipeline_action', true) = 'on'
       or current_setting('app.lead_system_write', true) = 'on' then
        return new;
    end if;
    if (new.admitted_at, new.admitted_by, new.admitted_course_id, new.admitted_batch_id, new.admitted_section_id,
        new.student_ref, new.admission_note, new.cancelled_at, new.cancelled_by, new.cancel_reason, new.cancel_note)
       is distinct from
       (old.admitted_at, old.admitted_by, old.admitted_course_id, old.admitted_batch_id, old.admitted_section_id,
        old.student_ref, old.admission_note, old.cancelled_at, old.cancelled_by, old.cancel_reason, old.cancel_note) then
        raise exception 'Use Mark admitted or Cancel admission for this.' using errcode = '42501';
    end if;
    return new;
end
$$;
create trigger leads_2_guard_admission before update on public.leads
    for each row execute function private.leads_guard_admission();

-- ---------------------------------------------------------------------------
-- Who may admit and cancel (§3.3 1.2)
-- ---------------------------------------------------------------------------

-- A who-rule {mode: all | roles | users, roles: [...], user_ids: [...]}; the Owner always passes.
create or replace function private.who_rule_allows(p_institution_id uuid, p_user uuid, p_rule jsonb)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((
        select m.status = 'active' and (
            '*' = any (r.permissions)
            or coalesce(p_rule ->> 'mode', 'all') = 'all'
            or (p_rule ->> 'mode' = 'roles' and (coalesce(p_rule -> 'roles', '[]') ? r.key or coalesce(p_rule -> 'roles', '[]') ? r.acts_as))
            or (p_rule ->> 'mode' = 'users' and coalesce(p_rule -> 'user_ids', '[]') ? p_user::text))
        from public.memberships m
        join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
        where m.institution_id = p_institution_id and m.user_id = p_user), false)
$$;

create or replace function public.can_mark_admitted()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.current_institution_id() is not null and public.can_write()
       and private.who_rule_allows(public.current_institution_id(), auth.uid(),
                                   private.setting(public.current_institution_id(), 'admission') -> 'mark')
$$;

create or replace function public.can_cancel_admission()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.current_institution_id() is not null and public.can_write()
       and (public.has_permission('admission.cancel')
            or coalesce(private.setting(public.current_institution_id(), 'admission') -> 'cancel' ->> 'mode', 'roles') <> 'roles'
               and private.who_rule_allows(public.current_institution_id(), auth.uid(),
                                           private.setting(public.current_institution_id(), 'admission') -> 'cancel')
            or private.who_rule_allows(public.current_institution_id(), auth.uid(),
                                       coalesce(private.setting(public.current_institution_id(), 'admission') -> 'cancel',
                                                '{"mode": "roles", "roles": ["admin"]}')))
$$;

-- ---------------------------------------------------------------------------
-- Student IDs (§3.5)
-- ---------------------------------------------------------------------------

create table public.student_id_rules (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    course_id uuid references public.courses (id) on delete cascade,
    batch_id uuid references public.batches (id) on delete cascade,
    section_id uuid references public.batch_sections (id) on delete cascade,
    kind text not null check (kind in ('pattern', 'range')),
    pattern text check (length(pattern) <= 40 and pattern ~ '\{0+\}'),
    range_start bigint check (range_start >= 0),
    range_end bigint,
    updated_at timestamptz not null default now(),
    check (num_nonnulls(course_id, batch_id, section_id) = 1),
    check ((kind = 'pattern' and pattern is not null and range_start is null and range_end is null)
        or (kind = 'range' and pattern is null and range_start is not null and range_end >= range_start
            and range_end - range_start < 100000))
);
create unique index student_id_rules_course_key on public.student_id_rules (institution_id, course_id) where course_id is not null;
create unique index student_id_rules_batch_key on public.student_id_rules (institution_id, batch_id) where batch_id is not null;
create unique index student_id_rules_section_key on public.student_id_rules (institution_id, section_id) where section_id is not null;

alter table public.student_id_rules enable row level security;
create policy student_id_rules_select on public.student_id_rules for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
revoke all on public.student_id_rules from anon, authenticated;
grant select on public.student_id_rules to authenticated;

-- The last number given in each series; never read by the app.
create table public.admission_counters (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    scope text not null check (length(scope) <= 200),
    last_value bigint not null default 0,
    primary key (institution_id, scope)
);
alter table public.admission_counters enable row level security;
revoke all on public.admission_counters from anon, authenticated;

-- {YYYY} {YY} {SESSION} {CODE} and {0…0}; with no number part the number goes at the end.
create or replace function private.ref_format(p_pattern text, p_year integer, p_code text, p_n bigint)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
    zeros text := substring(p_pattern from '\{(0+)\}');
    out text := p_pattern;
begin
    out := replace(out, '{YYYY}', p_year::text);
    out := replace(out, '{YY}', lpad((p_year % 100)::text, 2, '0'));
    out := replace(out, '{SESSION}', p_year || '-' || lpad(((p_year + 1) % 100)::text, 2, '0'));
    out := replace(out, '{CODE}', upper(coalesce(p_code, '')));
    if zeros is null then
        return out || p_n::text;
    end if;
    return replace(out, '{' || zeros || '}', lpad(p_n::text, length(zeros), '0'));
end
$$;

-- The year in the ID: the admission day, or the batch's start year (its date, a year in its name, this year).
create or replace function private.ref_year(p_institution_id uuid, p_batch_id uuid, p_at timestamptz)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select case when coalesce(private.setting(p_institution_id, 'admission') -> 'student_id' ->> 'year_from', 'admission') = 'batch'
                     and p_batch_id is not null
                then coalesce((select extract(year from b.start_date)::int from public.batches b where b.id = p_batch_id),
                              (select substring(b.name from '((?:19|20)[0-9]{2})')::int from public.batches b where b.id = p_batch_id),
                              extract(year from (p_at at time zone i.time_zone))::int)
                else extract(year from (p_at at time zone i.time_zone))::int end
    from public.institutions i where i.id = p_institution_id
$$;

-- The most exact rule: section → batch → course.
create or replace function private.student_rule(p_course_id uuid, p_batch_id uuid, p_section_id uuid)
returns public.student_id_rules
language sql
stable
security definer
set search_path = ''
as $$
    select r.* from public.student_id_rules r
    where (p_section_id is not null and r.section_id = p_section_id)
       or (p_batch_id is not null and r.batch_id = p_batch_id)
       or (p_course_id is not null and r.course_id = p_course_id)
    order by (r.section_id is not null) desc, (r.batch_id is not null) desc
    limit 1
$$;

create or replace function private.ref_used(p_institution_id uuid, p_ref text, p_except uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from public.leads l
                   where l.institution_id = p_institution_id and l.student_ref is not null and l.merged_into is null
                     and lower(btrim(l.student_ref)) = lower(btrim(p_ref)) and l.id is distinct from p_except)
$$;

-- The next ID for a place. p_take: count it (inside the admission); otherwise only a preview.
create or replace function private.next_student_ref(p_institution_id uuid, p_course_id uuid, p_batch_id uuid,
    p_section_id uuid, p_at timestamptz, p_take boolean)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    rule public.student_id_rules := private.student_rule(p_course_id, p_batch_id, p_section_id);
    cfg jsonb := coalesce(private.setting(p_institution_id, 'admission') -> 'student_id', '{}');
    v_pattern text;
    v_year integer;
    v_code text;
    v_scope text;
    n bigint;
    v_ref text;
    place text;
    tries integer := 0;
begin
    if rule.kind = 'range' then
        select min(g) into n from generate_series(rule.range_start, rule.range_end) g
        where not private.ref_used(p_institution_id, g::text, null);
        if n is null then
            place := coalesce((select s.name from public.batch_sections s where s.id = rule.section_id),
                              (select b.name from public.batches b where b.id = rule.batch_id),
                              (select c.name from public.courses c where c.id = rule.course_id));
            raise exception 'All student IDs of % (% – %) are used. Make the range bigger in Settings → Student ID rules.',
                place, rule.range_start, rule.range_end using errcode = '55000';
        end if;
        return n::text;
    end if;
    v_pattern := coalesce(rule.pattern, nullif(cfg ->> 'pattern', ''), '{YY}{000}');
    v_year := private.ref_year(p_institution_id, p_batch_id, coalesce(p_at, now()));
    v_code := (select short_code from public.courses where id = p_course_id);
    v_scope := coalesce(rule.id::text, 'default') || ':'
        || case when v_pattern ~ '\{(YYYY|YY|SESSION)\}' then v_year::text else 'all' end
        || case when v_pattern like '%{CODE}%' then ':' || upper(coalesce(v_code, '')) else '' end;
    if p_take then
        insert into public.admission_counters (institution_id, scope) values (p_institution_id, v_scope) on conflict do nothing;
        select last_value into n from public.admission_counters where institution_id = p_institution_id and scope = v_scope for update;
    else
        n := coalesce((select last_value from public.admission_counters where institution_id = p_institution_id and scope = v_scope), 0);
    end if;
    loop
        n := n + 1;
        tries := tries + 1;
        v_ref := private.ref_format(v_pattern, v_year, v_code, n);
        exit when not private.ref_used(p_institution_id, v_ref, null);
        if tries > 100000 then
            raise exception 'No free student ID in this series.' using errcode = '55000';
        end if;
    end loop;
    if p_take then
        update public.admission_counters set last_value = n where institution_id = p_institution_id and scope = v_scope;
    end if;
    return v_ref;
end
$$;

-- The ID the admission would give now (never counts a number).
create or replace function public.preview_student_ref(p_course_id uuid, p_batch_id uuid default null, p_section_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    mode text;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    mode := coalesce(private.setting(inst, 'admission') -> 'student_id' ->> 'mode', 'auto');
    if mode <> 'auto' then
        return jsonb_build_object('mode', mode);
    end if;
    begin
        return jsonb_build_object('mode', mode, 'ref', private.next_student_ref(inst, p_course_id, p_batch_id, p_section_id, now(), false));
    exception when sqlstate '55000' then
        return jsonb_build_object('mode', mode, 'full', true, 'message', sqlerrm);
    end;
end
$$;

-- Settings → Student ID rules: one rule per course, batch or section; ranges never overlap (§3.5 3.4).
create or replace function public.student_id_rule_save(p_level text, p_target uuid, p_row jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_kind text := p_row ->> 'kind';
    v_pattern text := nullif(btrim(coalesce(p_row ->> 'pattern', '')), '');
    v_start bigint;
    v_end bigint;
    clash text;
begin
    if inst is null or not public.can_write() or not public.has_permission('settings.manage') then
        raise exception 'Only an admin can change student ID rules.' using errcode = '42501';
    end if;
    if p_level not in ('course', 'batch', 'section') then
        raise exception 'Unknown place.' using errcode = '22023';
    end if;
    if (p_level = 'course' and not exists (select 1 from public.courses where id = p_target and institution_id = inst))
       or (p_level = 'batch' and not exists (select 1 from public.batches where id = p_target and institution_id = inst))
       or (p_level = 'section' and not exists (select 1 from public.batch_sections where id = p_target and institution_id = inst)) then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    delete from public.student_id_rules
    where institution_id = inst
      and ((p_level = 'course' and course_id = p_target) or (p_level = 'batch' and batch_id = p_target)
           or (p_level = 'section' and section_id = p_target));
    if v_kind is null or v_kind = 'inherit' then
        perform private.audit(inst, 'student_id_rule.removed', 'student_id_rule', p_target::text, null, jsonb_build_object('level', p_level));
        return;
    end if;
    if v_kind = 'pattern' then
        if v_pattern is null or v_pattern !~ '\{0+\}' or length(v_pattern) > 40 then
            raise exception 'The student ID pattern needs a number part, e.g. {0000}.' using errcode = '22023';
        end if;
    elsif v_kind = 'range' then
        begin
            v_start := (p_row ->> 'start')::bigint;
            v_end := (p_row ->> 'end')::bigint;
        exception when others then
            raise exception 'Type the first and last numbers.' using errcode = '22023';
        end;
        if v_start is null or v_end is null or v_start < 0 or v_end < v_start then
            raise exception 'The last number must not be smaller than the first.' using errcode = '22023';
        end if;
        if v_end - v_start >= 100000 then
            raise exception 'A range can hold at most 100,000 IDs.' using errcode = '22023';
        end if;
        select coalesce(s.name, b.name, c.name) into clash
        from public.student_id_rules r
        left join public.batch_sections s on s.id = r.section_id
        left join public.batches b on b.id = r.batch_id
        left join public.courses c on c.id = r.course_id
        where r.institution_id = inst and r.kind = 'range' and r.range_start <= v_end and r.range_end >= v_start
        limit 1;
        if clash is not null then
            raise exception 'This range overlaps the range of %.', clash using errcode = '23P01';
        end if;
        v_pattern := null;
    else
        raise exception 'Unknown kind.' using errcode = '22023';
    end if;
    insert into public.student_id_rules (institution_id, course_id, batch_id, section_id, kind, pattern, range_start, range_end)
    values (inst, case when p_level = 'course' then p_target end, case when p_level = 'batch' then p_target end,
            case when p_level = 'section' then p_target end, v_kind, v_pattern, v_start, v_end);
    perform private.audit(inst, 'student_id_rule.saved', 'student_id_rule', p_target::text, null,
        jsonb_build_object('level', p_level, 'kind', v_kind, 'pattern', v_pattern, 'start', v_start, 'end', v_end));
end
$$;

-- ---------------------------------------------------------------------------
-- The admit sheet's data (§3.3 1.3)
-- ---------------------------------------------------------------------------

create or replace function private.batch_taken(p_batch_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select count(*)::int from public.leads
    where admitted_batch_id = p_batch_id and admitted_at is not null and deleted_at is null and merged_into is null
$$;

-- Batches of a course with seats taken and left, and their active sections.
create or replace function public.admission_batches(p_course_id uuid)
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
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'start_date', b.start_date,
            'class_time', b.class_time, 'status', b.status, 'seat_capacity', b.seat_capacity,
            'taken', private.batch_taken(b.id),
            'left', case when b.seat_capacity is null then null else greatest(b.seat_capacity - private.batch_taken(b.id), 0) end,
            'sections', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name) order by s.sort_order, s.name)
                                  from public.batch_sections s where s.batch_id = b.id and s.is_active), '[]'))
        order by b.start_date nulls last, b.sort_order, b.name)
        from public.batches b
        where b.course_id = p_course_id and b.institution_id = inst and b.is_active), '[]');
end
$$;

-- Everything the sheet needs on opening: rules, courses (interested first), the kept ID, the year.
create or replace function public.admission_form(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    cfg jsonb;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or l.deleted_at is not null or l.merged_into is not null
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    cfg := coalesce(private.setting(inst, 'admission'), '{}');
    return jsonb_build_object(
        'can_mark', public.can_mark_admitted() and public.can_edit_lead(inst, l.assigned_to),
        'batch_required', coalesce((cfg ->> 'batch_required')::boolean, false),
        'allow_overbooking', coalesce((cfg ->> 'allow_overbooking')::boolean, false),
        'id_mode', coalesce(cfg -> 'student_id' ->> 'mode', 'auto'),
        'papers_on_admit', coalesce(cfg ->> 'papers_on_admit', 'warn'),
        'kept_ref', l.student_ref,
        'year', (select jsonb_build_object('id', y.id, 'name', y.name, 'status', y.status)
                 from public.academic_years y where y.id = l.academic_year_id),
        'courses', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'name_bn', c.name_bn,
                        'short_code', c.short_code, 'interested', c.id = any (l.course_ids))
                    order by (c.id = any (l.course_ids)) desc, c.sort_order, c.name)
                from public.courses c where c.institution_id = inst and c.is_active), '[]'));
end
$$;

-- ---------------------------------------------------------------------------
-- Mark admitted (§3.3 1.5)
-- ---------------------------------------------------------------------------

create or replace function public.mark_admitted(p_lead_id uuid, p_course_id uuid, p_batch_id uuid default null,
    p_admitted_at timestamptz default null, p_student_ref text default null, p_note text default null,
    p_section_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    kind text;
    cfg jsonb;
    c public.courses;
    b public.batches;
    s public.batch_sections;
    y public.academic_years;
    v_at timestamptz := coalesce(p_admitted_at, now());
    v_mode text;
    v_ref text := nullif(btrim(coalesce(p_student_ref, '')), '');
    v_note text := nullif(left(btrim(coalesce(p_note, '')), 1000), '');
    taken integer;
    v_missing integer;
    won uuid := private.stage_of_kind(inst, 'won');
    place text;
    who uuid;
    by_name text;
begin
    if not public.can_mark_admitted() then
        raise exception 'You can''t mark leads admitted.' using errcode = '42501';
    end if;
    l := private.pipeline_lead(p_lead_id);
    select st.kind into kind from public.pipeline_stages st where st.id = l.stage_id;
    if kind = 'won' then
        raise exception 'This lead is already admitted.' using errcode = '55000';
    end if;
    if kind = 'cancelled' then
        raise exception 'This admission was cancelled. Reopen the lead first.' using errcode = '55000';
    end if;
    if l.banked_at is not null then
        raise exception 'This lead is in the Lead Bank. Pull it into the leads first.' using errcode = '55000';
    end if;
    if won is null then
        raise exception 'There is no Admitted stage. Add one in Settings → Pipeline stages.' using errcode = '55000';
    end if;
    select * into y from public.academic_years where id = l.academic_year_id;
    if y.status in ('closed', 'archived') and not public.has_permission('year.reopen') then
        raise exception 'The year % is closed. Admissions into it are blocked.', y.name using errcode = '55000';
    end if;
    if v_at > now() + interval '1 day' then
        raise exception 'The admission date cannot be in the future.' using errcode = '22023';
    end if;
    cfg := coalesce(private.setting(inst, 'admission'), '{}');
    select * into c from public.courses where id = p_course_id and institution_id = inst and is_active;
    if c.id is null then
        raise exception 'Please choose a course.' using errcode = '22023';
    end if;
    if p_batch_id is null then
        if p_section_id is not null then
            raise exception 'Please choose a batch.' using errcode = '22023';
        end if;
        if coalesce((cfg ->> 'batch_required')::boolean, false) then
            raise exception 'Please choose a batch.' using errcode = '22023';
        end if;
    else
        select * into b from public.batches where id = p_batch_id and institution_id = inst and course_id = c.id and is_active;
        if b.id is null then
            raise exception 'This batch is not part of the course.' using errcode = '22023';
        end if;
        -- no two people take the last seat
        perform pg_advisory_xact_lock(hashtextextended('batch-seat:' || b.id::text, 0));
        if b.status = 'closed' then
            raise exception '% is closed.', b.name using errcode = '55000';
        end if;
        taken := private.batch_taken(b.id);
        if b.seat_capacity is not null and taken >= b.seat_capacity
           and not coalesce((cfg ->> 'allow_overbooking')::boolean, false) then
            raise exception '% is full (% of % seats).', b.name, taken, b.seat_capacity using errcode = '55000';
        end if;
        if p_section_id is not null then
            select * into s from public.batch_sections where id = p_section_id and batch_id = b.id and is_active;
            if s.id is null then
                raise exception 'This section is not part of the batch.' using errcode = '22023';
            end if;
        elsif exists (select 1 from public.batch_sections x where x.batch_id = b.id and x.is_active) then
            raise exception 'Please choose a section.' using errcode = '22023';
        end if;
    end if;

    -- the paper rule (§3.3 1.8): block while required papers are missing (papers: 20261204000150)
    if coalesce(cfg ->> 'papers_on_admit', 'warn') = 'block' then
        v_missing := private.papers_missing(l.id, c.id);
        if v_missing > 0 then
            raise exception '% required papers are missing. Tick them on the Papers card first.', v_missing using errcode = '55000';
        end if;
    end if;

    v_mode := coalesce(cfg -> 'student_id' ->> 'mode', 'auto');
    if v_mode = 'off' then
        v_ref := l.student_ref;
    elsif v_mode = 'manual' then
        v_ref := coalesce(v_ref, l.student_ref);
        if v_ref is null then
            raise exception 'Please type the student ID.' using errcode = '22023';
        end if;
    else
        v_ref := coalesce(v_ref, l.student_ref, private.next_student_ref(inst, c.id, b.id, s.id, v_at, true));
    end if;
    if v_ref is not null then
        if length(v_ref) > 40 then
            raise exception 'A student ID can be at most 40 characters.' using errcode = '22023';
        end if;
        if private.ref_used(inst, v_ref, l.id) then
            raise exception 'Student ID % is already used.', v_ref using errcode = '23505';
        end if;
    end if;

    place := c.name || coalesce(' · ' || b.name, '') || coalesce(' · ' || s.name, '');
    perform set_config('app.pipeline_action', 'on', true);
    perform set_config('app.stage_note', 'Admitted · ' || place || coalesce(' · ' || v_note, ''), true);
    update public.leads set stage_id = won, admitted_at = v_at, admitted_by = auth.uid(), admitted_course_id = c.id,
        admitted_batch_id = b.id, admitted_section_id = s.id, student_ref = v_ref, admission_note = v_note,
        cancelled_at = null, cancelled_by = null, cancel_reason = null, cancel_note = null,
        lost_reason_id = null, lost_at = null, lost_by = null, lost_note = null,
        call_attempts = 0, unreachable_at = null,
        course_ids = case when c.id = any (course_ids) then course_ids else course_ids || c.id end
    where id = l.id;
    perform set_config('app.stage_note', '', true);
    perform set_config('app.pipeline_action', 'off', true);
    update public.follow_ups set status = 'done', completed_at = now(), completed_by = auth.uid()
    where lead_id = l.id and status = 'pending';
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'admitted', jsonb_build_object('course_id', c.id, 'batch_id', b.id, 'section_id', s.id,
        'place', place, 'student_ref', v_ref, 'note', v_note, 'admitted_at', v_at,
        'from_stage', case when kind = 'lost' then 'not_now' end));

    -- "🎓 <name> is admitted" to the admins and the person who has the lead (not to oneself)
    by_name := coalesce((select full_name from public.profiles where id = auth.uid()), '—');
    for who in
        select m.user_id from public.memberships m join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
        where m.institution_id = inst and m.status = 'active' and m.user_id <> auth.uid()
          and (r.acts_as = 'admin' or m.user_id = l.assigned_to)
    loop
        perform private.notify_i18n(inst, who, 'lead_admitted',
            jsonb_build_object('en', jsonb_build_object('title', '🎓 ' || l.name || ' is admitted', 'body', place || ' · by ' || by_name),
                               'bn', jsonb_build_object('title', '🎓 ' || l.name || ' ভর্তি হয়েছেন', 'body', place || ' · ' || by_name)),
            jsonb_build_object('lead_id', l.id), 'admitted:' || l.id || ':' || extract(epoch from now())::bigint, false);
    end loop;

    return jsonb_build_object('student_ref', v_ref, 'place', place,
        'seats_left', case when b.seat_capacity is null then null else greatest(b.seat_capacity - private.batch_taken(b.id), 0) end);
end
$$;

-- ---------------------------------------------------------------------------
-- Cancel an admission (§3.3 1.7): the seat is freed, the student ID stays on the lead
-- ---------------------------------------------------------------------------

create or replace function public.cancel_admission(p_lead_id uuid, p_reason text, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    kind text;
    v_reason text := nullif(left(btrim(coalesce(p_reason, '')), 200), '');
    v_note text := nullif(left(btrim(coalesce(p_note, '')), 1000), '');
    target uuid := private.stage_of_kind(inst, 'cancelled');
    who uuid;
begin
    if not public.can_cancel_admission() then
        raise exception 'You can''t cancel admissions.' using errcode = '42501';
    end if;
    l := private.pipeline_lead(p_lead_id);
    select st.kind into kind from public.pipeline_stages st where st.id = l.stage_id;
    if kind <> 'won' or l.admitted_at is null then
        raise exception 'Only an admitted lead can be cancelled.' using errcode = '55000';
    end if;
    if v_reason is null then
        raise exception 'Please write why the admission is cancelled.' using errcode = '22023';
    end if;
    if target is null then
        raise exception 'There is no Admission cancelled stage. Add one in Settings → Pipeline stages.' using errcode = '55000';
    end if;
    perform set_config('app.pipeline_action', 'on', true);
    perform set_config('app.stage_note', 'Admission cancelled · ' || v_reason || coalesce(' · ' || v_note, ''), true);
    update public.leads set stage_id = target, admitted_at = null, admitted_by = null, admitted_course_id = null,
        admitted_batch_id = null, admitted_section_id = null, admission_note = null,
        cancelled_at = now(), cancelled_by = auth.uid(), cancel_reason = v_reason, cancel_note = v_note
    where id = l.id;
    perform set_config('app.stage_note', '', true);
    perform set_config('app.pipeline_action', 'off', true);
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'admission_cancelled', jsonb_build_object('reason', v_reason, 'note', v_note,
        'course_id', l.admitted_course_id, 'batch_id', l.admitted_batch_id, 'section_id', l.admitted_section_id,
        'student_ref', l.student_ref, 'admitted_at', l.admitted_at));
    for who in
        select m.user_id from public.memberships m join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
        where m.institution_id = inst and m.status = 'active' and m.user_id <> auth.uid()
          and (r.acts_as = 'admin' or m.user_id = l.assigned_to or m.user_id = l.admitted_by)
    loop
        perform private.notify_i18n(inst, who, 'lead_admitted',
            jsonb_build_object('en', jsonb_build_object('title', '↩ Admission cancelled: ' || l.name, 'body', v_reason),
                               'bn', jsonb_build_object('title', '↩ ভর্তি বাতিল: ' || l.name, 'body', v_reason)),
            jsonb_build_object('lead_id', l.id), 'admission-cancelled:' || l.id || ':' || extract(epoch from now())::bigint, true);
    end loop;
end
$$;

-- ---------------------------------------------------------------------------
-- The pipeline card also shows the admission (§3.3 1.6)
-- ---------------------------------------------------------------------------

create or replace function public.lead_pipeline(p_lead_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'history', coalesce((select jsonb_agg(jsonb_build_object('from', h.from_stage_id, 'to', h.to_stage_id, 'at', h.changed_at,
                                'note', h.note, 'by', p.full_name) order by h.changed_at desc, h.id desc)
                             from (select * from public.lead_stage_history where lead_id = l.id order by changed_at desc, id desc limit 50) h
                             left join public.profiles p on p.id = h.changed_by), '[]'),
        'follow_up', (select jsonb_build_object('id', f.id, 'due_at', f.due_at, 'note', f.note, 'purpose', f.purpose)
                      from public.follow_ups f where f.lead_id = l.id and f.status = 'pending'),
        'lost', case when l.lost_at is not null then jsonb_build_object('at', l.lost_at, 'note', l.lost_note,
                    'reason', (select name from public.lost_reasons where id = l.lost_reason_id),
                    'by', (select full_name from public.profiles where id = l.lost_by)) end,
        'year', (select jsonb_build_object('id', y.id, 'name', y.name, 'status', y.status)
                 from public.academic_years y where y.id = l.academic_year_id),
        'admission', case when l.admitted_at is not null or l.cancelled_at is not null then jsonb_build_object(
                    'admitted_at', l.admitted_at,
                    'by', (select full_name from public.profiles where id = l.admitted_by),
                    'course', (select name from public.courses where id = l.admitted_course_id),
                    'batch', (select name from public.batches where id = l.admitted_batch_id),
                    'section', (select name from public.batch_sections where id = l.admitted_section_id),
                    'student_ref', l.student_ref,
                    'note', l.admission_note,
                    'cancelled_at', l.cancelled_at,
                    'cancel_reason', l.cancel_reason,
                    'cancel_note', l.cancel_note,
                    'cancelled_by', (select full_name from public.profiles where id = l.cancelled_by)) end,
        'can_admit', public.can_mark_admitted() and public.can_edit_lead(l.institution_id, l.assigned_to),
        'can_cancel', public.can_cancel_admission() and public.can_edit_lead(l.institution_id, l.assigned_to))
    from public.leads l
    where l.id = p_lead_id and l.institution_id = public.current_institution_id() and public.is_active_member()
      and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
$$;

-- ---------------------------------------------------------------------------
-- Access
-- ---------------------------------------------------------------------------

revoke execute on function public.academic_years_list(), public.academic_year_save(uuid, jsonb),
    public.academic_year_set_current(uuid), public.set_lead_year(uuid, uuid),
    public.batch_section_save(uuid, uuid, text, boolean), public.can_mark_admitted(), public.can_cancel_admission(),
    public.preview_student_ref(uuid, uuid, uuid), public.student_id_rule_save(text, uuid, jsonb),
    public.admission_batches(uuid), public.admission_form(uuid),
    public.mark_admitted(uuid, uuid, uuid, timestamptz, text, text, uuid), public.cancel_admission(uuid, text, text)
    from public, anon;
grant execute on function public.academic_years_list(), public.academic_year_save(uuid, jsonb),
    public.academic_year_set_current(uuid), public.set_lead_year(uuid, uuid),
    public.batch_section_save(uuid, uuid, text, boolean), public.can_mark_admitted(), public.can_cancel_admission(),
    public.preview_student_ref(uuid, uuid, uuid), public.student_id_rule_save(text, uuid, jsonb),
    public.admission_batches(uuid), public.admission_form(uuid),
    public.mark_admitted(uuid, uuid, uuid, timestamptz, text, text, uuid), public.cancel_admission(uuid, text, text)
    to authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
