-- D258: own fields for students, guardians and payments. Settings → Own fields has a tab per record; the
-- Admission, Guardian and Payment forms show, require or hide them like the lead forms (one section, no
-- conditions for now). Values live in `leads.student_custom`, `lead_guardians.custom` and
-- `fee_payments.custom`; saving checks them and the required ones.

alter table public.leads add column student_custom jsonb not null default '{}'
    check (jsonb_typeof(student_custom) = 'object' and pg_column_size(student_custom) <= 16384);
alter table public.lead_guardians add column custom jsonb not null default '{}'
    check (jsonb_typeof(custom) = 'object' and pg_column_size(custom) <= 16384);
alter table public.fee_payments add column custom jsonb not null default '{}'
    check (jsonb_typeof(custom) = 'object' and pg_column_size(custom) <= 16384);

-- ---------------------------------------------------------------------------
-- Where each record type keeps its values
-- ---------------------------------------------------------------------------

create or replace function private.field_table(p_entity text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case p_entity when 'lead' then 'leads' when 'student' then 'leads' when 'guardian' then 'lead_guardians'
        when 'payment' then 'fee_payments' when 'referrer' then 'referrers' when 'structure_node' then 'structure_nodes' end
$$;

create or replace function private.field_column(p_entity text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case p_entity when 'student' then 'student_custom' else 'custom' end
$$;

-- The record type whose own fields a form shows.
create or replace function private.form_entity(p_form_key text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case p_form_key when 'admission' then 'student' when 'guardian' then 'guardian' when 'payment' then 'payment'
        else 'lead' end
$$;

create or replace function private.field_has_values(p_institution_id uuid, p_entity text, p_key text)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    tbl text := private.field_table(p_entity);
    found boolean := false;
begin
    if tbl is null or to_regclass('public.' || tbl) is null then
        return false;
    end if;
    execute format('select exists (select 1 from public.%I where institution_id = $1 and %I ? $2)', tbl, private.field_column(p_entity))
        using p_institution_id, p_key into found;
    return found;
end
$$;

create or replace function public.fields_list(p_entity text default 'lead')
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    manage boolean := public.has_permission('config.fields');
    tbl text := private.field_table(p_entity);
    col text := private.field_column(p_entity);
    counts jsonb := '{}';
begin
    if inst is null or not public.is_active_member() then
        return '[]';
    end if;
    if tbl is null then
        raise exception 'Unknown record type.' using errcode = '22023';
    end if;
    if manage and to_regclass('public.' || tbl) is not null then
        execute format('select coalesce(jsonb_object_agg(k, n), ''{}'') from (select k, count(*) n from public.%I t, '
            || 'jsonb_object_keys(t.%I) k where t.institution_id = $1 group by k) s', tbl, col)
            using inst into counts;
    end if;
    return coalesce((
        select jsonb_agg(jsonb_build_object('id', d.id, 'key', d.key, 'type', d.type, 'label_en', d.label_en,
                'label_bn', d.label_bn, 'help_en', d.help_en, 'help_bn', d.help_bn, 'config', d.config,
                'searchable', d.is_searchable, 'show_on_card', d.show_on_card, 'sort', d.sort,
                'archived', d.archived_at is not null,
                'used', case when manage then coalesce((counts ->> d.key)::int, 0) end)
            order by d.archived_at is not null, d.sort, d.created_at)
        from public.custom_field_defs d
        where d.institution_id = inst and d.entity = p_entity), '[]');
end
$$;


-- The first own field of a record form that is shown and required (by the field or the layout) but empty.
create or replace function private.form_custom_missing(p_institution_id uuid, p_form_key text, p_custom jsonb)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select d.label_en
    from public.custom_field_defs d
    left join lateral (select x from public.form_layouts l, jsonb_array_elements(l.layout -> 'sections') s,
                           jsonb_array_elements(coalesce(s -> 'fields', '[]')) x
                       where l.institution_id = p_institution_id and l.form_key = p_form_key and l.level_id is null
                         and l.status = 'published' and x ->> 'key' = d.key limit 1) f on true
    where d.institution_id = p_institution_id and d.entity = private.form_entity(p_form_key) and d.archived_at is null
      and d.type <> 'formula'
      and not coalesce((f.x ->> 'hidden')::boolean, false)
      and (coalesce((f.x ->> 'required')::boolean, false) or coalesce((d.config ->> 'required')::boolean, false))
      and (p_custom -> d.key is null or p_custom -> d.key = 'null'::jsonb or p_custom ->> d.key = ''
           or p_custom -> d.key = '[]'::jsonb)
    order by d.sort, d.created_at
    limit 1
$$;

-- Checks a record's own values against the fields and the form; raises the first problem.
create or replace function private.check_record_custom(p_institution_id uuid, p_form_key text, p_custom jsonb)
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
    miss := private.form_custom_missing(p_institution_id, p_form_key, coalesce(p_custom, '{}'));
    if miss is not null then
        raise exception 'Please fill in %.', miss using errcode = '22023';
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Publish: the record forms take their own fields (replaces D257)
-- ---------------------------------------------------------------------------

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
        -- the record forms keep one section and no conditions for now
        if p_form_key in ('admission', 'guardian', 'payment') and f ? 'show_if' and f -> 'show_if' <> 'null'::jsonb then
            raise exception 'Conditions are for the lead forms for now.' using errcode = '22023';
        end if;
        if not f ->> 'key' = any (private.form_builtin_fields(p_form_key)) and not private.reserved_field_key(f ->> 'key')
           and not exists (select 1 from public.custom_field_defs d where d.institution_id = inst and d.entity = private.form_entity(p_form_key)
                           and d.key = f ->> 'key' and d.archived_at is null) then
            raise exception 'Unknown field: %', f ->> 'key' using errcode = '22023';
        end if;
    end loop;
    foreach sys in array private.form_system_fields(p_form_key) loop
        if not sys = any (keys) then
            raise exception '% is needed by the app and must stay on the form.', sys using errcode = '22023';
        end if;
    end loop;
    if p_form_key in ('admission', 'guardian', 'payment') and jsonb_array_length(p_layout -> 'sections') > 1 then
        raise exception 'Sections are for the lead forms for now.' using errcode = '22023';
    end if;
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
-- Saving keeps the own values (replaces the D257 wrappers)
-- ---------------------------------------------------------------------------

drop function public.mark_admitted(uuid, uuid, uuid, timestamptz, text, text, uuid);
create function public.mark_admitted(p_lead_id uuid, p_course_id uuid, p_batch_id uuid default null,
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
    if p_custom is not null then
        update public.leads set student_custom = jsonb_strip_nulls(p_custom) where id = p_lead_id and institution_id = inst;
    end if;
    return r;
end
$$;

create or replace function public.guardian_save(p_lead_id uuid, p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    miss text := private.form_missing(inst, 'guardian', p);
    v_id uuid;
begin
    if miss is not null then
        raise exception 'Please fill in %.', miss using errcode = '22023';
    end if;
    perform private.check_record_custom(inst, 'guardian', p -> 'custom');
    v_id := private.guardian_write(p_lead_id, p_id, p - 'custom');
    if p ? 'custom' then
        update public.lead_guardians set custom = jsonb_strip_nulls(p -> 'custom') where id = v_id;
    end if;
    return v_id;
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
begin
    if miss is not null then
        raise exception 'Please fill in %.', miss using errcode = '22023';
    end if;
    perform private.check_record_custom(inst, 'payment', p -> 'custom');
    r := private.payment_write(p_lead_id, p - 'custom');
    if p ? 'custom' then
        update public.fee_payments set custom = jsonb_strip_nulls(p -> 'custom') where id = (r ->> 'id')::uuid;
    end if;
    return r;
end
$$;

-- ---------------------------------------------------------------------------
-- Reading and changing the values
-- ---------------------------------------------------------------------------

-- A guardian on the card, with its own values (replaces 3-F2).
create or replace function private.guardian_row(g public.lead_guardians)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', g.id, 'relation', g.relation, 'name', g.name, 'phone', g.phone, 'whatsapp', g.whatsapp,
        'occupation', g.occupation, 'nid', g.nid, 'is_primary', g.is_primary, 'custom', g.custom)
$$;

-- The student's own values on the lead page, and whether the person may change them.
create or replace function public.student_fields(p_lead_id uuid)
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
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object('values', l.student_custom,
        'can_edit', public.can_write() and public.can_edit_lead(inst, l.assigned_to) and l.deleted_at is null);
end
$$;

-- Replaces the student's own values (the app sends the whole object).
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
    perform private.check_record_custom(inst, 'admission', p_custom);
    update public.leads set student_custom = jsonb_strip_nulls(coalesce(p_custom, '{}')) where id = l.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'student_fields_changed', jsonb_build_object('keys', (select jsonb_agg(k) from jsonb_object_keys(coalesce(p_custom, '{}')) k)));
end
$$;

-- Own values of the lead's payments, by payment id (only those that have some).
create or replace function public.payment_fields(p_lead_id uuid)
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
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return coalesce((select jsonb_object_agg(p.id, p.custom) from public.fee_payments p
                     where p.lead_id = l.id and p.custom <> '{}'::jsonb), '{}');
end
$$;

revoke all on function private.field_table(text), private.field_column(text), private.form_entity(text),
    private.form_custom_missing(uuid, text, jsonb), private.check_record_custom(uuid, text, jsonb) from public, anon, authenticated;
revoke execute on function public.mark_admitted(uuid, uuid, uuid, timestamptz, text, text, uuid, jsonb),
    public.student_fields(uuid), public.student_fields_save(uuid, jsonb), public.payment_fields(uuid) from public, anon;
grant execute on function public.mark_admitted(uuid, uuid, uuid, timestamptz, text, text, uuid, jsonb),
    public.student_fields(uuid), public.student_fields_save(uuid, jsonb), public.payment_fields(uuid) to authenticated;
