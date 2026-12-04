-- 3-B: the Students tab (§3.4 2.1–2.3) and its Home card (§3.4 2.5), with papers (20261204000150),
-- the admission fee (20261204000300) and the confirmation steps (20261204000400). Runs after them.
-- Decision D135.

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('students',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"},
        "who": {"type": "object"}}}',
     '{"enabled": true, "who": {"mode": "all"}}',
     'The Students tab and who sees it (§3.4 2.2).', 'settings.manage');

-- On, and for this person: admins always, others by the who-rule.
create or replace function public.can_see_students()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.current_institution_id() is not null and public.is_active_member()
       and coalesce((private.setting(public.current_institution_id(), 'students') ->> 'enabled')::boolean, true)
       and (public.has_permission('settings.manage')
            or exists (select 1 from public.memberships m join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
                       where m.institution_id = public.current_institution_id() and m.user_id = auth.uid() and r.acts_as = 'admin')
            or private.who_rule_allows(public.current_institution_id(), auth.uid(),
                   coalesce(private.setting(public.current_institution_id(), 'students') -> 'who', '{"mode": "all"}')))
$$;

-- A page of admitted students the person may see.
-- p: {q, chip: all|mine|new_month|no_section|papers_missing|fee_due|fee_paid|steps_ready|not_confirmed|confirmed,
--     sort: newest|oldest|name|student_ref|next_call|papers|fee_due,
--     course_id, batch_id, year_id, offset, limit}
create or replace function public.students_list(p jsonb default '{}')
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    q text := public.search_clean(p ->> 'q');
    digits text;
    chip text := coalesce(p ->> 'chip', 'all');
    srt text := coalesce(p ->> 'sort', 'newest');
    v_course uuid := nullif(p ->> 'course_id', '')::uuid;
    v_batch uuid := nullif(p ->> 'batch_id', '')::uuid;
    v_year uuid := nullif(p ->> 'year_id', '')::uuid;
    lim integer := least(greatest(coalesce((p ->> 'limit')::int, 30), 1), 100);
    off integer := greatest(coalesce((p ->> 'offset')::int, 0), 0);
    month_start timestamptz := date_trunc('month', now() at time zone tz) at time zone tz;
    rows jsonb;
    total integer;
begin
    if not public.can_see_students() then
        raise exception 'You can''t see the Students tab.' using errcode = '42501';
    end if;
    digits := case when q is null then '' else regexp_replace(regexp_replace(q, '[^0-9]', '', 'g'), '^(00)?880', '0') end;
    with s as (
        select l.*
        from public.leads l
        where l.institution_id = inst and l.admitted_at is not null and l.deleted_at is null and l.merged_into is null
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
          and (v_course is null or l.admitted_course_id = v_course)
          and (v_batch is null or l.admitted_batch_id = v_batch)
          and (v_year is null or l.academic_year_id = v_year)
          and (chip <> 'mine' or l.assigned_to = auth.uid())
          and (chip <> 'new_month' or l.admitted_at >= month_start)
          and (chip <> 'papers_missing' or private.papers_missing(l.id) > 0)
          and (chip <> 'fee_due' or coalesce(l.fee_due, 0) > 0)
          and (chip <> 'fee_paid' or l.fee_due = 0)
          and (chip <> 'steps_ready' or l.wf_next_ready)
          and (chip <> 'not_confirmed' or l.wf_next is not null)
          and (chip <> 'confirmed' or l.wf_confirmed_at is not null)
          and (chip <> 'no_section' or (l.admitted_section_id is null
               and exists (select 1 from public.batch_sections x where x.batch_id = l.admitted_batch_id and x.is_active)))
          and (q is null or l.name ilike '%' || q || '%' or l.student_ref ilike '%' || q || '%'
               or l.guardian_name ilike '%' || q || '%'
               or (length(digits) >= 3 and (l.phone like '%' || digits || '%' or l.alt_phone like '%' || digits || '%'
                   or l.guardian_phone like '%' || digits || '%')))
    ), n as (
        select s.*, count(*) over () as total_n,
            row_number() over (order by
                case when srt = 'oldest' then s.admitted_at end asc,
                case when srt = 'name' then lower(s.name) end asc,
                case when srt = 'student_ref' then lower(s.student_ref) end asc nulls last,
                case when srt = 'next_call' then s.next_follow_up_at end asc nulls last,
                case when srt = 'papers' then private.papers_missing(s.id) end desc,
                case when srt = 'fee_due' then s.fee_due end desc nulls last,
                s.admitted_at desc, s.id) as rn
        from s
    )
    select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'name', n.name, 'phone', n.phone,
                'student_ref', n.student_ref, 'admitted_at', n.admitted_at,
                'course', c.name, 'course_bn', c.name_bn, 'batch', b.name, 'section', sec.name,
                'assigned_to', n.assigned_to, 'assigned_name', pr.full_name, 'rating', n.rating,
                'next_follow_up_at', n.next_follow_up_at, 'papers_missing', private.papers_missing(n.id),
                'fee_due', n.fee_due, 'fee_paid', n.fee_paid, 'fee_status', n.fee_status,
                'wf_next', n.wf_next, 'wf_next_ready', n.wf_next_ready, 'confirmed_at', n.wf_confirmed_at,
                'starred', exists (select 1 from public.lead_stars st where st.lead_id = n.id and st.user_id = auth.uid()))
            order by n.rn), '[]'),
        max(n.total_n)::int
    into rows, total
    from n
    left join public.courses c on c.id = n.admitted_course_id
    left join public.batches b on b.id = n.admitted_batch_id
    left join public.batch_sections sec on sec.id = n.admitted_section_id
    left join public.profiles pr on pr.id = n.assigned_to
    where n.rn > off and n.rn <= off + lim;
    -- The step names, so the app can label "Mark … on all ready" (workflow_bulk).
    return jsonb_build_object('rows', rows, 'total', coalesce(total, 0), 'offset', off, 'limit', lim,
        'steps', coalesce((select jsonb_agg(jsonb_build_object('key', x ->> 'key', 'label', x ->> 'label', 'label_bn', x ->> 'label_bn',
                    'icon', x ->> 'icon'))
                from jsonb_array_elements(private.wf_steps(inst)) x), '[]'));
end
$$;

-- The totals strip and the Home card: students, new this month, mine, no section, and seats per batch.
create or replace function public.students_summary(p_year_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    month_start timestamptz := date_trunc('month', now() at time zone tz) at time zone tz;
    out jsonb;
begin
    if not public.can_see_students() then
        raise exception 'You can''t see the Students tab.' using errcode = '42501';
    end if;
    select jsonb_build_object(
            'students', count(*),
            'new_month', count(*) filter (where l.admitted_at >= month_start),
            'mine', count(*) filter (where l.assigned_to = auth.uid()),
            'papers_missing', count(*) filter (where private.papers_missing(l.id) > 0),
            'fee_due', count(*) filter (where coalesce(l.fee_due, 0) > 0),
            'steps_ready', count(*) filter (where l.wf_next_ready),
            'not_confirmed', count(*) filter (where l.wf_next is not null),
            'confirmed', count(*) filter (where l.wf_confirmed_at is not null),
            'no_section', count(*) filter (where l.admitted_section_id is null and exists (
                select 1 from public.batch_sections x where x.batch_id = l.admitted_batch_id and x.is_active)))
    into out
    from public.leads l
    where l.institution_id = inst and l.admitted_at is not null and l.deleted_at is null and l.merged_into is null
      and (p_year_id is null or l.academic_year_id = p_year_id)
      and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at);
    return out || jsonb_build_object(
        'seats', coalesce((select jsonb_agg(jsonb_build_object('batch_id', b.id, 'course', c.name, 'batch', b.name,
                    'taken', private.batch_taken(b.id), 'capacity', b.seat_capacity)
                order by c.sort_order, c.name, b.sort_order, b.name)
            from public.batches b join public.courses c on c.id = b.course_id
            where b.institution_id = inst and b.is_active and c.is_active and b.seat_capacity is not null
              and b.status <> 'closed'), '[]'),
        'years', coalesce((select jsonb_agg(jsonb_build_object('id', y.id, 'name', y.name, 'status', y.status,
                    'is_current', y.is_current) order by y.start_date desc)
            from public.academic_years y where y.institution_id = inst and y.status <> 'archived'), '[]'));
end
$$;

revoke execute on function public.can_see_students(), public.students_list(jsonb), public.students_summary(uuid) from public, anon;
grant execute on function public.can_see_students(), public.students_list(jsonb), public.students_summary(uuid) to authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
