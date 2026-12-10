-- My account (spec §1.7 §1.7, §1.9, §1.10; D226): save my profile, record a password change,
-- turn off my own two-step sign-in, and delete my account.

alter table public.profiles add column if not exists deleted_at timestamptz;
comment on column public.profiles.deleted_at is 'Set when the person deleted their account (§1.10); the row stays as "Deleted user".';

-- ---------------------------------------------------------------------------
-- Profile: name, mobile and WhatsApp number (§1.9)
-- ---------------------------------------------------------------------------
create or replace function public.update_my_profile(p_full_name text, p_phone text, p_whatsapp text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    uid uuid := auth.uid();
    v_name text := btrim(coalesce(p_full_name, ''));
    v_phone text := nullif(btrim(coalesce(p_phone, '')), '');
    v_wa text := nullif(btrim(coalesce(p_whatsapp, '')), '');
    p public.profiles;
begin
    if uid is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    if length(v_name) < 2 or length(v_name) > 120 then
        raise exception 'Write your full name (2 to 120 letters).' using errcode = '22023';
    end if;
    if v_phone is not null then
        v_phone := public.bd_mobile(v_phone);
        if v_phone is null then
            raise exception 'Write your mobile number, like 01711-000000.' using errcode = '22023';
        end if;
    end if;
    if v_wa is not null and v_wa !~ '^\+[1-9][0-9]{7,14}$' then
        v_wa := public.bd_mobile(v_wa);
        if v_wa is null then
            raise exception 'That WhatsApp number doesn''t look right. Write a Bangladesh mobile number, like 01XXXXXXXXX.'
                using errcode = '22023';
        end if;
    end if;
    begin
        update public.profiles set full_name = v_name, phone = v_phone, whatsapp_number = v_wa
        where id = uid and deleted_at is null
        returning * into p;
    exception when unique_violation then
        raise exception 'This number belongs to someone else. Each person needs their own number.' using errcode = '23505';
    end;
    if p.id is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    return jsonb_build_object('full_name', p.full_name, 'email', p.email, 'phone', p.phone, 'whatsapp_number', p.whatsapp_number);
end
$$;

create or replace function public.my_profile()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('full_name', p.full_name, 'email', p.email, 'phone', p.phone, 'whatsapp_number', p.whatsapp_number)
    from public.profiles p where p.id = auth.uid()
$$;

-- ---------------------------------------------------------------------------
-- Password check without a new sign-in (the session and its second factor stay as they are).
-- Five wrong tries in 15 minutes → wait. An account with no password (SMS-code sign-in only) passes.
-- ---------------------------------------------------------------------------
create or replace function private.password_ok(p_user_id uuid, p_password text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    stored text;
begin
    if (select count(*) from public.user_events
        where user_id = p_user_id and action = 'password_wrong' and at > now() - interval '15 minutes') >= 5 then
        raise exception 'Too many wrong passwords. Wait 15 minutes and try again.' using errcode = '54000';
    end if;
    select u.encrypted_password into stored from auth.users u where u.id = p_user_id;
    if coalesce(stored, '') = '' then
        return true;
    end if;
    if extensions.crypt(coalesce(p_password, ''), stored) = stored then
        return true;
    end if;
    perform private.user_event(p_user_id, 'password_wrong');
    return false;
end
$$;

create or replace function public.check_my_password(p_password text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
    if auth.uid() is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    return private.password_ok(auth.uid(), p_password);
end
$$;

-- ---------------------------------------------------------------------------
-- Password changed in Auth (§1.7 §1.7): clears "must change", logs it, and can end my other sessions.
-- ---------------------------------------------------------------------------
create or replace function public.password_changed(p_sign_out_others boolean default false)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    uid uuid := auth.uid();
    others uuid[];
    n integer := 0;
begin
    if uid is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    update public.profiles set must_change_password = false where id = uid and must_change_password;
    if p_sign_out_others then
        select array_agg(session_id) into others from public.user_sessions
        where user_id = uid and revoked_at is null and session_id is distinct from private.current_session_id();
        if others is not null then
            n := private.revoke_sessions(uid, others, 'password_changed');
        end if;
    end if;
    perform private.user_event(uid, 'password_changed', jsonb_build_object('signed_out_others', n));
    return n;
end
$$;

-- ---------------------------------------------------------------------------
-- Turning my own two-step sign-in off (§1.26 §3): only where no institution of mine requires it.
-- The app removes the authenticator in Auth afterwards (that needs the aal2 session).
-- ---------------------------------------------------------------------------
create or replace function public.mfa_turned_off()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    uid uuid := auth.uid();
    inst_name text;
begin
    if uid is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    select i.name into inst_name
    from public.memberships m join public.institutions i on i.id = m.institution_id
    where m.user_id = uid and m.status = 'active' and private.mfa_required_since(m.institution_id, uid) is not null
    limit 1;
    if inst_name is not null then
        raise exception '% needs two-step sign-in for you, so it cannot be turned off.', inst_name using errcode = '42501';
    end if;
    delete from public.mfa_recovery_codes where user_id = uid;
    delete from public.mfa_session_grants where user_id = uid;
    perform private.user_event(uid, 'mfa_disabled');
end
$$;

-- ---------------------------------------------------------------------------
-- Delete my account (§1.10). The app checks the password first. Leads, calls, notes and payments stay
-- with the institution under "Deleted user"; my leads become unassigned. The password is checked here.
-- ---------------------------------------------------------------------------
create or replace function public.delete_my_account(p_password text, p_reason text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    uid uuid := auth.uid();
    blocker text;
    unassigned integer := 0;
    n integer;
    auth_done boolean := true;
    m record;
begin
    if uid is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    if exists (select 1 from public.profiles where id = uid and deleted_at is not null) then
        raise exception 'This account is already deleted.' using errcode = '55000';
    end if;
    if not private.password_ok(uid, p_password) then
        -- an answer, not an error, so the wrong try is counted
        return jsonb_build_object('deleted', false, 'wrong_password', true);
    end if;
    -- the last owner, or the account holder, of an institution must hand it over first
    select i.name into blocker
    from public.memberships mm join public.institutions i on i.id = mm.institution_id
    where mm.user_id = uid and mm.status = 'active' and mm.role_key = 'owner'
      and not exists (select 1 from public.memberships o
                      where o.institution_id = mm.institution_id and o.role_key = 'owner' and o.status = 'active'
                        and o.user_id <> uid)
    limit 1;
    if blocker is not null then
        raise exception 'You are the only Owner of %. Make someone else Owner first.', blocker using errcode = '55000';
    end if;
    select i.name into blocker from public.institutions i where i.account_owner_id = uid limit 1;
    if blocker is not null then
        raise exception 'You hold the account of %. Transfer the ownership first.', blocker using errcode = '55000';
    end if;

    -- my leads become unassigned; my team members lose me as team lead
    perform set_config('app.lead_reassign_bypass', 'on', true);
    for m in select institution_id from public.memberships where user_id = uid loop
        update public.leads set assigned_to = null, assignment_method = null
        where institution_id = m.institution_id and assigned_to = uid;
        get diagnostics n = row_count;
        unassigned := unassigned + n;
    end loop;
    perform set_config('app.lead_reassign_bypass', 'off', true);

    perform set_config('app.bypass_membership_guard', 'on', true);
    update public.memberships set team_lead_id = null where team_lead_id = uid;
    update public.memberships set status = 'removed' where user_id = uid and status <> 'removed';
    perform set_config('app.bypass_membership_guard', 'off', true);

    -- personal things go
    perform private.revoke_sessions(uid, null, 'signed_out');
    delete from public.push_tokens where user_id = uid;
    delete from public.push_devices where user_id = uid;
    delete from public.notifications where user_id = uid;
    delete from public.notification_prefs where user_id = uid;
    delete from public.lead_stars where user_id = uid;
    delete from public.saved_filters where owner_id = uid and not is_shared;
    delete from public.call_sync_devices where user_id = uid;
    delete from public.mfa_recovery_codes where user_id = uid;
    delete from public.mfa_session_grants where user_id = uid;

    update public.profiles
    set full_name = 'Deleted user', email = null, phone = null, whatsapp_number = null, avatar_url = null,
        must_change_password = false, last_institution_id = null, deleted_at = now()
    where id = uid;

    -- the login: a dead email, no password, banned, no identities or factors. Where the database role may
    -- not touch auth, the platform finishes it (the event says so).
    begin
        execute 'update auth.users set email = ''deleted-'' || id || ''@deleted.invalid'', phone = null,
                 encrypted_password = '''', banned_until = ''infinity'', raw_user_meta_data = ''{}'' where id = $1'
            using uid;
        execute 'delete from auth.identities where user_id = $1' using uid;
        execute 'delete from auth.mfa_factors where user_id = $1' using uid;
    exception when others then
        auth_done := false;
    end;

    perform private.user_event(uid, 'account_deleted', jsonb_build_object(
        'reason', left(nullif(btrim(coalesce(p_reason, '')), ''), 500),
        'leads_unassigned', unassigned,
        'login_closed', auth_done));
    return jsonb_build_object('deleted', true, 'leads_unassigned', unassigned, 'login_closed', auth_done);
end
$$;

revoke execute on function public.update_my_profile(text, text, text), public.my_profile(), public.password_changed(boolean),
    public.mfa_turned_off(), public.delete_my_account(text, text), public.check_my_password(text) from public, anon;
grant execute on function public.update_my_profile(text, text, text), public.my_profile(), public.password_changed(boolean),
    public.mfa_turned_off(), public.delete_my_account(text, text), public.check_my_password(text) to authenticated;
revoke execute on function private.password_ok(uuid, text) from public, anon, authenticated;
