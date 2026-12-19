-- Lead files: the list also says where the app puts new files (D252, §2.48).

-- A lead's files, newest first, and the storage folder the app uploads into (<institution>/<lead>).
create or replace function public.lead_files_list(p_lead uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    select * into l from public.leads where id = p_lead and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object(
        'can_edit', public.can_write() and public.can_edit_lead(inst, l.assigned_to),
        'folder', inst::text || '/' || l.id::text,
        'files', coalesce((
            select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'mime', f.mime, 'size_bytes', f.size_bytes,
                    'original_bytes', f.original_bytes, 'width', f.width, 'height', f.height, 'path', f.storage_path,
                    'paper_id', f.paper_id, 'paper', p.name, 'paper_bn', p.name_bn,
                    'by', pr.full_name, 'created_at', f.created_at)
                order by f.created_at desc)
            from public.lead_files f
            left join public.admission_papers p on p.id = f.paper_id
            left join public.profiles pr on pr.id = f.created_by
            where f.lead_id = l.id and f.deleted_at is null), '[]'));
end
$$;
