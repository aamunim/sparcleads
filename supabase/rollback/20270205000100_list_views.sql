-- reversible: views lose their sort and role limit (role views become views for everyone)
drop function if exists public.list_views();
drop function if exists public.saved_filter_save(uuid, text, jsonb, boolean, text[], text);
drop policy if exists saved_filters_select on public.saved_filters;
create policy saved_filters_select on public.saved_filters for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and (owner_id = (select auth.uid()) or is_shared));
drop function if exists private.can_share_views() cascade;
alter table public.saved_filters drop column if exists role_keys, drop column if exists sort;
drop trigger if exists roles_views_default on public.roles;
drop function if exists private.roles_views_default();
update public.roles set permissions = array_remove(permissions, 'config.views');
delete from public.permissions where key = 'config.views';

create or replace function public.saved_filter_save(p_id uuid, p_name text, p_filters jsonb, p_shared boolean default false)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    f public.saved_filters;
    v_id uuid;
begin
    if not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    if p_shared and not public.has_permission('settings.manage') then
        raise exception 'Only admins can share a filter.' using errcode = '42501';
    end if;
    p_filters := p_filters - array['sort'];   -- sorts are never stored (§2.5)
    if p_id is null then
        if (select count(*) from public.saved_filters where institution_id = inst and owner_id = auth.uid()) >= 50 then
            raise exception 'At most 50 saved filters.' using errcode = '54000';
        end if;
        insert into public.saved_filters (institution_id, owner_id, name, filters, is_shared)
        values (inst, auth.uid(), btrim(p_name), p_filters, p_shared) returning id into v_id;
        return v_id;
    end if;
    select * into f from public.saved_filters where id = p_id and institution_id = inst;
    if f.id is null or (f.owner_id <> auth.uid() and not (f.is_shared and public.has_permission('settings.manage'))) then
        raise exception 'This filter no longer exists.' using errcode = 'P0002';
    end if;
    update public.saved_filters set name = btrim(p_name), filters = p_filters, is_shared = p_shared where id = p_id;
    return p_id;
end
$$;

create or replace function public.saved_filter_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    delete from public.saved_filters
    where id = p_id and institution_id = public.current_institution_id()
      and (owner_id = auth.uid() or (is_shared and public.has_permission('settings.manage')));
end
$$;
revoke execute on function public.saved_filter_save(uuid, text, jsonb, boolean) from public, anon;
grant execute on function public.saved_filter_save(uuid, text, jsonb, boolean) to authenticated;
