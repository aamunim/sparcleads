-- Rollback of 20270215000100_self_form_papers. The drafts and the record of papers sent in are lost; answers already on the lead stay. Empty the applicant-papers bucket from the dashboard.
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

create or replace function private.form_builtin_fields(p_form_key text)
returns text[]
language sql
immutable
set search_path = ''
as $$
    select case
        when p_form_key in ('add_lead', 'edit_lead') then array['name', 'phone', 'branch', 'department', 'course', 'source',
            'rating', 'referred_by', 'alt_phone', 'email', 'area', 'workplace', 'guardian', 'notes']
        when p_form_key = 'public_apply' then array['name', 'phone', 'branch', 'course', 'education', 'call_time', 'area', 'note']
        when p_form_key = 'public_refer' then array['name', 'phone', 'course', 'education', 'call_time', 'area', 'note']
        when p_form_key = 'admission' then array['course', 'admitted_at', 'note']
        when p_form_key = 'guardian' then array['relation', 'name', 'phone', 'whatsapp', 'occupation', 'nid']
        when p_form_key = 'payment' then array['amount', 'method', 'paid_at', 'note']
        else array[]::text[]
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
    brand jsonb;
    cur public.pipeline_stages;
    course uuid;
    papers jsonb;
    pay jsonb;
    offer jsonb;
    out jsonb;
begin
    if k.id is null then
        return jsonb_build_object('active', false);
    end if;
    select * into l from public.leads where id = k.lead_id;
    cfg := private.self_cfg(k.institution_id);
    unlocked := private.self_session_ok(k.id, p_session);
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
        'need_code', coalesce((cfg ->> 'require_otp_all')::boolean, false) and not unlocked,
        'institution', (select name from public.institutions where id = k.institution_id),
        'short_name', nullif(brand ->> 'short_name', ''),
        'phone', nullif(brand ->> 'phone', ''),
        'address', nullif(brand ->> 'address', ''),
        'first_name', split_part(btrim(l.name), ' ', 1),
        'counsellor', (select nullif(split_part(btrim(p.full_name), ' ', 1), '') from public.profiles p where p.id = l.assigned_to),
        'expires_at', k.expires_at,
        'targets', (select coalesce(jsonb_agg(jsonb_build_object('key', t.key, 'masked', private.mask_phone(t.phone))), '[]')
                    from private.self_targets(l.id) t)));
    if coalesce((cfg ->> 'require_otp_all')::boolean, false) and not unlocked then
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
    -- what is still to do; the papers and the payment need an unlocked browser
    select coalesce(jsonb_agg(jsonb_build_object('name', p.name, 'name_bn', p.name_bn,
               'state', coalesce(lp.status, case when p.is_required then 'missing' else 'optional' end)) order by p.sort_order, p.name), '[]')
    into papers
    from public.admission_papers p
    left join public.lead_papers lp on lp.paper_id = p.id and lp.lead_id = l.id and lp.returned_at is null
    where p.institution_id = k.institution_id and p.is_active
      and (cardinality(p.course_ids) = 0 or p.course_ids && l.course_ids or course = any (p.course_ids));
    select jsonb_build_object('head', x.head, 'amount', x.amount, 'expires_at', x.expires_at,
               'token', case when unlocked then x.token end)
    into pay
    from public.payment_links x where x.lead_id = l.id and x.status = 'open' and x.expires_at > now()
    order by x.created_at desc limit 1;
    select jsonb_build_object('result', e ->> 'status', 'confirm_by', m.offer_until)
    into offer
    from public.merit_lists m cross join lateral jsonb_array_elements(m.list) e
    where m.institution_id = k.institution_id and m.is_current and e ->> 'lead_id' = l.id::text
      and e ->> 'status' in ('selected', 'waitlist')
    order by m.published_at desc limit 1;
    return out || jsonb_strip_nulls(jsonb_build_object(
        'papers_missing', (select count(*) from jsonb_array_elements(papers) e where e ->> 'state' = 'missing'),
        'papers', case when unlocked then papers end,
        'payment', pay,
        'offer', case when l.admitted_at is null then offer end));
end
$$;

create or replace function public.self_link_status(p_lead uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    k public.self_service_links;
begin
    select * into l from public.leads where id = p_lead and institution_id = inst and deleted_at is null;
    if l.id is null or not public.is_active_member() then
        raise exception 'This lead is not available.' using errcode = 'P0002';
    end if;
    select * into k from public.self_service_links where lead_id = l.id and revoked_at is null and expires_at > now();
    return jsonb_build_object(
        'on', private.module_enabled(inst, 'self_service'),
        'can_send', public.can_write() and public.can_edit_lead(inst, l.assigned_to),
        'active', k.id is not null,
        'created_at', k.created_at,
        'expires_at', k.expires_at,
        'last_opened_at', k.last_opened_at,
        'opens', coalesce(k.opens, 0),
        'sessions', (select coalesce(jsonb_agg(jsonb_build_object('at', s.otp_verified_at, 'phone', s.phone_used,
                         'device', s.user_agent, 'active', s.ended_at is null and s.expires_at > now()) order by s.otp_verified_at desc), '[]')
                     from (select s.* from public.self_service_sessions s join public.self_service_links x on x.id = s.link_id
                           where x.lead_id = l.id order by s.otp_verified_at desc limit 20) s));
end
$$;

create or replace function public.lead_papers(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    courses uuid[];
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    courses := private.paper_courses(l.id);
    return (
        with x as (
            select p.*, lp.status, lp.copy_type, lp.kept_at, lp.note, lp.received_at, lp.returned_at,
                rb.full_name as received_name, tb.full_name as returned_name,
                p.is_active and (cardinality(p.course_ids) = 0 or p.course_ids && courses) as applies
            from public.admission_papers p
            left join public.lead_papers lp on lp.lead_id = l.id and lp.paper_id = p.id
            left join public.profiles rb on rb.id = lp.received_by
            left join public.profiles tb on tb.id = lp.returned_by
            where p.institution_id = inst
        )
        select jsonb_build_object(
            'kept_at', (select kept_at from public.lead_paper_folders where lead_id = l.id),
            'required', count(*) filter (where x.applies and x.is_required and coalesce(x.status, '') <> 'not_needed'),
            'received', count(*) filter (where x.applies and x.is_required and x.status = 'received'),
            'missing', count(*) filter (where x.applies and x.is_required and x.status is null),
            'can_edit', public.can_write() and public.can_edit_lead(inst, l.assigned_to),
            'papers', coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'name_bn', x.name_bn,
                    'description', x.description, 'is_required', x.is_required, 'applies', x.applies,
                    'status', x.status, 'copy_type', x.copy_type, 'kept_at', x.kept_at, 'note', x.note,
                    'received_at', x.received_at, 'received_by', x.received_name,
                    'returned_at', x.returned_at, 'returned_by', x.returned_name)
                order by (not x.applies), x.sort_order, x.name)
                filter (where x.applies or x.status is not null), '[]'))
        from x);
end
$$;

do $$
begin
    if to_regclass('storage.objects') is not null then
        execute 'drop policy if exists applicant_papers_read on storage.objects';
    end if;
end
$$;
drop function public.paper_file_review(uuid, boolean, text);
drop function public.self_file_remove(text, text, text);
drop function public.self_upload_trashed(text[]);
drop function public.self_upload_done(uuid, boolean);
drop function public.self_upload_begin(text, text, text, text, text, integer);
drop function public.self_form_reopen(uuid);
drop function public.self_form_save(text, text, jsonb, boolean);
drop function public.self_form(text, text);
drop function private.self_form_hidden(uuid);
drop function private.self_open_lead(text, text);
drop function private.self_notice(uuid, text, text, text);
drop function private.self_paper_key(uuid, uuid);
drop function public.paper_file_ok(text);
drop trigger leads_paper_files_merge on public.leads;
drop function private.leads_paper_files_merge();
drop table public.lead_paper_files;
drop function private.paper_file_gone();
drop table private.paper_files_trash;
drop table public.self_forms;
delete from public.form_layouts where form_key = 'self_form';
alter table public.form_layouts drop constraint form_layouts_form_key_check;
alter table public.form_layouts add constraint form_layouts_form_key_check check (form_key in ('add_lead', 'edit_lead',
    'admission', 'guardian', 'payment', 'public_apply', 'public_refer', 'test_marks'));
delete from public.notifications where kind = 'self_service';
delete from public.notification_kinds where key = 'self_service';
update public.app_settings set value = value - 'form_on' - 'papers_on' where key = 'self_service';
update public.setting_definitions set
    schema = schema #- '{properties,form_on}' #- '{properties,papers_on}',
    default_value = default_value - 'form_on' - 'papers_on'
where key = 'self_service';
