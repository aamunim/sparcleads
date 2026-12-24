-- An own field can show on what is picked in more of the form's built-in fields (D384, continues D255, D361): the source and
-- branch of a lead, the class at admission, how a payment was made, and the course or branch on the online form.

create function private.form_condition_fields(p_form_key text)
returns text[]
language sql
immutable
set search_path = ''
as $$
    select case p_form_key
        when 'add_lead' then array['rating', 'course', 'source', 'branch']
        when 'edit_lead' then array['rating', 'course', 'source', 'branch']
        when 'admission' then array['course']
        when 'payment' then array['method']
        when 'public_apply' then array['course', 'branch']
        when 'public_refer' then array['course']
        else array[]::text[]
    end
$$;

-- The values of a condition on a built-in field: things of this institution. One that is switched off later may stay.
create function private.check_condition_values(p_institution_id uuid, p_key text, p_values text[])
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    case p_key
        when 'rating' then
            if not p_values <@ array['hot', 'warm', 'cold'] then
                raise exception 'Pick hot, warm or cold.' using errcode = '22023';
            end if;
        when 'course' then
            if exists (select 1 from unnest(p_values) x
                       where not exists (select 1 from public.courses k where k.institution_id = p_institution_id and k.id::text = x)) then
                raise exception 'Pick a course of your institution.' using errcode = '22023';
            end if;
        when 'source' then
            if exists (select 1 from unnest(p_values) x
                       where not exists (select 1 from public.lead_sources k where k.institution_id = p_institution_id and k.id::text = x)) then
                raise exception 'Pick a source of your institution.' using errcode = '22023';
            end if;
        when 'branch' then
            if exists (select 1 from unnest(p_values) x
                       where not exists (select 1 from public.branches k where k.institution_id = p_institution_id and k.id::text = x)) then
                raise exception 'Pick a branch of your institution.' using errcode = '22023';
            end if;
        -- a way to pay is a name in the settings, so an old one can stand in a condition
        when 'method' then
            null;
    end case;
end
$$;

drop function private.check_record_custom(uuid, text, jsonb);
drop function private.form_custom_values(uuid, text, jsonb);

create or replace function private.check_form_sections(p_institution_id uuid, p_form_key text, p_layout jsonb)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    s jsonb;
    i integer := 0;
    f jsonb;
    c jsonb;
    ctl jsonb;
    d public.custom_field_defs;
    v text;
    fields jsonb := '{}';
begin
    if jsonb_array_length(p_layout -> 'sections') not between 1 and 20 then
        raise exception 'A form has 1 to 20 sections.' using errcode = '22023';
    end if;
    if p_layout ? 'clear_hidden_on_save' and jsonb_typeof(p_layout -> 'clear_hidden_on_save') <> 'boolean' then
        raise exception 'Clear hidden answers must be yes or no.' using errcode = '22023';
    end if;
    for s in select x from jsonb_array_elements(p_layout -> 'sections') x loop
        i := i + 1;
        if jsonb_typeof(s) <> 'object' then
            raise exception 'Each section must be an object.' using errcode = '22023';
        end if;
        if length(coalesce(s ->> 'title_en', '')) > 60 or length(coalesce(s ->> 'title_bn', '')) > 60 then
            raise exception 'A section title is at most 60 letters.' using errcode = '22023';
        end if;
        if s ? 'collapsed' and jsonb_typeof(s -> 'collapsed') <> 'boolean' then
            raise exception 'Collapsed must be yes or no.' using errcode = '22023';
        end if;
        if i > 1 then
            if btrim(coalesce(s ->> 'title_en', '')) = '' and btrim(coalesce(s ->> 'title_bn', '')) = '' then
                raise exception 'Give section % a title.', i using errcode = '22023';
            end if;
            if jsonb_array_length(coalesce(s -> 'fields', '[]')) = 0 then
                raise exception 'Section % has no fields.', i using errcode = '22023';
            end if;
            if exists (select 1 from jsonb_array_elements(s -> 'fields') x
                       where x ->> 'key' = any (private.form_builtin_fields(p_form_key))) then
                raise exception 'Built-in fields stay in the first section.' using errcode = '22023';
            end if;
        end if;
        for f in select x from jsonb_array_elements(coalesce(s -> 'fields', '[]')) x loop
            fields := fields || jsonb_build_object(f ->> 'key', f);
        end loop;
    end loop;

    for f in select value from jsonb_each(fields) loop
        c := f -> 'show_if';
        continue when c is null or c = 'null'::jsonb;
        if f ->> 'key' = any (private.form_builtin_fields(p_form_key)) then
            raise exception 'Only own fields can show on a condition: %', f ->> 'key' using errcode = '22023';
        end if;
        if coalesce((f ->> 'hidden')::boolean, false) then
            raise exception 'A hidden field cannot have a condition: %', f ->> 'key' using errcode = '22023';
        end if;
        if jsonb_typeof(c) <> 'object' or coalesce(c ->> 'key', '') = '' or jsonb_typeof(c -> 'values') <> 'array'
           or jsonb_array_length(c -> 'values') not between 1 and 30
           or exists (select 1 from jsonb_array_elements(c -> 'values') x
                      where jsonb_typeof(x) <> 'string' or length(x #>> '{}') not between 1 and 200) then
            raise exception 'A condition needs a field and 1 to 30 values: %', f ->> 'key' using errcode = '22023';
        end if;
        if c ->> 'key' = f ->> 'key' then
            raise exception 'A field cannot depend on itself: %', f ->> 'key' using errcode = '22023';
        end if;
        ctl := fields -> (c ->> 'key');
        if ctl is null or coalesce((ctl ->> 'hidden')::boolean, false) then
            raise exception 'The field a condition uses must be on the form and shown: %', c ->> 'key' using errcode = '22023';
        end if;
        if ctl ? 'show_if' and ctl -> 'show_if' <> 'null'::jsonb then
            raise exception 'The field a condition uses cannot have a condition itself: %', c ->> 'key' using errcode = '22023';
        end if;
        if c ->> 'key' = any (private.form_condition_fields(p_form_key)) then
            perform private.check_condition_values(p_institution_id, c ->> 'key',
                array(select jsonb_array_elements_text(c -> 'values')));
            continue;
        end if;
        select * into d from public.custom_field_defs
        where institution_id = p_institution_id and entity = private.form_entity(p_form_key) and key = c ->> 'key'
          and archived_at is null;
        if d.id is null or d.type not in ('dropdown', 'multi_select', 'yes_no') then
            raise exception 'A condition can use a choice or yes/no field: %', c ->> 'key' using errcode = '22023';
        end if;
        for v in select jsonb_array_elements_text(c -> 'values') loop
            if d.type = 'yes_no' and v not in ('true', 'false') then
                raise exception 'Pick yes or no.' using errcode = '22023';
            end if;
            if d.type <> 'yes_no' and not exists (select 1 from jsonb_array_elements(d.config -> 'options') o where o ->> 'key' = v) then
                raise exception 'Unknown choice % of %', v, d.key using errcode = '22023';
            end if;
        end loop;
    end loop;
end
$$;

create or replace function private.check_record_custom(p_institution_id uuid, p_form_key text, p_custom jsonb, p_picked jsonb default '{}')
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    miss text;
begin
    if jsonb_typeof(coalesce(p_custom, '{}')) <> 'object' then
        raise exception 'Own field values must be an object.' using errcode = '22023';
    end if;
    perform private.check_custom_values(p_institution_id, private.form_entity(p_form_key), coalesce(p_custom, '{}'));
    miss := private.form_custom_missing(p_institution_id, p_form_key, p_picked || coalesce(p_custom, '{}'));
    if miss is not null then
        raise exception 'Please fill in %.', miss using errcode = '22023';
    end if;
end
$$;

create or replace function private.form_custom_values(p_institution_id uuid, p_form_key text, p_custom jsonb, p_picked jsonb default '{}')
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    allowed text[];
    shown jsonb := '{}';
    pf jsonb;
    k text;
    v jsonb;
    clean jsonb := '{}';
begin
    if jsonb_typeof(p_custom) <> 'object' then
        return null;
    end if;
    pf := private.form_public_fields(p_institution_id, p_form_key);
    allowed := array(select f ->> 'key' from jsonb_array_elements(pf) f);
    for k, v in select * from jsonb_each(p_custom) loop
        continue when not k = any (allowed) or v = 'null'::jsonb;
        if jsonb_typeof(v) = 'string' then
            continue when btrim(v #>> '{}') = '';
            v := to_jsonb(left(btrim(v #>> '{}'), 2000));
        end if;
        begin
            perform private.check_custom_values(p_institution_id, 'lead', jsonb_build_object(k, v));
            clean := clean || jsonb_build_object(k, v);
        exception when others then
            null;
        end;
    end loop;
    -- a field whose condition the answers do not meet is not on the form
    for k in select f ->> 'key' from jsonb_array_elements(pf) f
             where clean ? (f ->> 'key') and private.form_shows(f -> 'show_if', p_picked || clean) loop
        shown := shown || jsonb_build_object(k, clean -> k);
    end loop;
    return nullif(shown, '{}');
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
    perform private.check_record_custom(inst, 'admission', p_custom, jsonb_build_object('course', p_course_id));
    -- a class of a level with its own years is admitted into that level's year (D328)
    perform set_config('app.lead_system_write', 'on', true);
    update public.leads l set academic_year_id = private.fitting_year(inst, c.level_id, l.academic_year_id)
    from public.courses c
    where l.id = p_lead_id and l.institution_id = inst and l.admitted_at is null and c.id = p_course_id and c.institution_id = inst
      and l.academic_year_id is distinct from private.fitting_year(inst, c.level_id, l.academic_year_id);
    perform set_config('app.lead_system_write', 'off', true);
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

create or replace function public.student_fields_save(p_lead_id uuid, p_custom jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    if not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    l := private.pipeline_lead(p_lead_id);
    if not public.can_edit_lead(inst, l.assigned_to) then
        raise exception 'You can''t change this lead.' using errcode = '42501';
    end if;
    perform private.check_record_custom(inst, 'admission', p_custom, jsonb_build_object('course', l.admitted_course_id));
    update public.leads set student_custom = jsonb_strip_nulls(coalesce(p_custom, '{}')) where id = l.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'student_fields_changed', jsonb_build_object('keys', (select jsonb_agg(k) from jsonb_object_keys(coalesce(p_custom, '{}')) k)));
end
$$;

create or replace function public.record_payment(p_lead_id uuid, p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    miss text := private.form_missing(inst, 'payment', p);
    r jsonb;
    v_request uuid := (p ->> 'request_id')::uuid;
    old public.fee_payments;
begin
    if v_request is not null then
        -- two of the same at once: the second waits here and then finds the first
        perform pg_advisory_xact_lock(hashtextextended('payment:' || inst::text || v_request::text, 0));
        select * into old from public.fee_payments where institution_id = inst and request_id = v_request;
        if old.id is not null then
            if old.lead_id <> p_lead_id or old.received_by is distinct from auth.uid() or not public.can_take_payment() then
                raise exception 'You can''t take payments.' using errcode = '42501';
            end if;
            return jsonb_build_object('id', old.id, 'receipt_no', old.receipt_no,
                'due', (select l.fee_due from public.leads l where l.id = old.lead_id));
        end if;
    end if;
    if miss is not null then
        raise exception 'Please fill in %.', miss using errcode = '22023';
    end if;
    perform private.check_record_custom(inst, 'payment', p -> 'custom', jsonb_build_object('method', p -> 'method'));
    r := private.payment_write(p_lead_id, p - 'custom' - 'request_id');
    if p ? 'custom' then
        update public.fee_payments set custom = jsonb_strip_nulls(p -> 'custom') where id = (r ->> 'id')::uuid;
    end if;
    if v_request is not null then
        update public.fee_payments set request_id = v_request where id = (r ->> 'id')::uuid;
    end if;
    return r;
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
    clean := private.form_custom_values(e.institution_id, e.form_key, e.fields -> 'custom',
        jsonb_build_object('course', e.fields -> 'course_id', 'branch', e.fields -> 'branch_id'));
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

create or replace function public.lead_pipeline(p_lead_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'history', coalesce((select jsonb_agg(jsonb_build_object('from', h.from_stage_id, 'to', h.to_stage_id, 'at', h.changed_at,
                                'note', h.note, 'by', p.full_name) order by h.changed_at desc, h.id desc)
                             from (select * from public.lead_stage_history where lead_id = l.id order by changed_at desc, id desc limit 50) h
                             left join public.profiles p on p.id = h.changed_by), '[]'),
        'follow_up', (select jsonb_build_object('id', f.id, 'due_at', f.due_at, 'note', f.note, 'purpose', f.purpose)
                      from public.follow_ups f where f.lead_id = l.id and f.status = 'pending'),
        'lost', case when l.lost_at is not null then jsonb_build_object('at', l.lost_at, 'note', l.lost_note,
                    'reason', (select name from public.lost_reasons where id = l.lost_reason_id),
                    'by', (select full_name from public.profiles where id = l.lost_by)) end,
        'year', (select jsonb_build_object('id', y.id, 'name', y.name, 'status', y.status)
                 from public.academic_years y where y.id = l.academic_year_id),
        'admission', case when l.admitted_at is not null or l.cancelled_at is not null then jsonb_build_object(
                    'admitted_at', l.admitted_at,
                    'by', (select full_name from public.profiles where id = l.admitted_by),
                    'course', (select name from public.courses where id = l.admitted_course_id),
                    'course_id', l.admitted_course_id,
                    'batch', (select name from public.batches where id = l.admitted_batch_id),
                    'section', (select name from public.batch_sections where id = l.admitted_section_id),
                    'student_ref', l.student_ref,
                    'note', l.admission_note,
                    'cancelled_at', l.cancelled_at,
                    'cancel_reason', l.cancel_reason,
                    'cancel_note', l.cancel_note,
                    'cancelled_by', (select full_name from public.profiles where id = l.cancelled_by)) end,
        'can_admit', public.can_mark_admitted() and public.can_edit_lead(l.institution_id, l.assigned_to),
        'can_cancel', public.can_cancel_admission() and public.can_edit_lead(l.institution_id, l.assigned_to))
    from public.leads l
    where l.id = p_lead_id and l.institution_id = public.current_institution_id() and public.is_active_member()
      and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
$$;

revoke all on function private.form_condition_fields(text), private.check_condition_values(uuid, text, text[]),
    private.check_record_custom(uuid, text, jsonb, jsonb), private.form_custom_values(uuid, text, jsonb, jsonb)
    from public, anon, authenticated;
