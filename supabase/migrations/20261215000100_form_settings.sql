-- Settings → Forms (D230): which fields the lead forms and the public apply form show, hide or require,
-- the public form's protection settings and texts, a test of the junk score, and the public page and the
-- lead created from it using the layout's custom fields.

-- ---------------------------------------------------------------------------
-- Built-in fields a form may list (on top of custom fields)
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
        else array[]::text[]
    end
$$;

-- ---------------------------------------------------------------------------
-- Protection settings and texts (§1.28.3)
-- ---------------------------------------------------------------------------

create or replace function private.check_form_protection(p_institution_id uuid, p_form_key text, p jsonb)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    m jsonb;
    k text;
    v jsonb;
    lim constant jsonb := '{"min_fill_seconds":[0,30],"per_number_hour":[1,10],"per_device_hour":[1,50],
        "per_form_10min":[10,1000],"codes_per_day":[0,2000],"doubtful_from":[1,99],"junk_from":[1,100]}';
begin
    if p is null then
        return;
    end if;
    if jsonb_typeof(p) <> 'object' then
        raise exception 'Protection settings must be an object.' using errcode = '22023';
    end if;
    if p_form_key not in ('public_apply', 'public_refer') then
        raise exception 'Only public forms have protection settings.' using errcode = '22023';
    end if;
    for k, v in select * from jsonb_each(p) loop
        if lim ? k then
            if jsonb_typeof(v) <> 'number' then
                raise exception '% must be a number.', k using errcode = '22023';
            end if;
            if (v::text)::numeric <> trunc((v::text)::numeric)
               or (v::text)::numeric not between (lim -> k ->> 0)::int and (lim -> k ->> 1)::int then
                raise exception '% must be a whole number from % to %.', k, lim -> k ->> 0, lim -> k ->> 1 using errcode = '22023';
            end if;
        elsif k = 'sms_code' then
            if v #>> '{}' not in ('off', 'always', 'doubtful') then
                raise exception 'Unknown phone code setting.' using errcode = '22023';
            end if;
        elsif k = 'captcha' then
            if v #>> '{}' not in ('off', 'invisible', 'always') then
                raise exception 'Unknown captcha setting.' using errcode = '22023';
            end if;
        elsif k = 'doubtful_action' then
            if v #>> '{}' not in ('hold', 'code', 'accept') then
                raise exception 'Unknown action for doubtful entries.' using errcode = '22023';
            end if;
        elsif k = 'junk_action' then
            if v #>> '{}' not in ('hold', 'drop') then
                raise exception 'Unknown action for junk entries.' using errcode = '22023';
            end if;
        elsif k = 'points' then
            if jsonb_typeof(v) <> 'object' or exists (select 1 from jsonb_each(v) x where case jsonb_typeof(x.value)
                    when 'number' then (x.value::text)::numeric not between 0 and 100 else true end) then
                raise exception 'Points are numbers from 0 to 100.' using errcode = '22023';
            end if;
        else
            raise exception 'Unknown protection setting: %', k using errcode = '22023';
        end if;
    end loop;
    m := private.form_protection(p_institution_id, p_form_key) || p;
    if (m ->> 'junk_from')::int <= (m ->> 'doubtful_from')::int then
        raise exception 'The junk score must be above the doubtful score.' using errcode = '22023';
    end if;
    if (m ->> 'sms_code' <> 'off' or m ->> 'doubtful_action' = 'code') and not private.sms_provider_ready(p_institution_id) then
        raise exception 'Phone codes are not available yet.' using errcode = '22023';
    end if;
    if m ->> 'captcha' <> 'off' then
        raise exception 'Captcha is not available yet.' using errcode = '22023';
    end if;
end
$$;

create or replace function private.check_form_texts(p_form_key text, p jsonb)
returns void
language plpgsql
immutable
set search_path = ''
as $$
declare
    k text;
    v jsonb;
begin
    if p is null then
        return;
    end if;
    if jsonb_typeof(p) <> 'object' or p_form_key not in ('public_apply', 'public_refer') then
        raise exception 'Only public forms have their own texts.' using errcode = '22023';
    end if;
    for k, v in select * from jsonb_each(p) loop
        if k not in ('thanks_bn', 'thanks_en', 'intro_bn', 'intro_en') then
            raise exception 'Unknown form text: %', k using errcode = '22023';
        end if;
        if jsonb_typeof(v) <> 'string' or length(v #>> '{}') > (case when k like 'thanks%' then 500 else 300 end) then
            raise exception 'Form texts are at most 500 letters (thank-you) or 300 (top line).' using errcode = '22023';
        end if;
    end loop;
end
$$;

-- ---------------------------------------------------------------------------
-- Publish: built-in keys of the form, protection and texts checked (replaces 1-H)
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
    perform private.check_form_protection(inst, p_form_key, p_layout -> 'protection');
    perform private.check_form_texts(p_form_key, p_layout -> 'texts');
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
-- What Settings → Forms reads
-- ---------------------------------------------------------------------------

-- The four forms with their published version and how many fields are hidden / required.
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
        from unnest(array['add_lead', 'edit_lead', 'public_apply', 'public_refer']) with ordinality k(key, n)
        left join public.form_layouts l on l.institution_id = inst and l.form_key = k.key and l.level_id is null
            and l.status = 'published'
        left join public.profiles p on p.id = l.updated_by);
end
$$;

-- One form for its editor: the published layout, the protection over the defaults, the fields it may hold.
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
    if p_form_key not in ('add_lead', 'edit_lead', 'public_apply', 'public_refer') then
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
        'sms_ready', private.sms_provider_ready(inst),
        'captcha_ready', false,
        'slug', (select slug from public.institutions where id = inst));
end
$$;

-- Runs sample entry fields through the junk scorer with the given (unsaved) settings; nothing is stored.
create or replace function public.form_protection_test(p_form_key text, p_fields jsonb, p_protection jsonb default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    prot jsonb;
    scored jsonb;
    s integer;
    phone text := public.bd_mobile(p_fields ->> 'phone');
begin
    if not public.is_active_member() or not public.has_permission('config.forms') then
        raise exception 'You don''t have permission to change forms.' using errcode = '42501';
    end if;
    if p_form_key not in ('public_apply', 'public_refer') or jsonb_typeof(p_fields) <> 'object' then
        raise exception 'Only public forms can be tested.' using errcode = '22023';
    end if;
    prot := private.form_protection(inst, p_form_key) || coalesce(p_protection, '{}');
    if phone is not null and private.is_blocked(inst, 'phone', phone) then
        return jsonb_build_object('score', 100, 'reasons', '["blocked"]'::jsonb, 'verdict', 'blocked', 'action', 'drop');
    end if;
    scored := private.form_score(inst, p_form_key, p_fields, null, null, prot);
    s := (scored ->> 'score')::int;
    return scored || case
        when s >= (prot ->> 'junk_from')::int then jsonb_build_object('verdict', 'junk', 'action', prot ->> 'junk_action')
        when s >= (prot ->> 'doubtful_from')::int then jsonb_build_object('verdict', 'doubtful', 'action', prot ->> 'doubtful_action')
        else jsonb_build_object('verdict', 'ok', 'action', 'accept') end;
end
$$;

-- ---------------------------------------------------------------------------
-- The public page shows the layout's custom fields; the lead keeps their values
-- ---------------------------------------------------------------------------

-- Custom fields a public form shows, in layout order (labels and choices only).
create or replace function private.form_public_fields(p_institution_id uuid, p_form_key text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(jsonb_agg(jsonb_build_object('key', d.key, 'type', d.type, 'label_bn', d.label_bn, 'label_en', d.label_en,
            'help_bn', d.help_bn, 'help_en', d.help_en, 'options', coalesce(d.config -> 'options', '[]'),
            'required', coalesce((x.f ->> 'required')::boolean, false)) order by x.n), '[]')
    from public.form_layouts l,
        lateral (select f, row_number() over () n from jsonb_array_elements(l.layout -> 'sections') s,
                 jsonb_array_elements(coalesce(s -> 'fields', '[]')) f) x
    join public.custom_field_defs d on d.institution_id = p_institution_id and d.entity = 'lead' and d.key = x.f ->> 'key'
        and d.archived_at is null
        and d.type in ('text', 'long_text', 'integer', 'decimal', 'currency', 'date', 'yes_no', 'dropdown', 'multi_select',
                       'rating', 'phone', 'email', 'url')
    where l.institution_id = p_institution_id and l.form_key = p_form_key and l.level_id is null and l.status = 'published'
      and not coalesce((x.f ->> 'hidden')::boolean, false)
$$;

-- The custom values of a form entry that its form shows and the field accepts; null when none.
create or replace function private.form_custom_values(p_institution_id uuid, p_form_key text, p_custom jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    allowed text[];
    k text;
    v jsonb;
    clean jsonb := '{}';
begin
    if jsonb_typeof(p_custom) <> 'object' then
        return null;
    end if;
    allowed := array(select f ->> 'key' from jsonb_array_elements(private.form_public_fields(p_institution_id, p_form_key)) f);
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
    return nullif(clean, '{}');
end
$$;

-- Adds the custom fields of the layout (D230).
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
        'courses', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'name_bn', c.name_bn)
                                    order by c.sort_order, c.name), '[]')
                    from public.courses c
                    where c.institution_id = inst.id and c.is_active
                      and (coalesce(cardinality(limit_to), 0) = 0 or c.id = any (limit_to))),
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

-- Keeps the values of the form's custom fields on the new lead (D230).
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
    perform set_config('app.lead_system_write', 'on', true);
    v_id := private.lead_insert(e.institution_id, jsonb_strip_nulls(jsonb_build_object(
        'name', left(coalesce(nullif(btrim(e.fields ->> 'name'), ''), 'Web applicant'), 120),
        'phone', e.phone_norm, 'email', nullif(lower(btrim(e.fields ->> 'email')), ''),
        'area', left(e.fields ->> 'area', 120), 'notes', left(e.fields ->> 'note', 5000),
        'source_id', (select id from public.lead_sources where institution_id = e.institution_id and key = 'website'),
        'assignment_method', 'form', 'custom', clean)));
    course := (select id from public.courses where institution_id = e.institution_id and is_active
               and id::text = e.fields ->> 'course_id');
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

revoke execute on function public.forms_overview(), public.form_settings(text), public.form_protection_test(text, jsonb, jsonb)
    from public, anon;
grant execute on function public.forms_overview(), public.form_settings(text), public.form_protection_test(text, jsonb, jsonb)
    to authenticated;
revoke all on function private.form_builtin_fields(text), private.check_form_protection(uuid, text, jsonb),
    private.check_form_texts(text, jsonb), private.form_public_fields(uuid, text), private.form_custom_values(uuid, text, jsonb)
    from public, anon, authenticated;
