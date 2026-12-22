-- Rolls back 20270202000100. Role and member targets are lost.
create or replace function public.my_feature_flags()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select private.flags_for(public.current_institution_id())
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
                            where t.flag_key = f.key)) order by f.key), '[]')
            from public.feature_flags f);
end
$$;

drop function if exists public.platform_flag_person_add(text, uuid, text, text, text);
drop function if exists public.platform_flag_person_remove(uuid, text);
drop function if exists private.flag_for_me(public.feature_flags);
drop table if exists public.feature_flag_people;
