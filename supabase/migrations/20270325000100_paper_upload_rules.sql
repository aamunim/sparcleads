-- Paper upload rules (§2.48, D378): for each paper what may be sent (a picture, a PDF or both), the exact size of a
-- picture in pixels, and how many KB a picture and a PDF may be. Empty means no rule of its own.

alter table public.admission_papers
    add column upload_accept text not null default 'any' check (upload_accept in ('any', 'image', 'pdf')),
    add column img_width integer check (img_width between 16 and 2000),
    add column img_height integer check (img_height between 16 and 2000),
    add column img_max_kb integer check (img_max_kb between 10 and 10000),
    add column pdf_max_kb integer check (pdf_max_kb between 50 and 35000),
    add constraint admission_papers_size_pair check ((img_width is null) = (img_height is null));

-- What the app and the applicant's page need to know; null without a rule.
create or replace function private.paper_rule(p public.admission_papers)
returns jsonb
language sql
immutable
set search_path = ''
as $$
    select nullif(jsonb_strip_nulls(jsonb_build_object('accept', nullif(p.upload_accept, 'any'), 'width', p.img_width, 'height', p.img_height,
        'img_kb', p.img_max_kb, 'pdf_kb', p.pdf_max_kb)), '{}')
$$;
revoke all on function private.paper_rule(public.admission_papers) from public, anon, authenticated;

create or replace function public.admission_paper_save(p_id uuid, p_row jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_name text := btrim(coalesce(p_row ->> 'name', ''));
    v_courses uuid[];
    v_id uuid;
    -- the upload rule; an app from before it does not send it, and then it stays as it was
    v_rule boolean := p_row ? 'upload_accept';
    v_accept text := coalesce(nullif(p_row ->> 'upload_accept', ''), 'any');
    v_width integer := (p_row ->> 'img_width')::integer;
    v_height integer := (p_row ->> 'img_height')::integer;
    v_img_kb integer := (p_row ->> 'img_max_kb')::integer;
    v_pdf_kb integer := (p_row ->> 'pdf_max_kb')::integer;
begin
    if inst is null or not public.can_write() or not public.has_permission('settings.manage') then
        raise exception 'Only admins can change the required papers.' using errcode = '42501';
    end if;
    if v_name = '' or length(v_name) > 60 then
        raise exception 'Please enter a name (up to 60 letters).' using errcode = '22023';
    end if;
    select coalesce(array_agg(x::uuid), '{}') into v_courses from jsonb_array_elements_text(coalesce(p_row -> 'course_ids', '[]')) x;
    if exists (select 1 from unnest(v_courses) c where not exists (select 1 from public.courses where id = c and institution_id = inst)) then
        raise exception 'Unknown course.' using errcode = '22023';
    end if;
    if coalesce((p_row ->> 'some_courses')::boolean, false) and cardinality(v_courses) = 0 then
        raise exception 'Choose at least one course.' using errcode = '22023';
    end if;
    if v_accept not in ('any', 'image', 'pdf') then
        raise exception 'Unknown kind of file.' using errcode = '22023';
    end if;
    if (v_width is null) <> (v_height is null) then
        raise exception 'Give both the width and the height, or neither.' using errcode = '22023';
    end if;
    if v_width not between 16 and 2000 or v_height not between 16 and 2000 then
        raise exception 'The picture can be 16 to 2000 pixels wide and high.' using errcode = '22023';
    end if;
    if v_img_kb not between 10 and 10000 or v_pdf_kb not between 50 and 35000 then
        raise exception 'A picture can be 10 to 10000 KB, a PDF 50 to 35000 KB.' using errcode = '22023';
    end if;
    begin
        if p_id is null then
            insert into public.admission_papers (institution_id, name, name_bn, description, is_required, course_ids, sort_order, is_active,
                upload_accept, img_width, img_height, img_max_kb, pdf_max_kb)
            values (inst, v_name, nullif(btrim(p_row ->> 'name_bn'), ''), nullif(btrim(p_row ->> 'description'), ''),
                coalesce((p_row ->> 'is_required')::boolean, true), v_courses,
                coalesce((select max(sort_order) + 10 from public.admission_papers where institution_id = inst), 10),
                coalesce((p_row ->> 'is_active')::boolean, true), v_accept, v_width, v_height, v_img_kb, v_pdf_kb)
            returning id into v_id;
        else
            update public.admission_papers set name = v_name, name_bn = nullif(btrim(p_row ->> 'name_bn'), ''),
                description = nullif(btrim(p_row ->> 'description'), ''),
                is_required = coalesce((p_row ->> 'is_required')::boolean, is_required), course_ids = v_courses,
                is_active = coalesce((p_row ->> 'is_active')::boolean, is_active),
                upload_accept = case when v_rule then v_accept else upload_accept end,
                img_width = case when v_rule then v_width else img_width end,
                img_height = case when v_rule then v_height else img_height end,
                img_max_kb = case when v_rule then v_img_kb else img_max_kb end,
                pdf_max_kb = case when v_rule then v_pdf_kb else pdf_max_kb end, updated_at = now()
            where id = p_id and institution_id = inst
            returning id into v_id;
            if v_id is null then
                raise exception 'Paper not found.' using errcode = 'P0002';
            end if;
        end if;
    exception when unique_violation then
        raise exception 'A paper with this name already exists.' using errcode = '23505';
    end;
    perform private.audit(inst, 'admission_paper.saved', 'admission_paper', v_id::text, null, p_row);
    return v_id;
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
    d private.drives;
    everyone boolean;
    admin boolean := public.has_permission('settings.manage');
    courses uuid[];
begin
    select * into l from public.leads where id = p_lead and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    if not private.files_on(inst) then
        return jsonb_build_object('on', false);
    end if;
    select * into d from private.drives where tenant_id = inst;
    everyone := private.files_view_all(inst);
    courses := private.paper_courses(l.id);
    return jsonb_build_object(
        'on', true,
        'drive', d.state,
        'folder', inst || '/' || l.id || '/files',
        'can_add', public.can_write() and l.deleted_at is null,
        'papers', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'name_bn', p.name_bn,
                'rule', private.paper_rule(p),
                'has_file', exists (select 1 from public.lead_files f where f.lead_id = l.id and f.paper_id = p.id and f.deleted_at is null))
                order by p.sort_order, p.name)
            from public.admission_papers p
            where p.institution_id = inst and p.is_active and (cardinality(p.course_ids) = 0 or p.course_ids && courses)), '[]'),
        'files', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'mime', f.mime, 'size_bytes', f.size_bytes,
                'paper', p.name, 'paper_bn', p.name_bn, 'at', f.created_at, 'by', pr.full_name,
                'state', case when f.storage_path is not null then case when f.tries >= 8 then 'failed' else 'waiting' end
                              when f.drive_account <> d.account then 'elsewhere' else 'saved' end,
                'can_delete', public.can_write() and (f.uploaded_by = auth.uid() or admin)) order by f.created_at desc)
            from (select * from public.lead_files where lead_id = l.id and deleted_at is null and (uploaded_by = auth.uid() or everyone)
                  order by created_at desc limit 200) f
            left join public.admission_papers p on p.id = f.paper_id
            left join public.profiles pr on pr.id = f.uploaded_by), '[]'));
end
$$;

create or replace function public.lead_file_add(p_id uuid, p_lead uuid, p_name text, p_mime text, p_size integer, p_ext text,
    p_paper uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    f public.lead_files;
    p public.admission_papers;
    path text := inst || '/' || p_lead || '/files/' || p_id || '.' || p_ext;
    ticked boolean := false;
begin
    select * into f from public.lead_files where id = p_id;
    if f.id is not null then
        if f.institution_id is distinct from inst or f.uploaded_by is distinct from auth.uid() then
            raise exception 'Lead not found.' using errcode = 'P0002';
        end if;
        return jsonb_build_object('id', p_id, 'paper_ticked', false);
    end if;
    l := private.call_lead(coalesce(private.media_lead(p_lead), p_lead));
    if not private.files_on(inst) then
        raise exception 'Files are turned off, or Google Drive is not connected.' using errcode = '55000';
    end if;
    if coalesce(p_ext, '') !~ '^[a-z0-9]{1,5}$' or not private.media_uploaded(path) then
        raise exception 'The file has not arrived yet.' using errcode = 'P0002', detail = 'media_missing';
    end if;
    if p_paper is not null then
        select * into p from public.admission_papers where id = p_paper and institution_id = inst;
        if p.id is null then
            raise exception 'Paper not found.' using errcode = 'P0002';
        end if;
        -- the app checks this before it sends; an older app does not know the rule
        if p.upload_accept = 'image' and lower(p_mime) not like 'image/%' then
            raise exception '%: only a picture can be uploaded.', p.name using errcode = '22023';
        elsif p.upload_accept = 'pdf' and lower(p_mime) <> 'application/pdf' then
            raise exception '%: only a PDF can be uploaded.', p.name using errcode = '22023';
        elsif lower(p_mime) = 'application/pdf' and p_size > p.pdf_max_kb * 1024 then
            raise exception '%: a PDF can be at most % KB.', p.name, p.pdf_max_kb using errcode = '22023';
        end if;
    end if;
    insert into public.lead_files (id, institution_id, lead_id, paper_id, name, mime, size_bytes, storage_path, uploaded_by)
    values (p_id, inst, l.id, p.id, left(coalesce(nullif(btrim(p_name), ''), 'file'), 200), lower(p_mime), p_size, path, auth.uid());
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'file_added', jsonb_build_object('file_id', p_id, 'name', left(p_name, 200), 'paper', p.name));
    -- a paper with its file is a paper that was received (a copy), when this person may change the lead
    if p.id is not null and public.can_edit_lead(inst, l.assigned_to)
       and not exists (select 1 from public.lead_papers where lead_id = l.id and paper_id = p.id) then
        perform public.set_lead_paper(l.id, p.id, '{"status": "received", "copy_type": "photocopy"}');
        ticked := true;
    end if;
    perform private.drive_kick(true);
    return jsonb_build_object('id', p_id, 'paper_ticked', ticked);
end
$$;

create or replace function public.self_upload_begin(p_token text, p_session text, p_paper text, p_name text, p_mime text, p_size integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.self_open_lead(p_token, p_session);
    link uuid;
    p public.admission_papers;
    fid uuid := gen_random_uuid();
    path text;
begin
    if l.id is null then
        return jsonb_build_object('ok', false, 'error', 'code');
    end if;
    if l.admitted_at is not null or not (private.self_cfg(l.institution_id) ->> 'papers_on')::boolean then
        return jsonb_build_object('ok', false, 'error', 'closed');
    end if;
    if p_mime is null or p_mime not in ('image/jpeg', 'image/png', 'image/webp', 'application/pdf') then
        return jsonb_build_object('ok', false, 'error', 'type');
    end if;
    if p_size is null or p_size not between 1 and 4194304 then
        return jsonb_build_object('ok', false, 'error', 'size');
    end if;
    select k.id into link from public.self_service_links k where k.token_hash = private.sha256_hex(p_token);
    select x.* into p from public.admission_papers x
    where x.institution_id = l.institution_id and x.is_active and private.self_paper_key(link, x.id) = p_paper
      and (cardinality(x.course_ids) = 0 or x.course_ids && private.paper_courses(l.id));
    if p.id is null then
        return jsonb_build_object('ok', false, 'error', 'paper');
    end if;
    if p.upload_accept = 'image' and p_mime = 'application/pdf' then
        return jsonb_build_object('ok', false, 'error', 'only_image');
    elsif p.upload_accept = 'pdf' and p_mime <> 'application/pdf' then
        return jsonb_build_object('ok', false, 'error', 'only_pdf');
    elsif p_mime = 'application/pdf' and p_size > p.pdf_max_kb * 1024 then
        return jsonb_build_object('ok', false, 'error', 'pdf_big');
    end if;
    if exists (select 1 from public.lead_papers where lead_id = l.id and paper_id = p.id) then
        return jsonb_build_object('ok', false, 'error', 'done');
    end if;
    -- one at a time per lead, so that the limits hold
    perform 1 from public.leads where id = l.id for update;
    -- an upload that never finished does not count
    delete from public.lead_paper_files where lead_id = l.id and status = 'uploading' and created_at < now() - interval '10 minutes';
    if (select count(*) from public.lead_paper_files where lead_id = l.id and paper_id = p.id and status in ('uploading', 'waiting')) >= 3 then
        return jsonb_build_object('ok', false, 'error', 'paper_full');
    end if;
    if (select count(*) from public.lead_paper_files where lead_id = l.id) >= 30
       or (select count(*) from public.lead_paper_files where lead_id = l.id and created_at > now() - interval '1 day') >= 20 then
        return jsonb_build_object('ok', false, 'error', 'too_many');
    end if;
    path := l.institution_id || '/' || l.id || '/' || fid || case p_mime when 'image/jpeg' then '.jpg' when 'image/png' then '.png'
        when 'image/webp' then '.webp' else '.pdf' end;
    insert into public.lead_paper_files (id, institution_id, lead_id, paper_id, storage_path, name, mime, size_bytes)
    values (fid, l.institution_id, l.id, p.id, path,
        coalesce(nullif(left(btrim(regexp_replace(coalesce(p_name, ''), '[[:cntrl:]/\\"<>]+', ' ', 'g')), 120), ''), 'file'), p_mime, p_size);
    return jsonb_build_object('ok', true, 'id', fid, 'path', path);
end
$$;

create or replace function public.self_info(p_token text, p_session text default null, p_user_agent text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    k public.self_service_links := private.self_link(p_token);
    l public.leads;
    cfg jsonb;
    unlocked boolean;
    code_first boolean;
    brand jsonb;
    cur public.pipeline_stages;
    course uuid;
    papers jsonb;
    pay jsonb;
    offer jsonb;
    can_upload boolean;
    tests jsonb;
    form public.self_forms;
    out jsonb;
begin
    if k.id is null then
        return jsonb_build_object('active', false);
    end if;
    select * into l from public.leads where id = k.lead_id;
    cfg := private.self_cfg(k.institution_id);
    unlocked := private.self_session_ok(k.id, p_session);
    -- a link from the public form (D333) says nothing about the lead before the code: anyone can type a number there
    code_first := not unlocked and (k.for_phone is not null or coalesce((cfg ->> 'require_otp_all')::boolean, false));
    -- link previews only look; they are not counted as opens
    if coalesce(p_user_agent, '') !~* '(whatsapp|facebookexternalhit|bot|preview|slack|telegram)' then
        update public.self_service_links set opens = opens + 1, last_opened_at = now() where id = k.id;
        if k.last_opened_at is null
           or (k.last_opened_at at time zone 'Asia/Dhaka')::date < (now() at time zone 'Asia/Dhaka')::date then
            insert into public.lead_activity (institution_id, lead_id, action, details)
            values (k.institution_id, l.id, 'self_opened', '{}');
        end if;
    end if;
    brand := coalesce(private.setting(k.institution_id, 'branding'), '{}');
    select * into cur from public.pipeline_stages where id = l.stage_id;
    course := coalesce(l.admitted_course_id, l.pipeline_course_id, l.course_ids[1]);
    out := jsonb_strip_nulls(jsonb_build_object(
        'active', true,
        'unlocked', unlocked,
        'need_code', code_first,
        'institution', (select name from public.institutions where id = k.institution_id),
        'short_name', nullif(brand ->> 'short_name', ''),
        'phone', nullif(brand ->> 'phone', ''),
        'address', nullif(brand ->> 'address', ''),
        'first_name', case when unlocked or k.for_phone is null then split_part(btrim(l.name), ' ', 1) end,
        'counsellor', (select nullif(split_part(btrim(p.full_name), ' ', 1), '') from public.profiles p where p.id = l.assigned_to
                       and (unlocked or k.for_phone is null)),
        'expires_at', k.expires_at,
        'targets', (select coalesce(jsonb_agg(jsonb_build_object('key', t.key, 'masked', private.mask_phone(t.phone))), '[]')
                    from private.self_link_targets(k) t)));
    if code_first then
        return out;
    end if;
    out := out || jsonb_strip_nulls(jsonb_build_object(
        'course', (select jsonb_build_object('name', c.name, 'name_bn', c.name_bn) from public.courses c where c.id = course),
        'year', (select y.name from public.academic_years y where y.id = l.academic_year_id),
        'admitted', l.admitted_at is not null and l.cancelled_at is null,
        'student_ref', case when unlocked and l.admitted_at is not null then l.student_ref end,
        'steps', (select coalesce(jsonb_agg(jsonb_build_object('name', s.name, 'name_bn', s.name_bn,
                      'state', case when l.admitted_at is not null or s.sort_order < cur.sort_order then 'done'
                                    when s.id = cur.id then 'current' else 'todo' end) order by s.sort_order), '[]')
                  from public.pipeline_stages s
                  where s.institution_id = k.institution_id and s.is_active and s.kind in ('open', 'won')
                    and (s.course_ids is null or cardinality(s.course_ids) = 0 or l.pipeline_course_id = any (s.course_ids)))));
    can_upload := unlocked and l.admitted_at is null and (cfg ->> 'papers_on')::boolean;
    -- what is still to do; the papers and the payment need an unlocked browser
    select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('name', p.name, 'name_bn', p.name_bn,
               'about', p.description,
               'key', case when can_upload and lp.status is null then private.self_paper_key(k.id, p.id) end,
               'rule', case when can_upload and lp.status is null then private.paper_rule(p) end,
               'reason', case when lp.status is null and f.waiting = 0 then f.reason end,
               'files', case when unlocked and lp.status is null then f.files end,
               'state', coalesce(lp.status, case when f.waiting > 0 then 'waiting' when f.reason is not null then 'rejected'
                   when p.is_required then 'missing' else 'optional' end))) order by p.sort_order, p.name), '[]')
    into papers
    from public.admission_papers p
    left join public.lead_papers lp on lp.paper_id = p.id and lp.lead_id = l.id 
    left join lateral (
        select count(*) filter (where x.status = 'waiting') as waiting,
            (array_agg(x.reject_reason order by x.created_at desc) filter (where x.status = 'rejected'))[1] as reason,
            jsonb_agg(jsonb_build_object('key', private.self_paper_key(k.id, x.id), 'name', x.name) order by x.created_at)
                filter (where x.status = 'waiting') as files
        from public.lead_paper_files x where x.lead_id = l.id and x.paper_id = p.id) f on true
    where p.institution_id = k.institution_id and p.is_active
      and (cardinality(p.course_ids) = 0 or p.course_ids && l.course_ids or course = any (p.course_ids));
    select jsonb_build_object('head', x.head, 'amount', x.amount, 'expires_at', x.expires_at,
               'token', case when unlocked then x.token end)
    into pay
    from public.payment_links x where x.lead_id = l.id and x.status = 'open' and x.expires_at > now()
    order by x.created_at desc limit 1;
    if pay is null and private.fee_gateway_live(k.institution_id) and (cfg ->> 'payment_on')::boolean then
        -- nothing was sent: the applicant can pay what is due from here
        select jsonb_build_object('head', d.head, 'amount', d.due, 'can_start', unlocked) into pay
        from private.fee_due(l.id) d where d.due > 0;
    end if;
    select jsonb_build_object('result', o.result, 'confirm_by', o.offer_until, 'answer', o.answer,
        'can_answer', unlocked and o.result = 'selected' and o.answer is null and (cfg ->> 'offer_on')::boolean
            and coalesce(o.offer_until > now(), true),
        'letter', case when unlocked and private.self_offer_letter(l, o.result, o.answer, o.offer_until) then true end,
        'terms', case when unlocked and o.result = 'selected' and o.answer is distinct from 'declined' then private.offer_terms(k.institution_id) end,
        'late', o.answer is null and o.offer_until <= now(),
        'test', case when unlocked then o.test_name end,
        'fee', case when unlocked then l.fee_final end, 'discount', case when unlocked and l.fee_discount > 0 then l.fee_discount end)
    into offer
    from private.self_offer(l.id) o;
    tests := private.self_tests(k.id, l.id);
    select * into form from public.self_forms where lead_id = l.id;
    return out || jsonb_strip_nulls(jsonb_build_object(
        'form', case when l.admitted_at is null and (cfg ->> 'form_on')::boolean then
            case when form.submitted_at is not null then 'submitted' when form.saved_at is not null then 'draft' else 'todo' end end,
        'papers_missing', (select count(*) from jsonb_array_elements(papers) e where e ->> 'state' in ('missing', 'rejected')),
        'papers', case when unlocked then papers end,
        'documents', case when unlocked then private.self_documents(k.id, l.id) end,
        'payment', pay,
        'tests', case when unlocked and l.admitted_at is null then tests end,
        'tests_to_book', case when l.admitted_at is null then (select count(*) from jsonb_array_elements(tests) x
            where not x ? 'booked' and x -> 'slots' <> '[]') end,
        'offer', case when l.admitted_at is null then offer end));
end
$$;
