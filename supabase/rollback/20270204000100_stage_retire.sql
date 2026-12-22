-- reversible: drops the pipeline screen's functions and guard; leads already moved stay where they are
drop trigger if exists pipeline_stages_keeps_leads on public.pipeline_stages;
drop function if exists private.stage_keeps_leads();
drop function if exists public.pipeline_counts();
drop function if exists public.stage_retire(uuid, uuid, uuid);
drop function if exists public.stage_use(uuid, uuid);

create or replace function private.rules_on_lead()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.is_demo or new.deleted_at is not null or new.merged_into is not null
       or not exists (select 1 from public.rules r where r.institution_id = new.institution_id and r.status = 'active') then
        return null;
    end if;
    if tg_op = 'INSERT' then
        perform private.rule_emit(new.institution_id, new.id, 'lead_added', jsonb_build_object('source_id', new.source_id), new.id::text);
        return null;
    end if;
    if new.stage_id is distinct from old.stage_id then
        perform private.rule_emit(new.institution_id, new.id, 'stage_changed',
            jsonb_build_object('from', old.stage_id, 'to', new.stage_id), new.id || ':' || new.version);
    end if;
    if old.admitted_at is null and new.admitted_at is not null then
        perform private.rule_emit(new.institution_id, new.id, 'admitted', '{}', new.id || ':' || extract(epoch from new.admitted_at));
    end if;
    if old.cancelled_at is null and new.cancelled_at is not null then
        perform private.rule_emit(new.institution_id, new.id, 'admission_cancelled', '{}', new.id || ':' || extract(epoch from new.cancelled_at));
    end if;
    return null;
end
$$;
