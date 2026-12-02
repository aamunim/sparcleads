-- 1-G2: onboarding (spec §1.30, §0.13.8 additions): self-serve institution creation, the wizard's
-- saved steps, configuration packs (catalogue + apply, modules for now; stages, structure, years and
-- fees join when their tables arrive in Stages 2–3), the setup checklist, legal acceptances.
-- Decisions D36–D38.

-- ---------------------------------------------------------------------------
-- Institution profile (wizard step 1) and trial
-- ---------------------------------------------------------------------------

alter table public.institutions
    add column phone text check (phone is null or phone ~ '^(01[3-9][0-9]{8}|0[2-9][0-9]{6,9})$'),
    add column email text check (email is null or (length(email) <= 254 and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$')),
    add column address text check (address is null or length(address) <= 300),
    add column district text check (district is null or length(district) <= 40),
    add column website text check (website is null or (length(website) <= 200 and website ~ '^https?://')),
    add column receipt_name text check (receipt_name is null or length(receipt_name) between 1 and 120),
    add column trial_ends_at timestamptz,
    add column onboarding_finished_at timestamptz,
    add column created_by uuid references auth.users (id);

-- Platform switches for self-serve sign-up (D36)
insert into public.platform_config (key, value) values
    ('self_serve_signup', 'false'),
    ('trial_days', '14'),
    ('max_institutions_per_person', '3')
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- Legal acceptances (Terms and DPA ticked at sign-up)
-- ---------------------------------------------------------------------------

-- lint: platform-table legal_acceptances
create table public.legal_acceptances (
    id bigint generated always as identity primary key,
    user_id uuid not null references auth.users (id) on delete cascade,
    document text not null check (document in ('terms', 'dpa', 'privacy')),
    version text not null check (length(version) between 1 and 20),
    target_institution_id uuid references public.institutions (id) on delete set null,
    accepted_at timestamptz not null default now()
);
create index legal_acceptances_user_idx on public.legal_acceptances (user_id, accepted_at desc);
alter table public.legal_acceptances enable row level security;
-- lint: platform-policy legal_acceptances_own
create policy legal_acceptances_own on public.legal_acceptances for select to authenticated
    using (user_id = (select auth.uid()));
revoke all on public.legal_acceptances from anon, authenticated;
grant select on public.legal_acceptances to authenticated;

-- ---------------------------------------------------------------------------
-- Configuration packs (§0.13.8): the catalogue, and what each institution level applied
-- ---------------------------------------------------------------------------

-- lint: platform-table config_packs
create table public.config_packs (
    pack_id text not null check (pack_id in ('kg', 'school', 'college', 'polytechnic', 'university', 'coaching')),
    version text not null check (version ~ '^\d+\.\d+\.\d+$'),
    name_en text not null,
    name_bn text not null,
    json jsonb not null,
    checksum text not null,
    published_at timestamptz not null default now(),
    primary key (pack_id, version)
);
alter table public.config_packs enable row level security;
-- lint: platform-policy config_packs_select
create policy config_packs_select on public.config_packs for select to authenticated using (true);

-- Wave 1 packs (§0.13.9); config-packs/packs/*.json is the source; config_packs_check.py checks they match (D37).
insert into public.config_packs (pack_id, version, name_en, name_bn, json, checksum) values
    ('coaching', '0.1.0', 'Coaching / training', 'কোচিং / প্রশিক্ষণ',
     '{"pack_id": "coaching", "version": "0.1.0", "name_en": "Coaching / training", "name_bn": "কোচিং / প্রশিক্ষণ",
       "modules": ["lead_bank", "referrals", "credits", "scorecard"],
       "pipeline": [
         {"key": "new", "name_en": "New", "name_bn": "নতুন", "kind": "open"},
         {"key": "contacted", "name_en": "Contacted", "name_bn": "যোগাযোগ হয়েছে", "kind": "open"},
         {"key": "interested", "name_en": "Interested", "name_bn": "আগ্রহী", "kind": "open"},
         {"key": "demo_class", "name_en": "Demo class", "name_bn": "ডেমো ক্লাস", "kind": "open"},
         {"key": "admitted", "name_en": "Admitted", "name_bn": "ভর্তি", "kind": "won"},
         {"key": "not_now", "name_en": "Not now", "name_bn": "এখন না", "kind": "lost"}]}',
     'pending'),
    ('university', '0.1.0', 'Private university', 'বেসরকারি বিশ্ববিদ্যালয়',
     '{"pack_id": "university", "version": "0.1.0", "name_en": "Private university", "name_bn": "বেসরকারি বিশ্ববিদ্যালয়",
       "modules": ["lead_bank", "referrals", "merit_offers", "admission_tests", "events", "credits", "scorecard"],
       "pipeline": [
         {"key": "new", "name_en": "New", "name_bn": "নতুন", "kind": "open"},
         {"key": "contacted", "name_en": "Contacted", "name_bn": "যোগাযোগ হয়েছে", "kind": "open"},
         {"key": "counselling", "name_en": "Counselling", "name_bn": "কাউন্সেলিং", "kind": "open"},
         {"key": "applied", "name_en": "Applied", "name_bn": "আবেদন করেছে", "kind": "open"},
         {"key": "test_viva", "name_en": "Test / viva", "name_bn": "পরীক্ষা / ভাইভা", "kind": "open"},
         {"key": "offer", "name_en": "Offer made", "name_bn": "অফার দেওয়া হয়েছে", "kind": "open"},
         {"key": "admitted", "name_en": "Admitted", "name_bn": "ভর্তি", "kind": "won"},
         {"key": "not_now", "name_en": "Not now", "name_bn": "এখন না", "kind": "lost"}]}',
     'pending');
update public.config_packs set checksum = encode(extensions.digest(json::text, 'sha256'), 'hex');

-- One institution can hold several levels, each with its own type and pack (§0.13, §1.30 step 2).
create table public.institution_levels (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    key text not null check (key ~ '^[a-z][a-z0-9_]{1,39}$'),
    name text not null check (length(btrim(name)) between 1 and 60),
    institution_type text not null check (institution_type in ('kg', 'primary', 'high_school', 'college', 'polytechnic', 'university', 'coaching')),
    pack_id text,
    pack_version text,
    pack_applied_at timestamptz,
    sort integer not null default 0,
    created_at timestamptz not null default now(),
    unique (institution_id, key),
    foreign key (pack_id, pack_version) references public.config_packs (pack_id, version)
);
alter table public.institution_levels enable row level security;
create policy institution_levels_select on public.institution_levels for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));

-- ---------------------------------------------------------------------------
-- Wizard progress (§1.30.6)
-- ---------------------------------------------------------------------------

create table public.onboarding_progress (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    step_key text not null check (step_key in (
        'profile', 'types', 'structure', 'year', 'fees', 'stages', 'team', 'messaging', 'import', 'demo')),
    status text not null default 'pending' check (status in ('pending', 'done', 'skipped')),
    data jsonb not null default '{}' check (pg_column_size(data) <= 65536),
    updated_by uuid references auth.users (id),
    updated_at timestamptz not null default now(),
    primary key (institution_id, step_key)
);
alter table public.onboarding_progress enable row level security;
create policy onboarding_progress_select on public.onboarding_progress for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('onboarding.manage')));

revoke all on public.config_packs, public.institution_levels, public.onboarding_progress from anon, authenticated;
grant select on public.config_packs, public.institution_levels, public.onboarding_progress to authenticated;

-- onboarding.manage is the account owner's and Owners' (§1.30.6): Owners hold '*'; account owners
-- are always Owners. Nothing else to grant.

-- ---------------------------------------------------------------------------
-- Self-serve creation (§1.30 sign-up, D36)
-- ---------------------------------------------------------------------------

create or replace function private.platform_number(p_key text, p_default integer)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((select (value #>> '{}')::int from public.platform_config where key = p_key), p_default)
$$;

-- A verified account creates its institution in trial and becomes its Owner and account owner.
create or replace function public.create_institution(
    p_name text,
    p_slug text,
    p_phone text,
    p_accept_terms_version text,
    p_name_bn text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    uid uuid := auth.uid();
    u record;
    v_phone text;
    inst public.institutions;
begin
    if uid is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    if not coalesce((select (value #>> '{}')::boolean from public.platform_config where key = 'self_serve_signup'), false) then
        raise exception 'New institutions are created by the Admission Tracker team for now. Ask for an invite.' using errcode = '42501';
    end if;
    select email_confirmed_at, phone_confirmed_at into u from auth.users where id = uid;
    if u.email_confirmed_at is null and u.phone_confirmed_at is null then
        raise exception 'Confirm your email or phone first.' using errcode = '42501';
    end if;
    if nullif(btrim(p_accept_terms_version), '') is null then
        raise exception 'Accept the Terms and the data processing agreement to continue.' using errcode = '22023';
    end if;
    if (select count(*) from public.institutions where created_by = uid and status <> 'deleted')
       >= private.platform_number('max_institutions_per_person', 3) then
        raise exception 'You can create at most % institutions.', private.platform_number('max_institutions_per_person', 3)
            using errcode = '54000';
    end if;
    if length(btrim(coalesce(p_name, ''))) not between 2 and 120 then
        raise exception 'Write the institution''s name (2–120 characters).' using errcode = '22023';
    end if;
    if p_slug !~ '^[a-z0-9-]{3,40}$' then
        raise exception 'The web address uses 3–40 lowercase letters, digits and dashes.' using errcode = '22023';
    end if;
    if exists (select 1 from public.institutions where slug = p_slug) then
        raise exception 'This address is taken. Try another one.' using errcode = '23505';
    end if;
    v_phone := coalesce(public.bd_mobile(p_phone), nullif(regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g'), ''));
    if v_phone is null or v_phone !~ '^(01[3-9][0-9]{8}|0[2-9][0-9]{6,9})$' then
        raise exception 'Write a mobile or landline number, like 01XXXXXXXXX or 02XXXXXXX.' using errcode = '22023';
    end if;

    insert into public.institutions (name, name_bn, slug, status, phone, trial_ends_at, created_by)
    values (btrim(p_name), nullif(btrim(p_name_bn), ''), p_slug, 'trial', v_phone,
            now() + make_interval(days => private.platform_number('trial_days', 14)), uid)
    returning * into inst;

    perform set_config('app.bypass_membership_guard', 'on', true);
    insert into public.memberships (institution_id, user_id, role_key, status, joined_at)
    values (inst.id, uid, 'owner', 'active', now());
    perform set_config('app.bypass_membership_guard', 'off', true);

    insert into public.legal_acceptances (user_id, document, version, target_institution_id) values
        (uid, 'terms', btrim(p_accept_terms_version), inst.id),
        (uid, 'dpa', btrim(p_accept_terms_version), inst.id);
    insert into public.onboarding_progress (institution_id, step_key, status, data, updated_by)
    values (inst.id, 'profile', 'pending', jsonb_build_object('name_en', inst.name, 'phone', v_phone), uid);
    perform private.audit(inst.id, 'institution.create', 'institution', inst.id::text, null,
        jsonb_build_object('self_serve', true));
    return jsonb_build_object('institution_id', inst.id, 'slug', inst.slug, 'trial_ends_at', inst.trial_ends_at);
end
$$;

-- Live check of the web address (§1.30 step 1).
create or replace function public.slug_available(p_slug text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select p_slug ~ '^[a-z0-9-]{3,40}$' and not exists (select 1 from public.institutions where slug = p_slug)
$$;

-- ---------------------------------------------------------------------------
-- Wizard RPCs
-- ---------------------------------------------------------------------------

create or replace function public.onboarding_get()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when public.has_permission('onboarding.manage') then jsonb_build_object(
        'finished_at', (select onboarding_finished_at from public.institutions where id = public.current_institution_id()),
        'steps', coalesce((select jsonb_object_agg(step_key, jsonb_build_object('status', status, 'data', data, 'updated_at', updated_at))
                           from public.onboarding_progress where institution_id = public.current_institution_id()), '{}'),
        'levels', coalesce((select jsonb_agg(to_jsonb(l) order by l.sort) from public.institution_levels l
                            where l.institution_id = public.current_institution_id()), '[]'),
        'packs', (select jsonb_agg(jsonb_build_object('pack_id', pack_id, 'version', version, 'name_en', name_en,
                     'name_bn', name_bn, 'modules', json -> 'modules', 'stages', jsonb_array_length(json -> 'pipeline'))
                     order by pack_id) from public.config_packs)) end
$$;

-- Save one step; steps whose tables exist now are also applied (D38). Idempotent: last save wins.
create or replace function public.onboarding_save_step(p_step text, p_data jsonb, p_skip boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    d jsonb := coalesce(p_data, '{}');
    v_phone text;
    lvl jsonb;
    i integer := 0;
begin
    if not public.can_write() or not public.has_permission('onboarding.manage') then
        raise exception 'Only the owner can run the setup.' using errcode = '42501';
    end if;
    if p_step not in ('profile', 'types', 'structure', 'year', 'fees', 'stages', 'team', 'messaging', 'import', 'demo') then
        raise exception 'Unknown setup step.' using errcode = '22023';
    end if;
    if p_skip and p_step in ('profile', 'types') then
        raise exception 'This step cannot be skipped.' using errcode = '22023';
    end if;

    if p_step = 'profile' and not p_skip then
        if length(btrim(coalesce(d ->> 'name_en', ''))) not between 2 and 120 then
            raise exception 'Write the institution''s name (2–120 characters).' using errcode = '22023';
        end if;
        v_phone := coalesce(public.bd_mobile(d ->> 'phone'), nullif(regexp_replace(coalesce(d ->> 'phone', ''), '[^0-9]', '', 'g'), ''));
        if v_phone is null or v_phone !~ '^(01[3-9][0-9]{8}|0[2-9][0-9]{6,9})$' then
            raise exception 'Write a mobile or landline number, like 01XXXXXXXXX or 02XXXXXXX.' using errcode = '22023';
        end if;
        update public.institutions set
            name = btrim(d ->> 'name_en'),
            name_bn = nullif(btrim(d ->> 'name_bn'), ''),
            phone = v_phone,
            email = nullif(lower(btrim(d ->> 'email')), ''),
            address = nullif(btrim(d ->> 'address'), ''),
            district = nullif(btrim(d ->> 'district'), ''),
            website = nullif(btrim(d ->> 'website'), ''),
            receipt_name = coalesce(nullif(btrim(d ->> 'receipt_name'), ''), btrim(d ->> 'name_en'))
        where id = inst;
        -- short name and colour belong to the branding setting (§1.19)
        if d ? 'short_name' or d ? 'brand_color' then
            perform public.set_setting('branding',
                coalesce((select value from public.app_settings where institution_id = inst and key = 'branding'), '{}')
                || jsonb_strip_nulls(jsonb_build_object(
                    'short_name', nullif(btrim(d ->> 'short_name'), ''),
                    'accent_color', d ->> 'brand_color',
                    'hero_color', d ->> 'brand_color')),
                coalesce((select version from public.app_settings where institution_id = inst and key = 'branding'), 0));
        end if;
    elsif p_step = 'types' and not p_skip then
        if jsonb_typeof(d -> 'levels') <> 'array' or jsonb_array_length(d -> 'levels') = 0 then
            raise exception 'Choose at least one type.' using errcode = '22023';
        end if;
        for lvl in select * from jsonb_array_elements(d -> 'levels') loop
            i := i + 1;
            insert into public.institution_levels (institution_id, key, name, institution_type, sort)
            values (inst, coalesce(lvl ->> 'key', lvl ->> 'type'), coalesce(nullif(btrim(lvl ->> 'name'), ''), lvl ->> 'type'),
                    lvl ->> 'type', i)
            on conflict (institution_id, key) do update set name = excluded.name, institution_type = excluded.institution_type,
                sort = excluded.sort;
            if lvl ? 'pack_id' and lvl ->> 'pack_id' is not null then
                perform public.apply_pack(coalesce(lvl ->> 'key', lvl ->> 'type'), lvl ->> 'pack_id', false);
            end if;
        end loop;
    end if;

    insert into public.onboarding_progress (institution_id, step_key, status, data, updated_by, updated_at)
    values (inst, p_step, case when p_skip then 'skipped' else 'done' end, d, auth.uid(), now())
    on conflict (institution_id, step_key) do update set status = excluded.status, data = excluded.data,
        updated_by = excluded.updated_by, updated_at = now();
    perform private.config_version(inst, 'onboarding', p_step, null, jsonb_build_object('status',
        case when p_skip then 'skipped' else 'done' end, 'data', d));
    return public.onboarding_get();
end
$$;

-- Apply a pack to a level (§1.30.6): one transaction, idempotent by (institution, level, pack,
-- version). For now it switches on the pack's modules and records the pack; stages, structure,
-- fields and templates are created by the same call once their tables exist (D38).
create or replace function public.apply_pack(p_level_key text, p_pack_id text, p_preview boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    pack public.config_packs;
    lvl public.institution_levels;
    m text;
    added text[] := '{}';
begin
    if not public.can_write() or not public.has_permission('onboarding.manage') then
        raise exception 'Only the owner can apply a setup pack.' using errcode = '42501';
    end if;
    select * into pack from public.config_packs where pack_id = p_pack_id order by published_at desc limit 1;
    if pack.pack_id is null then
        raise exception 'This setup pack is not available yet.' using errcode = 'P0002';
    end if;
    select * into lvl from public.institution_levels where institution_id = inst and key = p_level_key;
    if lvl.id is null then
        raise exception 'Choose the type first.' using errcode = '22023';
    end if;
    for m in select jsonb_array_elements_text(pack.json -> 'modules') loop
        if exists (select 1 from public.modules where key = m) and not private.module_enabled(inst, m) then
            added := added || m;
        end if;
    end loop;
    if p_preview then
        return jsonb_build_object('pack_id', pack.pack_id, 'version', pack.version, 'modules_added', added,
            'stages', jsonb_array_length(pack.json -> 'pipeline'), 'already_applied',
            lvl.pack_id = pack.pack_id and lvl.pack_version = pack.version);
    end if;
    if lvl.pack_id = pack.pack_id and lvl.pack_version = pack.version then
        return jsonb_build_object('pack_id', pack.pack_id, 'version', pack.version, 'modules_added', '{}'::text[],
            'already_applied', true);
    end if;
    foreach m in array added loop
        insert into public.institution_modules (institution_id, module_key, enabled, changed_by)
        values (inst, m, true, auth.uid())
        on conflict (institution_id, module_key) do update set enabled = true, changed_by = auth.uid(), changed_at = now();
    end loop;
    update public.institution_levels set pack_id = pack.pack_id, pack_version = pack.version, pack_applied_at = now()
    where id = lvl.id;
    perform private.config_version(inst, 'pack', p_level_key, null,
        jsonb_build_object('pack_id', pack.pack_id, 'version', pack.version, 'modules_added', added));
    return jsonb_build_object('pack_id', pack.pack_id, 'version', pack.version, 'modules_added', added, 'already_applied', false);
exception when others then
    if sqlstate in ('42501', 'P0002', '22023') then
        raise;
    end if;
    raise exception 'Could not set up your stages. Nothing was changed. Try again.' using errcode = 'P0001';
end
$$;

create or replace function public.onboarding_finish()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not public.can_write() or not public.has_permission('onboarding.manage') then
        raise exception 'Only the owner can run the setup.' using errcode = '42501';
    end if;
    if not exists (select 1 from public.onboarding_progress
                   where institution_id = public.current_institution_id() and step_key = 'profile' and status = 'done')
       or not exists (select 1 from public.institution_levels where institution_id = public.current_institution_id()) then
        raise exception 'Finish the profile and the type first.' using errcode = '22023';
    end if;
    update public.institutions set onboarding_finished_at = coalesce(onboarding_finished_at, now())
    where id = public.current_institution_id();
end
$$;

-- "Get set up · X of N" (§1.30.5): ticks come from facts. Items whose features arrive later stay
-- unticked until then.
create or replace function public.onboarding_checklist()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    with inst as (select public.current_institution_id() as id),
    items as (
        select 'profile' as key, exists (select 1 from public.onboarding_progress p, inst
                                         where p.institution_id = inst.id and p.step_key = 'profile' and p.status = 'done') as done
        union all select 'structure', exists (select 1 from public.onboarding_progress p, inst
                                              where p.institution_id = inst.id and p.step_key = 'structure' and p.status = 'done')
        union all select 'year', exists (select 1 from public.onboarding_progress p, inst
                                         where p.institution_id = inst.id and p.step_key = 'year' and p.status = 'done')
        union all select 'fees', exists (select 1 from public.onboarding_progress p, inst
                                         where p.institution_id = inst.id and p.step_key = 'fees' and p.status in ('done', 'skipped'))
        union all select 'stages', exists (select 1 from public.institution_levels l, inst
                                           where l.institution_id = inst.id and l.pack_id is not null)
        union all select 'invite', exists (select 1 from public.invitations v, inst
                                           where v.institution_id = inst.id and v.status = 'accepted')
        union all select 'sms', false
        union all select 'first_leads', false
        union all select 'notifications', exists (select 1 from public.push_devices d, inst
                                                  where d.last_institution_id = inst.id and d.user_id = auth.uid() and d.permission = 'granted')
        union all select 'two_step', exists (select 1 from public.user_sessions s where s.user_id = auth.uid() and s.mfa_at is not null)
                                     or exists (select 1 from public.mfa_recovery_codes c where c.user_id = auth.uid())
        union all select 'sample_data', true
    )
    select case when public.is_active_member() then jsonb_build_object(
        'items', jsonb_agg(jsonb_build_object('key', key, 'done', done)),
        'done', count(*) filter (where done),
        'total', count(*)) end
    from items
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.create_institution(text, text, text, text, text), public.slug_available(text),
    public.onboarding_get(), public.onboarding_save_step(text, jsonb, boolean), public.apply_pack(text, text, boolean),
    public.onboarding_finish(), public.onboarding_checklist()
    from public, anon;
grant execute on function public.create_institution(text, text, text, text, text), public.slug_available(text),
    public.onboarding_get(), public.onboarding_save_step(text, jsonb, boolean), public.apply_pack(text, text, boolean),
    public.onboarding_finish(), public.onboarding_checklist()
    to authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
