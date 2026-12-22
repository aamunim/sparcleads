-- Rollback of D337. The leads and their batches stay.
create or replace function public.undo_import(p_batch_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    b public.import_batches;
    removed integer;
    kept integer;
begin
    select * into b from public.import_batches where id = p_batch_id and institution_id = inst for update;
    if b.id is null or not public.has_permission('import.run') then
        raise exception 'Import not found.' using errcode = 'P0002';
    end if;
    if b.created_by is distinct from auth.uid() and not public.has_permission('settings.manage') then
        raise exception 'Only the person who imported, or an admin, can undo it.' using errcode = '42501';
    end if;
    if b.undone_at is not null then
        raise exception 'This import was already undone.' using errcode = '55000';
    end if;
    if b.created_at < now() - interval '24 hours' then
        raise exception 'An import can be undone within 24 hours only.' using errcode = '55000';
    end if;
    select count(*) into kept from public.leads l
    where l.import_batch_id = b.id and l.deleted_at is null
      and (l.merged_into is not null
           or exists (select 1 from public.pipeline_stages s where s.id = l.stage_id and s.kind = 'won')
           or exists (select 1 from public.call_logs c where c.lead_id = l.id and c.deleted_at is null)
           or exists (select 1 from public.leads m where m.merged_into = l.id));
    perform set_config('app.lead_system_write', 'on', true);
    update public.leads l set deleted_at = now()
    where l.import_batch_id = b.id and l.deleted_at is null and l.merged_into is null
      and not exists (select 1 from public.pipeline_stages s where s.id = l.stage_id and s.kind = 'won')
      and not exists (select 1 from public.call_logs c where c.lead_id = l.id and c.deleted_at is null)
      and not exists (select 1 from public.leads m where m.merged_into = l.id);
    get diagnostics removed = row_count;
    perform set_config('app.lead_system_write', 'off', true);
    update public.import_batches set undone_at = now(), undone_by = auth.uid(), removed_count = removed, kept_count = kept
    where id = b.id;
    return jsonb_build_object('removed', removed, 'kept', kept);
end
$$;

drop function public.save_numbers_as_leads(uuid, jsonb, jsonb);
