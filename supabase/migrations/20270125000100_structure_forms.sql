-- D293: the institution structure in the forms. Add / Edit lead get Branch and Department as built-in fields and
-- the public apply page gets Branch, so Settings → Forms can show, require or hide them (the app and the page
-- ask only when the structure has two or more branches, or departments on). Both words are kept from own
-- fields. Mark admitted gets the departments (when on) and each class's department, to ask between the
-- branch and the class.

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

create or replace function private.reserved_field_key(p_key text)
returns boolean
language sql
immutable
set search_path = ''
as $$
    select p_key in ('id', 'institution_id', 'created_at', 'updated_at', 'created_by', 'deleted_at', 'stage', 'stage_id',
        'phone', 'alt_phone', 'extra_phones', 'whatsapp', 'name', 'email', 'status', 'assigned_to', 'branch_id', 'branch', 'department', 'source',
        'course', 'batch', 'notes', 'tags', 'score', 'version', 'custom', 'today', 'true', 'false', 'null', 'and', 'or', 'not')
$$;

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
        -- with departments on, the sheet asks for one between the branch and the class (D293)
        'departments', case when coalesce((st ->> 'use_departments')::boolean, false) then
            (select jsonb_agg(jsonb_build_object('id', d.id, 'name', d.name, 'branch_id', d.branch_id) order by d.sort_order, d.name)
             from public.departments d where d.institution_id = inst and d.is_active) end,
        'branches', (select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name) order by b.name)
                     from public.branches b where b.institution_id = inst and b.is_active
                     having count(*) > 1),
        'year', (select jsonb_build_object('id', y.id, 'name', y.name, 'status', y.status)
                 from public.academic_years y where y.id = l.academic_year_id),
        'courses', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'name_bn', c.name_bn,
                        'short_code', c.short_code, 'branch_id', c.branch_id,
                        'department_id', c.department_id, 'interested', c.id = any (l.course_ids))
                    order by (c.id = any (l.course_ids)) desc, c.sort_order, c.name)
                from public.courses c where c.institution_id = inst and c.is_active), '[]'));
end
$$;
