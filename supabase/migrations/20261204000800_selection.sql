-- 3-F3: selection before admission (§3.1 0.9.3 and the lottery / test / portal screens):
-- lotteries with an in-app draw that can be re-checked from its seed, admission tests with marks,
-- ranking and a published merit list, board / BTEB / university portal application tracking, and
-- the public roll-only results page. Decisions D148–D151.

insert into public.permissions (key, group_key, label_en, label_bn, owner_only, platform_only) values
    ('lottery.manage', 'admission', 'Lotteries', 'লটারি', false, false),
    ('tests.manage', 'admission', 'Admission tests and merit lists', 'ভর্তি পরীক্ষা ও মেধা তালিকা', false, false),
    ('tests.marks_entry', 'admission', 'Enter test marks', 'পরীক্ষার নম্বর দেওয়া', false, false),
    ('portal.manage', 'admission', 'Board and portal results', 'বোর্ড ও পোর্টালের ফল', false, false)
on conflict (key) do nothing;

update public.roles set permissions = permissions
    || array(select p from unnest(array['lottery.manage', 'tests.manage', 'tests.marks_entry', 'portal.manage']) p
             where not (p = any (permissions)))
where key = 'admin';

-- new institutions: the system Admin role starts with them too (as with the admission keys)
create or replace function private.roles_admission_default()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.key = 'admin' and new.is_system then
        new.permissions := new.permissions
            || array(select p from unnest(array['year.manage', 'year.close', 'seats.manage', 'admission.cancel',
                         'lottery.manage', 'tests.manage', 'tests.marks_entry', 'portal.manage']) p
                     where not (p = any (new.permissions)));
    end if;
    return new;
end
$$;

insert into public.notification_kinds (key, group_key, switchable, sort, title_en, title_bn) values
    ('selection', 'admission', true, 126, 'Lottery, test and portal results', 'লটারি, পরীক্ষা ও পোর্টালের ফল');

-- Who hears about a lead: the person who has it, else the admins.
create or replace function private.selection_tell(p_lead_id uuid, p_en text, p_bn text, p_dedupe text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads;
    who uuid;
begin
    select * into l from public.leads where id = p_lead_id;
    for who in
        select m.user_id from public.memberships m join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
        where m.institution_id = l.institution_id and m.status = 'active'
          and (m.user_id = l.assigned_to or l.assigned_to is null and r.acts_as = 'admin')
    loop
        perform private.notify_i18n(l.institution_id, who, 'selection',
            jsonb_build_object('en', jsonb_build_object('title', p_en, 'body', l.name),
                               'bn', jsonb_build_object('title', p_bn, 'body', l.name)),
            jsonb_build_object('lead_id', l.id), p_dedupe, false);
    end loop;
end
$$;

create or replace function private.selection_reason(p_reason text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
begin
    if length(btrim(coalesce(p_reason, ''))) < 5 then
        raise exception 'Please write a reason (at least 5 letters).' using errcode = '22023';
    end if;
    return left(btrim(p_reason), 300);
end
$$;

-- ---------------------------------------------------------------------------
-- Lotteries
-- ---------------------------------------------------------------------------

create table public.lotteries (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    course_id uuid not null references public.courses (id) on delete cascade,
    academic_year_id uuid references public.academic_years (id) on delete set null,
    name text not null check (length(btrim(name)) between 1 and 120),
    -- own: drawn in the app; government: the published result is imported
    source text not null default 'own' check (source in ('own', 'government')),
    status text not null default 'draft' check (status in ('draft', 'imported', 'drawn', 'published', 'closed')),
    seats integer not null check (seats between 1 and 10000),
    -- [{key, label, seats}]: seats kept for a quota; the rest are general
    quotas jsonb not null default '[]' check (jsonb_typeof(quotas) = 'array'),
    confirm_by timestamptz,
    -- a winner called from the waitlist gets this long to confirm
    confirm_hours integer not null default 48 check (confirm_hours between 1 and 720),
    public_token text unique,
    created_by uuid references auth.users (id) on delete set null default auth.uid(),
    created_at timestamptz not null default now(),
    published_at timestamptz,
    published_by uuid references auth.users (id) on delete set null,
    closed_at timestamptz
);
create index lotteries_year_idx on public.lotteries (institution_id, academic_year_id, created_at desc);

create table public.lottery_entries (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lottery_id uuid not null references public.lotteries (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    serial text not null check (serial ~ '^[A-Za-z0-9/-]{1,30}$'),
    quota text check (quota ~ '^[a-z][a-z0-9_]{0,29}$'),
    result text not null default 'pending'
        check (result in ('pending', 'won', 'waitlist', 'lost', 'expired', 'confirmed', 'withdrawn')),
    won_quota text,
    draw_position integer,
    wait_no integer,
    confirm_by timestamptz,
    decided_at timestamptz,
    added_by uuid references auth.users (id) on delete set null default auth.uid(),
    added_at timestamptz not null default clock_timestamp(),
    unique (institution_id, lottery_id, serial),
    unique (institution_id, lottery_id, lead_id)
);
create index lottery_entries_lead_idx on public.lottery_entries (institution_id, lead_id);

-- Every draw, kept: the seed and the order it gave, so anyone can re-run it.
create table public.lottery_draws (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lottery_id uuid not null references public.lotteries (id) on delete cascade,
    seed text not null,
    algorithm text not null,
    entries_hash text not null,
    -- [[serial, result, quota won, wait no], …] in draw order
    result jsonb not null,
    reason text check (length(reason) <= 300),
    drawn_by uuid references auth.users (id) on delete set null default auth.uid(),
    drawn_at timestamptz not null default clock_timestamp(),
    superseded_at timestamptz
);
create index lottery_draws_lottery_idx on public.lottery_draws (lottery_id, drawn_at desc);

alter table public.lotteries enable row level security;
alter table public.lottery_entries enable row level security;
alter table public.lottery_draws enable row level security;
create policy lotteries_select on public.lotteries for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
create policy lottery_draws_select on public.lottery_draws for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
create policy lottery_entries_select on public.lottery_entries for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)));
revoke all on public.lotteries, public.lottery_entries, public.lottery_draws from anon, authenticated;
grant select on public.lotteries, public.lottery_entries, public.lottery_draws to authenticated;

create or replace function private.lottery_entries_hash(p_lottery_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select encode(extensions.digest(coalesce(string_agg(e.serial || '|' || coalesce(e.quota, ''), ',' order by e.serial), ''), 'sha256'), 'hex')
    from public.lottery_entries e where e.lottery_id = p_lottery_id and e.result <> 'withdrawn'
$$;

-- The draw (algorithm 'sha256-serial-v1'): every entry gets the key sha256(seed ':' serial) and the
-- draw order is the keys in ascending order. Quotas are filled first from their own entries in that
-- order (in the order the quotas are listed); quota entries who miss out join everyone else for the
-- general seats; the rest form the waitlist in the same order. The same seed and entries always give
-- the same result.
create or replace function private.lottery_run(p_lottery_id uuid, p_seed text)
returns table (entry_id uuid, serial text, draw_position integer, result text, won_quota text, wait_no integer)
language plpgsql
security definer
set search_path = ''
as $$
declare
    lt public.lotteries;
    q jsonb;
    general integer;
begin
    select * into lt from public.lotteries where id = p_lottery_id;
    if to_regclass('pg_temp.lottery_pool') is null then
        create temp table lottery_pool (
            entry_id uuid, serial text, quota text, k text, pos integer, result text, won_quota text, wait_no integer) on commit drop;
    else
        truncate pg_temp.lottery_pool;
    end if;
    insert into pg_temp.lottery_pool
    select e.id, e.serial, e.quota, x.k, (row_number() over (order by x.k, e.serial))::int, null, null, null
    from public.lottery_entries e
    cross join lateral (select encode(extensions.digest(p_seed || ':' || e.serial, 'sha256'), 'hex') as k) x
    where e.lottery_id = p_lottery_id and e.result <> 'withdrawn';

    general := lt.seats;
    for q in select value from jsonb_array_elements(lt.quotas) loop
        general := general - greatest(coalesce((q ->> 'seats')::int, 0), 0);
        update pg_temp.lottery_pool p set result = 'won', won_quota = q ->> 'key'
        where p.entry_id in (select x.entry_id from pg_temp.lottery_pool x
                             where x.result is null and x.quota = q ->> 'key'
                             order by x.pos limit greatest(coalesce((q ->> 'seats')::int, 0), 0));
    end loop;
    update pg_temp.lottery_pool p set result = 'won'
    where p.entry_id in (select x.entry_id from pg_temp.lottery_pool x where x.result is null order by x.pos limit greatest(general, 0));
    update pg_temp.lottery_pool p set result = 'waitlist', wait_no = w.n
    from (select x.entry_id, (row_number() over (order by x.pos))::int as n from pg_temp.lottery_pool x where x.result is null) w
    where p.entry_id = w.entry_id;

    return query select p.entry_id, p.serial, p.pos, p.result, p.won_quota, p.wait_no from pg_temp.lottery_pool p order by p.pos;
end
$$;

create or replace function private.lottery_manage(p_id uuid)
returns public.lotteries
language plpgsql
security definer
set search_path = ''
as $$
declare
    lt public.lotteries;
begin
    if not (public.has_permission('lottery.manage') and public.can_write()) then
        raise exception 'You can''t manage lotteries.' using errcode = '42501';
    end if;
    select * into lt from public.lotteries where id = p_id and institution_id = public.current_institution_id() for update;
    if lt.id is null then
        raise exception 'Lottery not found.' using errcode = 'P0002';
    end if;
    return lt;
end
$$;

create or replace function private.lottery_row(lt public.lotteries)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', lt.id, 'name', lt.name, 'source', lt.source, 'status', lt.status, 'seats', lt.seats,
        'quotas', lt.quotas, 'confirm_by', lt.confirm_by, 'confirm_hours', lt.confirm_hours,
        'course_id', lt.course_id, 'course', c.name, 'course_bn', c.name_bn,
        'academic_year_id', lt.academic_year_id, 'year', y.name,
        'public_token', lt.public_token, 'published_at', lt.published_at, 'created_at', lt.created_at,
        'counts', (select jsonb_build_object('entries', count(*) filter (where e.result <> 'withdrawn'),
                'won', count(*) filter (where e.result = 'won'), 'confirmed', count(*) filter (where e.result = 'confirmed'),
                'waitlist', count(*) filter (where e.result = 'waitlist'), 'expired', count(*) filter (where e.result = 'expired'))
            from public.lottery_entries e where e.lottery_id = lt.id))
    from public.courses c
    left join public.academic_years y on y.id = lt.academic_year_id
    where c.id = lt.course_id
$$;

create or replace function public.lotteries_list(p_year_id uuid default null)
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
    return jsonb_build_object('can_manage', public.has_permission('lottery.manage') and public.can_write(),
        'rows', coalesce((select jsonb_agg(private.lottery_row(lt) order by lt.created_at desc)
            from public.lotteries lt where lt.institution_id = inst
              and (p_year_id is null or lt.academic_year_id is not distinct from p_year_id)), '[]'));
end
$$;

create or replace function public.lottery_get(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    lt public.lotteries;
begin
    select * into lt from public.lotteries where id = p_id and institution_id = inst;
    if lt.id is null or not public.is_active_member() then
        raise exception 'Lottery not found.' using errcode = 'P0002';
    end if;
    return private.lottery_row(lt) || jsonb_build_object(
        'can_manage', public.has_permission('lottery.manage') and public.can_write(),
        'entries', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'lead_id', e.lead_id, 'lead', l.name,
                'phone', l.phone, 'serial', e.serial, 'quota', e.quota, 'result', e.result, 'won_quota', e.won_quota,
                'draw_position', e.draw_position, 'wait_no', e.wait_no, 'confirm_by', e.confirm_by)
                order by e.draw_position nulls last, e.wait_no nulls last, e.serial)
            from public.lottery_entries e join public.leads l on l.id = e.lead_id
            where e.lottery_id = lt.id
              and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)), '[]'),
        'draws', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'seed', d.seed, 'algorithm', d.algorithm,
                'entries_hash', d.entries_hash, 'reason', d.reason, 'drawn_at', d.drawn_at, 'drawn_by', p.full_name,
                'superseded_at', d.superseded_at) order by d.drawn_at desc)
            from public.lottery_draws d left join public.profiles p on p.id = d.drawn_by where d.lottery_id = lt.id), '[]'));
end
$$;

-- Create (p_id null) or change a lottery. The seats and quotas are fixed once it is published.
create or replace function public.lottery_save(p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    lt public.lotteries;
    v_quotas jsonb := coalesce(p -> 'quotas', '[]');
    q jsonb;
    v_seats integer := (p ->> 'seats')::int;
begin
    if jsonb_typeof(v_quotas) <> 'array' or jsonb_array_length(v_quotas) > 10 then
        raise exception 'Up to 10 quotas.' using errcode = '22023';
    end if;
    for q in select value from jsonb_array_elements(v_quotas) loop
        if coalesce(q ->> 'key', '') !~ '^[a-z][a-z0-9_]{0,29}$' or length(btrim(coalesce(q ->> 'label', ''))) = 0
           or coalesce((q ->> 'seats')::int, -1) < 0 then
            raise exception 'Each quota needs a name and its seats.' using errcode = '22023';
        end if;
    end loop;
    if (select count(distinct value ->> 'key') from jsonb_array_elements(v_quotas)) <> jsonb_array_length(v_quotas) then
        raise exception 'Two quotas have the same name.' using errcode = '22023';
    end if;
    if v_seats is null or v_seats < 1 then
        raise exception 'Please enter the number of seats.' using errcode = '22023';
    end if;
    if (select coalesce(sum((value ->> 'seats')::int), 0) from jsonb_array_elements(v_quotas)) > v_seats then
        raise exception 'The quotas have more seats than the lottery.' using errcode = '22023';
    end if;
    if length(btrim(coalesce(p ->> 'name', ''))) = 0 then
        raise exception 'Please enter a name.' using errcode = '22023';
    end if;
    if p_id is null then
        if not (public.has_permission('lottery.manage') and public.can_write()) then
            raise exception 'You can''t manage lotteries.' using errcode = '42501';
        end if;
        if not exists (select 1 from public.courses where id = (p ->> 'course_id')::uuid and institution_id = inst) then
            raise exception 'Please choose a course.' using errcode = '22023';
        end if;
        insert into public.lotteries (institution_id, course_id, academic_year_id, name, source, seats, quotas, confirm_by, confirm_hours)
        values (inst, (p ->> 'course_id')::uuid,
            coalesce((select id from public.academic_years where id = (p ->> 'academic_year_id')::uuid and institution_id = inst),
                     (select id from public.academic_years where institution_id = inst and is_current)),
            left(btrim(p ->> 'name'), 120), coalesce(p ->> 'source', 'own'), v_seats, v_quotas,
            (p ->> 'confirm_by')::timestamptz, coalesce((p ->> 'confirm_hours')::int, 48))
        returning * into lt;
        return lt.id;
    end if;
    lt := private.lottery_manage(p_id);
    if lt.status = 'closed' then
        raise exception 'This lottery is closed.' using errcode = '55000';
    end if;
    if lt.status = 'published' and (v_seats <> lt.seats or v_quotas <> lt.quotas or coalesce(p ->> 'source', lt.source) <> lt.source) then
        raise exception 'The seats and quotas can''t change after the result is published.' using errcode = '55000';
    end if;
    update public.lotteries set name = left(btrim(p ->> 'name'), 120), seats = v_seats, quotas = v_quotas,
        source = coalesce(p ->> 'source', source), confirm_by = (p ->> 'confirm_by')::timestamptz,
        confirm_hours = coalesce((p ->> 'confirm_hours')::int, confirm_hours)
    where id = lt.id;
    -- published winners keep their own deadline unless the lottery's one moves
    if lt.status = 'published' and (p ->> 'confirm_by')::timestamptz is distinct from lt.confirm_by then
        update public.lottery_entries set confirm_by = (p ->> 'confirm_by')::timestamptz
        where lottery_id = lt.id and result = 'won' and confirm_by is not distinct from lt.confirm_by;
    end if;
    return lt.id;
end
$$;

-- Back to a draft when the entries change before publishing (the old draws stay in the log).
create or replace function private.lottery_entries_changed(lt public.lotteries)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if lt.status in ('published', 'closed') then
        raise exception 'The entries can''t change after the result is published.' using errcode = '55000';
    end if;
    if lt.status <> 'draft' then
        update public.lottery_entries set result = 'pending', won_quota = null, draw_position = null, wait_no = null
        where lottery_id = lt.id;
        update public.lotteries set status = 'draft' where id = lt.id;
    end if;
end
$$;

-- Add applicants: [{lead_id, serial?, quota?}]. A missing serial gets the next number.
create or replace function public.lottery_entries_add(p_id uuid, p_rows jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    lt public.lotteries := private.lottery_manage(p_id);
    r jsonb;
    l public.leads;
    v_serial text;
    n integer := 0;
begin
    perform private.lottery_entries_changed(lt);
    for r in select value from jsonb_array_elements(coalesce(p_rows, '[]')) loop
        select * into l from public.leads where id = (r ->> 'lead_id')::uuid and institution_id = inst
            and deleted_at is null and merged_into is null;
        if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
            raise exception 'Lead not found.' using errcode = 'P0002';
        end if;
        if exists (select 1 from public.lottery_entries where lottery_id = lt.id and lead_id = l.id) then
            continue;
        end if;
        v_serial := nullif(btrim(coalesce(r ->> 'serial', '')), '');
        if v_serial is null then
            v_serial := (select coalesce(max(serial::int), 0) + 1 from public.lottery_entries
                         where lottery_id = lt.id and serial ~ '^[0-9]{1,9}$')::text;
        end if;
        if v_serial !~ '^[A-Za-z0-9/-]{1,30}$' then
            raise exception 'A serial has letters, digits, / or - only.' using errcode = '22023';
        end if;
        if exists (select 1 from public.lottery_entries where lottery_id = lt.id and serial = v_serial) then
            raise exception 'Serial % is already used.', v_serial using errcode = '23505';
        end if;
        if r ->> 'quota' is not null and not exists (select 1 from jsonb_array_elements(lt.quotas) q where q ->> 'key' = r ->> 'quota') then
            raise exception 'Unknown quota.' using errcode = '22023';
        end if;
        insert into public.lottery_entries (institution_id, lottery_id, lead_id, serial, quota)
        values (inst, lt.id, l.id, v_serial, r ->> 'quota');
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, l.id, auth.uid(), 'lottery_entered', jsonb_build_object('lottery_id', lt.id, 'lottery', lt.name, 'serial', v_serial));
        n := n + 1;
    end loop;
    return n;
end
$$;

create or replace function public.lottery_entry_remove(p_entry_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    e public.lottery_entries;
    lt public.lotteries;
begin
    select * into e from public.lottery_entries where id = p_entry_id and institution_id = public.current_institution_id();
    if e.id is null then
        raise exception 'Entry not found.' using errcode = 'P0002';
    end if;
    lt := private.lottery_manage(e.lottery_id);
    perform private.lottery_entries_changed(lt);
    delete from public.lottery_entries where id = e.id;
end
$$;

-- The in-app draw. A second draw before publishing needs a reason; none after publishing.
create or replace function public.lottery_draw(p_id uuid, p_reason text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    lt public.lotteries := private.lottery_manage(p_id);
    v_seed text := encode(extensions.gen_random_bytes(32), 'hex');
    v_reason text;
    v_result jsonb;
    v_id uuid;
begin
    if lt.source <> 'own' then
        raise exception 'A government lottery''s result is imported, not drawn.' using errcode = '55000';
    end if;
    if lt.status in ('published', 'closed') then
        raise exception 'A draw can''t be repeated after the result is published.' using errcode = '55000';
    end if;
    if not exists (select 1 from public.lottery_entries where lottery_id = lt.id and result <> 'withdrawn') then
        raise exception 'Add the applicants first.' using errcode = '55000';
    end if;
    if exists (select 1 from public.lottery_draws where lottery_id = lt.id and superseded_at is null) then
        v_reason := private.selection_reason(p_reason);
        update public.lottery_draws set superseded_at = clock_timestamp() where lottery_id = lt.id and superseded_at is null;
    end if;
    update public.lottery_entries e set result = r.result, won_quota = r.won_quota, draw_position = r.draw_position,
        wait_no = r.wait_no, decided_at = now()
    from private.lottery_run(lt.id, v_seed) r where e.id = r.entry_id;
    select jsonb_agg(jsonb_build_array(r.serial, r.result, r.won_quota, r.wait_no) order by r.draw_position)
    into v_result from private.lottery_run(lt.id, v_seed) r;
    insert into public.lottery_draws (institution_id, lottery_id, seed, algorithm, entries_hash, result, reason)
    values (inst, lt.id, v_seed, 'sha256-serial-v1', private.lottery_entries_hash(lt.id), v_result, v_reason)
    returning id into v_id;
    update public.lotteries set status = 'drawn' where id = lt.id;
    return jsonb_build_object('draw_id', v_id, 'seed', v_seed, 'won', (select count(*) from jsonb_array_elements(v_result) x where x ->> 1 = 'won'),
        'waitlist', (select count(*) from jsonb_array_elements(v_result) x where x ->> 1 = 'waitlist'));
end
$$;

-- Re-run a draw from its seed: the same entries must give the same order (acceptance 6).
create or replace function public.lottery_verify(p_draw_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    d public.lottery_draws;
    v_result jsonb;
begin
    select * into d from public.lottery_draws where id = p_draw_id and institution_id = public.current_institution_id();
    if d.id is null or not public.is_active_member() then
        raise exception 'Draw not found.' using errcode = 'P0002';
    end if;
    if d.algorithm <> 'sha256-serial-v1' then
        raise exception 'Unknown draw method.' using errcode = '22023';
    end if;
    select jsonb_agg(jsonb_build_array(r.serial, r.result, r.won_quota, r.wait_no) order by r.draw_position)
    into v_result from private.lottery_run(d.lottery_id, d.seed) r;
    return jsonb_build_object('entries_same', private.lottery_entries_hash(d.lottery_id) = d.entries_hash,
        'order_same', v_result = d.result, 'seed', d.seed, 'algorithm', d.algorithm);
end
$$;

-- Import a published (government) result: {winners: [serial…], waitlist: [serial…]} in order.
-- With p_dry, only the counts: matched / not found / duplicate.
create or replace function public.lottery_import(p_id uuid, p jsonb, p_dry boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    lt public.lotteries := private.lottery_manage(p_id);
    v_in jsonb;
    v_matched integer;
    v_missing jsonb;
    v_dup jsonb;
begin
    if lt.status in ('published', 'closed') then
        raise exception 'The result is already published.' using errcode = '55000';
    end if;
    with x as (
        select btrim(value) as serial, 'won' as result, ord::int as n from jsonb_array_elements_text(coalesce(p -> 'winners', '[]')) with ordinality t(value, ord)
        union all
        select btrim(value), 'waitlist', ord::int from jsonb_array_elements_text(coalesce(p -> 'waitlist', '[]')) with ordinality t(value, ord)
    )
    select jsonb_agg(jsonb_build_object('serial', serial, 'result', result, 'n', n)) into v_in from x where serial <> '';
    v_in := coalesce(v_in, '[]');
    if jsonb_array_length(v_in) = 0 then
        raise exception 'Paste the winners'' serials, one per line.' using errcode = '22023';
    end if;
    select coalesce(jsonb_agg(distinct s), '[]') into v_dup
    from (select x ->> 'serial' s from jsonb_array_elements(v_in) x group by 1 having count(*) > 1) d;
    select coalesce(jsonb_agg(x ->> 'serial'), '[]') into v_missing from jsonb_array_elements(v_in) x
    where not exists (select 1 from public.lottery_entries e where e.lottery_id = lt.id and e.serial = x ->> 'serial');
    select count(distinct x ->> 'serial') into v_matched from jsonb_array_elements(v_in) x
    where exists (select 1 from public.lottery_entries e where e.lottery_id = lt.id and e.serial = x ->> 'serial');
    if not p_dry then
        if jsonb_array_length(v_dup) > 0 then
            raise exception 'Some serials are listed twice. Fix the list first.' using errcode = '22023';
        end if;
        update public.lottery_entries set result = 'lost', won_quota = null, wait_no = null, draw_position = null, decided_at = now()
        where lottery_id = lt.id and result <> 'withdrawn';
        update public.lottery_entries e set result = x ->> 'result',
            draw_position = case when x ->> 'result' = 'won' then (x ->> 'n')::int end,
            wait_no = case when x ->> 'result' = 'waitlist' then (x ->> 'n')::int end
        from jsonb_array_elements(v_in) x where e.lottery_id = lt.id and e.serial = x ->> 'serial';
        update public.lotteries set status = 'imported' where id = lt.id;
    end if;
    return jsonb_build_object('matched', v_matched, 'not_found', v_missing, 'duplicate', v_dup,
        'others_lost', (select count(*) from public.lottery_entries e where e.lottery_id = lt.id and e.result <> 'withdrawn'
            and not exists (select 1 from jsonb_array_elements(v_in) x where x ->> 'serial' = e.serial)));
end
$$;

-- Publish: winners get the confirmation deadline, everyone's lead shows the result, the public
-- roll-only page goes live and the people who have the leads hear about the winners.
create or replace function public.lottery_publish(p_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    lt public.lotteries := private.lottery_manage(p_id);
    e public.lottery_entries;
begin
    if lt.status not in ('drawn', 'imported') then
        raise exception 'Draw or import the result first.' using errcode = '55000';
    end if;
    update public.lotteries set status = 'published', published_at = now(), published_by = auth.uid(),
        public_token = coalesce(public_token, private.random_token())
    where id = lt.id returning * into lt;
    update public.lottery_entries set confirm_by = lt.confirm_by where lottery_id = lt.id and result = 'won';
    for e in select * from public.lottery_entries where lottery_id = lt.id and result in ('won', 'waitlist', 'lost') loop
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, e.lead_id, auth.uid(), 'lottery_result', jsonb_build_object('lottery_id', lt.id, 'lottery', lt.name,
            'serial', e.serial, 'result', e.result, 'wait_no', e.wait_no));
        if e.result = 'won' then
            perform private.selection_tell(e.lead_id, '🎉 Won the lottery: ' || lt.name, '🎉 লটারিতে নির্বাচিত: ' || lt.name,
                'lottery-won:' || e.id);
        end if;
    end loop;
    return lt.public_token;
end
$$;

-- Call the next people waiting, in order, for seats given up.
create or replace function private.lottery_call_next(p_lottery_id uuid, p_n integer)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    lt public.lotteries;
    e public.lottery_entries;
    n integer := 0;
begin
    select * into lt from public.lotteries where id = p_lottery_id;
    if lt.status <> 'published' or p_n <= 0 then
        return 0;
    end if;
    for e in select * from public.lottery_entries where lottery_id = lt.id and result = 'waitlist'
             order by wait_no, serial limit p_n for update skip locked loop
        update public.lottery_entries set result = 'won', wait_no = null, decided_at = now(),
            confirm_by = now() + make_interval(hours => lt.confirm_hours)
        where id = e.id;
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (lt.institution_id, e.lead_id, auth.uid(), 'lottery_called', jsonb_build_object('lottery_id', lt.id,
            'lottery', lt.name, 'serial', e.serial, 'confirm_by', now() + make_interval(hours => lt.confirm_hours)));
        perform private.selection_tell(e.lead_id, '🎉 Called from the lottery waitlist: ' || lt.name,
            '🎉 লটারির অপেক্ষমাণ তালিকা থেকে ডাক: ' || lt.name, 'lottery-called:' || e.id);
        n := n + 1;
    end loop;
    return n;
end
$$;

-- A winner confirmed (also happens when the lead is admitted) or gave the seat up.
create or replace function public.lottery_entry_set(p_entry_id uuid, p_result text, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    e public.lottery_entries;
    lt public.lotteries;
    l public.leads;
begin
    select * into e from public.lottery_entries where id = p_entry_id and institution_id = inst for update;
    if e.id is null then
        raise exception 'Entry not found.' using errcode = 'P0002';
    end if;
    l := private.pipeline_lead(e.lead_id);
    select * into lt from public.lotteries where id = e.lottery_id;
    if lt.status <> 'published' then
        raise exception 'The result is not published yet.' using errcode = '55000';
    end if;
    if p_result = 'confirmed' and e.result = 'won' or p_result = 'withdrawn' and e.result in ('won', 'waitlist', 'confirmed') then
        update public.lottery_entries set result = p_result, decided_at = now(), wait_no = null where id = e.id;
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, l.id, auth.uid(), 'lottery_' || p_result, jsonb_build_object('lottery_id', lt.id, 'lottery', lt.name,
            'serial', e.serial, 'note', nullif(left(btrim(coalesce(p_note, '')), 300), '')));
        if p_result = 'withdrawn' and e.result in ('won', 'confirmed') then
            perform private.lottery_call_next(lt.id, 1);
        end if;
    else
        raise exception 'This can''t be changed now.' using errcode = '55000';
    end if;
end
$$;

create or replace function public.lottery_close(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    lt public.lotteries := private.lottery_manage(p_id);
begin
    if lt.status <> 'published' then
        raise exception 'Only a published lottery can be closed.' using errcode = '55000';
    end if;
    update public.lotteries set status = 'closed', closed_at = now() where id = lt.id;
end
$$;

-- Admitting a lottery winner confirms the seat.
create or replace function private.leads_lottery_confirm()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.admitted_at is not null and old.admitted_at is null then
        update public.lottery_entries e set result = 'confirmed', decided_at = now()
        from public.lotteries lt
        where e.lead_id = new.id and e.result = 'won' and lt.id = e.lottery_id and lt.status = 'published';
    end if;
    return null;
end
$$;
create trigger leads_9_lottery_confirm after update of admitted_at on public.leads
    for each row execute function private.leads_lottery_confirm();

-- ---------------------------------------------------------------------------
-- Admission tests and merit lists
-- ---------------------------------------------------------------------------

create table public.admission_tests (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    course_id uuid not null references public.courses (id) on delete cascade,
    academic_year_id uuid references public.academic_years (id) on delete set null,
    name text not null check (length(btrim(name)) between 1 and 120),
    held_at timestamptz,
    centre text check (length(centre) <= 200),
    -- [{name, seats}]: candidates are seated room by room in admit-card order
    rooms jsonb not null default '[]' check (jsonb_typeof(rooms) = 'array'),
    capacity integer check (capacity between 1 and 100000),
    total_marks numeric(6, 2) not null default 100 check (total_marks > 0),
    -- equal marks: earlier date of birth / higher GPA / by lot / admit card order
    tie_rule text not null default 'admit_card' check (tie_rule in ('dob', 'gpa', 'lottery', 'admit_card')),
    card_prefix text not null default '' check (card_prefix ~ '^[A-Z0-9-]{0,8}$'),
    status text not null default 'draft' check (status in ('draft', 'published', 'closed')),
    public_token text unique,
    created_by uuid references auth.users (id) on delete set null default auth.uid(),
    created_at timestamptz not null default now()
);
create index admission_tests_year_idx on public.admission_tests (institution_id, academic_year_id, created_at desc);

create table public.test_marks (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    test_id uuid not null references public.admission_tests (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    admit_card_no text not null check (length(admit_card_no) between 1 and 20),
    room text check (length(room) <= 60),
    marks numeric(6, 2) check (marks >= 0),
    absent boolean not null default false,
    entered_by uuid references auth.users (id) on delete set null,
    entered_at timestamptz,
    unique (institution_id, test_id, admit_card_no),
    unique (institution_id, test_id, lead_id)
);
create index test_marks_lead_idx on public.test_marks (institution_id, lead_id);

create table public.merit_lists (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    test_id uuid not null references public.admission_tests (id) on delete cascade,
    cut_off numeric(6, 2),
    seats integer not null check (seats >= 0),
    waitlist integer not null default 0 check (waitlist >= 0),
    offer_until timestamptz,
    -- [{lead_id, admit_card_no, marks, rank, status selected|waitlist|below|absent}]
    list jsonb not null,
    reason text check (length(reason) <= 300),
    is_current boolean not null default true,
    published_by uuid references auth.users (id) on delete set null default auth.uid(),
    published_at timestamptz not null default clock_timestamp()
);
create unique index merit_lists_current_key on public.merit_lists (institution_id, test_id) where is_current;

alter table public.admission_tests enable row level security;
alter table public.test_marks enable row level security;
alter table public.merit_lists enable row level security;
create policy admission_tests_select on public.admission_tests for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
create policy merit_lists_select on public.merit_lists for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
create policy test_marks_select on public.test_marks for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)));
revoke all on public.admission_tests, public.test_marks, public.merit_lists from anon, authenticated;
grant select on public.admission_tests, public.test_marks, public.merit_lists to authenticated;

create or replace function private.test_manage(p_id uuid, p_perm text default 'tests.manage')
returns public.admission_tests
language plpgsql
security definer
set search_path = ''
as $$
declare
    t public.admission_tests;
begin
    if not ((public.has_permission(p_perm) or public.has_permission('tests.manage')) and public.can_write()) then
        raise exception 'You can''t change this test.' using errcode = '42501';
    end if;
    select * into t from public.admission_tests where id = p_id and institution_id = public.current_institution_id() for update;
    if t.id is null then
        raise exception 'Test not found.' using errcode = 'P0002';
    end if;
    if t.status = 'closed' then
        raise exception 'This test is closed.' using errcode = '55000';
    end if;
    return t;
end
$$;

create or replace function private.try_date(p text)
returns date
language plpgsql
immutable
set search_path = ''
as $$
begin
    return p::date;
exception when others then
    return null;
end
$$;

create or replace function private.try_numeric(p text)
returns numeric
language plpgsql
immutable
set search_path = ''
as $$
begin
    return p::numeric;
exception when others then
    return null;
end
$$;

-- The ranking: marks high to low; equal marks by the test's tie rule, then admit card order.
-- Absent candidates and those without marks are not ranked.
create or replace function private.test_rank(p_test_id uuid)
returns table (lead_id uuid, admit_card_no text, marks numeric, rank integer)
language sql
stable
security definer
set search_path = ''
as $$
    select m.lead_id, m.admit_card_no, m.marks, (row_number() over (order by m.marks desc,
            case when t.tie_rule = 'dob' then private.try_date(l.custom ->> 'dob') end asc nulls last,
            case when t.tie_rule = 'gpa' then private.try_numeric(l.custom ->> 'gpa') end desc nulls last,
            case when t.tie_rule = 'lottery' then encode(extensions.digest(t.id::text || ':' || m.admit_card_no, 'sha256'), 'hex') end,
            length(m.admit_card_no), m.admit_card_no))::int
    from public.test_marks m
    join public.admission_tests t on t.id = m.test_id
    join public.leads l on l.id = m.lead_id
    where m.test_id = p_test_id and not m.absent and m.marks is not null
$$;

-- Who is selected, waiting or below the line for a cut-off and a number of seats.
create or replace function private.merit_build(p_test_id uuid, p_cut_off numeric, p_seats integer, p_waitlist integer)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    with r as (
        select x.*, x.marks >= coalesce(p_cut_off, 0) as passed,
            count(*) filter (where x.marks >= coalesce(p_cut_off, 0)) over (order by x.rank) as n
        from private.test_rank(p_test_id) x
    )
    select coalesce(jsonb_agg(v order by o), '[]') from (
        select jsonb_build_object('lead_id', r.lead_id, 'admit_card_no', r.admit_card_no, 'marks', r.marks, 'rank', r.rank,
            'status', case when not r.passed then 'below' when r.n <= p_seats then 'selected'
                           when r.n <= p_seats + p_waitlist then 'waitlist' else 'below' end,
            'wait_no', case when r.passed and r.n > p_seats and r.n <= p_seats + p_waitlist then (r.n - p_seats)::int end) v,
            r.rank as o
        from r
        union all
        select jsonb_build_object('lead_id', m.lead_id, 'admit_card_no', m.admit_card_no, 'marks', m.marks, 'rank', null,
            'status', 'absent'), 1000000
        from public.test_marks m where m.test_id = p_test_id and (m.absent or m.marks is null)
    ) s
$$;

create or replace function private.test_row(t public.admission_tests)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', t.id, 'name', t.name, 'held_at', t.held_at, 'centre', t.centre, 'rooms', t.rooms,
        'capacity', t.capacity, 'total_marks', t.total_marks, 'tie_rule', t.tie_rule, 'card_prefix', t.card_prefix,
        'status', t.status, 'public_token', t.public_token,
        'course_id', t.course_id, 'course', c.name, 'course_bn', c.name_bn, 'academic_year_id', t.academic_year_id, 'year', y.name,
        'counts', (select jsonb_build_object('candidates', count(*), 'marked', count(*) filter (where m.marks is not null),
                'absent', count(*) filter (where m.absent)) from public.test_marks m where m.test_id = t.id),
        'merit', (select jsonb_build_object('id', ml.id, 'cut_off', ml.cut_off, 'seats', ml.seats, 'waitlist', ml.waitlist,
                'offer_until', ml.offer_until, 'published_at', ml.published_at,
                'selected', (select count(*) from jsonb_array_elements(ml.list) x where x ->> 'status' = 'selected'),
                'waiting', (select count(*) from jsonb_array_elements(ml.list) x where x ->> 'status' = 'waitlist'))
            from public.merit_lists ml where ml.test_id = t.id and ml.is_current))
    from public.courses c
    left join public.academic_years y on y.id = t.academic_year_id
    where c.id = t.course_id
$$;

create or replace function public.tests_list(p_year_id uuid default null)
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
    return jsonb_build_object('can_manage', public.has_permission('tests.manage') and public.can_write(),
        'can_mark', (public.has_permission('tests.marks_entry') or public.has_permission('tests.manage')) and public.can_write(),
        'rows', coalesce((select jsonb_agg(private.test_row(t) order by t.held_at desc nulls first, t.created_at desc)
            from public.admission_tests t where t.institution_id = inst
              and (p_year_id is null or t.academic_year_id is not distinct from p_year_id)), '[]'));
end
$$;

create or replace function public.test_get(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    t public.admission_tests;
    v_merit jsonb;
begin
    select * into t from public.admission_tests where id = p_id and institution_id = inst;
    if t.id is null or not public.is_active_member() then
        raise exception 'Test not found.' using errcode = 'P0002';
    end if;
    select list into v_merit from public.merit_lists where test_id = t.id and is_current;
    return private.test_row(t) || jsonb_build_object(
        'can_manage', public.has_permission('tests.manage') and public.can_write(),
        'can_mark', (public.has_permission('tests.marks_entry') or public.has_permission('tests.manage')) and public.can_write(),
        'candidates', coalesce((select jsonb_agg(jsonb_build_object('lead_id', m.lead_id, 'lead', l.name, 'phone', l.phone,
                'admit_card_no', m.admit_card_no, 'room', m.room, 'marks', m.marks, 'absent', m.absent,
                'rank', r.rank, 'status', x ->> 'status', 'wait_no', (x ->> 'wait_no')::int)
                order by r.rank nulls last, length(m.admit_card_no), m.admit_card_no)
            from public.test_marks m
            join public.leads l on l.id = m.lead_id
            left join private.test_rank(t.id) r on r.lead_id = m.lead_id
            left join lateral (select y from jsonb_array_elements(coalesce(v_merit, '[]')) y where y ->> 'lead_id' = m.lead_id::text) z(x) on true
            where m.test_id = t.id
              and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)), '[]'));
end
$$;

create or replace function public.test_save(p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    t public.admission_tests;
    v_rooms jsonb := coalesce(p -> 'rooms', '[]');
begin
    if length(btrim(coalesce(p ->> 'name', ''))) = 0 then
        raise exception 'Please enter a name.' using errcode = '22023';
    end if;
    if jsonb_typeof(v_rooms) <> 'array' or exists (select 1 from jsonb_array_elements(v_rooms) r
            where length(btrim(coalesce(r ->> 'name', ''))) = 0 or coalesce((r ->> 'seats')::int, 0) < 1) then
        raise exception 'Each room needs a name and its seats.' using errcode = '22023';
    end if;
    if p_id is null then
        if not (public.has_permission('tests.manage') and public.can_write()) then
            raise exception 'You can''t manage tests.' using errcode = '42501';
        end if;
        if not exists (select 1 from public.courses where id = (p ->> 'course_id')::uuid and institution_id = inst) then
            raise exception 'Please choose a course.' using errcode = '22023';
        end if;
        insert into public.admission_tests (institution_id, course_id, academic_year_id, name, held_at, centre, rooms, capacity,
            total_marks, tie_rule, card_prefix)
        values (inst, (p ->> 'course_id')::uuid,
            coalesce((select id from public.academic_years where id = (p ->> 'academic_year_id')::uuid and institution_id = inst),
                     (select id from public.academic_years where institution_id = inst and is_current)),
            left(btrim(p ->> 'name'), 120), (p ->> 'held_at')::timestamptz, nullif(left(btrim(coalesce(p ->> 'centre', '')), 200), ''),
            v_rooms, (p ->> 'capacity')::int, coalesce((p ->> 'total_marks')::numeric, 100), coalesce(p ->> 'tie_rule', 'admit_card'),
            upper(coalesce(p ->> 'card_prefix', '')))
        returning * into t;
        return t.id;
    end if;
    t := private.test_manage(p_id);
    if (p ->> 'total_marks')::numeric < (select max(marks) from public.test_marks where test_id = t.id) then
        raise exception 'Some marks are above the new total.' using errcode = '22023';
    end if;
    if (p ->> 'capacity')::int < (select count(*) from public.test_marks where test_id = t.id) then
        raise exception 'More candidates than the new capacity.' using errcode = '22023';
    end if;
    update public.admission_tests set name = left(btrim(p ->> 'name'), 120), held_at = (p ->> 'held_at')::timestamptz,
        centre = nullif(left(btrim(coalesce(p ->> 'centre', '')), 200), ''), rooms = v_rooms, capacity = (p ->> 'capacity')::int,
        total_marks = coalesce((p ->> 'total_marks')::numeric, total_marks), tie_rule = coalesce(p ->> 'tie_rule', tie_rule),
        card_prefix = upper(coalesce(p ->> 'card_prefix', card_prefix))
    where id = t.id;
    return t.id;
end
$$;

-- Seat candidates: admit card numbers in order (prefix + 4 digits), rooms filled one after another.
create or replace function private.test_seat(p_test_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    t public.admission_tests;
begin
    select * into t from public.admission_tests where id = p_test_id;
    update public.test_marks m set room = s.room
    from (
        select x.id, (select r ->> 'name' from jsonb_array_elements(t.rooms) with ordinality q(r, o)
                      where x.n <= (select sum((r2 ->> 'seats')::int) from jsonb_array_elements(t.rooms) with ordinality q2(r2, o2) where o2 <= o)
                      order by o limit 1) as room
        from (select id, row_number() over (order by length(admit_card_no), admit_card_no) as n from public.test_marks where test_id = t.id) x
    ) s where m.id = s.id and m.room is distinct from s.room;
end
$$;

create or replace function public.test_candidates_add(p_test_id uuid, p_lead_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    t public.admission_tests := private.test_manage(p_test_id);
    l public.leads;
    v_next integer;
    n integer := 0;
begin
    if t.status <> 'draft' then
        raise exception 'The merit list is published. Unpublish it to add candidates.' using errcode = '55000';
    end if;
    select coalesce(max(substring(admit_card_no from length(t.card_prefix) + 1)::int), 0) into v_next
    from public.test_marks where test_id = t.id and substring(admit_card_no from length(t.card_prefix) + 1) ~ '^[0-9]{1,9}$';
    for l in select * from public.leads where id = any (p_lead_ids) and institution_id = inst
             and deleted_at is null and merged_into is null order by name, id loop
        if not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
            raise exception 'Lead not found.' using errcode = 'P0002';
        end if;
        continue when exists (select 1 from public.test_marks where test_id = t.id and lead_id = l.id);
        v_next := v_next + 1;
        insert into public.test_marks (institution_id, test_id, lead_id, admit_card_no)
        values (inst, t.id, l.id, t.card_prefix || lpad(v_next::text, 4, '0'));
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, l.id, auth.uid(), 'test_registered', jsonb_build_object('test_id', t.id, 'test', t.name,
            'admit_card_no', t.card_prefix || lpad(v_next::text, 4, '0')));
        n := n + 1;
    end loop;
    if t.capacity is not null and (select count(*) from public.test_marks where test_id = t.id) > t.capacity
       or jsonb_array_length(t.rooms) > 0
          and (select count(*) from public.test_marks where test_id = t.id) > (select sum((r ->> 'seats')::int) from jsonb_array_elements(t.rooms) r) then
        raise exception 'The test is full.' using errcode = '55000';
    end if;
    perform private.test_seat(t.id);
    return n;
end
$$;

create or replace function public.test_candidate_remove(p_test_id uuid, p_lead_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    t public.admission_tests := private.test_manage(p_test_id);
begin
    if t.status <> 'draft' then
        raise exception 'The merit list is published. Unpublish it first.' using errcode = '55000';
    end if;
    if exists (select 1 from public.test_marks where test_id = t.id and lead_id = p_lead_id and (marks is not null or absent)) then
        raise exception 'This candidate already has marks.' using errcode = '55000';
    end if;
    delete from public.test_marks where test_id = t.id and lead_id = p_lead_id;
    perform private.test_seat(t.id);
end
$$;

-- Marks entry: [{lead_id, marks, absent}]. After the merit list is published a change needs a
-- reason, is logged on the lead, and the list must be published again to take it in.
create or replace function public.test_marks_save(p_test_id uuid, p_rows jsonb, p_reason text default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    t public.admission_tests := private.test_manage(p_test_id, 'tests.marks_entry');
    r jsonb;
    m public.test_marks;
    v_marks numeric;
    v_absent boolean;
    v_reason text;
    n integer := 0;
begin
    if t.status = 'published' then
        v_reason := private.selection_reason(p_reason);
    end if;
    for r in select value from jsonb_array_elements(coalesce(p_rows, '[]')) loop
        select * into m from public.test_marks where test_id = t.id and lead_id = (r ->> 'lead_id')::uuid for update;
        if m.id is null then
            raise exception 'Not a candidate of this test.' using errcode = 'P0002';
        end if;
        v_absent := coalesce((r ->> 'absent')::boolean, false);
        v_marks := case when v_absent then null else (r ->> 'marks')::numeric end;
        if v_marks is not null and (v_marks < 0 or v_marks > t.total_marks) then
            raise exception 'Marks must be between 0 and %.', t.total_marks using errcode = '22023';
        end if;
        continue when m.marks is not distinct from v_marks and m.absent = v_absent;
        update public.test_marks set marks = v_marks, absent = v_absent, entered_by = auth.uid(), entered_at = now() where id = m.id;
        if v_reason is not null then
            insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
            values (inst, m.lead_id, auth.uid(), 'test_marks_changed', jsonb_build_object('test_id', t.id, 'test', t.name,
                'from', m.marks, 'to', v_marks, 'absent', v_absent, 'reason', v_reason));
        end if;
        n := n + 1;
    end loop;
    return n;
end
$$;

-- What the merit list would look like for a cut-off and seats (nothing saved).
create or replace function public.merit_preview(p_test_id uuid, p_cut_off numeric, p_seats integer, p_waitlist integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    t public.admission_tests;
    v jsonb;
begin
    select * into t from public.admission_tests where id = p_test_id and institution_id = public.current_institution_id();
    if t.id is null or not public.is_active_member() then
        raise exception 'Test not found.' using errcode = 'P0002';
    end if;
    v := private.merit_build(t.id, p_cut_off, greatest(coalesce(p_seats, 0), 0), greatest(coalesce(p_waitlist, 0), 0));
    return jsonb_build_object(
        'selected', (select count(*) from jsonb_array_elements(v) x where x ->> 'status' = 'selected'),
        'waitlist', (select count(*) from jsonb_array_elements(v) x where x ->> 'status' = 'waitlist'),
        'below', (select count(*) from jsonb_array_elements(v) x where x ->> 'status' = 'below'),
        'absent', (select count(*) from jsonb_array_elements(v) x where x ->> 'status' = 'absent'),
        'last_selected_marks', (select min((x ->> 'marks')::numeric) from jsonb_array_elements(v) x where x ->> 'status' = 'selected'));
end
$$;

-- Publish (or publish again, with a reason) the merit list: {cut_off, seats, waitlist, offer_days}.
create or replace function public.merit_publish(p_test_id uuid, p jsonb, p_reason text default null)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    t public.admission_tests := private.test_manage(p_test_id);
    v_list jsonb;
    v_old jsonb;
    v_reason text;
    v_until timestamptz;
    x jsonb;
begin
    if not public.has_permission('tests.manage') then
        raise exception 'You can''t publish the merit list.' using errcode = '42501';
    end if;
    if not exists (select 1 from public.test_marks where test_id = t.id and marks is not null) then
        raise exception 'Enter the marks first.' using errcode = '55000';
    end if;
    if coalesce((p ->> 'seats')::int, 0) < 1 then
        raise exception 'Please enter the number of seats.' using errcode = '22023';
    end if;
    select list into v_old from public.merit_lists where test_id = t.id and is_current;
    if v_old is not null then
        v_reason := private.selection_reason(p_reason);
    end if;
    v_until := case when (p ->> 'offer_days')::int > 0 then now() + make_interval(days => (p ->> 'offer_days')::int) end;
    v_list := private.merit_build(t.id, (p ->> 'cut_off')::numeric, (p ->> 'seats')::int, coalesce((p ->> 'waitlist')::int, 0));
    update public.merit_lists set is_current = false where test_id = t.id and is_current;
    insert into public.merit_lists (institution_id, test_id, cut_off, seats, waitlist, offer_until, list, reason)
    values (inst, t.id, (p ->> 'cut_off')::numeric, (p ->> 'seats')::int, coalesce((p ->> 'waitlist')::int, 0), v_until, v_list, v_reason);
    update public.admission_tests set status = 'published', public_token = coalesce(public_token, private.random_token())
    where id = t.id returning * into t;
    for x in select value from jsonb_array_elements(v_list) loop
        -- only people whose result changed hear about it again
        continue when v_old is not null and exists (select 1 from jsonb_array_elements(v_old) o
            where o ->> 'lead_id' = x ->> 'lead_id' and o ->> 'status' = x ->> 'status');
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, (x ->> 'lead_id')::uuid, auth.uid(), 'merit_result', jsonb_build_object('test_id', t.id, 'test', t.name,
            'rank', x -> 'rank', 'marks', x -> 'marks', 'status', x ->> 'status', 'wait_no', x -> 'wait_no', 'offer_until', v_until));
        if x ->> 'status' = 'selected' then
            perform private.selection_tell((x ->> 'lead_id')::uuid, '🎉 On the merit list: ' || t.name,
                '🎉 মেধা তালিকায়: ' || t.name, 'merit:' || t.id || ':' || (x ->> 'lead_id'));
        end if;
    end loop;
    return t.public_token;
end
$$;

-- Take the merit list down to change candidates (it stays in the history).
create or replace function public.merit_unpublish(p_test_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    t public.admission_tests := private.test_manage(p_test_id);
    v_reason text := private.selection_reason(p_reason);
begin
    if t.status <> 'published' then
        raise exception 'The merit list is not published.' using errcode = '55000';
    end if;
    update public.merit_lists set is_current = false, reason = coalesce(reason || ' · ', '') || 'Unpublished: ' || v_reason
    where test_id = t.id and is_current;
    update public.admission_tests set status = 'draft' where id = t.id;
end
$$;

-- ---------------------------------------------------------------------------
-- Board / BTEB / NU / university portal applications (tracking only)
-- ---------------------------------------------------------------------------

create table public.external_applications (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    portal text not null check (portal in ('board', 'bteb', 'nu', 'university', 'other')),
    portal_name text check (length(portal_name) <= 80),
    application_no text check (application_no ~ '^[A-Za-z0-9/-]{1,30}$'),
    roll text check (roll ~ '^[0-9]{4,12}$'),
    applied_on date,
    -- the choices in order, as typed
    choices jsonb not null default '[]' check (jsonb_typeof(choices) = 'array' and jsonb_array_length(choices) <= 20),
    result text not null default 'pending'
        check (result in ('pending', 'nominated', 'not_nominated', 'migrated_in', 'migrated_out', 'confirmed')),
    round integer not null default 1 check (round between 1 and 20),
    confirmation_fee_paid boolean not null default false,
    deadline_on date,
    note text check (length(note) <= 500),
    created_at timestamptz not null default now(),
    updated_by uuid references auth.users (id) on delete set null,
    updated_at timestamptz not null default now()
);
create unique index external_applications_no_key on public.external_applications (institution_id, portal, application_no)
    where application_no is not null;
create index external_applications_lead_idx on public.external_applications (institution_id, lead_id);
create index external_applications_roll_idx on public.external_applications (institution_id, portal, roll);

alter table public.external_applications enable row level security;
create policy external_applications_select on public.external_applications for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)));
revoke all on public.external_applications from anon, authenticated;
grant select on public.external_applications to authenticated;

create or replace function private.external_app_row(a public.external_applications)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', a.id, 'lead_id', a.lead_id, 'portal', a.portal, 'portal_name', a.portal_name,
        'application_no', a.application_no, 'roll', a.roll, 'applied_on', a.applied_on, 'choices', a.choices,
        'result', a.result, 'round', a.round, 'confirmation_fee_paid', a.confirmation_fee_paid, 'deadline_on', a.deadline_on,
        'note', a.note, 'updated_at', a.updated_at)
$$;

create or replace function public.external_app_save(p_lead_id uuid, p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads := private.pipeline_lead(p_lead_id);
    a public.external_applications;
    v_roll text := nullif(translate(btrim(coalesce(p ->> 'roll', '')), '০১২৩৪৫৬৭৮৯', '0123456789'), '');
    v_no text := nullif(btrim(coalesce(p ->> 'application_no', '')), '');
    v_choices jsonb := coalesce(p -> 'choices', '[]');
begin
    if coalesce(p ->> 'portal', '') not in ('board', 'bteb', 'nu', 'university', 'other') then
        raise exception 'Please choose the portal.' using errcode = '22023';
    end if;
    if v_roll is not null and v_roll !~ '^[0-9]{4,12}$' then
        raise exception 'A roll has 4 to 12 digits.' using errcode = '22023';
    end if;
    if v_no is not null and v_no !~ '^[A-Za-z0-9/-]{1,30}$' then
        raise exception 'An application number has letters, digits, / or - only.' using errcode = '22023';
    end if;
    if jsonb_typeof(v_choices) <> 'array' or jsonb_array_length(v_choices) > 20 then
        raise exception 'Up to 20 choices.' using errcode = '22023';
    end if;
    if v_no is not null and exists (select 1 from public.external_applications where institution_id = inst
            and portal = p ->> 'portal' and application_no = v_no and id is distinct from p_id) then
        raise exception 'This application number is already on another lead.' using errcode = '23505';
    end if;
    if p_id is null then
        insert into public.external_applications (institution_id, lead_id, portal, portal_name, application_no, roll, applied_on,
            choices, result, round, confirmation_fee_paid, deadline_on, note, updated_by)
        values (inst, l.id, p ->> 'portal', nullif(left(btrim(coalesce(p ->> 'portal_name', '')), 80), ''), v_no, v_roll,
            (p ->> 'applied_on')::date, v_choices, coalesce(p ->> 'result', 'pending'), coalesce((p ->> 'round')::int, 1),
            coalesce((p ->> 'confirmation_fee_paid')::boolean, false), (p ->> 'deadline_on')::date,
            nullif(left(btrim(coalesce(p ->> 'note', '')), 500), ''), auth.uid())
        returning * into a;
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, l.id, auth.uid(), 'portal_applied', jsonb_build_object('portal', a.portal, 'application_no', a.application_no));
        return a.id;
    end if;
    select * into a from public.external_applications where id = p_id and lead_id = l.id for update;
    if a.id is null then
        raise exception 'Application not found.' using errcode = 'P0002';
    end if;
    update public.external_applications set portal = p ->> 'portal', portal_name = nullif(left(btrim(coalesce(p ->> 'portal_name', '')), 80), ''),
        application_no = v_no, roll = v_roll, applied_on = (p ->> 'applied_on')::date, choices = v_choices,
        result = coalesce(p ->> 'result', result), round = coalesce((p ->> 'round')::int, round),
        confirmation_fee_paid = coalesce((p ->> 'confirmation_fee_paid')::boolean, confirmation_fee_paid),
        deadline_on = (p ->> 'deadline_on')::date, note = nullif(left(btrim(coalesce(p ->> 'note', '')), 500), ''),
        updated_by = auth.uid(), updated_at = now()
    where id = a.id;
    if coalesce(p ->> 'result', a.result) <> a.result or coalesce((p ->> 'round')::int, a.round) <> a.round then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, l.id, auth.uid(), 'portal_result', jsonb_build_object('portal', a.portal, 'from', a.result,
            'to', coalesce(p ->> 'result', a.result), 'round', coalesce((p ->> 'round')::int, a.round)));
    end if;
    return a.id;
end
$$;

create or replace function public.external_app_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    a public.external_applications;
begin
    select * into a from public.external_applications where id = p_id and institution_id = public.current_institution_id();
    if a.id is null then
        raise exception 'Application not found.' using errcode = 'P0002';
    end if;
    perform private.pipeline_lead(a.lead_id);
    delete from public.external_applications where id = a.id;
end
$$;

-- The published nomination / migration result by roll: [{roll, result, round?}].
-- Matched: one application with that roll; unmatched: none; conflicting: more than one.
create or replace function public.external_apps_import(p_portal text, p_rows jsonb, p_dry boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    r record;
    v_matched integer := 0;
    v_unmatched jsonb := '[]';
    v_conflict jsonb := '[]';
    v_bad jsonb := '[]';
    a public.external_applications;
begin
    if not (public.has_permission('portal.manage') and public.can_write()) then
        raise exception 'You can''t import portal results.' using errcode = '42501';
    end if;
    if p_portal not in ('board', 'bteb', 'nu', 'university', 'other') then
        raise exception 'Please choose the portal.' using errcode = '22023';
    end if;
    for r in select translate(btrim(x ->> 'roll'), '০১২৩৪৫৬৭৮৯', '0123456789') as roll, lower(btrim(x ->> 'result')) as result,
                    (x ->> 'round')::int as round
             from jsonb_array_elements(coalesce(p_rows, '[]')) x loop
        if r.result not in ('pending', 'nominated', 'not_nominated', 'migrated_in', 'migrated_out', 'confirmed') then
            v_bad := v_bad || to_jsonb(r.roll);
            continue;
        end if;
        case (select count(*) from public.external_applications where institution_id = inst and portal = p_portal and roll = r.roll)
            when 0 then v_unmatched := v_unmatched || to_jsonb(r.roll);
            when 1 then
                v_matched := v_matched + 1;
                if not p_dry then
                    select * into a from public.external_applications where institution_id = inst and portal = p_portal and roll = r.roll for update;
                    if a.result <> r.result or coalesce(r.round, a.round) <> a.round then
                        update public.external_applications set result = r.result, round = coalesce(r.round, round),
                            updated_by = auth.uid(), updated_at = now() where id = a.id;
                        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
                        values (inst, a.lead_id, auth.uid(), 'portal_result', jsonb_build_object('portal', a.portal,
                            'from', a.result, 'to', r.result, 'round', coalesce(r.round, a.round), 'import', true));
                        if r.result in ('nominated', 'migrated_in') then
                            perform private.selection_tell(a.lead_id, '🎉 Nominated on the portal', '🎉 পোর্টালে মনোনীত',
                                'portal:' || a.id || ':' || r.result || ':' || coalesce(r.round, a.round));
                        end if;
                    end if;
                end if;
            else v_conflict := v_conflict || to_jsonb(r.roll);
        end case;
    end loop;
    return jsonb_build_object('matched', v_matched, 'unmatched', v_unmatched, 'conflicting', v_conflict, 'bad_result', v_bad);
end
$$;

-- The Applications screen: every visible application, by deadline.
create or replace function public.external_apps_list(p_portal text default null, p_result text default null)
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
    return jsonb_build_object('can_import', public.has_permission('portal.manage') and public.can_write(),
        'rows', coalesce((select jsonb_agg(private.external_app_row(a) || jsonb_build_object('lead', l.name, 'phone', l.phone)
                order by a.deadline_on nulls last, a.updated_at desc)
            from public.external_applications a join public.leads l on l.id = a.lead_id
            where a.institution_id = inst and (p_portal is null or a.portal = p_portal) and (p_result is null or a.result = p_result)
              and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
            limit 500), '[]'));
end
$$;

-- ---------------------------------------------------------------------------
-- The lead page card: lotteries, tests and portal applications of one lead
-- ---------------------------------------------------------------------------

create or replace function public.lead_selection(p_lead_id uuid)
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
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object(
        'can_edit', public.can_edit_lead(inst, l.assigned_to) and public.can_write() and l.deleted_at is null,
        'lotteries', coalesce((select jsonb_agg(jsonb_build_object('entry_id', e.id, 'lottery_id', lt.id, 'name', lt.name,
                'status', lt.status, 'serial', e.serial, 'quota', e.quota, 'won_quota', e.won_quota,
                'result', case when lt.status in ('published', 'closed') then e.result else 'pending' end,
                'wait_no', case when lt.status in ('published', 'closed') then e.wait_no end, 'confirm_by', e.confirm_by)
                order by lt.created_at desc)
            from public.lottery_entries e join public.lotteries lt on lt.id = e.lottery_id where e.lead_id = l.id), '[]'),
        'tests', coalesce((select jsonb_agg(jsonb_build_object('test_id', t.id, 'name', t.name, 'held_at', t.held_at,
                'centre', t.centre, 'room', m.room, 'admit_card_no', m.admit_card_no, 'marks', m.marks, 'absent', m.absent,
                'total_marks', t.total_marks, 'status', t.status,
                'merit', (select x from public.merit_lists ml, jsonb_array_elements(ml.list) x
                          where ml.test_id = t.id and ml.is_current and x ->> 'lead_id' = l.id::text),
                'offer_until', (select ml.offer_until from public.merit_lists ml where ml.test_id = t.id and ml.is_current))
                order by t.held_at desc nulls first)
            from public.test_marks m join public.admission_tests t on t.id = m.test_id where m.lead_id = l.id), '[]'),
        'applications', coalesce((select jsonb_agg(private.external_app_row(a) order by a.created_at)
            from public.external_applications a where a.lead_id = l.id), '[]'));
end
$$;

-- ---------------------------------------------------------------------------
-- Public roll-only results page (§0.8): no names or phones
-- ---------------------------------------------------------------------------

create or replace function public.public_results(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    lt public.lotteries;
    t public.admission_tests;
    ml public.merit_lists;
begin
    if p_token is null or p_token !~ '^[A-Za-z0-9_-]{32,64}$' then
        return null;
    end if;
    select * into lt from public.lotteries where public_token = p_token and status in ('published', 'closed');
    if lt.id is not null then
        return (select jsonb_build_object('kind', 'lottery', 'institution', i.name, 'institution_bn', i.name_bn, 'slug', i.slug,
                'title', lt.name, 'course', c.name, 'course_bn', c.name_bn, 'year', y.name, 'published_at', lt.published_at,
                'confirm_by', lt.confirm_by,
                'rows', coalesce((select jsonb_agg(jsonb_build_object('no', e.serial,
                        'result', case when e.result in ('won', 'confirmed') then 'selected' else e.result end, 'wait_no', e.wait_no)
                        order by case when e.result in ('won', 'confirmed') then 0 else 1 end, e.wait_no, e.draw_position, e.serial)
                    from public.lottery_entries e where e.lottery_id = lt.id and e.result in ('won', 'confirmed', 'waitlist')), '[]'))
            from public.institutions i join public.courses c on c.id = lt.course_id
            left join public.academic_years y on y.id = lt.academic_year_id
            where i.id = lt.institution_id and i.status not in ('pending_deletion', 'deleted', 'suspended', 'closing'));
    end if;
    select * into t from public.admission_tests where public_token = p_token and status in ('published', 'closed');
    select * into ml from public.merit_lists where test_id = t.id and is_current;
    if t.id is null or ml.id is null then
        return null;
    end if;
    return (select jsonb_build_object('kind', 'merit', 'institution', i.name, 'institution_bn', i.name_bn, 'slug', i.slug,
            'title', t.name, 'course', c.name, 'course_bn', c.name_bn, 'year', y.name, 'published_at', ml.published_at,
            'confirm_by', ml.offer_until,
            'rows', coalesce((select jsonb_agg(jsonb_build_object('no', x ->> 'admit_card_no', 'result', x ->> 'status',
                    'rank', (x ->> 'rank')::int, 'wait_no', (x ->> 'wait_no')::int) order by (x ->> 'rank')::int)
                from jsonb_array_elements(ml.list) x where x ->> 'status' in ('selected', 'waitlist')), '[]'))
        from public.institutions i join public.courses c on c.id = t.course_id
        left join public.academic_years y on y.id = t.academic_year_id
        where i.id = t.institution_id and i.status not in ('pending_deletion', 'deleted', 'suspended', 'closing'));
end
$$;

-- ---------------------------------------------------------------------------
-- Every 15 minutes: lottery winners past their deadline move out and the waitlist is called;
-- portal deadlines tomorrow remind the person who has the lead (cron `selection`).
-- ---------------------------------------------------------------------------

create or replace function private.selection_tick()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    e public.lottery_entries;
    a public.external_applications;
begin
    for e in select x.* from public.lottery_entries x join public.lotteries lt on lt.id = x.lottery_id
             where lt.status = 'published' and x.result = 'won' and x.confirm_by <= now()
             for update of x skip locked loop
        update public.lottery_entries set result = 'expired', decided_at = now() where id = e.id;
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (e.institution_id, e.lead_id, null, 'lottery_expired', jsonb_build_object('lottery_id', e.lottery_id, 'serial', e.serial));
        perform private.selection_tell(e.lead_id, '⌛ Lottery seat not confirmed in time', '⌛ লটারির আসন সময়মতো নিশ্চিত হয়নি',
            'lottery-expired:' || e.id);
        perform private.lottery_call_next(e.lottery_id, 1);
    end loop;
    for a in select x.* from public.external_applications x join public.leads l on l.id = x.lead_id
             where x.result in ('pending', 'nominated', 'migrated_in') and x.deadline_on is not null
               and x.deadline_on between (now() at time zone 'Asia/Dhaka')::date and (now() at time zone 'Asia/Dhaka')::date + 1
               and l.deleted_at is null loop
        perform private.selection_tell(a.lead_id, '⏰ Portal deadline ' || to_char(a.deadline_on, 'DD Mon'),
            '⏰ পোর্টালের শেষ তারিখ ' || to_char(a.deadline_on, 'DD/MM'), 'portal-deadline:' || a.id || ':' || a.deadline_on);
    end loop;
end
$$;

do $$
begin
    if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
        create extension if not exists pg_cron;
        perform cron.schedule('selection', '*/15 * * * *', 'select private.selection_tick()');
    end if;
end
$$;

revoke all on function private.selection_tell(uuid, text, text, text), private.selection_reason(text),
    private.lottery_entries_hash(uuid), private.lottery_run(uuid, text), private.lottery_manage(uuid),
    private.lottery_row(public.lotteries), private.lottery_entries_changed(public.lotteries), private.lottery_call_next(uuid, integer),
    private.leads_lottery_confirm(), private.test_manage(uuid, text), private.test_rank(uuid), private.try_date(text),
    private.try_numeric(text), private.merit_build(uuid, numeric, integer, integer), private.test_row(public.admission_tests),
    private.test_seat(uuid), private.external_app_row(public.external_applications), private.selection_tick()
    from public, anon, authenticated;
revoke all on function public.lotteries_list(uuid), public.lottery_get(uuid), public.lottery_save(uuid, jsonb),
    public.lottery_entries_add(uuid, jsonb), public.lottery_entry_remove(uuid), public.lottery_draw(uuid, text),
    public.lottery_verify(uuid), public.lottery_import(uuid, jsonb, boolean), public.lottery_publish(uuid),
    public.lottery_entry_set(uuid, text, text), public.lottery_close(uuid),
    public.tests_list(uuid), public.test_get(uuid), public.test_save(uuid, jsonb), public.test_candidates_add(uuid, uuid[]),
    public.test_candidate_remove(uuid, uuid), public.test_marks_save(uuid, jsonb, text),
    public.merit_preview(uuid, numeric, integer, integer), public.merit_publish(uuid, jsonb, text), public.merit_unpublish(uuid, text),
    public.external_app_save(uuid, uuid, jsonb), public.external_app_delete(uuid), public.external_apps_import(text, jsonb, boolean),
    public.external_apps_list(text, text), public.lead_selection(uuid), public.public_results(text) from public, anon;
grant execute on function public.lotteries_list(uuid), public.lottery_get(uuid), public.lottery_save(uuid, jsonb),
    public.lottery_entries_add(uuid, jsonb), public.lottery_entry_remove(uuid), public.lottery_draw(uuid, text),
    public.lottery_verify(uuid), public.lottery_import(uuid, jsonb, boolean), public.lottery_publish(uuid),
    public.lottery_entry_set(uuid, text, text), public.lottery_close(uuid),
    public.tests_list(uuid), public.test_get(uuid), public.test_save(uuid, jsonb), public.test_candidates_add(uuid, uuid[]),
    public.test_candidate_remove(uuid, uuid), public.test_marks_save(uuid, jsonb, text),
    public.merit_preview(uuid, numeric, integer, integer), public.merit_publish(uuid, jsonb, text), public.merit_unpublish(uuid, text),
    public.external_app_save(uuid, uuid, jsonb), public.external_app_delete(uuid), public.external_apps_import(text, jsonb, boolean),
    public.external_apps_list(text, text), public.lead_selection(uuid) to authenticated;
grant execute on function public.public_results(text) to anon, authenticated;
