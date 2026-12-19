-- Rollback for 20270103000100_file_services.sql: the D252 functions back, file services gone.

do $$
begin
    if to_regclass('cron.job') is not null and exists (select 1 from cron.job where jobname = 'file-tick') then
        perform cron.unschedule('file-tick');
    end if;
end
$$;

create or replace function public.upload_rules()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'can_edit', private.can_edit_upload_rules(),
        'defaults', private.upload_defaults(inst),
        'papers', coalesce((
            select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'name_bn', p.name_bn,
                    'accept', p.upload_accept, 'img_width', p.img_width, 'img_height', p.img_height,
                    'img_max_kb', p.img_max_kb, 'pdf_max_kb', p.pdf_max_kb, 'passport', p.passport,
                    'passport_bg', p.passport_bg, 'passport_face_pct', p.passport_face_pct)
                order by p.sort_order, p.name)
            from public.admission_papers p where p.institution_id = inst and p.is_active), '[]'));
end
$$;

create or replace function public.lead_file_add(
    p_lead uuid, p_paper uuid, p_name text, p_mime text, p_size integer, p_width integer, p_height integer,
    p_path text, p_original_bytes integer default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    rule jsonb;
    is_pdf boolean := p_mime = 'application/pdf';
    limit_kb integer;
    v_id uuid;
    paper_name text;
begin
    if not public.can_write() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    l := private.pipeline_lead(p_lead);
    if p_path is null or split_part(p_path, '/', 1) <> inst::text or split_part(p_path, '/', 2) <> l.id::text then
        raise exception 'The file is not in this lead''s folder.' using errcode = '22023';
    end if;
    if p_paper is not null then
        select name into paper_name from public.admission_papers where id = p_paper and institution_id = inst;
        if paper_name is null then
            raise exception 'Paper not found.' using errcode = 'P0002';
        end if;
    end if;
    rule := private.upload_rule_for(inst, p_paper);
    if rule ->> 'accept' = 'image' and is_pdf then
        return jsonb_build_object('error', 'only_image');
    end if;
    if rule ->> 'accept' = 'pdf' and not is_pdf then
        return jsonb_build_object('error', 'only_pdf');
    end if;
    limit_kb := ((rule ->> case when is_pdf then 'pdf_max_kb' else 'img_max_kb' end))::integer;
    if is_pdf and p_size > limit_kb * 1024 then
        return jsonb_build_object('error', 'pdf_too_big', 'limit_kb', limit_kb);
    end if;
    insert into public.lead_files (institution_id, lead_id, paper_id, name, mime, size_bytes, original_bytes,
        width, height, storage_path)
    values (inst, l.id, p_paper, left(btrim(p_name), 120), p_mime, p_size, p_original_bytes, p_width, p_height, p_path)
    returning id into v_id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'file_added',
        jsonb_build_object('file_id', v_id, 'name', left(btrim(p_name), 120), 'paper_id', p_paper, 'paper', paper_name));
    if p_paper is not null and coalesce((private.upload_defaults(inst) ->> 'auto_tick')::boolean, false)
       and not exists (select 1 from public.lead_papers where lead_id = l.id and paper_id = p_paper) then
        perform public.set_lead_paper(l.id, p_paper, '{"status": "received", "copy_type": "photocopy"}');
    end if;
    return jsonb_build_object('id', v_id, 'over', not is_pdf and p_size > limit_kb * 1024, 'limit_kb', limit_kb);
end
$$;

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

drop function if exists public.file_worker_pdf_done(uuid, boolean, text, integer, text, integer);
drop function if exists public.file_worker_problem(uuid, text, text, text);
drop function if exists public.file_worker_test_done(uuid, text, boolean, text, text, integer);
drop function if exists public.file_worker_claim(integer);
drop function if exists public.file_service_test(text);
drop function if exists public.file_service_key_remove(text);
drop function if exists public.file_service_key_set(text, text);
drop function if exists public.file_services();
drop function if exists private.file_tick();
drop function if exists private.file_kick(boolean);
drop function if exists private.file_has_work();
drop function if exists private.file_service_json(uuid, text);
drop function if exists private.file_service_ready(uuid, text);
drop function if exists private.file_services_admin();
drop index if exists public.lead_files_process_idx;
alter table public.lead_files drop column if exists process_state, drop column if exists process_error,
    drop column if exists process_started_at, drop column if exists process_tries;
drop table if exists private.file_service_keys;
drop table if exists public.file_service_status;
