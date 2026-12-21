-- D290: Institution structure in use, part 2 (admission and public forms).
-- Mark admitted gets the lead's branch, each class's branch, the branch list (two or more branches) and whether
-- the batch level shows, so the sheet offers that branch's classes and their sections; admitting to a class of
-- one branch moves the student to that branch. The public apply page gets the branch list and each class's
-- branch, and a lead made from it takes the class's branch, else the branch picked on the page.

create or replace function public.admission_form(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    cfg jsonb;
    st jsonb;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or l.deleted_at is not null or l.merged_into is not null
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    cfg := coalesce(private.setting(inst, 'admission'), '{}');
    st := coalesce(private.setting(inst, 'structure'), '{}');
    return jsonb_build_object(
        'can_mark', public.can_mark_admitted() and public.can_edit_lead(inst, l.assigned_to),
        'batch_required', coalesce((cfg ->> 'batch_required')::boolean, false),
        'allow_overbooking', coalesce((cfg ->> 'allow_overbooking')::boolean, false),
        'id_mode', coalesce(cfg -> 'student_id' ->> 'mode', 'auto'),
        'papers_on_admit', coalesce(cfg ->> 'papers_on_admit', 'warn'),
        'kept_ref', l.student_ref,
        'branch_id', l.branch_id,
        'show_batches', coalesce((st ->> 'show_batches')::boolean, true),
        -- with two or more branches the sheet offers the lead's branch's classes first (D290)
        'branches', (select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name) order by b.name)
                     from public.branches b where b.institution_id = inst and b.is_active
                     having count(*) > 1),
        'year', (select jsonb_build_object('id', y.id, 'name', y.name, 'status', y.status)
                 from public.academic_years y where y.id = l.academic_year_id),
        'courses', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'name_bn', c.name_bn,
                        'short_code', c.short_code, 'branch_id', c.branch_id, 'interested', c.id = any (l.course_ids))
                    order by (c.id = any (l.course_ids)) desc, c.sort_order, c.name)
                from public.courses c where c.institution_id = inst and c.is_active), '[]'));
end
$$;

create or replace function public.mark_admitted(p_lead_id uuid, p_course_id uuid, p_batch_id uuid default null,
    p_admitted_at timestamptz default null, p_student_ref text default null, p_note text default null,
    p_section_id uuid default null, p_custom jsonb default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    miss text := private.form_missing(inst, 'admission', jsonb_build_object('note', p_note));
    r jsonb;
begin
    if miss is not null then
        raise exception 'Please fill in %.', miss using errcode = '22023';
    end if;
    perform private.check_record_custom(inst, 'admission', p_custom);
    r := private.admit_lead(p_lead_id, p_course_id, p_batch_id, p_admitted_at, p_student_ref, p_note, p_section_id);
    -- a student admitted to a class of one branch belongs to that branch (D290)
    update public.leads l set branch_id = c.branch_id
    from public.courses c
    where l.id = p_lead_id and l.institution_id = inst and c.id = p_course_id and c.institution_id = inst
      and c.branch_id is not null and l.branch_id is distinct from c.branch_id;
    if p_custom is not null then
        update public.leads set student_custom = jsonb_strip_nulls(p_custom) where id = p_lead_id and institution_id = inst;
    end if;
    return r;
end
$$;

create or replace function public.public_form_info(p_slug text, p_form_key text, p_ref text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst public.institutions;
    prot jsonb;
    payload text;
    brand jsonb;
    ref jsonb;
    r public.referrers;
    inviter jsonb;
    limit_to uuid[];
begin
    select * into inst from public.institutions where slug = lower(p_slug);
    if inst.id is null or p_form_key not in ('public_apply', 'public_refer')
       or inst.status not in ('trial', 'active', 'past_due', 'grace') then
        return jsonb_build_object('open', false);
    end if;
    if p_ref is not null and private.referral_links_on(inst.id) then
        ref := private.referral_link_resolve(inst.id, p_ref);
    end if;
    if p_form_key = 'public_refer' and ref is null then
        return jsonb_build_object('open', false);
    end if;
    if ref is not null then
        select * into r from public.referrers where id = (ref ->> 'referrer_id')::uuid;
        limit_to := array(select jsonb_array_elements_text(ref -> 'courses')::uuid);
        inviter := jsonb_build_object(
            'code', ref ->> 'code',
            'name', case when (ref ->> 'hide_name')::boolean then null else r.name end,
            'info', case when (ref ->> 'show_info')::boolean and not (ref ->> 'hide_name')::boolean
                         then private.referrer_info_line(r.id) end);
    end if;
    brand := coalesce(private.setting(inst.id, 'branding'), '{}');
    prot := private.form_protection(inst.id, p_form_key);
    payload := inst.id::text || ':' || p_form_key || ':' || extract(epoch from now())::bigint || ':' || private.short_token(12);
    return jsonb_strip_nulls(jsonb_build_object(
        'open', true,
        'institution', inst.name,
        'institution_bn', inst.name_bn,
        'short_name', nullif(brand ->> 'short_name', ''),
        'phone', nullif(brand ->> 'phone', ''),
        'address', nullif(brand ->> 'address', ''),
        'inviter', inviter,
        'courses', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'name_bn', c.name_bn,
                                    'branch_id', c.branch_id)
                                    order by c.sort_order, c.name), '[]')
                    from public.courses c
                    where c.institution_id = inst.id and c.is_active
                      and (coalesce(cardinality(limit_to), 0) = 0 or c.id = any (limit_to))),
        -- with two or more branches the page asks for one and narrows the classes to it (D290)
        'branches', (select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name) order by b.name)
                     from public.branches b where b.institution_id = inst.id and b.is_active
                     having count(*) > 1),
        'layout', (select l.layout - 'protection' from public.form_layouts l
                   where l.institution_id = inst.id and l.form_key = p_form_key and l.status = 'published'
                   order by l.level_id nulls first limit 1),
        'custom_fields', private.form_public_fields(inst.id, p_form_key),
        'consent', (select jsonb_build_object('version_id', t.id, 'text_en', t.text_en, 'text_bn', t.text_bn, 'channels', t.channels)
                    from public.consent_texts t where t.institution_id = inst.id and t.form_key = p_form_key
                    order by t.version desc limit 1),
        'captcha', prot ->> 'captcha',
        'form_token', private.form_token_sign(payload)));
end
$$;

create or replace function private.form_entry_accepted(p_entry_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    e public.public_form_entries;
    existing uuid;
    v_id uuid;
    course uuid;
    ref jsonb;
    limit_to uuid[];
    v_note text;
    r public.referrers;
    u uuid;
    clean jsonb;
    v_branch uuid;
begin
    select * into e from public.public_form_entries where id = p_entry_id;
    if e.id is null or e.form_key not in ('public_apply', 'public_refer') then
        return null;
    end if;
    if nullif(e.fields ->> 'ref', '') is not null and private.referral_links_on(e.institution_id) then
        ref := private.referral_link_resolve(e.institution_id, e.fields ->> 'ref');
    end if;
    if ref is not null then
        limit_to := array(select jsonb_array_elements_text(ref -> 'courses')::uuid);
        course := (select id from public.courses where institution_id = e.institution_id and is_active
                   and id::text = e.fields ->> 'course_id'
                   and (cardinality(limit_to) = 0 or id = any (limit_to)));
        if course is null and cardinality(limit_to) = 1 then
            course := limit_to[1];
        end if;
        v_note := nullif(concat_ws(E'\n',
            nullif(btrim(coalesce(e.fields ->> 'note', '')), ''),
            case when nullif(e.fields ->> 'call_time', '') is not null then 'Call time: ' || (e.fields ->> 'call_time') end,
            case when nullif(e.fields ->> 'education', '') is not null then 'Education: ' || (e.fields ->> 'education') end), '');
        select * into r from public.referrers where id = (ref ->> 'referrer_id')::uuid;
        insert into public.referrals (institution_id, referrer_id, name, phone, course_id, area, note, channel, link_code, link_courses)
        values (e.institution_id, r.id, left(coalesce(nullif(btrim(e.fields ->> 'name'), ''), 'Web applicant'), 80), e.phone_norm,
            course, left(nullif(btrim(coalesce(e.fields ->> 'area', '')), ''), 80), left(v_note, 500), 'referrer_link',
            ref ->> 'code', limit_to)
        on conflict (institution_id, phone) where status = 'new' do nothing
        returning id into v_id;
        if v_id is not null then
            perform private.referrer_log(r.id, 'referral', left(btrim(e.fields ->> 'name'), 80),
                jsonb_build_object('referral_id', v_id, 'channel', 'referrer_link', 'code', ref ->> 'code'));
            for u in select private.referral_managers(e.institution_id) loop
                perform private.notify_i18n(e.institution_id, u, 'referral', jsonb_build_object(
                    'en', jsonb_build_object('title', '🔗 New referral through ' || r.name || '''s link', 'body', left(btrim(e.fields ->> 'name'), 80)),
                    'bn', jsonb_build_object('title', '🔗 ' || r.name || '-এর লিংকে নতুন রেফারেল', 'body', left(btrim(e.fields ->> 'name'), 80))),
                    jsonb_build_object('route', '/referrals'), 'referral:' || v_id);
            end loop;
        end if;
        return null;
    end if;
    if e.form_key <> 'public_apply' then
        return null;
    end if;
    select id into existing from public.leads
    where institution_id = e.institution_id and deleted_at is null and merged_into is null
      and (phone = e.phone_norm or alt_phone = e.phone_norm or e.phone_norm = any (extra_phones))
    order by created_at limit 1;
    if existing is not null then
        insert into public.lead_activity (institution_id, lead_id, action, details)
        values (e.institution_id, existing, 'web_form', jsonb_build_object('again', true, 'entry_id', e.id,
            'reviewed_by', e.reviewed_by, 'note', left(e.fields ->> 'note', 500)));
        return existing;
    end if;
    -- values for the custom fields this form shows (D230); a value the field refuses is dropped, not the lead
    clean := private.form_custom_values(e.institution_id, e.form_key, e.fields -> 'custom');
    course := (select id from public.courses where institution_id = e.institution_id and is_active
               and id::text = e.fields ->> 'course_id');
    -- the class's own branch, else the branch picked on the page (D290)
    v_branch := coalesce((select branch_id from public.courses where id = course),
        (select id from public.branches where institution_id = e.institution_id and is_active
         and id::text = e.fields ->> 'branch_id'));
    perform set_config('app.lead_system_write', 'on', true);
    v_id := private.lead_insert(e.institution_id, jsonb_strip_nulls(jsonb_build_object(
        'name', left(coalesce(nullif(btrim(e.fields ->> 'name'), ''), 'Web applicant'), 120),
        'phone', e.phone_norm, 'email', nullif(lower(btrim(e.fields ->> 'email')), ''),
        'area', left(e.fields ->> 'area', 120), 'notes', left(e.fields ->> 'note', 5000),
        'source_id', (select id from public.lead_sources where institution_id = e.institution_id and key = 'website'),
        'assignment_method', 'form', 'branch_id', v_branch, 'custom', clean)));
    if course is not null then
        insert into public.lead_courses (lead_id, course_id, institution_id) values (v_id, course, e.institution_id);
        update public.leads set course_ids = array[course], pipeline_course_id = course where id = v_id;
    end if;
    perform set_config('app.lead_system_write', 'off', true);
    insert into public.lead_activity (institution_id, lead_id, action, details)
    values (e.institution_id, v_id, 'web_form', jsonb_build_object('entry_id', e.id, 'reviewed_by', e.reviewed_by));
    return v_id;
end
$$;
