-- D392: "someone else changed this" was raised with SQLSTATE 40001. The API takes that for a clash between two
-- transactions and runs the call again, without end, so the person never got the message and the call kept a
-- connection of the pool. PT409 is answered at once, as HTTP 409.

create or replace function public.set_setting(p_key text, p_value jsonb, p_expected_version integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    def public.setting_definitions;
    cur public.app_settings;
    next_version integer;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Open an institution first.' using errcode = '42501';
    end if;
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    select * into def from public.setting_definitions where key = p_key;
    if not found then
        raise exception 'Unknown setting: %', p_key using errcode = '22023';
    end if;
    if not public.has_permission(def.write_permission) then
        raise exception 'You don''t have permission to change this setting.' using errcode = '42501';
    end if;

    select * into cur from public.app_settings where institution_id = inst and key = p_key for update;
    if coalesce(cur.version, 0) <> p_expected_version then
        raise exception 'Someone else changed this setting at %. Reload to see it.',
            coalesce(to_char(cur.updated_at at time zone 'Asia/Dhaka', 'HH12:MI AM'), 'the same time')
            using errcode = 'PT409';
    end if;
    next_version := coalesce(cur.version, 0) + 1;

    insert into public.app_settings (institution_id, key, value, version, updated_by, updated_at)
    values (inst, p_key, p_value, next_version, auth.uid(), now())
    on conflict (institution_id, key) do update
        set value = excluded.value, version = excluded.version,
            updated_by = excluded.updated_by, updated_at = excluded.updated_at;

    update public.config_versions set status = 'superseded'
    where institution_id = inst and config_kind = 'settings:' || p_key and status = 'published';

    insert into public.config_versions (institution_id, config_kind, object_key, version, status,
        before, after, created_by, published_by, published_at)
    values (inst, 'settings:' || p_key, p_key, next_version, 'published',
        coalesce(cur.value, def.default_value), p_value, auth.uid(), auth.uid(), now());

    perform private.audit(inst, 'settings.update', 'setting', p_key,
        coalesce(cur.value, def.default_value), p_value);

    return jsonb_build_object('key', p_key, 'value', p_value, 'version', next_version);
end
$$;

create or replace function public.template_save(p_id uuid, p_row jsonb, p_version integer DEFAULT NULL::integer)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    me uuid := auth.uid();
    admin boolean := public.has_permission('settings.manage');
    old public.message_templates;
    v_name text := btrim(coalesce(p_row ->> 'name', ''));
    v_body text := btrim(coalesce(p_row ->> 'body', ''));
    v_channels text[];
    v_courses uuid[];
    v_shared boolean;
    v_id uuid;
begin
    if inst is null or not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if not admin and not private.can_use_templates(inst, me) then
        raise exception 'Message templates are turned off for you. Ask an admin.' using errcode = '42501';
    end if;
    if p_id is not null then
        select * into old from public.message_templates where id = p_id and institution_id = inst for update;
        if old.id is null or not (old.is_shared or old.owner_id = me) then
            raise exception 'Template not found.' using errcode = 'P0002';
        end if;
        if (old.is_shared and not admin) or (not old.is_shared and old.owner_id <> me) then
            raise exception 'You can change only your own templates.' using errcode = '42501';
        end if;
        if p_version is not null and p_version <> old.version then
            raise exception 'Someone else changed this template. Open it again.' using errcode = 'PT409';
        end if;
    end if;
    if v_name = '' or length(v_name) > 60 then
        raise exception 'Please give the template a name.' using errcode = '22023';
    end if;
    if v_body = '' then
        raise exception 'Please write the message.' using errcode = '22023';
    end if;
    if v_body ~ '\{[a-z_]*($|[^a-z_}])' then
        raise exception 'Close the detail: %', substring(v_body from '\{[a-z_]*') using errcode = '22023';
    end if;
    v_channels := coalesce((select array_agg(distinct x) from jsonb_array_elements_text(coalesce(p_row -> 'channels', '["whatsapp","sms"]')) x),
                           '{}');
    if cardinality(v_channels) = 0 or not v_channels <@ array['whatsapp', 'sms', 'email'] then
        raise exception 'Choose WhatsApp, SMS or both.' using errcode = '22023';
    end if;
    if length(v_body) > (case when 'sms' = any (v_channels) then 1000 else 2000 end) then
        raise exception 'The message is too long (SMS up to 1,000 characters, WhatsApp up to 2,000).' using errcode = '22023';
    end if;
    v_courses := coalesce((select array_agg(c.id) from public.courses c
                           where c.institution_id = inst and c.id::text in (select jsonb_array_elements_text(coalesce(p_row -> 'course_ids', '[]')))), '{}');
    v_shared := case when p_id is not null then old.is_shared else coalesce((p_row ->> 'is_shared')::boolean, admin) end;
    if v_shared and not admin then
        raise exception 'Only an admin can add a shared template.' using errcode = '42501';
    end if;
    if p_id is not null and (p_row ? 'is_shared') and (p_row ->> 'is_shared')::boolean <> old.is_shared then
        if not admin then
            raise exception 'Only an admin can add a shared template.' using errcode = '42501';
        end if;
        v_shared := (p_row ->> 'is_shared')::boolean;
    end if;
    if p_id is null and v_shared and (select count(*) from public.message_templates where institution_id = inst and is_shared) >= 300 then
        raise exception 'At most 300 shared templates.' using errcode = '54000';
    end if;
    if p_id is null and not v_shared
       and (select count(*) from public.message_templates where institution_id = inst and not is_shared and owner_id = me) >= 50 then
        raise exception 'At most 50 of your own templates.' using errcode = '54000';
    end if;
    begin
        if p_id is null then
            insert into public.message_templates (institution_id, name, body, lang, channels, category, course_ids, is_shared, owner_id,
                sort_order, is_active)
            values (inst, v_name, v_body, coalesce(p_row ->> 'lang', 'bn'), v_channels, coalesce(p_row ->> 'category', 'other'), v_courses,
                v_shared, case when v_shared then null else me end, coalesce((p_row ->> 'sort_order')::int, 0),
                coalesce((p_row ->> 'is_active')::boolean, true))
            returning id into v_id;
        else
            update public.message_templates set name = v_name, body = v_body, lang = coalesce(p_row ->> 'lang', lang), channels = v_channels,
                category = coalesce(p_row ->> 'category', category), course_ids = v_courses, is_shared = v_shared,
                owner_id = case when v_shared then null else coalesce(owner_id, me) end,
                sort_order = coalesce((p_row ->> 'sort_order')::int, sort_order),
                is_active = coalesce((p_row ->> 'is_active')::boolean, is_active),
                version = version + 1, updated_at = now()
            where id = p_id
            returning id into v_id;
        end if;
    exception when unique_violation then
        raise exception 'A template with this name already exists.' using errcode = '23505';
    end;
    if v_shared or old.is_shared then
        insert into public.audit_log (institution_id, actor_id, action, object_kind, object_id, before, after)
        values (inst, me, case when p_id is null then 'template.create' else 'template.update' end, 'message_template', v_id,
            case when old.id is not null then private.template_row(old) end,
            (select private.template_row(t) from public.message_templates t where t.id = v_id));
    end if;
    return v_id;
end
$$;

create or replace function public.rule_save(p_id uuid, p jsonb, p_version integer DEFAULT NULL::integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.rules_need();
    r public.rules;
    st text := coalesce(p ->> 'status', 'draft');
    def jsonb;
    lim jsonb;
begin
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    if st not in ('draft', 'active', 'paused') then
        raise exception 'Choose draft or on.' using errcode = '22023';
    end if;
    lim := jsonb_strip_nulls(jsonb_build_object('once_days', p -> 'limits' -> 'once_days', 'max_messages', p -> 'limits' -> 'max_messages'));
    def := jsonb_build_object('name', btrim(coalesce(p ->> 'name', '')), 'trigger', p -> 'trigger',
        'conditions', coalesce(p -> 'conditions', '[]'), 'actions', coalesce(p -> 'actions', '[]'), 'limits', lim);
    perform private.rule_check_def(inst, def, st = 'active');
    if st = 'active' and (select count(*) from public.rules where institution_id = inst and status = 'active'
                          and id is distinct from p_id) >= 100 then
        raise exception 'At most 100 rules can be on. Turn one off first.' using errcode = '22023';
    end if;
    if p_id is null then
        if (select count(*) from public.rules where institution_id = inst) >= 300 then
            raise exception 'Too many rules. Delete ones you don''t use.' using errcode = '22023';
        end if;
        insert into public.rules (institution_id, name, status, trigger, conditions, actions, limits, starter_key, created_by, updated_by)
        values (inst, def ->> 'name', st, def -> 'trigger', def -> 'conditions', def -> 'actions', lim,
            nullif(p ->> 'starter_key', ''), auth.uid(), auth.uid())
        returning * into r;
        insert into public.rule_versions (rule_id, version, institution_id, def, saved_by) values (r.id, 1, inst, def, auth.uid());
        perform private.audit(inst, 'rule.create', 'rule', r.id::text, null, def || jsonb_build_object('status', st));
        return private.rule_json(r);
    end if;
    select * into r from public.rules where id = p_id and institution_id = inst for update;
    if r.id is null then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    if p_version is not null and p_version <> r.version then
        raise exception 'Someone else changed this rule. Open it again.' using errcode = 'PT409';
    end if;
    if def is distinct from jsonb_build_object('name', r.name, 'trigger', r.trigger, 'conditions', r.conditions,
                                               'actions', r.actions, 'limits', r.limits) then
        update public.rules set name = def ->> 'name', trigger = def -> 'trigger', conditions = def -> 'conditions',
            actions = def -> 'actions', limits = lim, version = version + 1
        where id = r.id returning * into r;
        insert into public.rule_versions (rule_id, version, institution_id, def, saved_by) values (r.id, r.version, inst, def, auth.uid());
    end if;
    update public.rules set status = st, updated_by = auth.uid(), updated_at = now(),
        fail_streak = case when st = 'active' then 0 else fail_streak end,
        last_error = case when st = 'active' then null else last_error end
    where id = r.id returning * into r;
    perform private.audit(inst, 'rule.update', 'rule', r.id::text, null, def || jsonb_build_object('status', st, 'version', r.version));
    return private.rule_json(r);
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
        raise exception 'Someone else published a change to this form. Reload to see it.' using errcode = 'PT409';
    end if;
    next_version := coalesce(cur.version, 0) + 1;
    update public.form_layouts set status = 'retired' where id = cur.id;
    insert into public.form_layouts (institution_id, form_key, level_id, version, status, layout, updated_by)
    values (inst, p_form_key, p_level_id, next_version, 'published', p_layout, auth.uid());
    perform private.config_version(inst, 'forms', p_form_key || coalesce(':' || p_level_id, ''), cur.layout, p_layout);
    return next_version;
end
$$;

create or replace function public.test_slots_save(p_test_id uuid, p jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    t public.admission_tests := private.test_manage(p_test_id);
    x jsonb;
    s public.test_slots;
    keep uuid[] := '{}';
    v_at timestamptz;
    v_place text;
    v_cap integer;
    v_booked integer;
begin
    if jsonb_typeof(p -> 'slots') is distinct from 'array' or jsonb_array_length(p -> 'slots') > 60 then
        raise exception 'A test can have up to 60 times.' using errcode = '22023';
    end if;
    for x in select value from jsonb_array_elements(p -> 'slots') loop
        v_at := (x ->> 'starts_at')::timestamptz;
        v_place := nullif(left(btrim(coalesce(x ->> 'place', '')), 200), '');
        v_cap := (x ->> 'capacity')::int;
        if v_at is null or v_cap is null or v_cap not between 1 and 5000 then
            raise exception 'Each time needs a date, a time and its seats.' using errcode = '22023';
        end if;
        s := null;
        if x ->> 'id' is not null then
            select * into s from public.test_slots where id = (x ->> 'id')::uuid and test_id = t.id for update;
            if s.id is null then
                raise exception 'Someone changed these times. Open the test again.' using errcode = 'PT409';
            end if;
            select count(*) into v_booked from public.test_marks where slot_id = s.id;
            if v_cap < v_booked then
                raise exception '% people already have this time.', v_booked using errcode = '22023';
            end if;
            update public.test_slots set starts_at = v_at, place = v_place, capacity = v_cap where id = s.id;
            if v_booked > 0 and (s.starts_at, coalesce(s.place, '')) is distinct from (v_at, coalesce(v_place, '')) then
                insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
                select t.institution_id, m.lead_id, auth.uid(), 'test_time_moved', jsonb_build_object('test', t.name, 'from', s.starts_at, 'to', v_at)
                from public.test_marks m where m.slot_id = s.id;
            end if;
        else
            insert into public.test_slots (institution_id, test_id, starts_at, place, capacity)
            values (t.institution_id, t.id, v_at, v_place, v_cap) returning * into s;
        end if;
        keep := keep || s.id;
    end loop;
    if exists (select 1 from public.test_slots z join public.test_marks m on m.slot_id = z.id where z.test_id = t.id and not z.id = any (keep)) then
        raise exception 'Someone has booked a time you removed.' using errcode = '55000';
    end if;
    delete from public.test_slots where test_id = t.id and not id = any (keep);
    if coalesce((p ->> 'open')::boolean, false) and cardinality(keep) = 0 then
        raise exception 'Add a time first.' using errcode = '22023';
    end if;
    update public.admission_tests set booking_open = coalesce((p ->> 'open')::boolean, false),
        change_hours = coalesce((p ->> 'change_hours')::int, change_hours)
    where id = t.id;
end
$$;
