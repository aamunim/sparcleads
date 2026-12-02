-- Members screen in the app (§1.29.3, §1.7): the members and pending invitations of the institution,
-- changing a member's role and switching a member off or on. The membership guard (tenancy core)
-- still applies its rules: not yourself, Owners only by an Owner, the last Owner and the account
-- owner stay. Decision D93.

create or replace function public.members_list()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not (public.has_permission('members.invite') or public.has_permission('users.manage')
            or public.has_permission('members.deactivate')) then
        raise exception 'You don''t have permission to see members.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'members', coalesce((select jsonb_agg(jsonb_build_object(
                'user_id', m.user_id, 'name', p.full_name, 'email', coalesce(p.email, u.email::text), 'phone', p.phone,
                'role_key', m.role_key, 'role_name', r.name_en, 'role_name_bn', r.name_bn, 'status', m.status,
                'joined_at', m.joined_at, 'me', m.user_id = auth.uid())
                order by (m.status = 'active') desc, r.rank desc, p.full_name)
            from public.memberships m
            left join public.profiles p on p.id = m.user_id
            left join auth.users u on u.id = m.user_id
            left join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
            where m.institution_id = inst and m.status in ('active', 'deactivated', 'pending')), '[]'),
        'invites', case when public.has_permission('members.invite') then coalesce((
            select jsonb_agg(jsonb_build_object('id', i.id, 'method', i.method, 'target', i.target, 'name_hint', i.name_hint,
                'role_key', i.role_key, 'expires_at', i.expires_at, 'uses', i.uses, 'max_uses', i.max_uses) order by i.created_at desc)
            from public.invitations i
            where i.institution_id = inst and i.status = 'pending' and i.expires_at > now()), '[]') else '[]' end,
        'roles', coalesce((select jsonb_agg(jsonb_build_object('key', r.key, 'name', r.name_en, 'name_bn', r.name_bn,
                'can_offer', private.can_offer_role(inst, r.key)) order by r.rank desc)
            from public.roles r where r.institution_id = inst), '[]'));
end
$$;

-- Change a member's role (users.manage, and only to a role the changer could offer) or switch them
-- off / on (members.deactivate).
create or replace function public.member_update(p_user_id uuid, p_role_key text default null, p_active boolean default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    m public.memberships;
begin
    if not public.can_write() then
        raise exception 'You can''t change this now.' using errcode = '42501';
    end if;
    select * into m from public.memberships where institution_id = inst and user_id = p_user_id for update;
    if m.id is null then
        raise exception 'This person is not a member.' using errcode = 'P0002';
    end if;
    if p_role_key is not null and p_role_key <> m.role_key then
        if not public.has_permission('users.manage') then
            raise exception 'Only people who manage users can change roles.' using errcode = '42501';
        end if;
        if not exists (select 1 from public.roles where institution_id = inst and key = p_role_key) then
            raise exception 'This role does not exist.' using errcode = '22023';
        end if;
        if not private.can_offer_role(inst, p_role_key) then
            raise exception 'You can only give a role whose rights you have yourself.' using errcode = '42501';
        end if;
        update public.memberships set role_key = p_role_key where id = m.id;
    end if;
    if p_active is not null and p_active <> (m.status = 'active') then
        if not public.has_permission('members.deactivate') then
            raise exception 'You don''t have permission to switch members off.' using errcode = '42501';
        end if;
        update public.memberships set status = case when p_active then 'active' else 'deactivated' end where id = m.id;
    end if;
end
$$;

revoke execute on function public.members_list(), public.member_update(uuid, text, boolean) from public, anon;
grant execute on function public.members_list(), public.member_update(uuid, text, boolean) to authenticated;
