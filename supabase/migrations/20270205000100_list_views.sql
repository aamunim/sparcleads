-- Saved views of the leads list (D306, §2.31): a saved filter also keeps a sort and can be for some roles.

insert into public.permissions (key, group_key, label_en, label_bn, owner_only, platform_only) values
    ('config.views', 'config', 'Shared list views', 'শেয়ার করা তালিকার ভিউ', false, false)
on conflict (key) do nothing;

update public.roles set permissions = permissions || array['config.views']
where key = 'admin' and not ('config.views' = any (permissions));

create or replace function private.roles_views_default()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.key = 'admin' and not ('config.views' = any (new.permissions)) then
        new.permissions := new.permissions || array['config.views'];
    end if;
    return new;
end
$$;
create trigger roles_views_default before insert on public.roles
    for each row execute function private.roles_views_default();

alter table public.saved_filters
    add column if not exists role_keys text[] check (cardinality(role_keys) between 1 and 20),
    add column if not exists sort text check (sort in ('next_call', 'newest', 'oldest', 'name', 'not_contacted_longest',
        'recently_contacted', 'score', 'ai_chance', 'ai_call_first', 'ai_rising', 'ai_falling', 'ai_lowest'));

create or replace function private.can_share_views()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.has_permission('config.views') or public.has_permission('settings.manage')
$$;
grant execute on function private.can_share_views() to authenticated;

-- own ones, and shared ones meant for my role; who manages views sees every shared one
drop policy if exists saved_filters_select on public.saved_filters;
create policy saved_filters_select on public.saved_filters for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and (owner_id = (select auth.uid())
                or (is_shared and (role_keys is null or (select public.current_role_key()) = any (role_keys)
                                   or (select private.can_share_views())))));

-- older apps send the first four only: they get a view for everyone, without a sort
drop function public.saved_filter_save(uuid, text, jsonb, boolean);
create function public.saved_filter_save(p_id uuid, p_name text, p_filters jsonb, p_shared boolean default false,
    p_roles text[] default null, p_sort text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    f public.saved_filters;
    v_id uuid;
    roles text[] := case when p_shared and cardinality(p_roles) > 0 then p_roles end;
begin
    if not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    if p_shared and not private.can_share_views() then
        raise exception 'You can''t share a view with others.' using errcode = '42501';
    end if;
    if roles is not null and exists (select 1 from unnest(roles) k
            where not exists (select 1 from public.roles r where r.institution_id = inst and r.key = k)) then
        raise exception 'Unknown role.' using errcode = '22023';
    end if;
    if p_id is not null then
        select * into f from public.saved_filters where id = p_id and institution_id = inst;
        if f.id is null or (f.owner_id <> auth.uid() and not (f.is_shared and private.can_share_views())) then
            raise exception 'This view no longer exists.' using errcode = 'P0002';
        end if;
    end if;
    -- 50 of your own, and 50 shared ones for the institution
    if p_shared and (f.id is null or not f.is_shared)
       and (select count(*) from public.saved_filters where institution_id = inst and is_shared) >= 50 then
        raise exception 'At most 50 shared views.' using errcode = '54000';
    end if;
    if not p_shared and (f.id is null or f.is_shared)
       and (select count(*) from public.saved_filters
            where institution_id = inst and owner_id = coalesce(f.owner_id, auth.uid()) and not is_shared) >= 50 then
        raise exception 'At most 50 views of your own.' using errcode = '54000';
    end if;
    p_filters := p_filters - array['sort'];
    if p_id is null then
        insert into public.saved_filters (institution_id, owner_id, name, filters, is_shared, role_keys, sort)
        values (inst, auth.uid(), btrim(p_name), p_filters, p_shared, roles, p_sort) returning id into v_id;
        return v_id;
    end if;
    update public.saved_filters set name = btrim(p_name), filters = p_filters, is_shared = p_shared, role_keys = roles,
        sort = p_sort where id = p_id;
    return p_id;
end
$$;
revoke execute on function public.saved_filter_save(uuid, text, jsonb, boolean, text[], text) from public, anon;
grant execute on function public.saved_filter_save(uuid, text, jsonb, boolean, text[], text) to authenticated;

create or replace function public.saved_filter_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    delete from public.saved_filters
    where id = p_id and institution_id = public.current_institution_id() and public.is_active_member()
      and (owner_id = auth.uid() or (is_shared and private.can_share_views()));
end
$$;

-- The views the leads list shows: `chip` = meant for me (a manager also gets other roles' views, without a chip).
create or replace function public.list_views()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    manage boolean;
    mine text := public.current_role_key();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    manage := private.can_share_views();
    return jsonb_build_object(
        'can_share', manage,
        'views', coalesce((
            select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'filters', f.filters, 'sort', f.sort,
                    'is_shared', f.is_shared, 'role_keys', f.role_keys, 'owner_id', f.owner_id,
                    'chip', f.role_keys is null or mine = any (f.role_keys),
                    'can_edit', f.owner_id = auth.uid() or (f.is_shared and manage))
                order by f.is_shared desc, f.sort_order, f.name)
            from public.saved_filters f
            where f.institution_id = inst
              and (f.owner_id = auth.uid() or (f.is_shared and (manage or f.role_keys is null or mine = any (f.role_keys))))
        ), '[]'::jsonb),
        'roles', case when manage then coalesce((
            select jsonb_agg(jsonb_build_object('key', r.key, 'name_en', r.name_en, 'name_bn', r.name_bn) order by r.rank desc)
            from public.roles r where r.institution_id = inst), '[]'::jsonb) else '[]'::jsonb end);
end
$$;
revoke execute on function public.list_views() from public, anon;
grant execute on function public.list_views() to authenticated;
