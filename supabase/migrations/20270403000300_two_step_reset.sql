-- D392: an admin's "Reset two-step sign-in" always failed: the audit log takes no digits in the name of an action.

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
    perform private.audit(inst, 'security.reset_two_step', 'member', p_user_id::text, null, jsonb_build_object('signed_out', p_sign_out));
    perform private.user_event(p_user_id, 'mfa_reset');
    perform private.notify_i18n(inst, p_user_id, 'security',
        '{"en": {"title": "Your two-step sign-in was reset", "body": "Set it up again at your next sign-in."},
          "bn": {"title": "আপনার দুই ধাপের সাইন-ইন রিসেট করা হয়েছে", "body": "পরের সাইন-ইনে আবার চালু করুন।"}}',
        '{}', null, true);
end
$$;
