-- Rollback for 20261210000100_type_packs.sql. Stages a pack added stay (they may hold leads).

-- Apply a pack to a level (§1.30.6): one transaction, idempotent by (institution, level, pack,
-- version). For now it switches on the pack's modules and records the pack; stages, structure,
-- fields and templates are created by the same call once their tables exist (D38).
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
    m text;
    added text[] := '{}';
begin
    if not public.can_write() or not public.has_permission('onboarding.manage') then
        raise exception 'Only the owner can apply a setup pack.' using errcode = '42501';
    end if;
    select * into pack from public.config_packs where pack_id = p_pack_id order by published_at desc limit 1;
    if pack.pack_id is null then
        raise exception 'This setup pack is not available yet.' using errcode = 'P0002';
    end if;
    select * into lvl from public.institution_levels where institution_id = inst and key = p_level_key;
    if lvl.id is null then
        raise exception 'Choose the type first.' using errcode = '22023';
    end if;
    for m in select jsonb_array_elements_text(pack.json -> 'modules') loop
        if exists (select 1 from public.modules where key = m) and not private.module_enabled(inst, m) then
            added := added || m;
        end if;
    end loop;
    if p_preview then
        return jsonb_build_object('pack_id', pack.pack_id, 'version', pack.version, 'modules_added', added,
            'stages', jsonb_array_length(pack.json -> 'pipeline'), 'already_applied',
            lvl.pack_id = pack.pack_id and lvl.pack_version = pack.version);
    end if;
    if lvl.pack_id = pack.pack_id and lvl.pack_version = pack.version then
        return jsonb_build_object('pack_id', pack.pack_id, 'version', pack.version, 'modules_added', '{}'::text[],
            'already_applied', true);
    end if;
    foreach m in array added loop
        insert into public.institution_modules (institution_id, module_key, enabled, changed_by)
        values (inst, m, true, auth.uid())
        on conflict (institution_id, module_key) do update set enabled = true, changed_by = auth.uid(), changed_at = now();
    end loop;
    update public.institution_levels set pack_id = pack.pack_id, pack_version = pack.version, pack_applied_at = now()
    where id = lvl.id;
    perform private.config_version(inst, 'pack', p_level_key, null,
        jsonb_build_object('pack_id', pack.pack_id, 'version', pack.version, 'modules_added', added));
    return jsonb_build_object('pack_id', pack.pack_id, 'version', pack.version, 'modules_added', added, 'already_applied', false);
exception when others then
    if sqlstate in ('42501', 'P0002', '22023') then
        raise;
    end if;
    raise exception 'Could not set up your stages. Nothing was changed. Try again.' using errcode = 'P0001';
end
$$;

drop function if exists private.pack_plan(uuid, public.config_packs);
drop function if exists private.pack_stage_id(uuid, jsonb);

update public.institution_levels set pack_id = null, pack_version = null, pack_applied_at = null
where pack_id in ('kg', 'school', 'college', 'polytechnic') and pack_version = '0.1.0';
delete from public.config_packs where pack_id in ('kg', 'school', 'college', 'polytechnic') and version = '0.1.0';
