-- Rollback of 20270107000100_record_forms.sql: the old save functions come back to public, the forms list
-- returns to the four lead and public forms. Published Admission / Guardian / Payment layouts are retired.

drop function public.mark_admitted(uuid, uuid, uuid, timestamptz, text, text, uuid);
drop function public.guardian_save(uuid, uuid, jsonb);
drop function public.record_payment(uuid, jsonb);
alter function private.admit_lead(uuid, uuid, uuid, timestamptz, text, text, uuid) rename to mark_admitted;
alter function private.mark_admitted(uuid, uuid, uuid, timestamptz, text, text, uuid) set schema public;
alter function private.guardian_write(uuid, uuid, jsonb) rename to guardian_save;
alter function private.guardian_save(uuid, uuid, jsonb) set schema public;
alter function private.payment_write(uuid, jsonb) rename to record_payment;
alter function private.record_payment(uuid, jsonb) set schema public;
grant execute on function public.mark_admitted(uuid, uuid, uuid, timestamptz, text, text, uuid), public.guardian_save(uuid, uuid, jsonb),
    public.record_payment(uuid, jsonb) to authenticated;

update public.form_layouts set status = 'retired' where form_key in ('admission', 'guardian', 'payment') and status = 'published';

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


drop function private.form_missing(uuid, text, jsonb);
drop function private.form_show_only_fields(text);
