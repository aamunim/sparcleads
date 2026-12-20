-- D257: the Admission (Mark admitted), Guardian and Payment forms join Settings → Forms. Their built-in
-- fields can be shown, required or hidden (the admission day and the payment day only shown or hidden);
-- the fields other settings govern (batch, section, student ID; transaction ID, college receipt) stay
-- with those settings. Saving checks the required fields on the server. Own fields for these records
-- come later.

-- ---------------------------------------------------------------------------
-- Built-in fields per form
-- ---------------------------------------------------------------------------

create or replace function private.form_builtin_fields(p_form_key text)
returns text[]
language sql
immutable
set search_path = ''
as $$
    select case
        when p_form_key in ('add_lead', 'edit_lead') then array['name', 'phone', 'course', 'source', 'rating', 'referred_by',
            'alt_phone', 'email', 'area', 'workplace', 'guardian', 'notes']
        when p_form_key in ('public_apply', 'public_refer') then array['name', 'phone', 'course', 'education', 'call_time',
            'area', 'note']
        when p_form_key = 'admission' then array['course', 'admitted_at', 'note']
        when p_form_key = 'guardian' then array['relation', 'name', 'phone', 'whatsapp', 'occupation', 'nid']
        when p_form_key = 'payment' then array['amount', 'method', 'paid_at', 'note']
        else array[]::text[]
    end
$$;

-- Fields that can be shown or hidden but not required (a day that defaults to today).
create or replace function private.form_show_only_fields(p_form_key text)
returns text[]
language sql
immutable
set search_path = ''
as $$
    select case p_form_key
        when 'admission' then array['admitted_at']
        when 'payment' then array['paid_at']
        else array[]::text[]
    end
$$;

-- The first required built-in field of the published layout that the saved values leave empty, as words.
create or replace function private.form_missing(p_institution_id uuid, p_form_key text, p_values jsonb)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select case x ->> 'key'
            when 'relation' then 'the relation' when 'name' then 'the name' when 'phone' then 'the phone number'
            when 'whatsapp' then 'the WhatsApp number' when 'occupation' then 'the occupation' when 'nid' then 'the NID'
            when 'note' then 'the note' else x ->> 'key' end
    from public.form_layouts l, jsonb_array_elements(l.layout -> 'sections') s, jsonb_array_elements(coalesce(s -> 'fields', '[]')) x
    where l.institution_id = p_institution_id and l.form_key = p_form_key and l.level_id is null and l.status = 'published'
      and coalesce((x ->> 'required')::boolean, false) and not coalesce((x ->> 'hidden')::boolean, false)
      and x ->> 'key' = any (private.form_builtin_fields(p_form_key))
      and not x ->> 'key' = any (private.form_system_fields(p_form_key))
      and nullif(btrim(coalesce(p_values ->> (x ->> 'key'), '')), '') is null
    limit 1
$$;

-- ---------------------------------------------------------------------------
-- Settings → Forms (replaces D230 / D255)
-- ---------------------------------------------------------------------------

create or replace function public.forms_overview()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.is_active_member() or not public.has_permission('config.forms') then
        raise exception 'You don''t have permission to change forms.' using errcode = '42501';
    end if;
    return (
        select jsonb_agg(jsonb_build_object(
                'form_key', k.key,
                'version', coalesce(l.version, 0),
                'updated_at', l.updated_at,
                'by', p.full_name,
                'hidden', coalesce((select count(*) from jsonb_array_elements(l.layout -> 'sections') s,
                    jsonb_array_elements(coalesce(s -> 'fields', '[]')) x where coalesce((x ->> 'hidden')::boolean, false)), 0),
                'required', coalesce((select count(*) from jsonb_array_elements(l.layout -> 'sections') s,
                    jsonb_array_elements(coalesce(s -> 'fields', '[]')) x where coalesce((x ->> 'required')::boolean, false)), 0),
                'protection', case when k.key in ('public_apply', 'public_refer') then private.form_protection(inst, k.key) end)
            order by k.n)
        from unnest(array['add_lead', 'edit_lead', 'admission', 'guardian', 'payment', 'public_apply', 'public_refer']) with ordinality k(key, n)
        left join public.form_layouts l on l.institution_id = inst and l.form_key = k.key and l.level_id is null
            and l.status = 'published'
        left join public.profiles p on p.id = l.updated_by);
end
$$;


create or replace function public.form_settings(p_form_key text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.form_layouts;
begin
    if not public.is_active_member() or not public.has_permission('config.forms') then
        raise exception 'You don''t have permission to change forms.' using errcode = '42501';
    end if;
    if p_form_key not in ('add_lead', 'edit_lead', 'admission', 'guardian', 'payment', 'public_apply', 'public_refer') then
        raise exception 'This form cannot be changed here yet.' using errcode = '22023';
    end if;
    select * into l from public.form_layouts
    where institution_id = inst and form_key = p_form_key and level_id is null and status = 'published';
    return jsonb_build_object(
        'form_key', p_form_key,
        'version', coalesce(l.version, 0),
        'updated_at', l.updated_at,
        'by', (select full_name from public.profiles where id = l.updated_by),
        'layout', l.layout,
        'protection', case when p_form_key in ('public_apply', 'public_refer') then private.form_protection(inst, p_form_key) end,
        'system_fields', to_jsonb(private.form_system_fields(p_form_key)),
        'builtin_fields', to_jsonb(private.form_builtin_fields(p_form_key)),
        'show_only', to_jsonb(private.form_show_only_fields(p_form_key)),
        'sms_ready', private.sms_provider_ready(inst),
        'captcha_ready', false,
        'slug', (select slug from public.institutions where id = inst));
end
$$;


create or replace function public.publish_form(p_form_key text, p_level_id uuid, p_layout jsonb, p_expected_version integer)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    cur public.form_layouts;
    f jsonb;
    sys text;
    keys text[] := '{}';
    next_version integer;
begin
    if not public.can_write() or not public.has_permission('config.forms') then
        raise exception 'You don''t have permission to change forms.' using errcode = '42501';
    end if;
    if jsonb_typeof(p_layout) <> 'object' or jsonb_typeof(p_layout -> 'sections') <> 'array' then
        raise exception 'A form needs sections.' using errcode = '22023';
    end if;
    for f in select x from jsonb_array_elements(p_layout -> 'sections') s, jsonb_array_elements(coalesce(s -> 'fields', '[]')) x loop
        if coalesce(f ->> 'key', '') = '' then
            raise exception 'Every field on a form needs its key.' using errcode = '22023';
        end if;
        if f ->> 'key' = any (keys) then
            raise exception '% is on the form twice.', f ->> 'key' using errcode = '22023';
        end if;
        keys := keys || (f ->> 'key');
        if f ->> 'key' = any (private.form_system_fields(p_form_key))
           and (coalesce((f ->> 'hidden')::boolean, false) or (f ->> 'required') = 'false' or f ? 'show_if') then
            raise exception '% is needed by the app and cannot be hidden or made optional.', f ->> 'key' using errcode = '22023';
        end if;
        if f ->> 'key' = any (private.form_show_only_fields(p_form_key)) and coalesce((f ->> 'required')::boolean, false) then
            raise exception '% can be shown or hidden, not required.', f ->> 'key' using errcode = '22023';
        end if;
        -- own fields belong to the lead forms for now; the record forms take their built-in fields only
        if p_form_key in ('admission', 'guardian', 'payment') and not f ->> 'key' = any (private.form_builtin_fields(p_form_key)) then
            raise exception 'Unknown field: %', f ->> 'key' using errcode = '22023';
        end if;
        if not f ->> 'key' = any (private.form_builtin_fields(p_form_key)) and not private.reserved_field_key(f ->> 'key')
           and not exists (select 1 from public.custom_field_defs d where d.institution_id = inst and d.entity = 'lead'
                           and d.key = f ->> 'key' and d.archived_at is null) then
            raise exception 'Unknown field: %', f ->> 'key' using errcode = '22023';
        end if;
    end loop;
    foreach sys in array private.form_system_fields(p_form_key) loop
        if not sys = any (keys) then
            raise exception '% is needed by the app and must stay on the form.', sys using errcode = '22023';
        end if;
    end loop;
    if p_form_key = 'guardian' and (select count(*) from jsonb_array_elements(p_layout -> 'sections') s,
            jsonb_array_elements(coalesce(s -> 'fields', '[]')) x
            where x ->> 'key' in ('name', 'phone') and coalesce((x ->> 'hidden')::boolean, false)) = 2 then
        raise exception 'A guardian needs a name or a phone number: keep one of them.' using errcode = '22023';
    end if;
    perform private.check_form_protection(inst, p_form_key, p_layout -> 'protection');
    perform private.check_form_texts(p_form_key, p_layout -> 'texts');
    perform private.check_form_sections(inst, p_form_key, p_layout);
    if (select count(distinct (form_key, level_id)) from public.form_layouts where institution_id = inst and status = 'published'
          and not (form_key = p_form_key and level_id is not distinct from p_level_id)) >= 50 then
        raise exception 'At most 50 forms.' using errcode = '54000';
    end if;

    select * into cur from public.form_layouts
    where institution_id = inst and form_key = p_form_key and level_id is not distinct from p_level_id and status = 'published'
    for update;
    if coalesce(cur.version, 0) <> p_expected_version then
        raise exception 'Someone else published a change to this form. Reload to see it.' using errcode = '40001';
    end if;
    next_version := coalesce(cur.version, 0) + 1;
    update public.form_layouts set status = 'retired' where id = cur.id;
    insert into public.form_layouts (institution_id, form_key, level_id, version, status, layout, updated_by)
    values (inst, p_form_key, p_level_id, next_version, 'published', p_layout, auth.uid());
    perform private.config_version(inst, 'forms', p_form_key || coalesce(':' || p_level_id, ''), cur.layout, p_layout);
    return next_version;
end
$$;


-- ---------------------------------------------------------------------------
-- Saving checks the form's required fields. The earlier functions move to private unchanged and the
-- public ones check first.
-- ---------------------------------------------------------------------------

alter function public.mark_admitted(uuid, uuid, uuid, timestamptz, text, text, uuid) set schema private;
alter function private.mark_admitted(uuid, uuid, uuid, timestamptz, text, text, uuid) rename to admit_lead;
alter function public.guardian_save(uuid, uuid, jsonb) set schema private;
alter function private.guardian_save(uuid, uuid, jsonb) rename to guardian_write;
alter function public.record_payment(uuid, jsonb) set schema private;
alter function private.record_payment(uuid, jsonb) rename to payment_write;
revoke all on function private.admit_lead(uuid, uuid, uuid, timestamptz, text, text, uuid), private.guardian_write(uuid, uuid, jsonb),
    private.payment_write(uuid, jsonb) from public, anon, authenticated;

create or replace function public.mark_admitted(p_lead_id uuid, p_course_id uuid, p_batch_id uuid default null,
    p_admitted_at timestamptz default null, p_student_ref text default null, p_note text default null,
    p_section_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    miss text := private.form_missing(public.current_institution_id(), 'admission', jsonb_build_object('note', p_note));
begin
    if miss is not null then
        raise exception 'Please fill in %.', miss using errcode = '22023';
    end if;
    return private.admit_lead(p_lead_id, p_course_id, p_batch_id, p_admitted_at, p_student_ref, p_note, p_section_id);
end
$$;

create or replace function public.guardian_save(p_lead_id uuid, p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    miss text := private.form_missing(public.current_institution_id(), 'guardian', p);
begin
    if miss is not null then
        raise exception 'Please fill in %.', miss using errcode = '22023';
    end if;
    return private.guardian_write(p_lead_id, p_id, p);
end
$$;

create or replace function public.record_payment(p_lead_id uuid, p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    miss text := private.form_missing(public.current_institution_id(), 'payment', p);
begin
    if miss is not null then
        raise exception 'Please fill in %.', miss using errcode = '22023';
    end if;
    return private.payment_write(p_lead_id, p);
end
$$;

revoke all on function private.form_show_only_fields(text), private.form_missing(uuid, text, jsonb) from public, anon, authenticated;
revoke execute on function public.mark_admitted(uuid, uuid, uuid, timestamptz, text, text, uuid), public.guardian_save(uuid, uuid, jsonb),
    public.record_payment(uuid, jsonb) from public, anon;
grant execute on function public.mark_admitted(uuid, uuid, uuid, timestamptz, text, text, uuid), public.guardian_save(uuid, uuid, jsonb),
    public.record_payment(uuid, jsonb) to authenticated;
