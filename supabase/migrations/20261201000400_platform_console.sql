-- 1-D: the minimal platform console (spec §8.4.1, §8.4.3–8.4.5, §8.4.9–8.4.10): platform roles,
-- platform audit, create an institution with an owner invite, suspend and enable.

-- ---------------------------------------------------------------------------
-- Platform admins: roles, and mandatory two-step sign-in (TOTP, aal2)
-- ---------------------------------------------------------------------------

alter table public.platform_admins
    add column role text not null default 'read_only'
        check (role in ('owner', 'billing', 'support', 'engineer', 'read_only')),
    add column full_name text check (full_name is null or length(btrim(full_name)) between 1 and 120);

comment on table public.platform_admins is
    'Platform staff (§8.4.10). Add the first one with the service role: insert into platform_admins (user_id, role) values (<auth user id>, ''owner'').';

-- Keys each platform role holds (§8.4.10). The owner holds every platform.* key.
create or replace function private.platform_role_permissions(p_role text)
returns text[]
language sql
immutable
set search_path = ''
as $$
    select case p_role
        when 'billing' then array['platform.billing', 'platform.plans', 'platform.institutions.read']
        when 'support' then array['platform.support', 'platform.inbox', 'platform.institutions.read']
        when 'engineer' then array['platform.flags', 'platform.health', 'platform.inbox', 'platform.institutions.read']
        when 'read_only' then array['platform.institutions.read']
        else array[]::text[]
    end
$$;

-- A platform admin who passed two-step sign-in in this session (§8.4.1).
create or replace function public.is_platform_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2'
       and exists (select 1 from public.platform_admins where user_id = auth.uid())
$$;

create or replace function public.has_platform_permission(p_perm text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.is_platform_admin() and exists (
        select 1 from public.platform_admins a
        where a.user_id = auth.uid()
          and (a.role = 'owner'
               or p_perm = any (private.platform_role_permissions(a.role))
               -- write access to institutions includes reading them
               or (p_perm = 'platform.institutions.read'
                   and 'platform.institutions' = any (private.platform_role_permissions(a.role))))
    )
$$;

-- What the console shows before two-step sign-in: is this person platform staff at all?
create or replace function public.platform_whoami()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'is_staff', a.user_id is not null,
        'role', a.role,
        'full_name', a.full_name,
        'aal', coalesce(auth.jwt() ->> 'aal', 'aal1'))
    from (select 1) one
    left join public.platform_admins a on a.user_id = auth.uid()
$$;

-- lint: platform-policy platform_admins_select_self
create policy platform_admins_select_self on public.platform_admins for select to authenticated
    using (user_id = (select auth.uid()));
grant select on public.platform_admins to authenticated;

-- ---------------------------------------------------------------------------
-- Platform audit (§8.4.9): append-only
-- ---------------------------------------------------------------------------

-- lint: platform-table platform_audit
create table public.platform_audit (
    id bigint generated always as identity primary key,
    actor_id uuid references auth.users (id),
    action text not null check (action ~ '^[a-z_]+\.[a-z_]+$'),
    target_institution_id uuid references public.institutions (id) on delete set null,
    reason text check (reason is null or length(reason) <= 300),
    before jsonb,
    after jsonb,
    at timestamptz not null default now()
);
create index platform_audit_institution_idx on public.platform_audit (target_institution_id, at desc);
create index platform_audit_recent_idx on public.platform_audit (at desc);
alter table public.platform_audit enable row level security;

-- lint: platform-policy platform_audit_select
create policy platform_audit_select on public.platform_audit for select to authenticated
    using ((select public.has_platform_permission('platform.institutions.read')));
revoke all on public.platform_audit from anon, authenticated;
grant select on public.platform_audit to authenticated;

create or replace function private.platform_audit_write(
    p_action text, p_institution_id uuid, p_reason text, p_before jsonb, p_after jsonb)
returns void
language sql
security definer
set search_path = ''
as $$
    insert into public.platform_audit (actor_id, action, target_institution_id, reason, before, after)
    values (auth.uid(), p_action, p_institution_id, p_reason, p_before, p_after)
$$;

-- ---------------------------------------------------------------------------
-- The first Owner to join becomes the account owner (§1.29.2: exactly one, an active Owner).
-- ---------------------------------------------------------------------------

create or replace function private.claim_account_owner()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.role_key = 'owner' and new.status = 'active' then
        update public.institutions set account_owner_id = new.user_id
        where id = new.institution_id and account_owner_id is null;
    end if;
    return new;
end
$$;

create trigger memberships_claim_account_owner after insert or update of role_key, status on public.memberships
    for each row execute function private.claim_account_owner();

-- ---------------------------------------------------------------------------
-- Console RPCs
-- ---------------------------------------------------------------------------

create or replace function public.platform_list_institutions(p_search text default null, p_status text default null)
returns table (
    id uuid, slug text, name text, status text, created_at timestamptz,
    account_owner_email text, active_members integer, pending_invites integer)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.institutions.read') then
        raise exception 'Platform access only.' using errcode = '42501';
    end if;
    return query
    select i.id, i.slug, i.name, i.status, i.created_at,
           (select u.email::text from auth.users u where u.id = i.account_owner_id),
           (select count(*)::int from public.memberships m where m.institution_id = i.id and m.status = 'active'),
           (select count(*)::int from public.invitations v
            where v.institution_id = i.id and v.status = 'pending' and v.expires_at > now())
    from public.institutions i
    where (p_status is null or i.status = p_status)
      and (p_search is null or p_search = ''
           or i.name ilike '%' || p_search || '%' or i.slug ilike '%' || p_search || '%'
           or i.id::text = p_search)
    order by i.created_at desc
    limit 200;
end
$$;

create or replace function public.platform_institution_detail(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst public.institutions;
begin
    if not public.has_platform_permission('platform.institutions.read') then
        raise exception 'Platform access only.' using errcode = '42501';
    end if;
    select * into inst from public.institutions where id = p_id;
    if inst.id is null then
        raise exception 'No such institution.' using errcode = 'P0002';
    end if;
    -- counts and names only: never lead data (§8.4.4 item 5)
    return jsonb_build_object(
        'institution', to_jsonb(inst),
        'account_owner', (select jsonb_build_object('email', u.email, 'full_name', p.full_name)
                          from auth.users u left join public.profiles p on p.id = u.id
                          where u.id = inst.account_owner_id),
        'members_by_role', coalesce((select jsonb_object_agg(role_key, n) from (
            select m.role_key, count(*) as n from public.memberships m
            where m.institution_id = p_id and m.status = 'active' group by m.role_key) x), '{}'::jsonb),
        'pending_invites', (select coalesce(jsonb_agg(jsonb_build_object(
                'id', v.id, 'method', v.method, 'target', private.mask_target(v.method, v.target),
                'role_key', v.role_key, 'expires_at', v.expires_at) order by v.created_at desc), '[]'::jsonb)
            from public.invitations v
            where v.institution_id = p_id and v.status = 'pending' and v.expires_at > now()),
        'history', (select coalesce(jsonb_agg(jsonb_build_object(
                'action', a.action, 'at', a.at, 'reason', a.reason,
                'by', (select email from auth.users where id = a.actor_id)) order by a.at desc), '[]'::jsonb)
            from (select * from public.platform_audit where target_institution_id = p_id order by at desc limit 50) a));
end
$$;

-- Create and invite (§8.4.5): the institution in `trial` and an email invite for its owner.
create or replace function public.platform_create_institution(
    p_name text,
    p_slug text,
    p_owner_email text,
    p_owner_name text default null,
    p_name_bn text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    email text := lower(btrim(p_owner_email));
    inst public.institutions;
    token text := private.random_token();
    code text;
begin
    if not public.has_platform_permission('platform.institutions') then
        raise exception 'You don''t have permission to create institutions.' using errcode = '42501';
    end if;
    if email is null or email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
        raise exception 'Write the owner''s email address.' using errcode = '22023';
    end if;
    if p_slug !~ '^[a-z0-9-]{3,40}$' then
        raise exception 'The short name uses 3–40 lowercase letters, digits and dashes.' using errcode = '22023';
    end if;
    if exists (select 1 from public.institutions where slug = p_slug) then
        raise exception 'The short name % is taken.', p_slug using errcode = '23505';
    end if;

    insert into public.institutions (name, name_bn, slug, status)
    values (btrim(p_name), nullif(btrim(p_name_bn), ''), p_slug, 'trial')
    returning * into inst;

    loop
        code := private.random_invite_code();
        exit when not exists (select 1 from public.invitations
                              where code_hash = private.sha256_hex(code) and status = 'pending');
    end loop;
    insert into public.invitations (institution_id, method, target, name_hint, role_key, token_hash, code_hash,
        max_uses, expires_at, language, created_by)
    values (inst.id, 'email', email, nullif(btrim(p_owner_name), ''), 'owner', private.sha256_hex(token),
        private.sha256_hex(code), 1, now() + interval '7 days', 'bn', auth.uid());

    perform private.platform_audit_write('institution.create', inst.id, null, null,
        jsonb_build_object('name', inst.name, 'slug', inst.slug, 'owner_email', email));

    return jsonb_build_object('institution_id', inst.id, 'slug', inst.slug,
        'path', '/join/' || token, 'code', left(code, 4) || '-' || right(code, 4));
end
$$;

-- Suspend (§8.4.5) keeps the data; members see the blocked screen. Enable returns to the status
-- the institution had before it was suspended.
create or replace function public.platform_set_suspended(p_id uuid, p_suspended boolean, p_reason text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst public.institutions;
    next_status text;
begin
    if not public.has_platform_permission('platform.institutions') then
        raise exception 'You don''t have permission to change institutions.' using errcode = '42501';
    end if;
    if nullif(btrim(p_reason), '') is null then
        raise exception 'Write the reason.' using errcode = '22023';
    end if;
    select * into inst from public.institutions where id = p_id for update;
    if inst.id is null then
        raise exception 'No such institution.' using errcode = 'P0002';
    end if;
    if p_suspended then
        if inst.status in ('suspended', 'pending_deletion', 'deleted') then
            raise exception 'This institution can''t be suspended now (it is %).', inst.status using errcode = '22023';
        end if;
        next_status := 'suspended';
    else
        if inst.status <> 'suspended' then
            raise exception 'This institution is not suspended.' using errcode = '22023';
        end if;
        select coalesce(a.before ->> 'status', 'active') into next_status
        from public.platform_audit a
        where a.target_institution_id = p_id and a.action = 'institution.suspend'
        order by a.at desc, a.id desc
        limit 1;
        next_status := coalesce(next_status, 'active');
    end if;

    update public.institutions set status = next_status where id = p_id;
    perform private.platform_audit_write(
        case when p_suspended then 'institution.suspend' else 'institution.enable' end,
        p_id, btrim(p_reason), jsonb_build_object('status', inst.status), jsonb_build_object('status', next_status));
    return next_status;
end
$$;

revoke execute on function public.has_platform_permission(text), public.platform_whoami(),
    public.platform_list_institutions(text, text), public.platform_institution_detail(uuid),
    public.platform_create_institution(text, text, text, text, text), public.platform_set_suspended(uuid, boolean, text)
    from public, anon;
grant execute on function public.has_platform_permission(text), public.platform_whoami(),
    public.platform_list_institutions(text, text), public.platform_institution_detail(uuid),
    public.platform_create_institution(text, text, text, text, text), public.platform_set_suspended(uuid, boolean, text)
    to authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
