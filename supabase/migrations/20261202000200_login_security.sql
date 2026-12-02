-- 1-G1: login security (spec §1.26 and its additions): the security policy, two-step sign-in
-- (policy, grace, grants, recovery codes), signed-in sessions with revoke, account events, the
-- staff security overview, and session expiry. Decisions D33–D35.

-- ---------------------------------------------------------------------------
-- Policy (§1.26 §1.1): one setting, versioned like every setting
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('security_policy',
     '{"type": "object", "additionalProperties": false, "properties": {
        "two_step": {"type": "object", "additionalProperties": false, "properties": {
            "mode": {"enum": ["off", "optional", "required_some_roles", "required_everyone"]},
            "roles": {"type": "array", "items": {"type": "string", "pattern": "^[a-z][a-z0-9_]{1,39}$"}, "uniqueItems": true},
            "methods": {"type": "object", "additionalProperties": false, "properties": {
                "authenticator": {"type": "boolean"}, "email": {"type": "boolean"}, "sms": {"type": "boolean"}}},
            "grace_days": {"enum": [0, 3, 7, 14]},
            "ask_on_new_device": {"type": "boolean"},
            "reask_days": {"enum": [0, 7, 14, 30, 60, 90]}}},
        "app_lock": {"type": "object", "additionalProperties": false, "properties": {
            "mode": {"enum": ["off", "optional", "required"]},
            "max_timeout_min": {"enum": [1, 5, 15, 30]}}},
        "sessions": {"type": "object", "additionalProperties": false, "properties": {
            "absolute_days": {"enum": [7, 30, 90]},
            "idle_days": {"enum": [0, 7, 14]}}},
        "passwords": {"type": "object", "additionalProperties": false, "properties": {
            "min_length": {"type": "integer", "minimum": 8, "maximum": 64},
            "block_common": {"type": "boolean"},
            "no_reuse_last": {"type": "integer", "minimum": 0, "maximum": 10},
            "expiry_days": {"enum": [0, 90, 180]}}},
        "failed_sign_ins": {"type": "object", "additionalProperties": false, "properties": {
            "lock_after": {"type": "integer", "minimum": 3, "maximum": 10},
            "lock_minutes": {"enum": [15, 30, 60]}}},
        "screen_protection": {"type": "object", "additionalProperties": false, "properties": {
            "block_screenshots": {"type": "boolean"}}},
        "integrity": {"type": "object", "additionalProperties": false, "properties": {
            "on_fail": {"enum": ["warn", "block"]}}}}}',
     '{"two_step": {"mode": "optional", "roles": ["owner", "admin"], "methods": {"authenticator": true, "email": true, "sms": false},
       "grace_days": 7, "ask_on_new_device": true, "reask_days": 30},
       "app_lock": {"mode": "optional", "max_timeout_min": 15},
       "sessions": {"absolute_days": 30, "idle_days": 0},
       "passwords": {"min_length": 8, "block_common": true, "no_reuse_last": 0, "expiry_days": 0},
       "failed_sign_ins": {"lock_after": 5, "lock_minutes": 15},
       "screen_protection": {"block_screenshots": false},
       "integrity": {"on_fail": "warn"}}',
     'Two-step sign-in, app lock, sessions, passwords and lockout for members (§1.26).', 'security.manage');

-- Admins get the staff-security rights by default (§1.26 §7); Owners have everything.
update public.roles set permissions = permissions || array['security.view_staff', 'security.reset_2fa', 'security.sign_out_others']
where key = 'admin' and not ('security.view_staff' = any (permissions));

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
            'discounts.approve', 'audit.view', 'config.branches', 'config.roles',
            'config.terminology', 'config.modules', 'config.branding', 'settings.language',
            'security.view_staff', 'security.reset_2fa', 'security.sign_out_others'], true, 'admin'),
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

-- ---------------------------------------------------------------------------
-- Second factors: grants (email / SMS codes, recovery codes) and recovery codes
-- ---------------------------------------------------------------------------

-- lint: platform-table mfa_session_grants
create table public.mfa_session_grants (
    session_id uuid not null,
    user_id uuid not null references auth.users (id) on delete cascade,
    method text not null check (method in ('email', 'sms', 'recovery')),
    verified_at timestamptz not null default now(),
    primary key (session_id, method)
);
alter table public.mfa_session_grants enable row level security;

-- lint: platform-table mfa_recovery_codes
create table public.mfa_recovery_codes (
    user_id uuid not null references auth.users (id) on delete cascade,
    code_hash text not null,
    used_at timestamptz,
    created_at timestamptz not null default now(),
    primary key (user_id, code_hash)
);
alter table public.mfa_recovery_codes enable row level security;

-- Account events of a person, across institutions (§1.26 §7). Institution actions also go to audit_log.
-- lint: platform-table user_events
create table public.user_events (
    id bigint generated always as identity primary key,
    user_id uuid not null references auth.users (id) on delete cascade,
    actor_id uuid references auth.users (id),
    action text not null check (action ~ '^[a-z_]+$'),
    details jsonb not null default '{}',
    at timestamptz not null default now()
);
create index user_events_user_idx on public.user_events (user_id, at desc);
alter table public.user_events enable row level security;
-- lint: platform-policy user_events_select_own
create policy user_events_select_own on public.user_events for select to authenticated
    using (user_id = (select auth.uid()));

-- Signed-in sessions (§1.26 §5): never the full IP, only a prefix.
-- lint: platform-table user_sessions
create table public.user_sessions (
    session_id uuid primary key,
    user_id uuid not null references auth.users (id) on delete cascade,
    device_key text check (device_key is null or length(device_key) <= 200),
    label text check (label is null or length(label) <= 120),
    platform text not null default 'android' check (platform in ('android', 'web')),
    app_version text check (app_version is null or length(app_version) <= 40),
    ip_prefix text check (ip_prefix is null or length(ip_prefix) <= 60),
    created_at timestamptz not null default now(),
    last_seen_at timestamptz not null default now(),
    mfa_at timestamptz,
    revoked_at timestamptz,
    revoked_by uuid references auth.users (id),
    revoke_reason text check (revoke_reason is null or revoke_reason in (
        'signed_out', 'signed_out_elsewhere', 'admin', 'expired', 'idle', 'not_me', 'password_changed'))
);
create index user_sessions_user_idx on public.user_sessions (user_id, last_seen_at desc);
alter table public.user_sessions enable row level security;
-- lint: platform-policy user_sessions_select_own
create policy user_sessions_select_own on public.user_sessions for select to authenticated
    using (user_id = (select auth.uid()));

revoke all on public.mfa_session_grants, public.mfa_recovery_codes, public.user_events, public.user_sessions
    from anon, authenticated;
grant select on public.user_events to authenticated;
grant select (session_id, device_key, label, platform, app_version, ip_prefix, created_at, last_seen_at, mfa_at,
    revoked_at, revoke_reason) on public.user_sessions to authenticated;

create or replace function private.user_event(p_user_id uuid, p_action text, p_details jsonb default '{}')
returns void
language sql
security definer
set search_path = ''
as $$
    insert into public.user_events (user_id, actor_id, action, details) values (p_user_id, auth.uid(), p_action, coalesce(p_details, '{}'))
$$;

create or replace function private.current_session_id()
returns uuid
language sql
stable
set search_path = ''
as $$
    select nullif(auth.jwt() ->> 'session_id', '')::uuid
$$;

-- ---------------------------------------------------------------------------
-- Policy checks: mfa_satisfied() with roles, grace and re-ask; revoked sessions see nothing
-- ---------------------------------------------------------------------------

-- Does the policy of this institution ask this member for two-step sign-in, and since when?
create or replace function private.mfa_required_since(p_institution_id uuid, p_user_id uuid)
returns timestamptz
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    policy jsonb := private.setting(p_institution_id, 'security_policy') -> 'two_step';
    legacy jsonb := (select value from public.app_settings where institution_id = p_institution_id and key = 'security_2fa_required_roles');
    m public.memberships;
    since timestamptz;
begin
    select * into m from public.memberships where institution_id = p_institution_id and user_id = p_user_id and status = 'active';
    if m.id is null then
        return null;
    end if;
    -- the older single key (1-B) still counts, without grace
    if legacy ? m.role_key then
        return '-infinity';
    end if;
    if policy ->> 'mode' = 'required_everyone'
       or (policy ->> 'mode' = 'required_some_roles' and (policy -> 'roles') ? m.role_key) then
        since := greatest(coalesce(m.joined_at, m.created_at),
            (select updated_at from public.app_settings where institution_id = p_institution_id and key = 'security_policy'));
        return since + make_interval(days => coalesce((policy ->> 'grace_days')::int, 7));
    end if;
    return null;
end
$$;

create or replace function public.mfa_satisfied()
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    required_from timestamptz;
    reask integer;
begin
    if inst is null then
        return true;
    end if;
    required_from := private.mfa_required_since(inst, auth.uid());
    if required_from is null or required_from > now() then
        return true; -- not required, or still in the grace period
    end if;
    if coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2' then
        return true;
    end if;
    reask := coalesce((private.setting(inst, 'security_policy') #>> '{two_step,reask_days}')::int, 30);
    return exists (
        select 1 from public.mfa_session_grants g
        where g.session_id = private.current_session_id() and g.user_id = auth.uid()
          and (reask = 0 or g.verified_at > now() - make_interval(days => reask)));
end
$$;

-- A revoked session sees nothing, even before its access token runs out (§1.26 §5, 60 s target).
create or replace function public.is_active_member()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.current_role_key() is not null
       and public.institution_readable()
       and not exists (select 1 from public.user_sessions s
                       where s.session_id = private.current_session_id() and s.revoked_at is not null)
       and public.mfa_satisfied()
$$;

-- What the app needs to show: required? from when? enrolled methods? (§1.26 §3)
create or replace function public.my_security_status()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'required_from', private.mfa_required_since(public.current_institution_id(), auth.uid()),
        'satisfied', public.mfa_satisfied(),
        'aal', coalesce(auth.jwt() ->> 'aal', 'aal1'),
        'recovery_codes_left', (select count(*) from public.mfa_recovery_codes where user_id = auth.uid() and used_at is null),
        'policy', private.setting(public.current_institution_id(), 'security_policy'))
$$;

-- ---------------------------------------------------------------------------
-- Recovery codes: 10 × xxxxx-xxxxx, shown once, hashes only
-- ---------------------------------------------------------------------------

create or replace function public.make_recovery_codes()
returns text[]
language plpgsql
security definer
set search_path = ''
as $$
declare
    codes text[] := '{}';
    raw text;
begin
    if auth.uid() is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    -- only right after the authenticator check (the app asks for the password before)
    if coalesce(auth.jwt() ->> 'aal', 'aal1') <> 'aal2' then
        raise exception 'Confirm with your authenticator first.' using errcode = '42501';
    end if;
    delete from public.mfa_recovery_codes where user_id = auth.uid();
    for i in 1..10 loop
        raw := lower(private.random_invite_code() || substr(private.random_invite_code(), 1, 2));
        codes := codes || (substr(raw, 1, 5) || '-' || substr(raw, 6, 5));
        insert into public.mfa_recovery_codes (user_id, code_hash) values (auth.uid(), private.sha256_hex(substr(raw, 1, 10)));
    end loop;
    perform private.user_event(auth.uid(), 'mfa_recovery_codes_made');
    return codes;
end
$$;

-- A recovery code is one second factor for this session (§1.26 §3). Five wrong tries → 15 minutes.
create or replace function public.use_recovery_code(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    uid uuid := auth.uid();
    sid uuid := private.current_session_id();
    clean text := lower(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
    left_count integer;
begin
    if uid is null or sid is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    if (select count(*) from public.user_events
        where user_id = uid and action = 'mfa_code_wrong' and at > now() - interval '15 minutes') >= 5 then
        raise exception 'Too many wrong codes. Wait 15 minutes and try again.' using errcode = '54000';
    end if;
    update public.mfa_recovery_codes set used_at = now()
    where user_id = uid and code_hash = private.sha256_hex(clean) and used_at is null;
    if not found then
        perform private.user_event(uid, 'mfa_code_wrong', jsonb_build_object('method', 'recovery'));
        return jsonb_build_object('ok', false, 'message', 'That code didn''t work.');
    end if;
    insert into public.mfa_session_grants (session_id, user_id, method) values (sid, uid, 'recovery')
    on conflict (session_id, method) do update set verified_at = now();
    update public.user_sessions set mfa_at = now() where session_id = sid;
    perform private.user_event(uid, 'recovery_used');
    select count(*) into left_count from public.mfa_recovery_codes where user_id = uid and used_at is null;
    return jsonb_build_object('ok', true, 'codes_left', left_count);
end
$$;

-- ---------------------------------------------------------------------------
-- Sessions: report, list, revoke (§1.26 §5)
-- ---------------------------------------------------------------------------

-- First three IPv4 octets or the IPv6 /48 of the caller, never the full address.
create or replace function private.request_ip_prefix()
returns text
language plpgsql
stable
set search_path = ''
as $$
declare
    headers jsonb := nullif(current_setting('request.headers', true), '')::jsonb;
    ip text := btrim(split_part(coalesce(headers ->> 'x-forwarded-for', headers ->> 'x-real-ip', ''), ',', 1));
begin
    if ip ~ '^\d+\.\d+\.\d+\.\d+$' then
        return regexp_replace(ip, '\.\d+$', '.0/24');
    elsif ip like '%:%' then
        return array_to_string((string_to_array(ip, ':'))[1:3], ':') || '::/48';
    end if;
    return null;
exception when others then
    return null;
end
$$;

-- The app reports its session at sign-in and on foreground (at most every few minutes).
create or replace function public.report_app_session(
    p_device_key text, p_label text, p_platform text default 'android', p_app_version text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    uid uuid := auth.uid();
    sid uuid := private.current_session_id();
    is_new_device boolean;
    s public.user_sessions;
begin
    if uid is null or sid is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    select * into s from public.user_sessions where session_id = sid;
    if s.revoked_at is not null then
        return jsonb_build_object('revoked', true, 'message', 'You were signed out because the session ended. Please sign in again.');
    end if;
    is_new_device := s.session_id is null and p_device_key is not null and not exists (
        select 1 from public.user_sessions where user_id = uid and device_key = p_device_key);
    insert into public.user_sessions (session_id, user_id, device_key, label, platform, app_version, ip_prefix, last_seen_at)
    values (sid, uid, left(p_device_key, 200), left(p_label, 120), coalesce(p_platform, 'android'), left(p_app_version, 40),
            private.request_ip_prefix(), now())
    on conflict (session_id) do update set last_seen_at = now(), app_version = excluded.app_version,
        label = coalesce(excluded.label, user_sessions.label), ip_prefix = coalesce(excluded.ip_prefix, user_sessions.ip_prefix);
    -- a sign-in on a new phone: tell the person in each institution they are in (§1.26 §6)
    if is_new_device and exists (select 1 from public.user_sessions where user_id = uid and session_id <> sid) then
        perform private.user_event(uid, 'new_device', jsonb_build_object('label', p_label));
        perform private.notify_i18n(m.institution_id, uid, 'security',
            jsonb_build_object(
                'en', jsonb_build_object('title', 'New sign-in on ' || coalesce(p_label, 'a phone'),
                                         'body', 'Not you? Open the app to secure your account.'),
                'bn', jsonb_build_object('title', coalesce(p_label, 'একটি ফোন') || '-এ নতুন সাইন-ইন',
                                         'body', 'আপনি না হলে অ্যাপ খুলে অ্যাকাউন্ট সুরক্ষিত করুন।')),
            jsonb_build_object('session_id', sid), 'new-device:' || sid, true)
        from public.memberships m where m.user_id = uid and m.status = 'active';
    end if;
    return jsonb_build_object('revoked', false, 'new_device', is_new_device);
end
$$;

-- Stop sessions: rows are stamped at once (is_active_member then refuses them); refresh tokens are
-- deleted where the database role may, otherwise by the revoke-session function (D34).
create or replace function private.revoke_sessions(p_user_id uuid, p_session_ids uuid[], p_reason text)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    n integer;
begin
    update public.user_sessions set revoked_at = now(), revoked_by = auth.uid(), revoke_reason = p_reason
    where user_id = p_user_id and revoked_at is null and (p_session_ids is null or session_id = any (p_session_ids));
    get diagnostics n = row_count;
    begin
        execute 'delete from auth.sessions where user_id = $1 and ($2::uuid[] is null or id = any ($2))'
            using p_user_id, p_session_ids;
    exception when others then
        null; -- not allowed here: the access tokens are refused anyway, and expire within the hour
    end;
    -- their phones stop getting pushes
    delete from public.push_tokens t where t.user_id = p_user_id and t.device_id in (
        select s.device_key from public.user_sessions s
        where s.user_id = p_user_id and s.revoked_at is not null and (p_session_ids is null or s.session_id = any (p_session_ids)));
    return n;
end
$$;

create or replace function public.my_sessions()
returns setof public.user_sessions
language sql
stable
security definer
set search_path = ''
as $$
    select * from public.user_sessions where user_id = auth.uid() and revoked_at is null order by last_seen_at desc
$$;

-- Sign out one of my sessions, or all the others (§1.26 §5).
create or replace function public.revoke_my_sessions(p_session_id uuid default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    targets uuid[];
    n integer;
begin
    if auth.uid() is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    select array_agg(session_id) into targets from public.user_sessions
    where user_id = auth.uid() and revoked_at is null
      and (case when p_session_id is null then session_id is distinct from private.current_session_id()
                else session_id = p_session_id end);
    if targets is null then
        return 0;
    end if;
    n := private.revoke_sessions(auth.uid(), targets, 'signed_out_elsewhere');
    perform private.user_event(auth.uid(), 'session_revoked', jsonb_build_object('count', n));
    return n;
end
$$;

-- "This wasn't me" (§1.26 §6): every session ends, a new password is required, admins are told.
create or replace function public.report_not_me()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    uid uuid := auth.uid();
    who text;
begin
    if uid is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    select coalesce(full_name, email, 'Someone') into who from public.profiles where id = uid;
    perform private.revoke_sessions(uid, null, 'not_me');
    update public.profiles set must_change_password = true where id = uid;
    perform private.user_event(uid, 'suspicious_reported');
    perform private.notify_i18n(m.institution_id, a.user_id, 'security',
        jsonb_build_object(
            'en', jsonb_build_object('title', who || ' reported a sign-in that wasn''t them'),
            'bn', jsonb_build_object('title', who || ' জানিয়েছেন একটি সাইন-ইন তাঁর ছিল না')),
        jsonb_build_object('user_id', uid), 'not-me:' || uid || ':' || to_char(now(), 'YYYYMMDDHH24MI'), true)
    from public.memberships m
    join public.memberships a on a.institution_id = m.institution_id and a.status = 'active' and a.user_id <> uid
    join public.roles r on r.institution_id = a.institution_id and r.key = a.role_key
    where m.user_id = uid and m.status = 'active'
      and ('*' = any (r.permissions) or 'security.view_staff' = any (r.permissions));
end
$$;

-- ---------------------------------------------------------------------------
-- Admin actions on a member (§1.26 §7)
-- ---------------------------------------------------------------------------

create or replace function private.check_member_target(p_user_id uuid, p_perm text)
returns public.memberships
language plpgsql
security definer
set search_path = ''
as $$
declare
    m public.memberships;
begin
    if not public.can_write() or not public.has_permission(p_perm) then
        raise exception 'You don''t have permission to do this.' using errcode = '42501';
    end if;
    select * into m from public.memberships
    where institution_id = public.current_institution_id() and user_id = p_user_id and status in ('active', 'deactivated');
    if m.id is null then
        raise exception 'This person is not a member here.' using errcode = 'P0002';
    end if;
    if p_user_id = auth.uid() then
        raise exception 'Use your own security page for your account.' using errcode = '22023';
    end if;
    if m.role_key = 'owner' and public.current_role_key() <> 'owner' then
        raise exception 'Only an Owner can do this for an Owner.' using errcode = '42501';
    end if;
    return m;
end
$$;

-- Sign a member out of the sessions that work in this institution (§1.26 additions: only those).
create or replace function public.sign_out_member(p_user_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    targets uuid[];
    n integer := 0;
begin
    perform private.check_member_target(p_user_id, 'security.sign_out_others');
    select array_agg(s.session_id) into targets
    from public.user_sessions s join public.session_context c on c.session_id = s.session_id
    where s.user_id = p_user_id and s.revoked_at is null and c.institution_id = inst;
    if targets is not null then
        n := private.revoke_sessions(p_user_id, targets, 'admin');
    end if;
    perform private.audit(inst, 'security.sign_out', 'member', p_user_id::text, null, jsonb_build_object('sessions', n));
    perform private.user_event(p_user_id, 'session_revoked', jsonb_build_object('by_admin', true, 'count', n));
    return n;
end
$$;

-- Reset two-step sign-in: the person sets it up again at the next sign-in (§1.26 §3 Lost phone).
create or replace function public.reset_member_two_step(p_user_id uuid, p_sign_out boolean default true)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    m public.memberships;
begin
    m := private.check_member_target(p_user_id, 'security.reset_2fa');
    -- an account in other institutions too: only the platform may reset it (as for passwords, §1.7 additions)
    if exists (select 1 from public.memberships where user_id = p_user_id and status = 'active' and institution_id <> inst) then
        raise exception 'This person also uses other institutions. They can reset it with their recovery codes, or ask support.'
            using errcode = '42501';
    end if;
    begin
        execute 'delete from auth.mfa_factors where user_id = $1' using p_user_id;
    exception when others then
        null; -- removed by the platform function where the database role may not
    end;
    delete from public.mfa_recovery_codes where user_id = p_user_id;
    delete from public.mfa_session_grants where user_id = p_user_id;
    if p_sign_out then
        perform private.revoke_sessions(p_user_id, null, 'admin');
    end if;
    perform private.audit(inst, 'security.reset_2fa', 'member', p_user_id::text, null, jsonb_build_object('signed_out', p_sign_out));
    perform private.user_event(p_user_id, 'mfa_reset');
    perform private.notify_i18n(inst, p_user_id, 'security',
        '{"en": {"title": "Your two-step sign-in was reset", "body": "Set it up again at your next sign-in."},
          "bn": {"title": "আপনার দুই ধাপের সাইন-ইন রিসেট করা হয়েছে", "body": "পরের সাইন-ইনে আবার চালু করুন।"}}',
        '{}', null, true);
end
$$;

-- Staff security tab (§1.26 §7): per member, without lead data.
create or replace function public.staff_security()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    rows jsonb;
begin
    if not public.has_permission('security.view_staff') then
        raise exception 'You don''t have permission to see staff security.' using errcode = '42501';
    end if;
    with members as (
        select m.user_id, m.role_key, p.full_name, p.email,
               private.mfa_required_since(inst, m.user_id) as required_from,
               (select count(*) from public.mfa_recovery_codes c where c.user_id = m.user_id and c.used_at is null) as codes,
               (select count(*) from public.user_sessions s join public.session_context sc on sc.session_id = s.session_id
                where s.user_id = m.user_id and s.revoked_at is null and sc.institution_id = inst) as sessions_here,
               (select count(*) from public.user_sessions s
                where s.user_id = m.user_id and s.revoked_at is null) as sessions_all,
               (select max(s.last_seen_at) from public.user_sessions s where s.user_id = m.user_id) as last_seen,
               (select max(s.mfa_at) from public.user_sessions s where s.user_id = m.user_id) as last_mfa
        from public.memberships m join public.profiles p on p.id = m.user_id
        where m.institution_id = inst and m.status = 'active'
    )
    select jsonb_build_object(
        'members', coalesce(jsonb_agg(jsonb_build_object(
            'user_id', user_id, 'name', coalesce(full_name, email), 'role_key', role_key,
            'two_step_required_from', required_from, 'recovery_codes_left', codes,
            'sessions', sessions_here, 'other_sessions', sessions_all - sessions_here,
            'last_seen_at', last_seen,
            'meets_rules', required_from is null or required_from > now() or last_mfa is not null or codes > 0)
            order by coalesce(full_name, email)), '[]'),
        'meeting', count(*) filter (where required_from is null or required_from > now() or last_mfa is not null or codes > 0),
        'total', count(*))
    into rows
    from members;
    return rows;
end
$$;

-- ---------------------------------------------------------------------------
-- Session expiry (cron `session-expiry`, 17 * * * *): absolute and idle limits of the institution
-- the session works in. Idle: writes nothing.
-- ---------------------------------------------------------------------------

create or replace function private.session_expiry()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    r record;
    n integer := 0;
begin
    for r in
        select s.user_id, s.session_id,
               case when s.created_at < now() - make_interval(days => coalesce((p #>> '{sessions,absolute_days}')::int, 30))
                    then 'expired' else 'idle' end as reason
        from public.user_sessions s
        left join public.session_context c on c.session_id = s.session_id
        cross join lateral (select private.setting(c.institution_id, 'security_policy') as p) pol
        where s.revoked_at is null
          and (s.created_at < now() - make_interval(days => coalesce((p #>> '{sessions,absolute_days}')::int, 30))
               or (coalesce((p #>> '{sessions,idle_days}')::int, 0) > 0
                   and s.last_seen_at < now() - make_interval(days => (p #>> '{sessions,idle_days}')::int)))
        limit 1000
    loop
        n := n + private.revoke_sessions(r.user_id, array[r.session_id], r.reason);
    end loop;
    return n;
end
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('session-expiry', '17 * * * *', 'select private.session_expiry()');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.my_security_status(), public.make_recovery_codes(), public.use_recovery_code(text),
    public.report_app_session(text, text, text, text), public.my_sessions(), public.revoke_my_sessions(uuid),
    public.report_not_me(), public.sign_out_member(uuid), public.reset_member_two_step(uuid, boolean),
    public.staff_security()
    from public, anon;
grant execute on function public.my_security_status(), public.make_recovery_codes(), public.use_recovery_code(text),
    public.report_app_session(text, text, text, text), public.my_sessions(), public.revoke_my_sessions(uuid),
    public.report_not_me(), public.sign_out_member(uuid), public.reset_member_two_step(uuid, boolean),
    public.staff_security()
    to authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
