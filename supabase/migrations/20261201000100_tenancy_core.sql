-- 1-B: tenancy core (spec §1.6, §1.8, §1.23, §1.27.5, §1.29.2, §0.3.3).
-- institutions, profiles, permissions, roles, branches, memberships, session context,
-- and the helpers every RLS policy uses: current_institution_id(), is_active_member(),
-- has_permission(), institution_writable().

-- ---------------------------------------------------------------------------
-- Platform tables (not owned by one institution)
-- ---------------------------------------------------------------------------

-- lint: platform-table institutions
create table public.institutions (
    id uuid primary key default gen_random_uuid(),
    slug text not null unique check (slug ~ '^[a-z0-9-]{3,40}$'),
    name text not null check (length(btrim(name)) between 1 and 120),
    name_bn text check (name_bn is null or length(btrim(name_bn)) between 1 and 120),
    status text not null default 'trial' check (status in (
        'trial', 'active', 'past_due', 'grace', 'read_only',
        'pending_deletion', 'deleted', 'suspended', 'closing')),
    account_owner_id uuid references auth.users (id),
    time_zone text not null default 'Asia/Dhaka',
    is_practice boolean not null default false,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);
comment on table public.institutions is 'One row per tenant. Status lifecycle: §1.27.5.';
alter table public.institutions enable row level security;

-- lint: platform-table profiles
create table public.profiles (
    id uuid primary key references auth.users (id) on delete cascade,
    full_name text check (full_name is null or length(btrim(full_name)) between 1 and 120),
    email text check (email is null or (length(email) <= 254 and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$')),
    phone text unique check (phone is null or phone ~ '^01[3-9][0-9]{8}$'),
    whatsapp_number text check (whatsapp_number is null or whatsapp_number ~ '^(01[3-9][0-9]{8}|\+[1-9][0-9]{7,14})$'),
    avatar_url text,
    last_institution_id uuid references public.institutions (id) on delete set null,
    list_design text not null default 'new' check (list_design in ('new', 'classic')),
    must_change_password boolean not null default false,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);
comment on table public.profiles is 'Global per person (§1.29.2). Everything per institution lives in memberships.';
alter table public.profiles enable row level security;

-- lint: platform-table permissions
create table public.permissions (
    key text primary key check (key ~ '^(\*|[a-z_]+\.[a-z0-9_]+)$'),
    group_key text not null,
    label_en text not null,
    label_bn text not null,
    owner_only boolean not null default false,
    platform_only boolean not null default false
);
comment on table public.permissions is 'Permission catalogue (§1.8 §2.1, §1.24). Owner-only keys follow institutions.account_owner_id, never *.';
alter table public.permissions enable row level security;

-- lint: platform-table platform_admins
create table public.platform_admins (
    user_id uuid primary key references auth.users (id) on delete cascade,
    created_at timestamptz not null default now()
);
alter table public.platform_admins enable row level security;

-- ---------------------------------------------------------------------------
-- Tenant tables
-- ---------------------------------------------------------------------------

create table public.roles (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    key text not null check (key ~ '^[a-z][a-z0-9_]{1,39}$'),
    name_en text not null check (length(btrim(name_en)) between 1 and 60),
    name_bn text not null check (length(btrim(name_bn)) between 1 and 60),
    description text check (description is null or length(description) <= 300),
    rank integer not null default 0,
    permissions text[] not null default '{}',
    is_system boolean not null default false,
    acts_as text not null default 'caller' check (acts_as in ('caller', 'team_lead', 'admin')),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    unique (institution_id, key)
);
alter table public.roles enable row level security;

create table public.branches (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 120),
    code text check (code is null or code ~ '^[A-Z0-9-]{1,12}$'),
    is_active boolean not null default true,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);
create unique index branches_name_key on public.branches (institution_id, lower(name));
alter table public.branches enable row level security;

create table public.memberships (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    role_key text not null,
    scope jsonb check (scope is null or jsonb_typeof(scope) = 'object'),
    team_lead_id uuid references auth.users (id),
    status text not null default 'active' check (status in ('pending', 'active', 'deactivated', 'removed')),
    leaderboard_hidden boolean not null default false,
    call_sync_required boolean not null default false,
    requested_at timestamptz,
    request_note text check (request_note is null or length(request_note) <= 200),
    joined_at timestamptz,
    invited_by uuid references auth.users (id),
    deactivated_at timestamptz,
    deactivated_by uuid references auth.users (id),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    unique (institution_id, user_id),
    foreign key (institution_id, role_key) references public.roles (institution_id, key) on update cascade
);
create index memberships_user_idx on public.memberships (user_id, status);
alter table public.memberships enable row level security;

-- The institution the current session works in (§1.29.2). Written only by switch_institution().
create table public.session_context (
    session_id uuid primary key,
    user_id uuid not null references auth.users (id) on delete cascade,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    entered_at timestamptz not null default now()
);
create index session_context_user_idx on public.session_context (user_id);
alter table public.session_context enable row level security;

-- Settings: one definition per key with its JSON schema (§1.17, config-packs/schema), and one
-- value per institution. Values are written only through set_setting() (next migration).
-- lint: platform-table setting_definitions
create table public.setting_definitions (
    key text primary key check (key ~ '^[a-z][a-z0-9_]{1,63}$'),
    schema jsonb not null,
    default_value jsonb not null,
    description text not null,
    write_permission text not null default 'settings.manage' references public.permissions (key),
    created_at timestamptz not null default now()
);
alter table public.setting_definitions enable row level security;

create table public.app_settings (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    key text not null references public.setting_definitions (key) on update restrict,
    value jsonb not null check (pg_column_size(value) <= 65536),
    version integer not null default 1,
    updated_by uuid references auth.users (id),
    updated_at timestamptz not null default now(),
    primary key (institution_id, key)
);
alter table public.app_settings enable row level security;

-- ---------------------------------------------------------------------------
-- Phone rule (§2.3): one bd_mobile(), mirrored in shared/…/BdMobile.kt with shared vectors.
-- ---------------------------------------------------------------------------

create or replace function private.bd_mobile_one(p_digits text)
returns text
language sql
immutable
parallel safe
set search_path = ''
as $$
    select case
        when d ~ '^01[3-9][0-9]{8}$' then d
        else null
    end
    from (
        select case
            when p_digits ~ '^8800?1[3-9][0-9]{8}$' then '0' || right(p_digits, 10)
            when p_digits ~ '^1[3-9][0-9]{8}$' then '0' || p_digits
            else p_digits
        end as d
    ) x
$$;

create or replace function private.bd_mobile_part(p_part text)
returns text[]
language plpgsql
immutable
parallel safe
set search_path = ''
as $$
declare
    d text := regexp_replace(coalesce(p_part, ''), '[^0-9]', '', 'g');
    a text;
    b text;
begin
    if left(d, 2) = '00' then
        d := substr(d, 3);
    end if;
    if length(d) = 22 and left(d, 2) = '01' and substr(d, 12, 2) = '01' then
        a := private.bd_mobile_one(substr(d, 1, 11));
        b := private.bd_mobile_one(substr(d, 12));
        if a is not null and b is not null then
            return array[a, b];
        end if;
    elsif length(d) = 26 and left(d, 4) = '8801' and substr(d, 14, 4) = '8801' then
        a := private.bd_mobile_one(substr(d, 1, 13));
        b := private.bd_mobile_one(substr(d, 14));
        if a is not null and b is not null then
            return array[a, b];
        end if;
    end if;
    a := private.bd_mobile_one(d);
    return case when a is null then '{}'::text[] else array[a] end;
end
$$;

-- Every Bangladesh mobile found in the text, in order (§2.3 §3.1).
create or replace function public.bd_mobiles(p_text text)
returns text[]
language plpgsql
immutable
parallel safe
set search_path = ''
as $$
declare
    t text;
    part text;
    found text[] := '{}';
begin
    if p_text is null or btrim(p_text) = '' then
        return found;
    end if;
    t := translate(p_text, '০১২৩৪৫৬৭৮৯', '0123456789');
    foreach part in array regexp_split_to_array(t, '[,/;|' || chr(10) || ']|\s+or\s+|\s+বা\s+', 'i') loop
        found := found || private.bd_mobile_part(part);
    end loop;
    if cardinality(found) = 0 then
        found := private.bd_mobile_part(t);
    end if;
    return found;
end
$$;

-- The first mobile, or null.
create or replace function public.bd_mobile(p_text text)
returns text
language sql
immutable
parallel safe
set search_path = ''
as $$
    select case
        when p_text ~ '^01[3-9][0-9]{8}$' then p_text
        else (public.bd_mobiles(p_text))[1]
    end
$$;

-- Reserved fake range for seed, demo and practice data (decisions D17): valid for bd_mobile,
-- refused by every send adapter.
create or replace function public.is_fake_mobile(p_mobile text)
returns boolean
language sql
immutable
parallel safe
set search_path = ''
as $$
    select coalesce(p_mobile ~ '^0130000[0-9]{4}$', false)
$$;

-- ---------------------------------------------------------------------------
-- Session and permission helpers. Security definer so RLS policies can call them
-- without recursing into the tables they protect. Policies wrap them as (select …).
-- ---------------------------------------------------------------------------

create or replace function public.is_platform_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from public.platform_admins where user_id = auth.uid())
$$;

create or replace function public.current_institution_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
    select sc.institution_id
    from public.session_context sc
    where sc.session_id = nullif(auth.jwt() ->> 'session_id', '')::uuid
      and sc.user_id = auth.uid()
$$;

create or replace function public.institution_status()
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select i.status from public.institutions i where i.id = public.current_institution_id()
$$;

-- Readable: sign-in, view, reports, export (§1.27.5). pending_deletion is the owner's only.
create or replace function public.institution_readable()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1 from public.institutions i
        where i.id = public.current_institution_id()
          and (i.status in ('trial', 'active', 'past_due', 'grace', 'read_only', 'closing')
               or (i.status = 'pending_deletion' and i.account_owner_id = auth.uid()))
    )
$$;

create or replace function public.institution_writable()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(public.institution_status() in ('trial', 'active', 'past_due', 'grace'), false)
$$;

create or replace function public.current_role_key()
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select m.role_key
    from public.memberships m
    where m.institution_id = public.current_institution_id()
      and m.user_id = auth.uid()
      and m.status = 'active'
$$;

-- 2FA policy (§1.26.3): roles listed in the setting security_2fa_required_roles need aal2.
-- Email / SMS second-factor grants (mfa_session_grants) arrive with the auth step.
create or replace function public.mfa_satisfied()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2'
        or not exists (
            select 1
            from public.app_settings s
            where s.institution_id = public.current_institution_id()
              and s.key = 'security_2fa_required_roles'
              and s.value ? public.current_role_key()
        )
$$;

create or replace function public.is_active_member()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.current_role_key() is not null
       and public.institution_readable()
       and public.mfa_satisfied()
$$;

create or replace function public.has_permission(p_perm text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.is_active_member() and (
        -- owner-only keys come from being the account owner, never from a role (§1.24 additions)
        case when exists (select 1 from public.permissions p where p.key = p_perm and p.owner_only) then
            exists (select 1 from public.institutions i
                    where i.id = public.current_institution_id() and i.account_owner_id = auth.uid())
        when exists (select 1 from public.permissions p where p.key = p_perm and p.platform_only) then
            false
        else
            exists (
                select 1
                from public.roles r
                where r.institution_id = public.current_institution_id()
                  and r.key = public.current_role_key()
                  and (p_perm = any (r.permissions) or '*' = any (r.permissions))
            )
        end
    )
$$;

-- A member may change institution data: active member, writable institution.
create or replace function public.can_write()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.is_active_member() and public.institution_writable()
$$;

-- ---------------------------------------------------------------------------
-- Default roles for a new institution (decisions D1, D16)
-- ---------------------------------------------------------------------------

create or replace function private.seed_institution_defaults()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into public.roles (institution_id, key, name_en, name_bn, rank, permissions, is_system, acts_as)
    values
        (new.id, 'owner', 'Owner', 'মালিক', 100, array['*'], true, 'admin'),
        (new.id, 'admin', 'Admin', 'অ্যাডমিন', 90, array[
            'settings.manage', 'users.manage', 'members.invite', 'members.deactivate',
            'leads.view_all', 'leads.edit_all', 'leads.assign', 'leads.delete', 'leads.merge',
            'leads.export', 'import.run', 'reports.view_all', 'payments.manage',
            'discounts.approve', 'audit.view', 'config.branches', 'config.roles'], true, 'admin'),
        (new.id, 'manager', 'Manager', 'ম্যানেজার', 70, array[
            'leads.view_all', 'leads.edit_all', 'leads.assign', 'leads.merge', 'leads.export',
            'reports.view_all', 'discounts.approve_limited'], false, 'team_lead'),
        (new.id, 'team_leader', 'Team Leader', 'টিম লিডার', 60, array[
            'leads.view_team', 'leads.edit_team', 'leads.assign', 'leads.merge',
            'reports.view_team', 'discounts.approve_limited'], true, 'team_lead'),
        (new.id, 'counsellor', 'Counsellor', 'কাউন্সেলর', 40, array[
            'leads.view_own', 'leads.edit_own'], true, 'caller'),
        (new.id, 'accounts', 'Accounts', 'হিসাব', 30, array[
            'leads.view_all', 'payments.manage', 'discounts.approve', 'billing.view'], false, 'caller'),
        (new.id, 'viewer', 'Viewer', 'দর্শক', 10, array['leads.view_all'], false, 'caller');
    return new;
end
$$;

create trigger institutions_seed_defaults
    after insert on public.institutions
    for each row execute function private.seed_institution_defaults();

-- ---------------------------------------------------------------------------
-- Guards
-- ---------------------------------------------------------------------------

create or replace function private.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    new.updated_at := now();
    return new;
end
$$;

create trigger institutions_touch before update on public.institutions
    for each row execute function private.touch_updated_at();
create trigger profiles_touch before update on public.profiles
    for each row execute function private.touch_updated_at();
create trigger roles_touch before update on public.roles
    for each row execute function private.touch_updated_at();
create trigger branches_touch before update on public.branches
    for each row execute function private.touch_updated_at();
create trigger memberships_touch before update on public.memberships
    for each row execute function private.touch_updated_at();

-- Phones are stored normalised; a number that is not a BD mobile is refused.
create or replace function private.profiles_normalise()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if new.phone is not null then
        new.phone := coalesce(public.bd_mobile(new.phone), new.phone);
    end if;
    if new.whatsapp_number is not null and new.whatsapp_number !~ '^\+' then
        new.whatsapp_number := coalesce(public.bd_mobile(new.whatsapp_number), new.whatsapp_number);
    end if;
    if new.email is not null then
        new.email := lower(btrim(new.email));
    end if;
    return new;
end
$$;

create trigger profiles_normalise before insert or update on public.profiles
    for each row execute function private.profiles_normalise();

-- A profile for every new auth user.
create or replace function private.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into public.profiles (id, email, full_name)
    values (new.id, new.email, nullif(btrim(new.raw_user_meta_data ->> 'full_name'), ''))
    on conflict (id) do nothing;
    return new;
end
$$;

create trigger on_auth_user_created
    after insert on auth.users
    for each row execute function private.handle_new_user();

-- System roles cannot be deleted or renamed (decisions D1).
create or replace function private.roles_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if tg_op = 'DELETE' then
        if old.is_system then
            raise exception 'A built-in role cannot be deleted.' using errcode = '42501';
        end if;
        return old;
    end if;
    if old.is_system and (new.key <> old.key or new.is_system <> old.is_system) then
        raise exception 'A built-in role cannot be renamed.' using errcode = '42501';
    end if;
    if old.key = 'owner' and new.permissions <> old.permissions then
        raise exception 'The Owner role always has every permission.' using errcode = '42501';
    end if;
    if new.institution_id <> old.institution_id then
        raise exception 'A role cannot move to another institution.' using errcode = '42501';
    end if;
    return new;
end
$$;

create trigger roles_guard before update or delete on public.roles
    for each row execute function private.roles_guard();

-- Membership guard (§1.8 §2.1 profile guard, moved to memberships by §1.29.2).
-- Server code that must bypass it sets app.bypass_membership_guard = 'on' locally.
create or replace function private.memberships_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    actor uuid := auth.uid();
    actor_role text;
    lead_acts_as text;
begin
    if actor is null or current_setting('app.bypass_membership_guard', true) = 'on' then
        null; -- trusted server context
    else
        if new.institution_id is distinct from public.current_institution_id()
           or (tg_op = 'UPDATE' and old.institution_id <> new.institution_id) then
            raise exception 'You can only change members of the institution you are in.' using errcode = '42501';
        end if;
        if not public.has_permission('users.manage') then
            raise exception 'Only people who manage users can change members.' using errcode = '42501';
        end if;
        if tg_op = 'INSERT' then
            raise exception 'Members join through an invitation.' using errcode = '42501';
        end if;
        if new.user_id = actor and (new.role_key <> old.role_key or new.status <> old.status) then
            raise exception 'You cannot change your own role or status.' using errcode = '42501';
        end if;
        actor_role := public.current_role_key();
        if (old.role_key = 'owner' or new.role_key = 'owner') and actor_role <> 'owner' then
            raise exception 'Only an Owner can change an Owner.' using errcode = '42501';
        end if;
    end if;

    if tg_op = 'UPDATE' then
        -- the last active owner and the account owner stay owners
        if old.role_key = 'owner' and old.status = 'active'
           and (new.role_key <> 'owner' or new.status <> 'active') then
            if not exists (
                select 1 from public.memberships m
                where m.institution_id = old.institution_id and m.role_key = 'owner'
                  and m.status = 'active' and m.id <> old.id
            ) then
                raise exception 'The last Owner cannot be changed or switched off.' using errcode = '23514';
            end if;
            if exists (select 1 from public.institutions i
                       where i.id = old.institution_id and i.account_owner_id = old.user_id) then
                raise exception 'The account owner must stay an active Owner. Transfer the ownership first.'
                    using errcode = '23514';
            end if;
        end if;
        if new.status = 'deactivated' and old.status <> 'deactivated' then
            new.deactivated_at := now();
            new.deactivated_by := actor;
        elsif new.status = 'active' and old.status <> 'active' then
            new.deactivated_at := null;
            new.deactivated_by := null;
            new.joined_at := coalesce(old.joined_at, now());
        end if;
    elsif new.status = 'active' then
        new.joined_at := coalesce(new.joined_at, now());
    end if;

    if new.team_lead_id is not null then
        if new.team_lead_id = new.user_id then
            raise exception 'A person cannot be their own team lead.' using errcode = '23514';
        end if;
        select r.acts_as into lead_acts_as
        from public.memberships m
        join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
        where m.institution_id = new.institution_id and m.user_id = new.team_lead_id and m.status = 'active';
        if lead_acts_as is null or lead_acts_as = 'caller' then
            raise exception 'The team lead must be an active Team Leader, Manager, Admin or Owner.'
                using errcode = '23514';
        end if;
    end if;
    return new;
end
$$;

create trigger memberships_guard before insert or update on public.memberships
    for each row execute function private.memberships_guard();

-- ---------------------------------------------------------------------------
-- RLS policies. First term: institution_id = current_institution_id() (§1.8 additions).
-- ---------------------------------------------------------------------------

create policy institutions_select on public.institutions for select to authenticated
    using (id = (select public.current_institution_id()) and (select public.is_active_member()));

-- lint: platform-policy institutions_platform_select
create policy institutions_platform_select on public.institutions for select to authenticated
    using ((select public.is_platform_admin()));

-- lint: platform-policy profiles_select_own
create policy profiles_select_own on public.profiles for select to authenticated
    using (id = (select auth.uid()));

create policy profiles_select_members on public.profiles for select to authenticated
    using (
        (select public.is_active_member())
        and exists (
            select 1 from public.memberships m
            where m.institution_id = (select public.current_institution_id())
              and m.user_id = profiles.id
        )
    );

-- lint: platform-policy profiles_update_own
create policy profiles_update_own on public.profiles for update to authenticated
    using (id = (select auth.uid()))
    with check (id = (select auth.uid()));

-- lint: platform-policy permissions_select
create policy permissions_select on public.permissions for select to authenticated
    using (true);

create policy roles_select on public.roles for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));

create policy roles_insert on public.roles for insert to authenticated
    with check (institution_id = (select public.current_institution_id())
                and (select public.can_write()) and (select public.has_permission('config.roles')));

create policy roles_update on public.roles for update to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('config.roles')))
    with check (institution_id = (select public.current_institution_id())
                and (select public.can_write()) and (select public.has_permission('config.roles')));

create policy roles_delete on public.roles for delete to authenticated
    using (institution_id = (select public.current_institution_id())
           and (select public.can_write()) and (select public.has_permission('config.roles')));

create policy branches_select on public.branches for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));

create policy branches_insert on public.branches for insert to authenticated
    with check (institution_id = (select public.current_institution_id())
                and (select public.can_write()) and (select public.has_permission('config.branches')));

create policy branches_update on public.branches for update to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('config.branches')))
    with check (institution_id = (select public.current_institution_id())
                and (select public.can_write()) and (select public.has_permission('config.branches')));

create policy branches_delete on public.branches for delete to authenticated
    using (institution_id = (select public.current_institution_id())
           and (select public.can_write()) and (select public.has_permission('config.branches')));

create policy memberships_select on public.memberships for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));

create policy memberships_update on public.memberships for update to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('users.manage')))
    with check (institution_id = (select public.current_institution_id())
                and (select public.can_write()) and (select public.has_permission('users.manage')));

-- lint: platform-policy setting_definitions_select
create policy setting_definitions_select on public.setting_definitions for select to authenticated
    using (true);

create policy app_settings_select on public.app_settings for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));

-- session_context, platform_admins and app_settings writes: no client policies (functions only).

-- ---------------------------------------------------------------------------
-- Grants: nothing for anon; authenticated only what the policies allow.
-- ---------------------------------------------------------------------------

revoke all on public.institutions, public.profiles, public.permissions, public.platform_admins,
    public.roles, public.branches, public.memberships, public.session_context,
    public.setting_definitions, public.app_settings from anon, authenticated;

grant select on public.institutions, public.profiles, public.permissions, public.roles,
    public.branches, public.memberships, public.setting_definitions, public.app_settings to authenticated;
grant update (full_name, avatar_url, whatsapp_number, list_design) on public.profiles to authenticated;
grant insert, update, delete on public.roles, public.branches to authenticated;
grant update (role_key, scope, team_lead_id, status, leaderboard_hidden, call_sync_required)
    on public.memberships to authenticated;

revoke execute on all functions in schema private from public, anon, authenticated;
revoke execute on function public.is_platform_admin(), public.current_institution_id(),
    public.institution_status(), public.institution_readable(), public.institution_writable(),
    public.current_role_key(), public.mfa_satisfied(), public.is_active_member(),
    public.has_permission(text), public.can_write() from public, anon;
grant execute on function public.is_platform_admin(), public.current_institution_id(),
    public.institution_status(), public.institution_readable(), public.institution_writable(),
    public.current_role_key(), public.mfa_satisfied(), public.is_active_member(),
    public.has_permission(text), public.can_write() to authenticated;
