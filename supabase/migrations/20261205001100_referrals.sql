-- 6-A: referrers and referrals (§6.1–6.2, reduced by the Product boundary): referrer records (former students and
-- anyone who sends applicants), the referral inbox (import as a lead, give credit to an existing lead, reject),
-- the lead's referrer, rewards owed to referrers (a record only: due / paid / cancelled) with bonus tiers, thanks,
-- top referrers, import from admitted applicants and same-phone duplicates. Referral links and the public pages
-- follow in 6-B. Out of scope: alumni campaigns, SMS to alumni, schools, refer score, next contact, birthdays,
-- self-update link, call sync of alumni. D198–D200.

-- ---------------------------------------------------------------------------
-- Permissions (§6.1 additions): view, manage, rewards; Owner through '*'
-- ---------------------------------------------------------------------------

insert into public.permissions (key, group_key, label_en, label_bn, owner_only, platform_only) values
    ('referrals.view', 'leads', 'See referrers and referrals', 'রেফারার ও রেফারেল দেখা', false, false),
    ('referrals.manage', 'leads', 'Manage referrers and the referral inbox', 'রেফারার ও রেফারেল ইনবক্স সামলানো', false, false),
    ('referrals.rewards', 'leads', 'Referral rewards (see and mark paid)', 'রেফারেল পুরস্কার (দেখা ও পরিশোধ)', false, false)
on conflict (key) do nothing;

update public.roles set permissions = permissions
    || array(select p from unnest(array['referrals.view', 'referrals.manage', 'referrals.rewards']) p where not (p = any (permissions)))
where key = 'admin';
update public.roles set permissions = permissions
    || array(select p from unnest(array['referrals.view']) p where not (p = any (permissions)))
where key = 'team_leader' and is_system;
update public.roles set permissions = permissions
    || array(select p from unnest(array['referrals.rewards']) p where not (p = any (permissions)))
where key = 'accounts';

create or replace function private.roles_referrals_default()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    add text[] := case
        when new.key = 'admin' then array['referrals.view', 'referrals.manage', 'referrals.rewards']
        when new.key = 'team_leader' and new.is_system then array['referrals.view']
        when new.key = 'accounts' then array['referrals.rewards']
        else '{}'::text[] end;
begin
    new.permissions := new.permissions || array(select p from unnest(add) p where not (p = any (new.permissions)));
    return new;
end
$$;
create trigger roles_referrals_default before insert on public.roles
    for each row execute function private.roles_referrals_default();

-- ---------------------------------------------------------------------------
-- Settings → Referrals (§6.1 12.3 items 1–3, mockup review 2 #16)
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('referrals',
     '{"type": "object", "additionalProperties": false, "properties": {
        "rewards_on": {"type": "boolean"},
        "amount": {"type": "integer", "minimum": 0, "maximum": 1000000},
        "by_course": {"type": "object", "additionalProperties": {"type": "integer", "minimum": 0, "maximum": 1000000}},
        "tiers": {"type": "array", "maxItems": 10, "items": {"type": "object", "additionalProperties": false,
            "required": ["at", "amount"], "properties": {
                "at": {"type": "integer", "minimum": 2, "maximum": 1000},
                "amount": {"type": "integer", "minimum": 0, "maximum": 1000000}}}},
        "thanks_bn": {"type": "string", "maxLength": 1000},
        "thanks_en": {"type": "string", "maxLength": 1000},
        "links_on": {"type": "boolean"}}}',
     '{"rewards_on": false, "amount": 0, "by_course": {}, "tiers": [], "links_on": true,
       "thanks_bn": "আসসালামু আলাইকুম {first_name}, আপনার পরামর্শে {student} আমাদের {course} কোর্সে ভর্তি হয়েছেন। আন্তরিক ধন্যবাদ! 🙏",
       "thanks_en": "Hello {first_name}, thanks to you {student} has joined our {course} course. Thank you so much! 🙏"}',
     'Referrals (§6.1): rewards on/off, the amount (and per course), bonus tiers, the thanks message and referral links.',
     'settings.manage');

-- ---------------------------------------------------------------------------
-- Tables (§6.1 12.2, reduced)
-- ---------------------------------------------------------------------------

create table public.referrers (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 80),
    phone text check (phone ~ '^01[3-9][0-9]{8}$'),
    whatsapp text check (whatsapp ~ '^01[3-9][0-9]{8}$'),
    email text check (length(email) <= 120),
    course_id uuid references public.courses (id) on delete set null,
    course_name_old text check (length(btrim(course_name_old)) between 1 and 80),
    session text check (length(session) <= 20),
    passing_year smallint check (passing_year between 1950 and 2100),
    student_ref text check (length(student_ref) <= 40),
    lead_id uuid references public.leads (id) on delete set null,
    ref_code text not null,
    notes text check (length(notes) <= 2000),
    custom jsonb not null default '{}',
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    deleted_at timestamptz,
    deleted_by uuid references auth.users (id) on delete set null
);
-- the code is in public links without the institution (6-B), so it is unique on the platform
-- lint: global-unique referrers_ref_code_key
create unique index referrers_ref_code_key on public.referrers (ref_code);
create unique index referrers_phone_key on public.referrers (institution_id, phone) where deleted_at is null and phone is not null;
create index referrers_inst_idx on public.referrers (institution_id, deleted_at, name);
create index referrers_lead_idx on public.referrers (lead_id);
alter table public.referrers enable row level security;

create table public.referrals (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    referrer_id uuid not null references public.referrers (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 80),
    phone text not null check (phone ~ '^01[3-9][0-9]{8}$'),
    course_id uuid references public.courses (id) on delete set null,
    area text check (length(area) <= 80),
    note text check (length(note) <= 500),
    channel text not null default 'staff' check (channel in ('staff', 'referrer_link', 'prospect_link')),
    status text not null default 'new' check (status in ('new', 'imported', 'credited', 'rejected')),
    lead_id uuid references public.leads (id) on delete set null,
    reject_reason text check (length(reject_reason) <= 120),
    link_code text,
    link_courses uuid[] not null default '{}',
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    handled_by uuid references auth.users (id) on delete set null,
    handled_at timestamptz
);
-- the same number waits in the inbox only once
create unique index referrals_waiting_key on public.referrals (institution_id, phone) where status = 'new';
create index referrals_inbox_idx on public.referrals (institution_id, status, created_at desc);
create index referrals_referrer_idx on public.referrals (referrer_id, created_at desc);
alter table public.referrals enable row level security;

alter table public.leads add column referred_by_referrer_id uuid references public.referrers (id) on delete set null;
create index leads_referrer_idx on public.leads (referred_by_referrer_id) where referred_by_referrer_id is not null;

create table public.referral_rewards (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    referrer_id uuid not null references public.referrers (id) on delete cascade,
    lead_id uuid references public.leads (id) on delete set null,
    course_id uuid references public.courses (id) on delete set null,
    kind text not null check (kind in ('admission', 'bonus')),
    tier_at integer,
    amount integer not null check (amount between 0 and 1000000),
    status text not null default 'due' check (status in ('due', 'paid', 'cancelled')),
    flagged text check (flagged in ('admission_cancelled')),
    paid_at timestamptz,
    paid_by uuid references auth.users (id) on delete set null,
    method text check (method in ('cash', 'bkash', 'nagad', 'bank', 'fee_credit', 'other')),
    note text check (length(note) <= 300),
    created_at timestamptz not null default now(),
    constraint referral_rewards_kind_ok check ((kind = 'bonus') = (tier_at is not null))
);
-- one live reward per lead, one live bonus per tier
create unique index referral_rewards_lead_key on public.referral_rewards (institution_id, lead_id)
    where kind = 'admission' and status <> 'cancelled';
create unique index referral_rewards_tier_key on public.referral_rewards (institution_id, referrer_id, tier_at)
    where kind = 'bonus' and status <> 'cancelled';
create index referral_rewards_referrer_idx on public.referral_rewards (referrer_id);
alter table public.referral_rewards enable row level security;

-- The referrer's history (§6.2 13.3, reduced): notes, changes, referrals, admissions, rewards, thanks.
create table public.referrer_events (
    id bigint generated always as identity primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    referrer_id uuid not null references public.referrers (id) on delete cascade,
    kind text not null check (kind in ('note', 'created', 'edited', 'referral', 'referral_imported', 'referral_credited',
        'referral_rejected', 'admitted', 'reward', 'thanked', 'deleted', 'restored', 'merged')),
    body text check (length(body) <= 2000),
    data jsonb not null default '{}',
    by_user uuid references auth.users (id) on delete set null,
    happened_at timestamptz not null default now()
);
create index referrer_events_idx on public.referrer_events (referrer_id, happened_at desc);
alter table public.referrer_events enable row level security;

-- ---------------------------------------------------------------------------
-- Access
-- ---------------------------------------------------------------------------

-- Admins always; manage implies view (§6.1 12.1). The Referrals module must be on.
create or replace function private.referrals_can(p_what text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(public.is_active_member()
        and private.module_enabled(public.current_institution_id(), 'referrals')
        and (public.has_permission('settings.manage') or public.has_permission('referrals.' || p_what)
             or (p_what = 'view' and public.has_permission('referrals.manage'))), false)
$$;

create or replace function public.referrals_access()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('view', private.referrals_can('view'), 'manage', private.referrals_can('manage'),
        'rewards', private.referrals_can('rewards'))
$$;

create policy referrers_select on public.referrers for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select private.referrals_can('view')));
create policy referrals_select on public.referrals for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select private.referrals_can('view')));
-- reward amounts only for people with the rewards right (§6.1 acceptance 3)
create policy referral_rewards_select on public.referral_rewards for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select private.referrals_can('rewards')));
create policy referrer_events_select on public.referrer_events for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select private.referrals_can('view')));
revoke all on public.referrers, public.referrals, public.referral_rewards, public.referrer_events from anon, authenticated;
grant select on public.referrers, public.referrals, public.referral_rewards, public.referrer_events to authenticated;

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

-- 8 characters from the 31-letter alphabet (no 0/O, 1/I/L): ABCDEFGHJKMNPQRSTUVWXYZ23456789.
create or replace function private.ref_code_new()
returns text
language plpgsql
volatile
set search_path = ''
as $$
declare
    abc constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
    b bytea;
    v text;
begin
    loop
        b := extensions.gen_random_bytes(8);
        v := '';
        for i in 0 .. 7 loop
            v := v || substr(abc, (get_byte(b, i) % 31) + 1, 1);
        end loop;
        exit when not exists (select 1 from public.referrers where ref_code = v);
    end loop;
    return v;
end
$$;

create or replace function private.referrers_before_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if tg_op = 'INSERT' and coalesce(new.ref_code, '') = '' then
        new.ref_code := private.ref_code_new();
    end if;
    if new.course_id is not null and not exists (select 1 from public.courses where id = new.course_id
            and institution_id = new.institution_id) then
        raise exception 'Unknown course.' using errcode = '22023';
    end if;
    if new.lead_id is not null and not exists (select 1 from public.leads where id = new.lead_id
            and institution_id = new.institution_id) then
        raise exception 'Unknown lead.' using errcode = '22023';
    end if;
    new.updated_at := now();
    return new;
end
$$;
create trigger referrers_before_write before insert or update on public.referrers
    for each row execute function private.referrers_before_write();

create or replace function private.referrer_log(p_referrer uuid, p_kind text, p_body text default null, p_data jsonb default '{}')
returns void
language sql
security definer
set search_path = ''
as $$
    insert into public.referrer_events (institution_id, referrer_id, kind, body, data, by_user)
    select r.institution_id, r.id, p_kind, p_body, coalesce(p_data, '{}'), auth.uid()
    from public.referrers r where r.id = p_referrer
$$;

-- People who manage referrals: they hear about new referrals and admissions by referral.
create or replace function private.referral_managers(p_institution_id uuid)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
    select m.user_id from public.memberships m
    where m.institution_id = p_institution_id and m.status = 'active'
      and (private.user_has_permission(p_institution_id, m.user_id, 'referrals.manage')
           or private.user_has_permission(p_institution_id, m.user_id, 'settings.manage'))
$$;

-- A lead the caller may see, as {id, name, assignee} (else only that it exists).
create or replace function private.referral_lead_hint(p_institution_id uuid, p_phone text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('exists', true,
        'id', case when public.lead_visible(p_institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into,
                                            l.banked_at) then l.id end,
        'name', case when public.lead_visible(p_institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into,
                                              l.banked_at) then l.name end,
        'assignee', (select p.full_name from public.profiles p where p.id = l.assigned_to),
        'referrer', (select r.name from public.referrers r where r.id = l.referred_by_referrer_id))
    from public.leads l
    where l.institution_id = p_institution_id and l.deleted_at is null and l.merged_into is null
      and (l.phone = p_phone or l.alt_phone = p_phone or p_phone = any (l.extra_phones))
    order by l.created_at limit 1
$$;

-- ---------------------------------------------------------------------------
-- Referrers: list, one, save, delete, notes
-- ---------------------------------------------------------------------------

-- p: {q, chip: all | referred | no_course, sort: az | referrals | admitted | latest | newest, offset}
create or replace function public.referrers_list(p jsonb default '{}')
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    q text := nullif(lower(btrim(coalesce(p ->> 'q', ''))), '');
    digits text := nullif(regexp_replace(coalesce(p ->> 'q', ''), '\D', '', 'g'), '');
    chip text := coalesce(p ->> 'chip', 'all');
    srt text := coalesce(p ->> 'sort', 'az');
    off integer := greatest(coalesce((p ->> 'offset')::int, 0), 0);
    month_start timestamptz := date_trunc('month', now() at time zone private.inst_tz(inst)) at time zone private.inst_tz(inst);
    rows jsonb;
    more boolean;
begin
    if not private.referrals_can('view') then
        raise exception 'You don''t have access to Referrals. An admin can give it in Settings → Roles.' using errcode = '42501';
    end if;
    with c as (
        select r.*,
            (select count(*) from public.referrals x where x.referrer_id = r.id) as n_ref,
            (select count(*) from public.referrals x where x.referrer_id = r.id and x.status = 'new') as n_new,
            (select count(*) from public.leads l where l.referred_by_referrer_id = r.id and l.deleted_at is null and l.merged_into is null) as n_leads,
            (select count(*) from public.leads l where l.referred_by_referrer_id = r.id and l.deleted_at is null and l.merged_into is null
                and l.admitted_at is not null) as n_adm,
            (select max(x.created_at) from public.referrals x where x.referrer_id = r.id) as last_ref
        from public.referrers r
        where r.institution_id = inst and r.deleted_at is null
          and (q is null or lower(r.name) like '%' || q || '%' or lower(r.ref_code) = q
               or (digits is not null and length(digits) >= 3 and (r.phone like '%' || digits || '%' or r.whatsapp like '%' || digits || '%'))
               or lower(coalesce(r.student_ref, '')) = q)
    ), f as (
        select c.*, row_number() over (order by
            case when srt = 'referrals' then n_ref + n_leads end desc nulls last,
            case when srt = 'admitted' then n_adm end desc nulls last,
            case when srt = 'latest' then last_ref end desc nulls last,
            case when srt = 'newest' then created_at end desc nulls last,
            lower(name), id) as rn
        from c
        where chip = 'all' or (chip = 'referred' and n_ref + n_leads > 0) or (chip = 'no_course' and course_id is null)
    )
    select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'phone', f.phone, 'whatsapp', f.whatsapp,
            'course', coalesce(co.name, f.course_name_old), 'course_bn', co.name_bn, 'has_course', f.course_id is not null or f.course_name_old is not null,
            'passing_year', f.passing_year, 'referrals', f.n_ref, 'new', f.n_new, 'leads', f.n_leads, 'admitted', f.n_adm,
            'last_referral_at', f.last_ref) order by f.rn) filter (where f.rn <= off + 50), '[]'),
        coalesce(max(f.rn) > off + 50, false)
    into rows, more
    from f left join public.courses co on co.id = f.course_id
    where f.rn > off and f.rn <= off + 51;
    return jsonb_build_object(
        'rows', rows,
        'more', more,
        'can_manage', private.referrals_can('manage'),
        'can_rewards', private.referrals_can('rewards'),
        'total', (select count(*) from public.referrers where institution_id = inst and deleted_at is null),
        'referred_month', (select count(*) from public.referrals where institution_id = inst and created_at >= month_start),
        'admitted_month', (select count(*) from public.leads where institution_id = inst and referred_by_referrer_id is not null
                           and deleted_at is null and admitted_at >= month_start),
        'rewards_due', case when private.referrals_can('rewards') then
            (select coalesce(sum(amount), 0) from public.referral_rewards where institution_id = inst and status = 'due') end,
        'inbox_new', (select count(*) from public.referrals where institution_id = inst and status = 'new'));
end
$$;

create or replace function public.referrer_get(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    r public.referrers;
    rewards boolean := private.referrals_can('rewards');
begin
    if not private.referrals_can('view') then
        raise exception 'You don''t have access to Referrals.' using errcode = '42501';
    end if;
    select * into r from public.referrers where id = p_id and institution_id = inst;
    if r.id is null then
        raise exception 'This referrer no longer exists.' using errcode = 'P0002';
    end if;
    return jsonb_build_object(
        'id', r.id, 'name', r.name, 'phone', r.phone, 'whatsapp', r.whatsapp, 'email', r.email,
        'course_id', r.course_id, 'course', (select name from public.courses where id = r.course_id),
        'course_bn', (select name_bn from public.courses where id = r.course_id),
        'course_name_old', r.course_name_old, 'session', r.session, 'passing_year', r.passing_year, 'student_ref', r.student_ref,
        'notes', r.notes, 'ref_code', r.ref_code, 'deleted', r.deleted_at is not null,
        'lead', (select jsonb_build_object('id', l.id, 'name', l.name) from public.leads l where l.id = r.lead_id
                 and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)),
        'can_manage', private.referrals_can('manage'),
        'can_rewards', rewards,
        'counts', jsonb_build_object(
            'referrals', (select count(*) from public.referrals where referrer_id = r.id),
            'leads', (select count(*) from public.leads where referred_by_referrer_id = r.id and deleted_at is null and merged_into is null),
            'admitted', (select count(*) from public.leads where referred_by_referrer_id = r.id and deleted_at is null
                         and merged_into is null and admitted_at is not null),
            'reward_due', case when rewards then (select coalesce(sum(amount), 0) from public.referral_rewards
                                                  where referrer_id = r.id and status = 'due') end),
        'referrals', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'phone', x.phone,
                'course', co.name, 'course_bn', co.name_bn, 'status', x.status, 'reject_reason', x.reject_reason,
                'channel', x.channel, 'created_at', x.created_at, 'lead_id', x.lead_id) order by x.created_at desc), '[]')
            from (select * from public.referrals where referrer_id = r.id order by created_at desc limit 100) x
            left join public.courses co on co.id = x.course_id),
        -- leads credited to this referrer (also those linked from the lead page), newest first
        'leads', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name,
                'course', co.name, 'course_bn', co.name_bn, 'admitted_at', l.admitted_at,
                'visible', public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at),
                'thanked', exists (select 1 from public.referrer_events e where e.referrer_id = r.id and e.kind = 'thanked'
                                   and e.data ->> 'lead_id' = l.id::text)) order by l.created_at desc), '[]')
            from (select * from public.leads where referred_by_referrer_id = r.id and deleted_at is null and merged_into is null
                  order by created_at desc limit 100) l
            left join public.courses co on co.id = coalesce(l.admitted_course_id, l.pipeline_course_id)),
        'rewards', case when rewards then (select coalesce(jsonb_agg(jsonb_build_object('id', w.id, 'kind', w.kind, 'tier_at', w.tier_at,
                'amount', w.amount, 'status', w.status, 'flagged', w.flagged, 'paid_at', w.paid_at, 'method', w.method, 'note', w.note,
                'created_at', w.created_at, 'lead', l.name, 'course', co.name, 'course_bn', co.name_bn) order by w.created_at desc), '[]')
            from public.referral_rewards w left join public.leads l on l.id = w.lead_id left join public.courses co on co.id = w.course_id
            where w.referrer_id = r.id) end,
        'history', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'kind', e.kind, 'body', e.body, 'data', e.data,
                'by', p.full_name, 'at', e.happened_at) order by e.happened_at desc, e.id desc), '[]')
            from (select * from public.referrer_events where referrer_id = r.id order by happened_at desc, id desc limit 100) e
            left join public.profiles p on p.id = e.by_user));
end
$$;

-- p: {name, phone, whatsapp, email, course_id, course_name_old, session, passing_year, student_ref, notes, lead_id}
create or replace function public.referrer_save(p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_name text := btrim(coalesce(p ->> 'name', ''));
    v_phone text;
    v_wa text;
    v_year integer;
    v_course uuid := nullif(p ->> 'course_id', '')::uuid;
    v_old text := nullif(btrim(coalesce(p ->> 'course_name_old', '')), '');
    other public.referrers;
    v_id uuid;
    before jsonb;
begin
    if not public.can_write() or not private.referrals_can('manage') then
        raise exception 'Only people who manage referrals can change referrers.' using errcode = '42501';
    end if;
    if length(v_name) = 0 then
        raise exception 'Please type the name.' using errcode = '22023';
    end if;
    if length(v_name) > 80 then
        raise exception 'Keep the name to 80 letters.' using errcode = '22023';
    end if;
    if coalesce(btrim(p ->> 'phone'), '') <> '' then
        v_phone := public.bd_mobile(p ->> 'phone');
        if v_phone is null then
            raise exception 'Enter a valid Bangladesh mobile number (01XXXXXXXXX).' using errcode = '22023';
        end if;
    end if;
    if coalesce(btrim(p ->> 'whatsapp'), '') <> '' then
        v_wa := public.bd_mobile(p ->> 'whatsapp');
        if v_wa is null then
            raise exception 'The WhatsApp number looks wrong.' using errcode = '22023';
        end if;
        if v_wa = v_phone then
            v_wa := null;
        end if;
    end if;
    if v_course is null and v_old is null then
        raise exception 'Please choose the course, or type the old course name.' using errcode = '22023';
    end if;
    if coalesce(btrim(p ->> 'passing_year'), '') <> '' then
        if (p ->> 'passing_year') !~ '^\s*[0-9]{4}\s*$' or (p ->> 'passing_year')::int not between 1950 and 2100 then
            raise exception 'Passing year: 4 digits, like 2024.' using errcode = '22023';
        end if;
        v_year := (p ->> 'passing_year')::int;
    end if;
    if v_phone is not null then
        select * into other from public.referrers
        where institution_id = inst and deleted_at is null and phone = v_phone and id is distinct from p_id;
        if other.id is not null then
            raise exception '% already has this number.', other.name using errcode = '23505', hint = other.id::text;
        end if;
    end if;
    if p_id is null then
        insert into public.referrers (institution_id, name, phone, whatsapp, email, course_id, course_name_old, session, passing_year,
            student_ref, notes, lead_id, created_by)
        values (inst, v_name, v_phone, v_wa, nullif(lower(btrim(coalesce(p ->> 'email', ''))), ''), v_course, v_old,
            nullif(btrim(coalesce(p ->> 'session', '')), ''), v_year, nullif(btrim(coalesce(p ->> 'student_ref', '')), ''),
            nullif(btrim(coalesce(p ->> 'notes', '')), ''), nullif(p ->> 'lead_id', '')::uuid, auth.uid())
        returning id into v_id;
        perform private.referrer_log(v_id, 'created');
        return v_id;
    end if;
    select to_jsonb(r) into before from public.referrers r where id = p_id and institution_id = inst and deleted_at is null for update;
    if before is null then
        raise exception 'This referrer no longer exists.' using errcode = 'P0002';
    end if;
    update public.referrers set name = v_name, phone = v_phone, whatsapp = v_wa,
        email = nullif(lower(btrim(coalesce(p ->> 'email', ''))), ''), course_id = v_course, course_name_old = v_old,
        session = nullif(btrim(coalesce(p ->> 'session', '')), ''), passing_year = v_year,
        student_ref = nullif(btrim(coalesce(p ->> 'student_ref', '')), ''), notes = nullif(btrim(coalesce(p ->> 'notes', '')), '')
    where id = p_id;
    perform private.referrer_log(p_id, 'edited', null, jsonb_build_object('fields', (
        select coalesce(jsonb_agg(k), '[]') from jsonb_each(before) b(k, v)
        join lateral (select to_jsonb(r) as a from public.referrers r where r.id = p_id) n on true
        where k in ('name', 'phone', 'whatsapp', 'email', 'course_id', 'course_name_old', 'session', 'passing_year', 'student_ref', 'notes')
          and n.a -> k is distinct from v)));
    return p_id;
end
$$;

-- Delete (soft) or bring back. Leads they referred keep their history and their referrer link.
create or replace function public.referrer_delete(p_ids uuid[], p_restore boolean default false)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    n integer;
    r record;
begin
    if not public.can_write() or not private.referrals_can('manage') then
        raise exception 'Only people who manage referrals can delete referrers.' using errcode = '42501';
    end if;
    if cardinality(p_ids) > 5000 then
        raise exception 'At most 5,000 at a time.' using errcode = '22023';
    end if;
    n := 0;
    for r in select id, phone from public.referrers where institution_id = inst and id = any (p_ids)
             and (deleted_at is null) = not p_restore loop
        if p_restore and r.phone is not null and exists (select 1 from public.referrers where institution_id = inst
                and deleted_at is null and phone = r.phone) then
            continue;
        end if;
        update public.referrers set deleted_at = case when p_restore then null else now() end,
            deleted_by = case when p_restore then null else auth.uid() end
        where id = r.id;
        perform private.referrer_log(r.id, case when p_restore then 'restored' else 'deleted' end);
        n := n + 1;
    end loop;
    return n;
end
$$;

create or replace function public.referrer_note(p_id uuid, p_body text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    v text := btrim(coalesce(p_body, ''));
begin
    if not public.can_write() or not private.referrals_can('view') then
        raise exception 'You don''t have access to Referrals.' using errcode = '42501';
    end if;
    if length(v) = 0 or length(v) > 2000 then
        raise exception 'Write a note of up to 2,000 letters.' using errcode = '22023';
    end if;
    if not exists (select 1 from public.referrers where id = p_id and institution_id = public.current_institution_id()) then
        raise exception 'This referrer no longer exists.' using errcode = 'P0002';
    end if;
    perform private.referrer_log(p_id, 'note', v);
end
$$;

-- Small search for pickers (lead page "Referred by", inbox): name, phone or code.
create or replace function public.referrers_find(p_q text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when private.referrals_can('view') then coalesce((
        select jsonb_agg(jsonb_build_object('id', r.id, 'name', r.name, 'phone', r.phone,
            'course', coalesce(co.name, r.course_name_old), 'passing_year', r.passing_year) order by lower(r.name))
        from (select * from public.referrers r
              where r.institution_id = public.current_institution_id() and r.deleted_at is null
                and (lower(r.name) like '%' || lower(btrim(p_q)) || '%' or upper(r.ref_code) = upper(btrim(p_q))
                     or (length(regexp_replace(p_q, '\D', '', 'g')) >= 3
                         and r.phone like '%' || regexp_replace(p_q, '\D', '', 'g') || '%'))
              order by lower(r.name) limit 20) r
        left join public.courses co on co.id = r.course_id), '[]') else '[]' end
$$;

-- ---------------------------------------------------------------------------
-- The referral inbox (§6.2 13.8)
-- ---------------------------------------------------------------------------

-- Staff add a referral: {name, phone, course_id, area, note}. Returns {id, lead: hint or null}.
create or replace function public.referral_add(p_referrer_id uuid, p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    r public.referrers;
    v_phone text := public.bd_mobile(p ->> 'phone');
    v_name text := btrim(coalesce(p ->> 'name', ''));
    v_course uuid := nullif(p ->> 'course_id', '')::uuid;
    v_id uuid;
    hint jsonb;
    u uuid;
begin
    if not public.can_write() or not private.referrals_can('view') then
        raise exception 'You don''t have access to Referrals.' using errcode = '42501';
    end if;
    select * into r from public.referrers where id = p_referrer_id and institution_id = inst and deleted_at is null;
    if r.id is null then
        raise exception 'This referrer no longer exists.' using errcode = 'P0002';
    end if;
    if length(v_name) = 0 or length(v_name) > 80 then
        raise exception 'Please type the name (up to 80 letters).' using errcode = '22023';
    end if;
    if v_phone is null then
        raise exception 'Enter a valid Bangladesh mobile number (01XXXXXXXXX).' using errcode = '22023';
    end if;
    if length(coalesce(p ->> 'area', '')) > 80 or length(coalesce(p ->> 'note', '')) > 500 then
        raise exception 'Area: up to 80 letters; note: up to 500.' using errcode = '22023';
    end if;
    if v_course is not null and not exists (select 1 from public.courses where id = v_course and institution_id = inst) then
        raise exception 'Unknown course.' using errcode = '22023';
    end if;
    if exists (select 1 from public.referrals where institution_id = inst and phone = v_phone and status = 'new') then
        raise exception 'This number is already waiting in the referral inbox.' using errcode = '23505';
    end if;
    hint := private.referral_lead_hint(inst, v_phone);
    insert into public.referrals (institution_id, referrer_id, name, phone, course_id, area, note, channel, created_by)
    values (inst, r.id, v_name, v_phone, v_course, nullif(btrim(coalesce(p ->> 'area', '')), ''),
        nullif(btrim(coalesce(p ->> 'note', '')), ''), 'staff', auth.uid())
    returning id into v_id;
    perform private.referrer_log(r.id, 'referral', v_name, jsonb_build_object('referral_id', v_id, 'channel', 'staff'));
    for u in select private.referral_managers(inst) loop
        continue when u = auth.uid();
        perform private.notify_i18n(inst, u, 'referral', jsonb_build_object(
            'en', jsonb_build_object('title', '🎓 New referral from ' || r.name, 'body', v_name),
            'bn', jsonb_build_object('title', '🎓 ' || r.name || ' নতুন রেফারেল দিয়েছেন', 'body', v_name)),
            jsonb_build_object('route', '/referrals'), 'referral:' || v_id);
    end loop;
    return jsonb_build_object('id', v_id, 'lead', hint);
end
$$;

-- p_tab: new | handled; 50 a page, newest first, with both counts.
create or replace function public.referral_inbox(p_tab text default 'new', p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not private.referrals_can('view') then
        raise exception 'You don''t have access to Referrals.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'can_manage', private.referrals_can('manage'),
        'new', (select count(*) from public.referrals where institution_id = inst and status = 'new'),
        'handled', (select count(*) from public.referrals where institution_id = inst and status <> 'new'),
        'rows', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'phone', x.phone,
                'course_id', x.course_id, 'course', co.name, 'course_bn', co.name_bn, 'area', x.area, 'note', x.note,
                'channel', x.channel, 'status', x.status, 'reject_reason', x.reject_reason, 'created_at', x.created_at,
                'referrer_id', x.referrer_id, 'referrer', r.name, 'by', pb.full_name, 'handled_by', ph.full_name,
                'handled_at', x.handled_at, 'lead_id', x.lead_id,
                'link_courses', (select coalesce(jsonb_agg(c2.name), '[]') from public.courses c2 where c2.id = any (x.link_courses)),
                'existing', case when x.status = 'new' then private.referral_lead_hint(inst, x.phone) end)
                order by x.created_at desc), '[]')
            from (select * from public.referrals where institution_id = inst
                  and (case when p_tab = 'handled' then status <> 'new' else status = 'new' end)
                  order by coalesce(handled_at, created_at) desc limit 50 offset greatest(p_offset, 0)) x
            join public.referrers r on r.id = x.referrer_id
            left join public.courses co on co.id = x.course_id
            left join public.profiles pb on pb.id = x.created_by
            left join public.profiles ph on ph.id = x.handled_by));
end
$$;

-- The same row handled twice (two managers): the second hears who was first.
create or replace function private.referral_take(p_id uuid)
returns public.referrals
language plpgsql
security definer
set search_path = ''
as $$
declare
    x public.referrals;
begin
    if not public.can_write() or not private.referrals_can('manage') then
        raise exception 'Only people who manage referrals can do this.' using errcode = '42501';
    end if;
    select * into x from public.referrals where id = p_id and institution_id = public.current_institution_id() for update;
    if x.id is null then
        raise exception 'This referral no longer exists.' using errcode = 'P0002';
    end if;
    if x.status <> 'new' then
        raise exception 'Already % by %.', case x.status when 'imported' then 'imported' when 'credited' then 'credited'
            else 'rejected' end, coalesce((select full_name from public.profiles where id = x.handled_by), 'someone')
            using errcode = '55000';
    end if;
    return x;
end
$$;

-- Import as a lead (source Referral, the referrer linked). Assign to a person or leave it to the rules.
create or replace function public.referral_import(p_id uuid, p_course_ids uuid[], p_assign_to uuid default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    x public.referrals;
    hint jsonb;
    v_lead uuid;
    row jsonb;
    rname text;
begin
    x := private.referral_take(p_id);
    if coalesce(cardinality(p_course_ids), 0) = 0 then
        raise exception 'Choose at least one course.' using errcode = '22023';
    end if;
    hint := private.referral_lead_hint(inst, x.phone);
    if hint is not null then
        raise exception 'This number is already a lead. Give credit instead.' using errcode = '23505';
    end if;
    row := jsonb_strip_nulls(jsonb_build_object('name', x.name, 'phone', x.phone, 'area', x.area, 'notes', x.note,
        'source_id', (select id from public.lead_sources where institution_id = inst and key = 'referral')));
    if p_assign_to is not null then
        row := row || jsonb_build_object('assigned_to', p_assign_to, 'assignment_method', 'manual');
    end if;
    v_lead := public.create_lead(row, p_course_ids, '{}', null);
    perform set_config('app.lead_system_write', 'on', true);
    update public.leads set referred_by_referrer_id = x.referrer_id where id = v_lead;
    perform set_config('app.lead_system_write', 'off', true);
    update public.referrals set status = 'imported', lead_id = v_lead, handled_by = auth.uid(), handled_at = now() where id = x.id;
    select name into rname from public.referrers where id = x.referrer_id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, v_lead, auth.uid(), 'referral', jsonb_build_object('referrer_id', x.referrer_id, 'referrer', rname,
        'referral_id', x.id, 'channel', x.channel));
    perform private.referrer_log(x.referrer_id, 'referral_imported', x.name, jsonb_build_object('referral_id', x.id, 'lead_id', v_lead));
    -- the person who got it hears (§6.2 13.8)
    if (select assigned_to from public.leads where id = v_lead) is distinct from auth.uid()
       and (select assigned_to from public.leads where id = v_lead) is not null then
        perform private.notify_i18n(inst, (select assigned_to from public.leads where id = v_lead), 'referral', jsonb_build_object(
            'en', jsonb_build_object('title', '🎓 Referral lead for you', 'body', x.name || ' · referred by ' || rname),
            'bn', jsonb_build_object('title', '🎓 আপনার জন্য রেফারেল লিড', 'body', x.name || ' · রেফার করেছেন ' || rname)),
            jsonb_build_object('lead_id', v_lead), 'referral_lead:' || v_lead);
    end if;
    return v_lead;
end
$$;

-- Set (or clear) the referrer of a lead; one per lead. A confirmed admission earns the reward then (trigger).
create or replace function private.lead_set_referrer(p_lead uuid, p_referrer uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    was text := coalesce(current_setting('app.lead_system_write', true), 'off');
begin
    perform set_config('app.lead_system_write', 'on', true);
    update public.leads set referred_by_referrer_id = p_referrer where id = p_lead;
    perform set_config('app.lead_system_write', was, true);
end
$$;

-- Give credit to the lead that already has this number. {confirm, current} when someone else has the credit.
create or replace function public.referral_credit(p_id uuid, p_replace boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    x public.referrals;
    l public.leads;
    rname text;
begin
    x := private.referral_take(p_id);
    select * into l from public.leads
    where institution_id = inst and deleted_at is null and merged_into is null
      and (phone = x.phone or alt_phone = x.phone or x.phone = any (extra_phones))
    order by created_at limit 1;
    if l.id is null then
        raise exception 'No lead has this number. Import it instead.' using errcode = 'P0002';
    end if;
    if l.referred_by_referrer_id is not null and l.referred_by_referrer_id <> x.referrer_id and not p_replace then
        return jsonb_build_object('confirm', true, 'current', (select name from public.referrers where id = l.referred_by_referrer_id));
    end if;
    perform private.lead_set_referrer(l.id, x.referrer_id);
    update public.referrals set status = 'credited', lead_id = l.id, handled_by = auth.uid(), handled_at = now() where id = x.id;
    select name into rname from public.referrers where id = x.referrer_id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'referral', jsonb_build_object('referrer_id', x.referrer_id, 'referrer', rname,
        'referral_id', x.id, 'credit', true));
    perform private.referrer_log(x.referrer_id, 'referral_credited', x.name, jsonb_build_object('referral_id', x.id, 'lead_id', l.id));
    return jsonb_build_object('ok', true, 'lead_id', l.id);
end
$$;

-- Reject (Wrong number / Not interested / other), and Undo within 2 minutes by the same person.
create or replace function public.referral_reject(p_id uuid, p_reason text, p_undo boolean default false)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    x public.referrals;
begin
    if p_undo then
        update public.referrals set status = 'new', reject_reason = null, handled_by = null, handled_at = null
        where id = p_id and institution_id = public.current_institution_id() and status = 'rejected'
          and handled_by = auth.uid() and handled_at > now() - interval '2 minutes'
          and not exists (select 1 from public.referrals y where y.institution_id = referrals.institution_id
                          and y.phone = referrals.phone and y.status = 'new');
        if not found then
            raise exception 'It can no longer be undone.' using errcode = '55000';
        end if;
        return;
    end if;
    x := private.referral_take(p_id);
    update public.referrals set status = 'rejected', reject_reason = left(nullif(btrim(coalesce(p_reason, '')), ''), 120),
        handled_by = auth.uid(), handled_at = now()
    where id = x.id;
    perform private.referrer_log(x.referrer_id, 'referral_rejected', x.name, jsonb_build_object('referral_id', x.id, 'reason', p_reason));
end
$$;

-- The lead page: who referred this lead, and the picker (§6.2 13.8 "Alumni referral: <name>").
create or replace function public.lead_referrer(p_lead uuid)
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
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
       or not private.module_enabled(inst, 'referrals') then
        return null;
    end if;
    return jsonb_build_object(
        'referrer', (select jsonb_build_object('id', r.id, 'name', r.name) from public.referrers r where r.id = l.referred_by_referrer_id),
        'can_view', private.referrals_can('view'),
        'can_set', private.referrals_can('manage') and public.can_edit_lead(inst, l.assigned_to));
end
$$;

create or replace function public.set_lead_referrer(p_lead uuid, p_referrer uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    rname text;
begin
    select * into l from public.leads where id = p_lead and institution_id = inst for update;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'This lead no longer exists.' using errcode = 'P0002';
    end if;
    if not public.can_write() or not private.referrals_can('manage') or not public.can_edit_lead(inst, l.assigned_to) then
        raise exception 'Only people who manage referrals can change who referred a lead.' using errcode = '42501';
    end if;
    if p_referrer is not null and not exists (select 1 from public.referrers where id = p_referrer and institution_id = inst
            and deleted_at is null) then
        raise exception 'Unknown referrer.' using errcode = '22023';
    end if;
    if l.referred_by_referrer_id is not distinct from p_referrer then
        return;
    end if;
    perform private.lead_set_referrer(l.id, p_referrer);
    select name into rname from public.referrers where id = p_referrer;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'referral', jsonb_build_object('referrer_id', p_referrer, 'referrer', rname,
        'before', l.referred_by_referrer_id, 'set', true));
    if p_referrer is not null then
        perform private.referrer_log(p_referrer, 'referral_credited', l.name, jsonb_build_object('lead_id', l.id));
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Rewards (§6.2 13.9): earned at Admission confirmed (D199)
-- ---------------------------------------------------------------------------

-- Confirmed = admitted, and every confirmation step done when the institution has steps (§3.6).
create or replace function private.referral_confirmed(l public.leads)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select l.admitted_at is not null and l.deleted_at is null and l.merged_into is null
        and (l.wf_confirmed_at is not null or jsonb_array_length(private.wf_steps(l.institution_id)) = 0)
$$;

-- Confirmed referred admissions of a referrer (the tier count).
create or replace function private.referrer_admitted(p_referrer uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select count(*)::int from public.leads l where l.referred_by_referrer_id = p_referrer and private.referral_confirmed(l)
$$;

-- Bonus at N admitted, once each; dropping below cancels an unpaid bonus.
create or replace function private.referrer_check_tiers(p_referrer uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    r public.referrers;
    cfg jsonb;
    n integer;
    t jsonb;
begin
    select * into r from public.referrers where id = p_referrer;
    if r.id is null then
        return;
    end if;
    cfg := private.setting(r.institution_id, 'referrals');
    n := private.referrer_admitted(r.id);
    update public.referral_rewards set status = 'cancelled', note = 'below the bonus count'
    where referrer_id = r.id and kind = 'bonus' and status = 'due' and tier_at > n;
    if not coalesce((cfg ->> 'rewards_on')::boolean, false) then
        return;
    end if;
    for t in select x from jsonb_array_elements(coalesce(cfg -> 'tiers', '[]')) x where (x ->> 'at')::int <= n loop
        if not exists (select 1 from public.referral_rewards where referrer_id = r.id and kind = 'bonus'
                       and tier_at = (t ->> 'at')::int and status <> 'cancelled') then
            insert into public.referral_rewards (institution_id, referrer_id, kind, tier_at, amount)
            values (r.institution_id, r.id, 'bonus', (t ->> 'at')::int, (t ->> 'amount')::int);
            insert into public.referrer_events (institution_id, referrer_id, kind, body, data)
            values (r.institution_id, r.id, 'reward', null, jsonb_build_object('bonus_at', (t ->> 'at')::int,
                'amount', (t ->> 'amount')::int));
        end if;
    end loop;
end
$$;

create or replace function private.referral_on_confirmed(p_lead uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads;
    r public.referrers;
    cfg jsonb;
    v_course uuid;
    v_amount integer;
    u uuid;
    rid uuid;
begin
    select * into l from public.leads where id = p_lead;
    select * into r from public.referrers where id = l.referred_by_referrer_id;
    if r.id is null then
        return;
    end if;
    cfg := private.setting(l.institution_id, 'referrals');
    v_course := coalesce(l.admitted_course_id, l.pipeline_course_id);
    insert into public.referrer_events (institution_id, referrer_id, kind, body, data)
    values (l.institution_id, r.id, 'admitted', l.name, jsonb_build_object('lead_id', l.id, 'course_id', v_course));
    if coalesce((cfg ->> 'rewards_on')::boolean, false)
       and not exists (select 1 from public.referral_rewards where institution_id = l.institution_id and lead_id = l.id
                       and kind = 'admission' and status <> 'cancelled') then
        v_amount := coalesce((cfg -> 'by_course' ->> v_course::text)::int, (cfg ->> 'amount')::int, 0);
        insert into public.referral_rewards (institution_id, referrer_id, lead_id, course_id, kind, amount)
        values (l.institution_id, r.id, l.id, v_course, 'admission', v_amount)
        returning id into rid;
        insert into public.referrer_events (institution_id, referrer_id, kind, body, data)
        values (l.institution_id, r.id, 'reward', l.name, jsonb_build_object('lead_id', l.id, 'amount', v_amount, 'reward_id', rid));
    end if;
    perform private.referrer_check_tiers(r.id);
    for u in select private.referral_managers(l.institution_id) loop
        perform private.notify_i18n(l.institution_id, u, 'referral', jsonb_build_object(
            'en', jsonb_build_object('title', '🎉 Admitted by referral', 'body', l.name || ' · referred by ' || r.name || '. Say thanks?'),
            'bn', jsonb_build_object('title', '🎉 রেফারেলে ভর্তি', 'body', l.name || ' · রেফার করেছেন ' || r.name || '। ধন্যবাদ জানাবেন?')),
            jsonb_build_object('route', '/referrer', 'referrer_id', r.id, 'thank', l.id), 'referral_admitted:' || l.id);
    end loop;
end
$$;

-- Admission cancelled (or the referrer changed): due rewards are cancelled; a paid one is flagged for managers.
create or replace function private.referral_on_unconfirmed(p_lead uuid, p_referrer uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.referral_rewards set status = 'cancelled', note = 'admission cancelled'
    where lead_id = p_lead and kind = 'admission' and status = 'due';
    update public.referral_rewards set flagged = 'admission_cancelled'
    where lead_id = p_lead and kind = 'admission' and status = 'paid';
    if p_referrer is not null then
        perform private.referrer_check_tiers(p_referrer);
    end if;
end
$$;

create or replace function private.leads_referral_reward()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    was boolean := old.referred_by_referrer_id is not null and private.referral_confirmed(old);
    now_ok boolean := new.referred_by_referrer_id is not null and private.referral_confirmed(new);
begin
    if was and (not now_ok or new.referred_by_referrer_id is distinct from old.referred_by_referrer_id) then
        perform private.referral_on_unconfirmed(new.id, old.referred_by_referrer_id);
    end if;
    if now_ok and (not was or new.referred_by_referrer_id is distinct from old.referred_by_referrer_id) then
        perform private.referral_on_confirmed(new.id);
    end if;
    return null;
end
$$;
create trigger leads_9_referral_reward after update of admitted_at, wf_confirmed_at, referred_by_referrer_id, deleted_at
    on public.leads for each row execute function private.leads_referral_reward();

-- Mark paid (method, note) or back to due (§6.2 13.3).
create or replace function public.referral_reward_set(p_id uuid, p_status text, p_method text default null, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    w public.referral_rewards;
begin
    if not public.can_write() or not private.referrals_can('rewards') then
        raise exception 'Only people who handle referral rewards can do this.' using errcode = '42501';
    end if;
    select * into w from public.referral_rewards where id = p_id and institution_id = public.current_institution_id() for update;
    if w.id is null then
        raise exception 'This reward no longer exists.' using errcode = 'P0002';
    end if;
    if p_status = 'paid' then
        if w.status <> 'due' then
            raise exception 'Only a due reward can be marked paid.' using errcode = '55000';
        end if;
        if p_method is null or p_method not in ('cash', 'bkash', 'nagad', 'bank', 'fee_credit', 'other') then
            raise exception 'Choose how it was given.' using errcode = '22023';
        end if;
        update public.referral_rewards set status = 'paid', paid_at = now(), paid_by = auth.uid(), method = p_method,
            note = left(nullif(btrim(coalesce(p_note, '')), ''), 300)
        where id = w.id;
    elsif p_status = 'due' then
        if w.status <> 'paid' then
            raise exception 'Only a paid reward can go back to due.' using errcode = '55000';
        end if;
        update public.referral_rewards set status = 'due', paid_at = null, paid_by = null, method = null, flagged = null where id = w.id;
    elsif p_status = 'cancelled' then
        if w.status <> 'due' then
            raise exception 'Only a due reward can be cancelled.' using errcode = '55000';
        end if;
        update public.referral_rewards set status = 'cancelled', note = left(nullif(btrim(coalesce(p_note, '')), ''), 300) where id = w.id;
    else
        raise exception 'Unknown status.' using errcode = '22023';
    end if;
    perform private.referrer_log(w.referrer_id, 'reward', null, jsonb_build_object('reward_id', w.id, 'status', p_status,
        'method', p_method));
end
$$;

-- 🙏 Say thanks: the filled message (the app opens WhatsApp with it) and the mark (§6.2 13.3).
create or replace function public.referrer_thanks(p_referrer uuid, p_lead uuid, p_mark boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    r public.referrers;
    l public.leads;
    cfg jsonb := private.setting(inst, 'referrals');
    lang text := coalesce((select ui_language from public.profiles where id = auth.uid()), 'bn');
    msg text;
    course text;
begin
    if not private.referrals_can('view') then
        raise exception 'You don''t have access to Referrals.' using errcode = '42501';
    end if;
    select * into r from public.referrers where id = p_referrer and institution_id = inst;
    select * into l from public.leads where id = p_lead and institution_id = inst and referred_by_referrer_id = r.id;
    if r.id is null or l.id is null then
        raise exception 'This referral no longer exists.' using errcode = 'P0002';
    end if;
    if p_mark then
        if not public.can_write() then
            raise exception 'Your account is not active.' using errcode = '42501';
        end if;
        perform private.referrer_log(r.id, 'thanked', l.name, jsonb_build_object('lead_id', l.id));
        return jsonb_build_object('ok', true);
    end if;
    select case when lang = 'en' then name else coalesce(name_bn, name) end into course
    from public.courses where id = coalesce(l.admitted_course_id, l.pipeline_course_id);
    msg := coalesce(nullif(cfg ->> case when lang = 'en' then 'thanks_en' else 'thanks_bn' end, ''),
        (select d.default_value ->> case when lang = 'en' then 'thanks_en' else 'thanks_bn' end
         from public.setting_definitions d where d.key = 'referrals'), '');
    msg := replace(replace(replace(replace(msg, '{first_name}', split_part(r.name, ' ', 1)), '{name}', r.name),
        '{student}', l.name), '{course}', coalesce(course, ''));
    return jsonb_build_object('message', msg, 'phone', coalesce(r.whatsapp, r.phone));
end
$$;

-- ---------------------------------------------------------------------------
-- Top referrers (§6.2 13.12): ranked by admitted, then referrals
-- ---------------------------------------------------------------------------

create or replace function public.referrers_top(p_from date default null, p_to date default null, p_limit integer default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := private.inst_tz(inst);
    t0 timestamptz := case when p_from is null then '-infinity'::timestamptz else p_from::timestamp at time zone tz end;
    t1 timestamptz := case when p_to is null then 'infinity'::timestamptz else (p_to + 1)::timestamp at time zone tz end;
begin
    if not private.referrals_can('view') then
        raise exception 'You don''t have access to Referrals.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(x order by (x ->> 'admitted')::int desc, (x ->> 'referrals')::int desc, x ->> 'name'), '[]')
        from (select jsonb_build_object('id', r.id, 'name', r.name, 'course', coalesce(co.name, r.course_name_old),
                'passing_year', r.passing_year,
                'referrals', (select count(*) from public.referrals f where f.referrer_id = r.id and f.created_at >= t0 and f.created_at < t1),
                'leads', (select count(*) from public.leads l where l.referred_by_referrer_id = r.id and l.deleted_at is null
                          and l.merged_into is null and l.created_at >= t0 and l.created_at < t1),
                'admitted', (select count(*) from public.leads l where l.referred_by_referrer_id = r.id and l.deleted_at is null
                             and l.merged_into is null and l.admitted_at >= t0 and l.admitted_at < t1)) as x
              from public.referrers r left join public.courses co on co.id = r.course_id
              where r.institution_id = inst and r.deleted_at is null) y
        where (x ->> 'referrals')::int + (x ->> 'leads')::int + (x ->> 'admitted')::int > 0
        limit least(greatest(p_limit, 1), 200));
end
$$;

-- ---------------------------------------------------------------------------
-- Import (§6.2 13.6, reduced): from admitted applicants of a year, and from rows of a file
-- ---------------------------------------------------------------------------

-- Admitted (not cancelled) applicants of a year who are not referrers yet (by lead or phone) become referrers.
create or replace function public.referrers_from_admitted(p_year_id uuid, p_course_id uuid default null, p_preview boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    n integer;
    l record;
    v_id uuid;
begin
    if not private.referrals_can('manage') then
        raise exception 'Only people who manage referrals can import.' using errcode = '42501';
    end if;
    select count(*) into n from public.leads x
    where x.institution_id = inst and x.academic_year_id = p_year_id and x.admitted_at is not null and x.deleted_at is null
      and x.merged_into is null and (p_course_id is null or x.admitted_course_id = p_course_id)
      and not exists (select 1 from public.referrers r where r.institution_id = inst and r.deleted_at is null
                      and (r.lead_id = x.id or r.phone = x.phone));
    if p_preview then
        return jsonb_build_object('count', n);
    end if;
    if not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    n := 0;
    for l in select x.* from public.leads x
             where x.institution_id = inst and x.academic_year_id = p_year_id and x.admitted_at is not null and x.deleted_at is null
               and x.merged_into is null and (p_course_id is null or x.admitted_course_id = p_course_id)
               and not exists (select 1 from public.referrers r where r.institution_id = inst and r.deleted_at is null
                               and (r.lead_id = x.id or r.phone = x.phone))
             order by x.name limit 5000 loop
        v_id := null;
        insert into public.referrers (institution_id, name, phone, course_id, session, student_ref, lead_id, created_by)
        values (inst, left(l.name, 80), l.phone, l.admitted_course_id, (select name from public.academic_years where id = p_year_id),
            l.student_ref, l.id, auth.uid())
        on conflict do nothing
        returning id into v_id;
        if v_id is not null then
            perform private.referrer_log(v_id, 'created', null, jsonb_build_object('from_lead', l.id));
            n := n + 1;
        end if;
    end loop;
    return jsonb_build_object('added', n);
end
$$;

-- rows: [{name, phone, whatsapp, passing_year, session, student_ref, course_name}] (≤ 5,000), one course for all
-- (or the row's course name when it matches). update = fill in the ones already there (same phone).
create or replace function public.referrers_import(p_rows jsonb, p_course_id uuid default null, p_update boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    x jsonb;
    i integer := 0;
    added integer := 0;
    updated integer := 0;
    there integer := 0;
    errs jsonb := '[]';
    v_phone text;
    v_wa text;
    v_year integer;
    v_course uuid;
    v_old text;
    ex uuid;
    v_id uuid;
begin
    if not public.can_write() or not private.referrals_can('manage') then
        raise exception 'Only people who manage referrals can import.' using errcode = '42501';
    end if;
    if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 5000 then
        raise exception 'At most 5,000 rows.' using errcode = '22023';
    end if;
    if p_course_id is not null and not exists (select 1 from public.courses where id = p_course_id and institution_id = inst) then
        raise exception 'Unknown course.' using errcode = '22023';
    end if;
    for x in select v from jsonb_array_elements(p_rows) v loop
        i := i + 1;
        v_phone := public.bd_mobile(x ->> 'phone');
        v_wa := public.bd_mobile(x ->> 'whatsapp');
        v_year := case when coalesce(x ->> 'passing_year', '') ~ '^\s*(19[5-9][0-9]|20[0-9][0-9]|2100)\s*$'
                       then (x ->> 'passing_year')::int end;
        v_old := nullif(btrim(coalesce(x ->> 'course_name', '')), '');
        v_course := coalesce(p_course_id, (select id from public.courses where institution_id = inst
                                           and (lower(name) = lower(v_old) or lower(name_bn) = lower(v_old)) limit 1));
        if v_course is not null then
            v_old := null;
        end if;
        if length(btrim(coalesce(x ->> 'name', ''))) = 0 or (coalesce(btrim(x ->> 'phone'), '') <> '' and v_phone is null)
           or (v_course is null and v_old is null) then
            if jsonb_array_length(errs) < 50 then
                errs := errs || jsonb_build_object('row', i, 'error', case
                    when length(btrim(coalesce(x ->> 'name', ''))) = 0 then 'name'
                    when v_course is null and v_old is null then 'course' else 'phone' end);
            end if;
            continue;
        end if;
        ex := (select id from public.referrers where institution_id = inst and deleted_at is null and phone = v_phone);
        if ex is not null then
            if p_update then
                update public.referrers set whatsapp = coalesce(whatsapp, nullif(v_wa, v_phone)),
                    passing_year = coalesce(passing_year, v_year), session = coalesce(session, left(nullif(btrim(x ->> 'session'), ''), 20)),
                    student_ref = coalesce(student_ref, left(nullif(btrim(x ->> 'student_ref'), ''), 40))
                where id = ex;
                updated := updated + 1;
            else
                there := there + 1;
            end if;
            continue;
        end if;
        insert into public.referrers (institution_id, name, phone, whatsapp, course_id, course_name_old, session, passing_year,
            student_ref, created_by)
        values (inst, left(btrim(x ->> 'name'), 80), v_phone, nullif(v_wa, v_phone), v_course, left(v_old, 80),
            left(nullif(btrim(x ->> 'session'), ''), 20), v_year, left(nullif(btrim(x ->> 'student_ref'), ''), 40), auth.uid())
        returning id into v_id;
        perform private.referrer_log(v_id, 'created', null, jsonb_build_object('import', true));
        added := added + 1;
    end loop;
    return jsonb_build_object('added', added, 'updated', updated, 'there', there,
        'failed', i - added - updated - there, 'errors', errs);
end
$$;

-- ---------------------------------------------------------------------------
-- Duplicates (§6.2 13.7, reduced): one's phone is another's WhatsApp. Merge moves everything to the kept one.
-- ---------------------------------------------------------------------------

create or replace function public.referrer_duplicates()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when private.referrals_can('manage') then coalesce(jsonb_agg(jsonb_build_object(
            'a', jsonb_build_object('id', a.id, 'name', a.name, 'phone', a.phone, 'referrals',
                (select count(*) from public.referrals where referrer_id = a.id), 'created_at', a.created_at),
            'b', jsonb_build_object('id', b.id, 'name', b.name, 'phone', b.phone, 'referrals',
                (select count(*) from public.referrals where referrer_id = b.id), 'created_at', b.created_at))), '[]') else '[]' end
    from public.referrers a join public.referrers b
      on b.institution_id = a.institution_id and b.id <> a.id and b.deleted_at is null and a.whatsapp is not null and b.phone = a.whatsapp
    where a.institution_id = public.current_institution_id() and a.deleted_at is null
$$;

create or replace function public.referrer_merge(p_keep uuid, p_drop uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    k public.referrers;
    d public.referrers;
begin
    if not public.can_write() or not private.referrals_can('manage') then
        raise exception 'Only people who manage referrals can merge.' using errcode = '42501';
    end if;
    select * into k from public.referrers where id = p_keep and institution_id = inst and deleted_at is null for update;
    select * into d from public.referrers where id = p_drop and institution_id = inst and deleted_at is null for update;
    if k.id is null or d.id is null or k.id = d.id then
        raise exception 'Choose two different referrers.' using errcode = '22023';
    end if;
    update public.referrals set referrer_id = k.id where referrer_id = d.id;
    update public.referral_rewards set referrer_id = k.id where referrer_id = d.id;
    update public.referrer_events set referrer_id = k.id where referrer_id = d.id;
    perform set_config('app.lead_system_write', 'on', true);
    update public.leads set referred_by_referrer_id = k.id where referred_by_referrer_id = d.id;
    perform set_config('app.lead_system_write', 'off', true);
    update public.referrers set deleted_at = now(), deleted_by = auth.uid(), phone = null where id = d.id;
    update public.referrers set whatsapp = coalesce(nullif(k.whatsapp, d.phone), case when d.phone is distinct from k.phone then d.phone end),
        email = coalesce(k.email, d.email), passing_year = coalesce(k.passing_year, d.passing_year), session = coalesce(k.session, d.session),
        student_ref = coalesce(k.student_ref, d.student_ref), lead_id = coalesce(k.lead_id, d.lead_id),
        course_id = coalesce(k.course_id, d.course_id), course_name_old = case when coalesce(k.course_id, d.course_id) is null
            then coalesce(k.course_name_old, d.course_name_old) end
    where id = k.id;
    perform private.referrer_log(k.id, 'merged', d.name, jsonb_build_object('merged_id', d.id));
    -- duplicate bonuses after the move (both had one for the same tier): keep the paid or older
    update public.referral_rewards w set status = 'cancelled', note = 'merged'
    where w.referrer_id = k.id and w.kind = 'bonus' and w.status = 'due'
      and exists (select 1 from public.referral_rewards o where o.referrer_id = k.id and o.kind = 'bonus' and o.tier_at = w.tier_at
                  and o.status <> 'cancelled' and o.id <> w.id and (o.status = 'paid' or o.created_at < w.created_at));
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke all on function private.referrals_can(text), private.ref_code_new(), private.referrers_before_write(),
    private.referrer_log(uuid, text, text, jsonb), private.referral_managers(uuid), private.referral_lead_hint(uuid, text),
    private.referral_take(uuid), private.lead_set_referrer(uuid, uuid), private.referral_confirmed(public.leads),
    private.referrer_admitted(uuid), private.referrer_check_tiers(uuid), private.referral_on_confirmed(uuid),
    private.referral_on_unconfirmed(uuid, uuid), private.leads_referral_reward(), private.roles_referrals_default()
    from public, anon, authenticated;
grant execute on function private.referrals_can(text) to authenticated;
revoke all on function public.referrals_access(), public.referrers_list(jsonb), public.referrer_get(uuid),
    public.referrer_save(uuid, jsonb), public.referrer_delete(uuid[], boolean), public.referrer_note(uuid, text),
    public.referrers_find(text), public.referral_add(uuid, jsonb), public.referral_inbox(text, integer),
    public.referral_import(uuid, uuid[], uuid), public.referral_credit(uuid, boolean), public.referral_reject(uuid, text, boolean),
    public.lead_referrer(uuid), public.set_lead_referrer(uuid, uuid), public.referral_reward_set(uuid, text, text, text),
    public.referrer_thanks(uuid, uuid, boolean), public.referrers_top(date, date, integer),
    public.referrers_from_admitted(uuid, uuid, boolean), public.referrers_import(jsonb, uuid, boolean),
    public.referrer_duplicates(), public.referrer_merge(uuid, uuid) from public, anon;
grant execute on function public.referrals_access(), public.referrers_list(jsonb), public.referrer_get(uuid),
    public.referrer_save(uuid, jsonb), public.referrer_delete(uuid[], boolean), public.referrer_note(uuid, text),
    public.referrers_find(text), public.referral_add(uuid, jsonb), public.referral_inbox(text, integer),
    public.referral_import(uuid, uuid[], uuid), public.referral_credit(uuid, boolean), public.referral_reject(uuid, text, boolean),
    public.lead_referrer(uuid), public.set_lead_referrer(uuid, uuid), public.referral_reward_set(uuid, text, text, text),
    public.referrer_thanks(uuid, uuid, boolean), public.referrers_top(date, date, integer),
    public.referrers_from_admitted(uuid, uuid, boolean), public.referrers_import(jsonb, uuid, boolean),
    public.referrer_duplicates(), public.referrer_merge(uuid, uuid) to authenticated;
