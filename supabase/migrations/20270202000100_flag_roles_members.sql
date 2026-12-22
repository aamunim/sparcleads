-- Feature flags for a role or for named members (spec §1.20 review, mockup #55; D302). Only ever turns a
-- flag on: the kill switch and an institution's "off" override still win.

-- lint: platform-table feature_flag_people
create table public.feature_flag_people (
    id uuid primary key default gen_random_uuid(),
    flag_key text not null references public.feature_flags (key) on delete cascade,
    target_institution uuid not null references public.institutions (id) on delete cascade,
    role_key text,
    user_id uuid references auth.users (id) on delete cascade,
    created_at timestamptz not null default now(),
    check (num_nonnulls(role_key, user_id) = 1)
);
create unique index feature_flag_people_role on public.feature_flag_people (flag_key, target_institution, role_key)
    where role_key is not null;
create unique index feature_flag_people_member on public.feature_flag_people (flag_key, target_institution, user_id)
    where user_id is not null;
alter table public.feature_flag_people enable row level security;
revoke all on public.feature_flag_people from anon, authenticated;

create or replace function private.flag_for_me(f public.feature_flags)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select not f.killed
        and not exists (select 1 from public.feature_flag_targets t
                        where t.flag_key = f.key and t.target_institution = public.current_institution_id() and not t.enabled)
        and exists (select 1 from public.feature_flag_people p
                    where p.flag_key = f.key and p.target_institution = public.current_institution_id()
                      and (p.role_key = public.current_role_key() or p.user_id = auth.uid()))
$$;

create or replace function public.my_feature_flags()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(jsonb_object_agg(f.key,
        private.flag_on(public.current_institution_id(), f) or private.flag_for_me(f)), '{}')
    from public.feature_flags f
$$;

create or replace function public.platform_flags()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not (public.has_platform_permission('platform.flags') or public.has_platform_permission('platform.institutions.read')) then
        raise exception 'You don''t have permission to see flags.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(jsonb_build_object('key', f.key, 'description', f.description, 'state', f.state,
                'percent', f.percent, 'killed', f.killed, 'updated_at', f.updated_at,
                'targets', (select coalesce(jsonb_agg(jsonb_build_object('institution', t.target_institution, 'name', i.name,
                                'enabled', t.enabled) order by i.name), '[]')
                            from public.feature_flag_targets t join public.institutions i on i.id = t.target_institution
                            where t.flag_key = f.key),
                'people', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', i.name, 'role', p.role_key,
                                'member', m.full_name) order by i.name, p.role_key nulls last, m.full_name), '[]')
                            from public.feature_flag_people p join public.institutions i on i.id = p.target_institution
                            left join public.profiles m on m.id = p.user_id
                            where p.flag_key = f.key)) order by f.key), '[]')
            from public.feature_flags f);
end
$$;

-- p_role or p_member (the email or phone of an active member), never both.
create or replace function public.platform_flag_person_add(p_key text, p_institution uuid, p_role text default null,
    p_member text default null, p_reason text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_role text := nullif(lower(btrim(coalesce(p_role, ''))), '');
    v_member text := nullif(btrim(coalesce(p_member, '')), '');
    uid uuid;
    n integer;
begin
    if not public.has_platform_permission('platform.flags') then
        raise exception 'You don''t have permission to change flags.' using errcode = '42501';
    end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then
        raise exception 'Write a reason.' using errcode = '22023';
    end if;
    if num_nonnulls(v_role, v_member) <> 1 then
        raise exception 'Write a role or a member, one of the two.' using errcode = '22023';
    end if;
    if not exists (select 1 from public.feature_flags where key = p_key) then
        raise exception 'There is no such flag.' using errcode = '22023';
    end if;
    if v_role is not null then
        if not exists (select 1 from public.roles where institution_id = p_institution and key = v_role) then
            raise exception 'This institution has no role with that key.' using errcode = '22023';
        end if;
    else
        select (array_agg(p.id))[1], count(*) into uid, n
        from public.memberships m join public.profiles p on p.id = m.user_id
        where m.institution_id = p_institution and m.status = 'active'
          and (lower(p.email) = lower(v_member)
               or private.contact_norm('phone', p.phone) = private.contact_norm('phone', v_member));
        if n <> 1 then
            raise exception 'No single active member has that email or phone.' using errcode = '22023';
        end if;
    end if;
    insert into public.feature_flag_people (flag_key, target_institution, role_key, user_id)
    values (p_key, p_institution, v_role, uid)
    on conflict do nothing;
    perform private.platform_audit_write('flag.person_add', p_institution, btrim(p_reason), null,
        jsonb_build_object('flag', p_key, 'role', v_role, 'user', uid));
end
$$;

create or replace function public.platform_flag_person_remove(p_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    r public.feature_flag_people;
begin
    if not public.has_platform_permission('platform.flags') then
        raise exception 'You don''t have permission to change flags.' using errcode = '42501';
    end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then
        raise exception 'Write a reason.' using errcode = '22023';
    end if;
    delete from public.feature_flag_people where id = p_id returning * into r;
    if r.id is not null then
        perform private.platform_audit_write('flag.person_remove', r.target_institution, btrim(p_reason),
            jsonb_build_object('flag', r.flag_key, 'role', r.role_key, 'user', r.user_id), null);
    end if;
end
$$;

revoke execute on function private.flag_for_me(public.feature_flags) from public, anon, authenticated;
revoke execute on function public.platform_flag_person_add(text, uuid, text, text, text),
    public.platform_flag_person_remove(uuid, text) from public, anon;
grant execute on function public.platform_flag_person_add(text, uuid, text, text, text),
    public.platform_flag_person_remove(uuid, text) to authenticated;
