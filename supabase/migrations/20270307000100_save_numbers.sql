-- D337: many numbers picked on the phone become leads in one go (§2.13 13.3, §2.47; continues D224 and D264).

-- p_rows: [{name, phone, intro}], at most 200; p_options: {from: contacts|calls, course_ids, source_id, rating, tag_ids}.
-- The leads belong to an import batch, so they count as brought in, not typed, and can be undone for 24 hours.
create function public.save_numbers_as_leads(p_batch_id uuid, p_rows jsonb, p_options jsonb default '{}')
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    b public.import_batches;
    opt jsonb;
    r jsonb;
    v_phone text;
    v_id uuid;
    saved jsonb := '[]';
    already integer := 0;
    failed integer := 0;
    why text;
begin
    if not public.can_write() or not public.has_permission('leads.create') then
        raise exception 'Your role cannot add leads.' using errcode = '42501';
    end if;
    if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) > 200 then
        raise exception 'Send at most 200 rows at a time.' using errcode = '22023';
    end if;
    if p_batch_id is null then
        opt := jsonb_build_object('phone', case when p_options ->> 'from' = 'calls' then 'calls' else 'contacts' end,
            'course_ids', coalesce(p_options -> 'course_ids', '[]'), 'source_id', p_options -> 'source_id',
            'rating', p_options -> 'rating', 'tag_ids', coalesce(p_options -> 'tag_ids', '[]'));
        if opt ->> 'rating' not in ('hot', 'warm', 'cold') then
            raise exception 'Unknown value.' using errcode = '22023';
        end if;
        if jsonb_array_length(opt -> 'course_ids') = 0 and exists (select 1 from public.courses where institution_id = inst and is_active) then
            raise exception 'Please choose an interested course.' using errcode = '23514', hint = 'course_required';
        end if;
        if exists (select 1 from jsonb_array_elements_text(opt -> 'course_ids') c
                   where not exists (select 1 from public.courses where id = c::uuid and institution_id = inst))
           or exists (select 1 from jsonb_array_elements_text(opt -> 'tag_ids') t
                      where not exists (select 1 from public.tags where id = t::uuid and institution_id = inst)) then
            raise exception 'Unknown reference.' using errcode = '22023';
        end if;
        perform private.lead_check_refs(inst, jsonb_build_object('source_id', opt -> 'source_id'));
        insert into public.import_batches (institution_id, file_name, created_by, options)
        values (inst, case when opt ->> 'phone' = 'calls' then 'Call log' else 'Phonebook' end, auth.uid(), opt) returning * into b;
    else
        select * into b from public.import_batches where id = p_batch_id and institution_id = inst and created_by = auth.uid()
            and options ->> 'phone' is not null for update;
        if b.id is null then
            raise exception 'Import not found.' using errcode = 'P0002';
        end if;
        if b.undone_at is not null then
            raise exception 'This import was undone.' using errcode = '55000';
        end if;
        opt := b.options;
    end if;
    if opt ->> 'phone' = 'contacts' and not public.can_import_contacts() then
        raise exception 'An admin has not allowed you to add leads from the phonebook.' using errcode = '42501';
    end if;

    for r in select value from jsonb_array_elements(p_rows) loop
        v_phone := public.bd_mobile(r ->> 'phone');
        if v_phone is null then
            failed := failed + 1;
            why := coalesce(why, 'Enter a valid Bangladesh mobile number (01XXXXXXXXX).');
            continue;
        end if;
        -- a lead of anybody, also one this person cannot see; and a number that comes twice
        if private.import_find(inst, v_phone, null, null) is not null then
            already := already + 1;
            continue;
        end if;
        begin
            v_id := private.lead_insert(inst, jsonb_strip_nulls(jsonb_build_object(
                'name', coalesce(left(nullif(btrim(r ->> 'name'), ''), 120), v_phone), 'phone', v_phone,
                'phone_intro', left(nullif(btrim(r ->> 'intro'), ''), 200),
                'source_id', opt -> 'source_id', 'rating', opt -> 'rating', 'import_batch_id', b.id)));
            perform private.lead_set_courses(inst, v_id,
                array(select c::uuid from jsonb_array_elements_text(opt -> 'course_ids') c), false);
            perform private.lead_set_tags(inst, v_id, array(select t::uuid from jsonb_array_elements_text(opt -> 'tag_ids') t));
            saved := saved || jsonb_build_object('phone', v_phone, 'lead_id', v_id,
                'name', coalesce(left(nullif(btrim(r ->> 'name'), ''), 120), v_phone));
        exception when others then
            failed := failed + 1;
            why := coalesce(why, sqlerrm);
        end;
    end loop;

    update public.import_batches set created_count = created_count + jsonb_array_length(saved), skipped_count = skipped_count + already,
        error_count = error_count + failed, rows_done = rows_done + jsonb_array_length(p_rows) where id = b.id;
    return jsonb_build_object('batch_id', b.id, 'saved', saved, 'already', already, 'failed', failed, 'error', why);
end
$$;
revoke execute on function public.save_numbers_as_leads(uuid, jsonb, jsonb) from public, anon;
grant execute on function public.save_numbers_as_leads(uuid, jsonb, jsonb) to authenticated;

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
    -- numbers picked on the phone (D337): the person who saved them takes them back without the import right
    if b.id is null or not (public.has_permission('import.run')
            or (b.options ->> 'phone' is not null and b.created_by = auth.uid() and public.can_write())) then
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
