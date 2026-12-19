-- Rollback of 20261229000100_security_policy_rest.sql: removes password checks, expiry and email/SMS codes.
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('mfa-codes-cleanup');
    end if;
exception when others then null;
end
$$;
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
drop function if exists public.mfa_verify_code(text);
drop function if exists public.mfa_send_code(text);
drop function if exists public.mfa_methods();
drop function if exists private.mask_email(text);
drop function if exists private.mfa_codes_cleanup();
drop table if exists public.mfa_codes;
drop function if exists public.password_check(text);
drop function if exists private.password_expires_at(uuid);
drop function if exists private.password_is_common(text, uuid);
drop function if exists private.password_rules(uuid);
drop trigger if exists on_auth_password_change on auth.users;
drop function if exists private.on_auth_password_change();
drop table if exists public.password_history;
alter table public.profiles drop column if exists password_changed_at;
