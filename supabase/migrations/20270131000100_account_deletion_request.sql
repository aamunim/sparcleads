-- Account deletion without signing in (§1.10, D300; a Google Play requirement): the public page
-- /delete-account. "I can't sign in" leaves a request that platform staff with platform.delete decide
-- in the console; the person's account is shared by every institution, so no single institution's
-- admin can delete it. The closing steps of delete_my_account move to private.close_account, which
-- both paths use.

-- lint: platform-table account_deletion_requests
create table public.account_deletion_requests (
    id uuid primary key default gen_random_uuid(),
    name text not null check (char_length(name) between 1 and 120),
    contact text not null check (char_length(contact) between 5 and 120),
    note text check (char_length(note) <= 500),
    user_id uuid references auth.users (id) on delete set null,
    status text not null default 'open' check (status in ('open', 'deleted', 'rejected')),
    decided_by uuid references auth.users (id) on delete set null,
    decided_at timestamptz,
    decision_note text check (char_length(decision_note) <= 500),
    created_at timestamptz not null default now()
);
create index account_deletion_requests_open_idx on public.account_deletion_requests (status, created_at desc);
alter table public.account_deletion_requests enable row level security;
revoke all on public.account_deletion_requests from anon, authenticated;

create or replace function private.close_account(p_uid uuid, p_reason text, p_self boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    blocker text;
    unassigned integer := 0;
    n integer;
    auth_done boolean := true;
    m record;
begin
    if exists (select 1 from public.profiles where id = p_uid and deleted_at is not null) then
        raise exception 'This account is already deleted.' using errcode = '55000';
    end if;
    -- the last owner, or the account holder, of an institution must hand it over first
    select i.name into blocker
    from public.memberships mm join public.institutions i on i.id = mm.institution_id
    where mm.user_id = p_uid and mm.status = 'active' and mm.role_key = 'owner'
      and not exists (select 1 from public.memberships o
                      where o.institution_id = mm.institution_id and o.role_key = 'owner' and o.status = 'active'
                        and o.user_id <> p_uid)
    limit 1;
    if blocker is not null then
        raise exception '% the only Owner of %. Make someone else Owner first.',
            case when p_self then 'You are' else 'This person is' end, blocker
            using errcode = '55000';
    end if;
    select i.name into blocker from public.institutions i where i.account_owner_id = p_uid limit 1;
    if blocker is not null then
        raise exception '% the account of %. Transfer the ownership first.',
            case when p_self then 'You hold' else 'This person holds' end, blocker using errcode = '55000';
    end if;

    -- my leads become unassigned; my team members lose me as team lead
    perform set_config('app.lead_reassign_bypass', 'on', true);
    for m in select institution_id from public.memberships where user_id = p_uid loop
        update public.leads set assigned_to = null, assignment_method = null
        where institution_id = m.institution_id and assigned_to = p_uid;
        get diagnostics n = row_count;
        unassigned := unassigned + n;
    end loop;
    perform set_config('app.lead_reassign_bypass', 'off', true);

    perform set_config('app.bypass_membership_guard', 'on', true);
    update public.memberships set team_lead_id = null where team_lead_id = p_uid;
    update public.memberships set status = 'removed' where user_id = p_uid and status <> 'removed';
    perform set_config('app.bypass_membership_guard', 'off', true);

    -- personal things go
    perform private.revoke_sessions(p_uid, null, 'signed_out');
    delete from public.push_tokens where user_id = p_uid;
    delete from public.push_devices where user_id = p_uid;
    delete from public.notifications where user_id = p_uid;
    delete from public.notification_prefs where user_id = p_uid;
    delete from public.lead_stars where user_id = p_uid;
    delete from public.saved_filters where owner_id = p_uid and not is_shared;
    delete from public.call_sync_devices where user_id = p_uid;
    delete from public.mfa_recovery_codes where user_id = p_uid;
    delete from public.mfa_session_grants where user_id = p_uid;

    update public.profiles
    set full_name = 'Deleted user', email = null, phone = null, whatsapp_number = null, avatar_url = null,
        must_change_password = false, last_institution_id = null, deleted_at = now()
    where id = p_uid;

    -- the login: a dead email, no password, banned, no identities or factors. Where the database role may
    -- not touch auth, the platform finishes it (the event says so).
    begin
        execute 'update auth.users set email = ''deleted-'' || id || ''@deleted.invalid'', phone = null,
                 encrypted_password = '''', banned_until = ''infinity'', raw_user_meta_data = ''{}'' where id = $1'
            using p_uid;
        execute 'delete from auth.identities where user_id = $1' using p_uid;
        execute 'delete from auth.mfa_factors where user_id = $1' using p_uid;
    exception when others then
        auth_done := false;
    end;

    perform private.user_event(p_uid, 'account_deleted', jsonb_build_object(
        'reason', left(nullif(btrim(coalesce(p_reason, '')), ''), 500),
        'leads_unassigned', unassigned,
        'login_closed', auth_done));
    return jsonb_build_object('deleted', true, 'leads_unassigned', unassigned, 'login_closed', auth_done);
end
$$;
revoke execute on function private.close_account(uuid, text, boolean) from public, anon, authenticated;

create or replace function public.delete_my_account(p_password text, p_reason text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    uid uuid := auth.uid();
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
    return private.close_account(uid, p_reason, true);
end
$$;

-- The public form. The answer never says whether an account matched.
create or replace function public.request_account_deletion(p_name text, p_contact text, p_note text default null)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_name text := left(btrim(coalesce(p_name, '')), 120);
    v_contact text := left(btrim(coalesce(p_contact, '')), 120);
    v_email text := private.contact_norm('email', p_contact);
    v_phone text := private.contact_norm('phone', p_contact);
    who uuid;
    matches integer;
begin
    if v_name = '' or char_length(v_contact) < 5 then
        raise exception 'Write your name and the email or phone of the account.' using errcode = '22023';
    end if;
    -- one at a time, so two sends cannot both pass the limits
    perform pg_advisory_xact_lock(hashtext('account_deletion_requests'));
    if (select count(*) from public.account_deletion_requests
        where lower(contact) = lower(v_contact) and created_at > now() - interval '1 day') >= 3 then
        raise exception 'We already have your request. We will answer it.' using errcode = '54000';
    end if;
    if (select count(*) from public.account_deletion_requests where created_at > now() - interval '1 day') >= 200 then
        raise exception 'Too many requests today. Try again tomorrow.' using errcode = '54000';
    end if;
    select count(*), (array_agg(p.id))[1] into matches, who from public.profiles p
    where p.deleted_at is null and (lower(p.email) = v_email or private.contact_norm('phone', p.phone) = v_phone);
    insert into public.account_deletion_requests (name, contact, note, user_id)
    values (v_name, v_contact, left(nullif(btrim(coalesce(p_note, '')), ''), 500), case when matches = 1 then who end);
    return true;
end
$$;

-- Open requests first, then the last 50 decided ones.
create or replace function public.platform_account_deletions()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.delete') then
        raise exception 'You don''t have permission to delete accounts.' using errcode = '42501';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object(
            'id', r.id, 'name', r.name, 'contact', r.contact, 'note', r.note, 'status', r.status,
            'created_at', r.created_at, 'decided_at', r.decided_at, 'decision_note', r.decision_note,
            'account', case when p.id is null or p.deleted_at is not null then null
                else jsonb_build_object('name', p.full_name, 'email', p.email, 'phone', p.phone) end,
            'institutions', coalesce((select jsonb_agg(i.name || ' (' || m.role_key || ')' order by i.name)
                from public.memberships m join public.institutions i on i.id = m.institution_id
                where m.user_id = r.user_id and m.status = 'active'), '[]'))
            order by (r.status = 'open') desc, r.created_at desc)
        from (select * from public.account_deletion_requests where status = 'open'
              union all
              (select * from public.account_deletion_requests where status <> 'open' order by decided_at desc limit 50)) r
        left join public.profiles p on p.id = r.user_id), '[]');
end
$$;

-- Delete the matched account (the note says how the person was checked) or close the request.
create or replace function public.platform_account_deletion_decide(p_id uuid, p_delete boolean, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    r public.account_deletion_requests;
    v_note text := left(nullif(btrim(coalesce(p_note, '')), ''), 500);
begin
    if not public.has_platform_permission('platform.delete') then
        raise exception 'You don''t have permission to delete accounts.' using errcode = '42501';
    end if;
    select * into r from public.account_deletion_requests where id = p_id for update;
    if r.id is null or r.status <> 'open' then
        raise exception 'This request is already closed.' using errcode = '55000';
    end if;
    if p_delete then
        if r.user_id is null then
            raise exception 'No account matches this request.' using errcode = '55000';
        end if;
        if r.user_id = auth.uid() or exists (select 1 from public.platform_admins where user_id = r.user_id) then
            raise exception 'A platform staff account cannot be deleted here.' using errcode = '55000';
        end if;
        if v_note is null then
            raise exception 'Write how you checked that the request is from this person.' using errcode = '22023';
        end if;
        perform private.close_account(r.user_id, 'Requested without signing in', false);
    end if;
    update public.account_deletion_requests
    set status = case when p_delete then 'deleted' else 'rejected' end,
        decided_by = auth.uid(), decided_at = now(), decision_note = v_note
    where id = p_id;
end
$$;

revoke execute on function public.delete_my_account(text, text), public.request_account_deletion(text, text, text),
    public.platform_account_deletions(), public.platform_account_deletion_decide(uuid, boolean, text) from public, anon;
grant execute on function public.delete_my_account(text, text), public.request_account_deletion(text, text, text),
    public.platform_account_deletions(), public.platform_account_deletion_decide(uuid, boolean, text) to authenticated;
grant execute on function public.request_account_deletion(text, text, text) to anon;
