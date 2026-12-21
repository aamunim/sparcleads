-- Rollback for 20270120000100_pack_contents.sql. Back to the D225 pack_plan and apply_pack, and the 0.1.0 packs.
-- Fields, templates and draft rules a pack already added stay (they may hold data or have been edited).
-- Levels on a 0.2.0 pack go back to 0.1.0 (same stages and modules), so the 0.2.0 rows can go.

update public.institution_levels set pack_version = '0.1.0'
where pack_version = '0.2.0' and pack_id in ('kg', 'school', 'college', 'polytechnic', 'university', 'coaching');
delete from public.config_packs where version = '0.2.0'
    and pack_id in ('kg', 'school', 'college', 'polytechnic', 'university', 'coaching');

create or replace function private.pack_plan(p_inst uuid, p_pack public.config_packs)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'pack_id', p_pack.pack_id, 'version', p_pack.version, 'name_en', p_pack.name_en, 'name_bn', p_pack.name_bn,
        'modules', coalesce((select jsonb_agg(jsonb_build_object('key', m.key, 'name_en', m.name_en, 'name_bn', m.name_bn,
                        'added', not private.module_enabled(p_inst, m.key)) order by x.ord)
                    from jsonb_array_elements_text(p_pack.json -> 'modules') with ordinality as x(key, ord)
                    join public.modules m on m.key = x.key), '[]'),
        'stages', coalesce((select jsonb_agg(jsonb_build_object('key', s.value ->> 'key', 'name_en', s.value ->> 'name_en',
                        'name_bn', s.value ->> 'name_bn', 'kind', coalesce(s.value ->> 'kind', 'open'),
                        'exists', private.pack_stage_id(p_inst, s.value) is not null) order by s.ord)
                    from jsonb_array_elements(p_pack.json -> 'pipeline') with ordinality as s(value, ord)), '[]'))
$$;

create or replace function public.apply_pack(p_level_key text, p_pack_id text, p_preview boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    pack public.config_packs;
    lvl public.institution_levels;
    plan jsonb;
    s record;
    prev_sort integer := 0;
    found_id uuid;
    colours text[] := array['#0EA5E9', '#6366F1', '#8B5CF6', '#F59E0B', '#F97316', '#14B8A6', '#EC4899', '#10B981'];
    added_modules text[] := '{}';
    added_stages text[] := '{}';
begin
    if not public.can_write() or not public.has_permission('onboarding.manage') then
        raise exception 'Only the owner can apply a setup pack.' using errcode = '42501';
    end if;
    select * into pack from public.config_packs where pack_id = p_pack_id order by published_at desc, version desc limit 1;
    if pack.pack_id is null then
        raise exception 'This setup pack is not available yet.' using errcode = 'P0002';
    end if;
    if p_level_key is not null then
        select * into lvl from public.institution_levels where institution_id = inst and key = p_level_key;
    end if;
    if lvl.id is null and (p_level_key is not null or not p_preview) then
        raise exception 'Choose the type first.' using errcode = '22023';
    end if;
    plan := private.pack_plan(inst, pack);
    if p_preview then
        return plan || jsonb_build_object(
            'modules_added', coalesce((select jsonb_agg(m ->> 'key') from jsonb_array_elements(plan -> 'modules') m
                                       where (m ->> 'added')::boolean), '[]'),
            'stages_added', (select count(*) from jsonb_array_elements(plan -> 'stages') x
                             where not (x ->> 'exists')::boolean and x ->> 'kind' = 'open'),
            'already_applied', coalesce(lvl.pack_id = pack.pack_id and lvl.pack_version = pack.version, false));
    end if;
    if lvl.pack_id = pack.pack_id and lvl.pack_version = pack.version then
        return plan || jsonb_build_object('modules_added', '[]'::jsonb, 'stages_added', 0, 'already_applied', true);
    end if;

    for s in select m ->> 'key' as key from jsonb_array_elements(plan -> 'modules') m where (m ->> 'added')::boolean loop
        insert into public.institution_modules (institution_id, module_key, enabled, changed_by)
        values (inst, s.key, true, auth.uid())
        on conflict (institution_id, module_key) do update set enabled = true, changed_by = auth.uid(), changed_at = now();
        added_modules := added_modules || s.key;
    end loop;

    -- New open stages go right after the pack stage before them (one the institution has, or one just added);
    -- later stages move down one place when the spot is taken.
    -- Won and lost stages are never added: every institution has its own Admitted and Not Now.
    for s in select x.value, x.ord from jsonb_array_elements(pack.json -> 'pipeline') with ordinality as x(value, ord) loop
        found_id := private.pack_stage_id(inst, s.value);
        if found_id is not null then
            select sort_order into prev_sort from public.pipeline_stages where id = found_id;
        elsif coalesce(s.value ->> 'kind', 'open') = 'open' then
            prev_sort := prev_sort + 1;
            if exists (select 1 from public.pipeline_stages where institution_id = inst and sort_order = prev_sort) then
                update public.pipeline_stages set sort_order = sort_order + 1
                where institution_id = inst and sort_order >= prev_sort;
            end if;
            insert into public.pipeline_stages (institution_id, key, name, name_bn, kind, color, sort_order)
            values (inst, s.value ->> 'key', s.value ->> 'name_en', s.value ->> 'name_bn', 'open',
                    colours[1 + (cardinality(added_stages) % array_length(colours, 1))], prev_sort);
            added_stages := added_stages || (s.value ->> 'key');
        end if;
    end loop;

    update public.institution_levels set pack_id = pack.pack_id, pack_version = pack.version, pack_applied_at = now()
    where id = lvl.id;
    perform private.config_version(inst, 'pack', p_level_key, null,
        jsonb_build_object('pack_id', pack.pack_id, 'version', pack.version, 'modules_added', added_modules,
                           'stages_added', added_stages));
    return plan || jsonb_build_object('modules_added', to_jsonb(added_modules), 'stages_added', cardinality(added_stages),
        'already_applied', false);
exception when others then
    if sqlstate in ('42501', 'P0002', '22023') then
        raise;
    end if;
    raise exception 'Could not set up your stages. Nothing was changed. Try again.' using errcode = 'P0001';
end
$$;

revoke execute on function private.pack_plan(uuid, public.config_packs) from public, anon, authenticated;
