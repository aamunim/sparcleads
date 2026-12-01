-- 1-C1: invitations and joining (spec §1.29.3–1.29.4 and additions), boot information for the
-- app's status machine (§1.7 §1.1 additions).

create table public.invitations (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    method text not null check (method in ('phone', 'email', 'link')),
    -- normalised phone (01XXXXXXXXX) or lowercase email; null for link invites
    target text,
    name_hint text check (name_hint is null or length(btrim(name_hint)) between 1 and 120),
    role_key text not null,
    scope jsonb check (scope is null or jsonb_typeof(scope) = 'object'),
    team_lead_id uuid references auth.users (id),
    -- only hashes are stored: the token (32 random bytes) and the 8-character code are shown once
    token_hash text not null,
    code_hash text not null,
    max_uses integer not null default 1 check (max_uses between 1 and 50),
    uses integer not null default 0 check (uses >= 0),
    expires_at timestamptz not null,
    status text not null default 'pending' check (status in ('pending', 'accepted', 'revoked', 'expired')),
    language text not null default 'bn' check (language in ('bn', 'en')),
    created_by uuid not null references auth.users (id),
    last_sent_at timestamptz,
    send_count integer not null default 0,
    accepted_by uuid references auth.users (id),
    accepted_at timestamptz,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    check ((method = 'link') = (target is null)),
    check (method = 'link' or max_uses = 1),
    check (method <> 'phone' or target ~ '^01[3-9][0-9]{8}$'),
    check (method <> 'email' or target ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
    foreign key (institution_id, role_key) references public.roles (institution_id, key) on update cascade
);
-- A token or code is typed without knowing the institution, so these two are unique platform-wide.
-- lint: global-unique invitations_token_key
create unique index invitations_token_key on public.invitations (token_hash);
-- lint: global-unique invitations_code_pending_key
create unique index invitations_code_pending_key on public.invitations (code_hash) where status = 'pending';
create unique index invitations_target_pending_key on public.invitations (institution_id, method, target)
    where status = 'pending' and target is not null;
create index invitations_list_idx on public.invitations (institution_id, status, created_at desc);
create index invitations_expiry_idx on public.invitations (expires_at) where status = 'pending';
alter table public.invitations enable row level security;

create trigger invitations_touch before update on public.invitations
    for each row execute function private.touch_updated_at();
create trigger invitations_audit after insert or update or delete on public.invitations
    for each row execute function private.audit_row();

create policy invitations_select on public.invitations for select to authenticated
    using (institution_id = (select public.current_institution_id())
           and (select public.has_permission('members.invite')));

revoke all on public.invitations from anon, authenticated;
grant select (id, institution_id, method, target, name_hint, role_key, scope, team_lead_id, max_uses, uses,
              expires_at, status, language, created_by, last_sent_at, send_count, accepted_by, accepted_at,
              created_at, updated_at)
    on public.invitations to authenticated;

-- Wrong invite codes per person (10 per hour, §1.29.4).
-- lint: platform-table invite_code_attempts
create table public.invite_code_attempts (
    id bigint generated always as identity primary key,
    user_id uuid not null references auth.users (id) on delete cascade,
    at timestamptz not null default now()
);
create index invite_code_attempts_user_idx on public.invite_code_attempts (user_id, at desc);
alter table public.invite_code_attempts enable row level security;
revoke all on public.invite_code_attempts from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Wider permissions include narrower ones: leads.view_all covers leads.view_team and
-- leads.view_own, and so on. has_permission() is redefined to apply this.
-- ---------------------------------------------------------------------------

create or replace function private.permission_and_wider(p_perm text)
returns text[]
language sql
immutable
set search_path = ''
as $$
    select array[p_perm] || case p_perm
        when 'leads.view_own' then array['leads.view_team', 'leads.view_all']
        when 'leads.view_team' then array['leads.view_all']
        when 'leads.edit_own' then array['leads.edit_team', 'leads.edit_all']
        when 'leads.edit_team' then array['leads.edit_all']
        when 'reports.view_team' then array['reports.view_all']
        when 'discounts.approve_limited' then array['discounts.approve']
        else array[]::text[]
    end
$$;

create or replace function public.has_permission(p_perm text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.is_active_member() and (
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
                  and (r.permissions && private.permission_and_wider(p_perm) or '*' = any (r.permissions))
            )
        end
    )
$$;


-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

create or replace function private.random_token()
returns text
language sql
volatile
set search_path = ''
as $$
    select rtrim(translate(encode(extensions.gen_random_bytes(32), 'base64'), '+/', '-_'), '=')
$$;

-- 8 characters without 0/O, 1/I/L (§1.29.2 additions), e.g. K7QM2XPA, shown as K7QM-2XPA.
create or replace function private.random_invite_code()
returns text
language plpgsql
volatile
set search_path = ''
as $$
declare
    alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
    b bytea := extensions.gen_random_bytes(8);
    c text := '';
begin
    for i in 0..7 loop
        c := c || substr(alphabet, 1 + (get_byte(b, i) % length(alphabet)), 1);
    end loop;
    return c;
end
$$;

create or replace function private.sha256_hex(p text)
returns text
language sql
immutable
set search_path = ''
as $$
    select encode(extensions.digest(p, 'sha256'), 'hex')
$$;

-- Dash optional, case-insensitive, Bangla-free (codes are Latin).
create or replace function private.normalise_invite_code(p text)
returns text
language sql
immutable
set search_path = ''
as $$
    select upper(regexp_replace(coalesce(p, ''), '[^A-Za-z0-9]', '', 'g'))
$$;

create or replace function private.mask_target(p_method text, p_target text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case p_method
        when 'phone' then left(p_target, 3) || '•••••' || right(p_target, 3)
        when 'email' then left(p_target, 1) || '•••@' || split_part(p_target, '@', 2)
        else null
    end
$$;

-- Every permission of a role is also held by the current member (owner: everything).
create or replace function private.can_offer_role(p_institution_id uuid, p_role_key text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select case
        when public.current_role_key() = 'owner' then true
        when p_role_key = 'owner' then false
        else coalesce((
            select bool_and(public.has_permission(perm))
            from public.roles r, unnest(r.permissions) as perm
            where r.institution_id = p_institution_id and r.key = p_role_key and perm <> '*'
        ), true)
        and not exists (
            select 1 from public.roles r
            where r.institution_id = p_institution_id and r.key = p_role_key and '*' = any (r.permissions))
    end
$$;

-- ---------------------------------------------------------------------------
-- RPCs for admins: create, change role, revoke, mark sent
-- ---------------------------------------------------------------------------

-- Returns the token and code once; only their hashes are kept.
create or replace function public.create_invitation(
    p_method text,
    p_target text,
    p_role_key text,
    p_name_hint text default null,
    p_scope jsonb default null,
    p_team_lead_id uuid default null,
    p_expires_in_days integer default null,
    p_max_uses integer default 1,
    p_language text default 'bn')
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_target text;
    days integer;
    token text := private.random_token();
    code text;
    member_status text;
    member_name text;
    inv public.invitations;
begin
    if not public.can_write() or not public.has_permission('members.invite') then
        raise exception 'You don''t have permission to invite people.' using errcode = '42501';
    end if;
    if not exists (select 1 from public.roles where institution_id = inst and key = p_role_key) then
        raise exception 'This role does not exist.' using errcode = '22023';
    end if;
    if not private.can_offer_role(inst, p_role_key) then
        raise exception 'You can''t give a role with more rights than yours.' using errcode = '42501';
    end if;

    v_target := case p_method
        when 'phone' then public.bd_mobile(p_target)
        when 'email' then nullif(lower(btrim(p_target)), '')
        when 'link' then null
    end;
    if p_method = 'phone' and v_target is null then
        raise exception 'Write a Bangladesh mobile number, like 01XXXXXXXXX.' using errcode = '22023';
    end if;
    if p_method = 'email' and (v_target is null or v_target !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$') then
        raise exception 'Write a valid email address.' using errcode = '22023';
    end if;
    if p_method not in ('phone', 'email', 'link') then
        raise exception 'Choose phone, email or link.' using errcode = '22023';
    end if;
    if p_method <> 'link' and p_max_uses <> 1 then
        raise exception 'A phone or email invite is for one person.' using errcode = '22023';
    end if;

    if v_target is not null then
        select p.full_name, m.status into member_name, member_status
        from public.profiles p
        join auth.users u on u.id = p.id
        join public.memberships m on m.user_id = p.id and m.institution_id = inst
        where (p_method = 'phone' and p.phone = v_target) or (p_method = 'email' and lower(u.email) = v_target)
        limit 1;
        if member_status = 'active' then
            raise exception '% is already a member.', v_target using errcode = '23505';
        elsif member_status = 'deactivated' then
            raise exception '% was deactivated. Reactivate instead?', coalesce(member_name, v_target)
                using errcode = '23505';
        end if;
        if exists (select 1 from public.invitations
                   where institution_id = inst and method = p_method and invitations.target = v_target
                     and status = 'pending' and expires_at > now()) then
            raise exception 'There is already a pending invite for this %. Resend it?',
                case p_method when 'phone' then 'number' else 'email' end using errcode = '23505';
        end if;
        -- an expired but not yet swept invite must not block the new one
        update public.invitations set status = 'expired'
        where institution_id = inst and method = p_method and invitations.target = v_target
          and status = 'pending' and expires_at <= now();
    end if;

    days := coalesce(p_expires_in_days, (
        select (coalesce(s.value, d.default_value))::text::integer
        from public.setting_definitions d
        left join public.app_settings s on s.institution_id = inst and s.key = d.key
        where d.key = 'invite_default_expiry_days'), 7);
    if days not in (1, 3, 7, 30) then
        raise exception 'Choose 1, 3, 7 or 30 days.' using errcode = '22023';
    end if;

    -- a fresh code that no pending invite uses
    loop
        code := private.random_invite_code();
        exit when not exists (select 1 from public.invitations
                              where code_hash = private.sha256_hex(code) and status = 'pending');
    end loop;

    insert into public.invitations (institution_id, method, target, name_hint, role_key, scope, team_lead_id,
        token_hash, code_hash, max_uses, expires_at, language, created_by)
    values (inst, p_method, v_target, nullif(btrim(p_name_hint), ''), p_role_key, p_scope, p_team_lead_id,
        private.sha256_hex(token), private.sha256_hex(code), p_max_uses, now() + make_interval(days => days),
        p_language, auth.uid())
    returning * into inv;

    return jsonb_build_object(
        'id', inv.id, 'token', token, 'code', left(code, 4) || '-' || right(code, 4),
        'path', '/join/' || token, 'expires_at', inv.expires_at,
        'institution_name', (select name from public.institutions where id = inst));
end
$$;

create or replace function public.revoke_invitation(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not public.can_write() or not public.has_permission('members.invite') then
        raise exception 'You don''t have permission to manage invites.' using errcode = '42501';
    end if;
    update public.invitations set status = 'revoked'
    where id = p_id and institution_id = public.current_institution_id() and status = 'pending';
    if not found then
        raise exception 'This invite is no longer pending.' using errcode = '22023';
    end if;
end
$$;

create or replace function public.change_invitation_role(p_id uuid, p_role_key text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.can_write() or not public.has_permission('members.invite') then
        raise exception 'You don''t have permission to manage invites.' using errcode = '42501';
    end if;
    if not private.can_offer_role(inst, p_role_key) then
        raise exception 'You can''t give a role with more rights than yours.' using errcode = '42501';
    end if;
    update public.invitations set role_key = p_role_key
    where id = p_id and institution_id = inst and status = 'pending';
    if not found then
        raise exception 'This invite is no longer pending.' using errcode = '22023';
    end if;
end
$$;

-- Called by the app after it sent (or shared) the invite: cooldown 60 s, at most 5 sends per day.
create or replace function public.mark_invitation_sent(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inv public.invitations;
begin
    if not public.can_write() or not public.has_permission('members.invite') then
        raise exception 'You don''t have permission to manage invites.' using errcode = '42501';
    end if;
    select * into inv from public.invitations
    where id = p_id and institution_id = public.current_institution_id() and status = 'pending'
    for update;
    if not found then
        raise exception 'This invite is no longer pending.' using errcode = '22023';
    end if;
    if inv.last_sent_at > now() - interval '60 seconds' then
        return jsonb_build_object('sent', false,
            'wait_seconds', ceil(extract(epoch from inv.last_sent_at + interval '60 seconds' - now()))::int);
    end if;
    if inv.last_sent_at::date = now()::date and inv.send_count >= 5 then
        raise exception 'This invite was sent 5 times today. Try again tomorrow.' using errcode = '54000';
    end if;
    update public.invitations
    set send_count = case when last_sent_at::date = now()::date then send_count + 1 else 1 end,
        last_sent_at = now()
    where id = p_id;
    return jsonb_build_object('sent', true);
end
$$;

-- ---------------------------------------------------------------------------
-- Joining: preview (also without sign-in, for the /join page) and accept
-- ---------------------------------------------------------------------------

create or replace function private.find_invitation(p_token text, p_code text)
returns public.invitations
language sql
stable
security definer
set search_path = ''
as $$
    select i.* from public.invitations i
    where (p_token is not null and i.token_hash = private.sha256_hex(p_token))
       or (p_token is null and p_code is not null and i.status = 'pending'
           and i.code_hash = private.sha256_hex(private.normalise_invite_code(p_code)))
    order by i.created_at desc
    limit 1
$$;

create or replace function public.invitation_preview(p_token text default null, p_code text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inv public.invitations;
    inst public.institutions;
    state text;
begin
    inv := private.find_invitation(p_token, p_code);
    if inv.id is null then
        return jsonb_build_object('state', 'not_found');
    end if;
    select * into inst from public.institutions where id = inv.institution_id;
    state := case
        when inv.status = 'revoked' then 'revoked'
        when inv.status = 'expired' or (inv.status = 'pending' and inv.expires_at <= now()) then 'expired'
        when inv.status = 'accepted' or inv.uses >= inv.max_uses then 'used'
        when inst.status not in ('trial', 'active', 'past_due', 'grace') then 'institution_unavailable'
        else 'valid'
    end;
    return jsonb_build_object(
        'state', state,
        'institution_name', inst.name,
        'institution_name_bn', inst.name_bn,
        'role_name_en', (select name_en from public.roles where institution_id = inv.institution_id and key = inv.role_key),
        'role_name_bn', (select name_bn from public.roles where institution_id = inv.institution_id and key = inv.role_key),
        'inviter_name', coalesce((select full_name from public.profiles where id = inv.created_by), 'Someone'),
        'method', inv.method,
        'target_hint', private.mask_target(inv.method, inv.target),
        'expires_at', inv.expires_at,
        'already_member', exists (select 1 from public.memberships m
                                  where m.institution_id = inv.institution_id and m.user_id = auth.uid()
                                    and m.status = 'active'));
end
$$;

-- Accept by link token or typed code; creates an active membership. A wrong code returns
-- {joined: false, error: 'not_found'}; every other refusal raises with the message to show.
create or replace function public.accept_invitation(p_token text default null, p_code text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    uid uuid := auth.uid();
    inv public.invitations;
    inst public.institutions;
    u record;
    who text;
    m public.memberships;
begin
    if uid is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    if p_token is null and p_code is not null then
        if (select count(*) from public.invite_code_attempts
            where user_id = uid and at > now() - interval '1 hour') >= 10 then
            raise exception 'Too many wrong codes. Try again in an hour.' using errcode = '54000';
        end if;
    end if;

    inv := private.find_invitation(p_token, p_code);
    if inv.id is null then
        if p_token is null and p_code is not null then
            -- returned, not raised, so the attempt is kept and counts toward the hourly limit
            insert into public.invite_code_attempts (user_id) values (uid);
            return jsonb_build_object('joined', false, 'error', 'not_found',
                'message', 'That code didn''t work. Check it, or ask for a new invite.');
        end if;
        raise exception 'This invite is not valid. Ask for a new invite.' using errcode = 'P0002';
    end if;
    select * into inv from public.invitations where id = inv.id for update;
    select * into inst from public.institutions where id = inv.institution_id;
    who := coalesce((select full_name from public.profiles where id = inv.created_by), 'the person who invited you');

    if exists (select 1 from public.memberships
               where institution_id = inv.institution_id and user_id = uid and status = 'active') then
        return jsonb_build_object('already_member', true, 'institution_id', inv.institution_id,
            'institution_name', inst.name);
    end if;
    if inv.status = 'revoked' then
        raise exception 'This invite is no longer valid. Ask % for a new invite.', who using errcode = '22023';
    end if;
    if inv.status = 'expired' or inv.expires_at <= now() then
        raise exception 'This invite has expired. Ask % for a new invite.', who using errcode = '22023';
    end if;
    if inv.status = 'accepted' or inv.uses >= inv.max_uses then
        raise exception 'This invite was already used. Ask % for a new invite.', who using errcode = '22023';
    end if;
    if inst.status not in ('trial', 'active', 'past_due', 'grace') then
        raise exception 'This institution can''t take new members right now.' using errcode = '42501';
    end if;

    -- a phone or email invite is for that number or address only (§1.29.4)
    select au.email, au.email_confirmed_at, au.phone, au.phone_confirmed_at, p.phone as profile_phone
    into u
    from auth.users au left join public.profiles p on p.id = au.id
    where au.id = uid;
    if inv.method = 'phone' and not (
        (u.phone_confirmed_at is not null and public.bd_mobile(u.phone) = inv.target)) then
        raise exception 'This invite was sent to %. Sign in with that number, or ask for a new invite.',
            private.mask_target('phone', inv.target) using errcode = '42501';
    end if;
    if inv.method = 'email' and not (u.email_confirmed_at is not null and lower(u.email) = inv.target) then
        raise exception 'This invite was sent to %. Sign in with that email, or ask for a new invite.',
            private.mask_target('email', inv.target) using errcode = '42501';
    end if;

    perform set_config('app.bypass_membership_guard', 'on', true);
    insert into public.memberships (institution_id, user_id, role_key, scope, team_lead_id, status, invited_by, joined_at)
    values (inv.institution_id, uid, inv.role_key, inv.scope, inv.team_lead_id, 'active', inv.created_by, now())
    on conflict (institution_id, user_id) do update
        set role_key = excluded.role_key, scope = excluded.scope, team_lead_id = excluded.team_lead_id,
            status = 'active', invited_by = excluded.invited_by, joined_at = now(),
            deactivated_at = null, deactivated_by = null
    returning * into m;
    perform set_config('app.bypass_membership_guard', 'off', true);

    update public.invitations
    set uses = uses + 1,
        status = case when uses + 1 >= max_uses then 'accepted' else status end,
        accepted_by = uid, accepted_at = now()
    where id = inv.id;

    update public.profiles
    set full_name = coalesce(full_name, inv.name_hint)
    where id = uid;

    perform private.audit(inv.institution_id, 'members.joined', 'membership', m.id::text, null,
        jsonb_build_object('user_id', uid, 'role_key', m.role_key, 'invitation_id', inv.id));

    return jsonb_build_object('joined', true, 'institution_id', inv.institution_id,
        'institution_name', inst.name, 'role_key', m.role_key);
end
$$;

-- ---------------------------------------------------------------------------
-- Boot information for the app's status machine (§1.7 §1.1 additions)
-- ---------------------------------------------------------------------------

create or replace function public.boot_info()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'profile', jsonb_build_object(
            'id', p.id, 'full_name', p.full_name, 'email', p.email, 'phone', p.phone,
            'must_change_password', p.must_change_password,
            'last_institution_id', p.last_institution_id),
        'current_institution_id', public.current_institution_id(),
        'memberships', coalesce((
            select jsonb_agg(jsonb_build_object(
                'institution_id', i.id, 'slug', i.slug, 'name', i.name, 'name_bn', i.name_bn,
                'institution_status', i.status, 'is_account_owner', i.account_owner_id = p.id,
                'role_key', m.role_key, 'membership_status', m.status)
                order by i.name)
            from public.memberships m
            join public.institutions i on i.id = m.institution_id
            where m.user_id = p.id and m.status in ('active', 'pending') and i.status <> 'deleted'), '[]'::jsonb))
    from public.profiles p
    where p.id = auth.uid()
$$;

-- ---------------------------------------------------------------------------
-- Cron: expire old invites hourly (`invites-expire`, 11 * * * *). Writes nothing when idle.
-- ---------------------------------------------------------------------------

create or replace function private.invites_expire()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    n integer;
begin
    update public.invitations set status = 'expired'
    where status = 'pending' and expires_at <= now();
    get diagnostics n = row_count;
    return n;
end
$$;

do $$
begin
    if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
        create extension if not exists pg_cron;
        perform cron.schedule('invites-expire', '11 * * * *', 'select private.invites_expire()');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.create_invitation(text, text, text, text, jsonb, uuid, integer, integer, text),
    public.revoke_invitation(uuid), public.change_invitation_role(uuid, text), public.mark_invitation_sent(uuid),
    public.invitation_preview(text, text), public.accept_invitation(text, text), public.boot_info()
    from public, anon;
grant execute on function public.create_invitation(text, text, text, text, jsonb, uuid, integer, integer, text),
    public.revoke_invitation(uuid), public.change_invitation_role(uuid, text), public.mark_invitation_sent(uuid),
    public.accept_invitation(text, text), public.boot_info()
    to authenticated;
-- The /join web page shows the preview before anyone signs in.
grant execute on function public.invitation_preview(text, text) to anon, authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
