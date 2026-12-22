-- Rollback of 20270131000100_account_deletion_request.sql: delete_my_account as in
-- 20261211000100_account_self_service.sql; the requests table and its functions did not exist before.

drop function if exists public.platform_account_deletion_decide(uuid, boolean, text);
drop function if exists public.platform_account_deletions();
drop function if exists public.request_account_deletion(text, text, text);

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

drop function if exists private.close_account(uuid, text, boolean);
drop table if exists public.account_deletion_requests;
