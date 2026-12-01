-- Rollback for 20261201000400_platform_console.sql
drop table if exists public.platform_audit;
drop function if exists public.platform_set_suspended(uuid, boolean, text),
    public.platform_create_institution(text, text, text, text, text),
    public.platform_institution_detail(uuid), public.platform_list_institutions(text, text),
    public.platform_whoami(), public.has_platform_permission(text);
drop trigger if exists memberships_claim_account_owner on public.memberships;
drop function if exists private.claim_account_owner(), private.platform_audit_write(text, uuid, text, jsonb, jsonb),
    private.platform_role_permissions(text);
drop policy if exists platform_admins_select_self on public.platform_admins;
revoke select on public.platform_admins from authenticated;
alter table public.platform_admins drop column if exists role, drop column if exists full_name;

-- is_platform_admin() as it was before this migration (no two-step check)
create or replace function public.is_platform_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from public.platform_admins where user_id = auth.uid())
$$;
