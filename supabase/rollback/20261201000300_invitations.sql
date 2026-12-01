-- Rollback for 20261201000300_invitations.sql
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('invites-expire');
    end if;
exception when others then
    null;
end
$$;
drop function if exists public.boot_info(), public.accept_invitation(text, text),
    public.invitation_preview(text, text), public.mark_invitation_sent(uuid),
    public.change_invitation_role(uuid, text), public.revoke_invitation(uuid),
    public.create_invitation(text, text, text, text, jsonb, uuid, integer, integer, text);
drop function if exists private.invites_expire(), private.find_invitation(text, text),
    private.can_offer_role(uuid, text), private.mask_target(text, text), private.normalise_invite_code(text),
    private.sha256_hex(text), private.random_invite_code(), private.random_token();
drop table if exists public.invite_code_attempts, public.invitations;

-- has_permission() as it was before this migration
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
drop function if exists private.permission_and_wider(text);
