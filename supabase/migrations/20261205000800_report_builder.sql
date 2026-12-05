-- 4-G3: the Report Builder over other data (§4.7): pick a source (leads, admissions, admission-time payments, calls,
-- follow-ups), a period, filters, up to two "group by" dimensions and one measure, optionally next to the same period a
-- year before; save it (saved_reports kind 'builder'). Only leads the caller may see count; money needs the money
-- right. Payments are the money taken at admission, as in the Collection report (no installments). D194.

-- One row per record of the source in [t0, t1), on leads the caller may see that pass the filters.
-- shift moves the record's time forward (one year for "previous year"), so time keys line up with this period.
create or replace function private.builder_rows(p_institution_id uuid, p_source text, t0 timestamptz, t1 timestamptz, f jsonb,
    p_shift interval)
returns table (ts timestamptz, stage_id uuid, course_id uuid, source_id uuid, campaign_id uuid, branch_id uuid, person uuid,
    extra text, val numeric, ok boolean, days numeric)
language sql
stable
security definer
set search_path = ''
as $$
    with v as (
        select l.* from public.leads l
        where l.institution_id = p_institution_id and l.deleted_at is null and l.merged_into is null
          and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
          and private.lead_matches(l, f - 'stage_ids' - 'user_ids')
          and (not (f ? 'stage_ids') or l.stage_id::text in (select jsonb_array_elements_text(f -> 'stage_ids')))
    ), r as (
        select l.created_at as ts, l.stage_id, coalesce(l.pipeline_course_id, l.course_ids[1]) as course_id, l.source_id, l.campaign_id,
            l.branch_id, l.assigned_to as person, null::text as extra, 1::numeric as val,
            (l.admitted_at is not null and l.cancelled_at is null) as ok,
            case when l.admitted_at is not null and l.cancelled_at is null
                then round((extract(epoch from l.admitted_at - l.created_at) / 86400)::numeric, 1) end as days
        from v l where p_source = 'leads' and l.created_at >= t0 and l.created_at < t1
        union all
        select l.admitted_at, l.stage_id, coalesce(l.admitted_course_id, l.pipeline_course_id), l.source_id, l.campaign_id, l.branch_id,
            coalesce(l.admitted_by, l.assigned_to), null, 1, true,
            round((extract(epoch from l.admitted_at - l.created_at) / 86400)::numeric, 1)
        from v l where p_source = 'admissions' and l.admitted_at >= t0 and l.admitted_at < t1 and l.cancelled_at is null
        union all
        select p.paid_at, l.stage_id, coalesce(p.course_id, l.admitted_course_id), l.source_id, l.campaign_id, l.branch_id,
            p.received_by, p.method, case when p.kind = 'refund' then -p.amount else p.amount end, p.kind = 'payment', null
        from public.fee_payments p join v l on l.id = p.lead_id
        where p_source = 'payments' and p.institution_id = p_institution_id and p.voided_at is null
          and p.paid_at >= t0 and p.paid_at < t1
        union all
        select c.called_at, l.stage_id, coalesce(l.pipeline_course_id, l.course_ids[1]), l.source_id, l.campaign_id, l.branch_id,
            c.user_id, c.outcome, round(coalesce(c.duration_sec, 0) / 60.0, 2), c.outcome = 'connected', null
        from public.call_logs c join v l on l.id = c.lead_id
        where p_source = 'calls' and c.institution_id = p_institution_id and c.deleted_at is null and c.outcome <> 'message'
          and c.called_at >= t0 and c.called_at < t1
        union all
        select u.due_at, l.stage_id, coalesce(l.pipeline_course_id, l.course_ids[1]), l.source_id, l.campaign_id, l.branch_id,
            coalesce(u.completed_by, l.assigned_to), u.status, 1, u.status = 'done',
            case when u.completed_at is not null then round((extract(epoch from u.completed_at - u.due_at) / 86400)::numeric, 1) end
        from public.follow_ups u join v l on l.id = u.lead_id
        where p_source = 'followups' and u.institution_id = p_institution_id and u.due_at >= t0 and u.due_at < t1
    )
    select r.ts + p_shift, r.stage_id, r.course_id, r.source_id, r.campaign_id, r.branch_id, r.person, r.extra, r.val, r.ok, r.days
    from r
    where not (f ? 'user_ids') or r.person::text in (select jsonb_array_elements_text(f -> 'user_ids'))
$$;

-- The key of a row for one dimension.
create or replace function private.builder_key(p_dim text, ts timestamptz, p_tz text, p_stage uuid, p_course uuid, p_source uuid,
    p_campaign uuid, p_branch uuid, p_person uuid, p_extra text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case p_dim
        when 'stage' then p_stage::text
        when 'course' then p_course::text
        when 'source' then p_source::text
        when 'campaign' then p_campaign::text
        when 'branch' then p_branch::text
        when 'person' then p_person::text
        when 'detail' then p_extra
        when 'day' then to_char(ts at time zone p_tz, 'YYYY-MM-DD')
        when 'week' then to_char(date_trunc('week', ts at time zone p_tz), 'YYYY-MM-DD')
        when 'month' then to_char(ts at time zone p_tz, 'YYYY-MM')
        when 'weekday' then extract(isodow from ts at time zone p_tz)::text
        when 'hour' then lpad(extract(hour from ts at time zone p_tz)::text, 2, '0')
    end
$$;

-- What people read for a key (names in English and Bangla where the list has them).
create or replace function private.builder_label(p_institution_id uuid, p_dim text, p_key text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case
        when p_key is null then jsonb_build_object('name', '—')
        when p_dim = 'stage' then (select jsonb_build_object('name', s.name, 'name_bn', s.name_bn) from public.pipeline_stages s
            where s.id::text = p_key and s.institution_id = p_institution_id)
        when p_dim = 'course' then (select jsonb_build_object('name', c.name, 'name_bn', c.name_bn) from public.courses c
            where c.id::text = p_key and c.institution_id = p_institution_id)
        when p_dim = 'source' then (select jsonb_build_object('name', s.name, 'name_bn', s.name_bn) from public.lead_sources s
            where s.id::text = p_key and s.institution_id = p_institution_id)
        when p_dim = 'campaign' then (select jsonb_build_object('name', c.name) from public.campaigns c
            where c.id::text = p_key and c.institution_id = p_institution_id)
        when p_dim = 'branch' then (select jsonb_build_object('name', b.name) from public.branches b
            where b.id::text = p_key and b.institution_id = p_institution_id)
        when p_dim = 'person' then (select jsonb_build_object('name', coalesce(p.full_name, '—')) from public.profiles p
            where p.id::text = p_key)
    end
$$;

-- The Report Builder. p: {source, from, to, group_by: [dim, dim?], measure, filters: {course_ids, source_ids,
-- campaign_ids, branch_ids, stage_ids, user_ids}, prev_year}. Up to 500 rows, biggest first (time keys in order).
create or replace function public.builder_report(p jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    src text := coalesce(p ->> 'source', 'leads');
    meas text := coalesce(p ->> 'measure', 'count');
    d1 text;
    d2 text;
    d_from date;
    d_to date;
    tz text;
    t0 timestamptz;
    t1 timestamptz;
    f jsonb;
    prev boolean := coalesce((p ->> 'prev_year')::boolean, false);
    timed text[] := array['day', 'week', 'month', 'weekday', 'hour'];
    res jsonb;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if not public.can_see_reports() then
        raise exception 'Reports are not open to you. Ask an admin (Settings → Reports).' using errcode = '42501';
    end if;
    if src not in ('leads', 'admissions', 'payments', 'calls', 'followups') then
        raise exception 'Choose what to report on.' using errcode = '22023';
    end if;
    if src = 'payments' and not (public.has_permission('settings.manage') or public.has_permission('payments.manage')) then
        raise exception 'Only admins and people who manage payments can see money.' using errcode = '42501';
    end if;
    if not (meas = any (case src
            when 'leads' then array['count', 'rate', 'median_days']
            when 'admissions' then array['count', 'median_days', 'avg_days']
            when 'payments' then array['count', 'sum', 'avg']
            when 'calls' then array['count', 'rate', 'sum', 'avg']
            else array['count', 'rate', 'avg_days'] end)) then
        raise exception 'That measure does not fit this source.' using errcode = '22023';
    end if;
    if jsonb_typeof(p -> 'group_by') = 'array' then
        d1 := p -> 'group_by' ->> 0;
        d2 := p -> 'group_by' ->> 1;
        if jsonb_array_length(p -> 'group_by') > 2 then
            raise exception 'Group by up to two things.' using errcode = '22023';
        end if;
    end if;
    if (d1 is not null and not (d1 = any (array['stage', 'course', 'source', 'campaign', 'branch', 'person', 'detail'] || timed)))
       or (d2 is not null and not (d2 = any (array['stage', 'course', 'source', 'campaign', 'branch', 'person', 'detail'] || timed)))
       or (d1 is null and d2 is not null) or d1 = d2 then
        raise exception 'Choose different things to group by.' using errcode = '22023';
    end if;
    if 'detail' in (d1, d2) and src not in ('payments', 'calls', 'followups') then
        raise exception 'That grouping does not fit this source.' using errcode = '22023';
    end if;
    begin
        d_from := (p ->> 'from')::date;
        d_to := (p ->> 'to')::date;
    exception when others then
        d_from := null;
    end;
    if d_from is null or d_to is null or d_to < d_from or d_to - d_from > 366 then
        raise exception 'Choose dates up to a year apart.' using errcode = '22023';
    end if;
    tz := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    t0 := d_from::timestamp at time zone tz;
    t1 := (d_to + 1)::timestamp at time zone tz;
    f := private.report_filters(inst, coalesce(p -> 'filters', '{}')) || jsonb_strip_nulls(jsonb_build_object(
        'stage_ids', (select jsonb_agg(s.id) from public.pipeline_stages s where s.institution_id = inst
            and s.id::text in (select jsonb_array_elements_text(case when jsonb_typeof(p -> 'filters' -> 'stage_ids') = 'array'
                then p -> 'filters' -> 'stage_ids' else '[]' end))),
        'user_ids', (select jsonb_agg(m.user_id) from public.memberships m where m.institution_id = inst
            and m.user_id::text in (select jsonb_array_elements_text(case when jsonb_typeof(p -> 'filters' -> 'user_ids') = 'array'
                then p -> 'filters' -> 'user_ids' else '[]' end)))));

    with cur as (
        select private.builder_key(d1, r.ts, tz, r.stage_id, r.course_id, r.source_id, r.campaign_id, r.branch_id, r.person, r.extra) as k1,
            private.builder_key(d2, r.ts, tz, r.stage_id, r.course_id, r.source_id, r.campaign_id, r.branch_id, r.person, r.extra) as k2,
            r.val, r.ok, r.days
        from private.builder_rows(inst, src, t0, t1, f, interval '0') r
    ), old as (
        select private.builder_key(d1, r.ts, tz, r.stage_id, r.course_id, r.source_id, r.campaign_id, r.branch_id, r.person, r.extra) as k1,
            private.builder_key(d2, r.ts, tz, r.stage_id, r.course_id, r.source_id, r.campaign_id, r.branch_id, r.person, r.extra) as k2,
            r.val, r.ok, r.days
        from private.builder_rows(inst, src, t0 - interval '1 year', t1 - interval '1 year', f, interval '1 year') r
        where prev
    ), allr as (
        select 'cur' as w, * from cur
        union all
        select 'old', * from old
    ), agg as (
        select w, k1, k2, grouping(k1, k2) as g, count(*) as n,
            case meas
                when 'count' then count(*)::numeric
                when 'sum' then sum(val)
                when 'avg' then round(avg(val), 2)
                when 'rate' then round(100.0 * count(*) filter (where ok) / nullif(count(*), 0), 1)
                when 'median_days' then round((percentile_cont(0.5) within group (order by days))::numeric, 1)
                when 'avg_days' then round(avg(days), 1)
            end as v
        from allr group by grouping sets ((w, k1, k2), (w))
    ), keys as (
        select k1, k2 from cur group by k1, k2
        union
        select k1, k2 from old group by k1, k2
    ), rows as (
        select k.k1, k.k2, c.n, c.v, o.n as pn, o.v as pv
        from keys k
        left join agg c on c.w = 'cur' and c.g = 0 and c.k1 is not distinct from k.k1 and c.k2 is not distinct from k.k2
        left join agg o on o.w = 'old' and o.g = 0 and o.k1 is not distinct from k.k1 and o.k2 is not distinct from k.k2
        where d1 is not null
    ), ranked as (
        select r.*, row_number() over (order by
            case when d1 = any (timed) then r.k1 end, coalesce(r.v, 0) desc, r.k1, r.k2) as rn,
            count(*) over () as total_rows
        from rows r
    )
    select jsonb_build_object(
        'source', src, 'measure', meas, 'group_by', to_jsonb(array_remove(array[d1, d2], null)),
        'from', d_from, 'to', d_to, 'prev_year', prev, 'filters', f,
        'total', jsonb_build_object(
            'n', coalesce((select n from agg where w = 'cur' and g = 3), 0),
            'v', (select v from agg where w = 'cur' and g = 3),
            'pn', case when prev then coalesce((select n from agg where w = 'old' and g = 3), 0) end,
            'pv', (select v from agg where w = 'old' and g = 3)),
        'rows', coalesce((select jsonb_agg(jsonb_build_object(
                'k1', r.k1, 'l1', private.builder_label(inst, d1, r.k1),
                'k2', r.k2, 'l2', case when d2 is not null then private.builder_label(inst, d2, r.k2) end,
                'n', coalesce(r.n, 0), 'v', r.v, 'pn', r.pn, 'pv', r.pv) order by r.rn)
            from ranked r where r.rn <= 500), '[]'),
        'truncated', coalesce((select max(total_rows) > 500 from ranked), false))
    into res;
    return res;
end
$$;

-- ---------------------------------------------------------------------------
-- Saved builder reports: kind 'builder', for everyone who may see reports
-- ---------------------------------------------------------------------------

alter table public.saved_reports drop constraint saved_reports_kind_check;
alter table public.saved_reports add constraint saved_reports_kind_check check (kind in ('compare', 'builder'));
drop policy saved_reports_select on public.saved_reports;
create policy saved_reports_select on public.saved_reports for select to authenticated
    using (institution_id = (select public.current_institution_id())
           and (owner_id = (select auth.uid())
                or (shared and case when kind = 'builder' then (select public.can_see_reports()) else (select public.can_compare()) end)));

-- A compare save only touches compare reports.
create or replace function public.saved_report_save(p_id uuid, p_name text, p_config jsonb, p_shared boolean default false)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    rid uuid;
begin
    if not public.can_compare() then
        raise exception 'You may not compare people.' using errcode = '42501';
    end if;
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    if coalesce(p_shared, false) and not (public.has_permission('settings.manage') or public.has_permission('reports.share')) then
        raise exception 'You may not share reports.' using errcode = '42501';
    end if;
    if p_id is null then
        if (select count(*) from public.saved_reports where institution_id = inst and owner_id = auth.uid()) >= 50 then
            raise exception 'Up to 50 saved reports each.' using errcode = '22023';
        end if;
        insert into public.saved_reports (institution_id, owner_id, name, config, shared)
        values (inst, auth.uid(), btrim(p_name), coalesce(p_config, '{}'), coalesce(p_shared, false))
        returning id into rid;
    else
        update public.saved_reports set name = btrim(p_name), config = coalesce(p_config, '{}'), shared = coalesce(p_shared, false),
            updated_at = now()
        where id = p_id and institution_id = inst and owner_id = auth.uid() and kind = 'compare'
        returning id into rid;
        if rid is null then
            raise exception 'Only the person who saved a report can change it.' using errcode = '42501';
        end if;
    end if;
    return rid;
end
$$;

create or replace function public.builder_save(p_id uuid, p_name text, p_config jsonb, p_shared boolean default false)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    rid uuid;
begin
    if inst is null or not public.is_active_member() or not public.can_see_reports() then
        raise exception 'Reports are not open to you. Ask an admin (Settings → Reports).' using errcode = '42501';
    end if;
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    if coalesce(p_shared, false) and not (public.has_permission('settings.manage') or public.has_permission('reports.share')) then
        raise exception 'You may not share reports.' using errcode = '42501';
    end if;
    if p_name is null or length(btrim(p_name)) not between 1 and 80 then
        raise exception 'Give the report a name.' using errcode = '22023';
    end if;
    if p_id is null then
        if (select count(*) from public.saved_reports where institution_id = inst and owner_id = auth.uid()) >= 50 then
            raise exception 'Up to 50 saved reports each.' using errcode = '22023';
        end if;
        insert into public.saved_reports (institution_id, owner_id, kind, name, config, shared)
        values (inst, auth.uid(), 'builder', btrim(p_name), coalesce(p_config, '{}'), coalesce(p_shared, false))
        returning id into rid;
    else
        update public.saved_reports set name = btrim(p_name), config = coalesce(p_config, '{}'), shared = coalesce(p_shared, false),
            updated_at = now()
        where id = p_id and institution_id = inst and owner_id = auth.uid() and kind = 'builder'
        returning id into rid;
        if rid is null then
            raise exception 'Only the person who saved a report can change it.' using errcode = '42501';
        end if;
    end if;
    return rid;
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke all on function private.builder_rows(uuid, text, timestamptz, timestamptz, jsonb, interval),
    private.builder_key(text, timestamptz, text, uuid, uuid, uuid, uuid, uuid, uuid, text),
    private.builder_label(uuid, text, text) from public, anon, authenticated;
revoke all on function public.builder_report(jsonb), public.builder_save(uuid, text, jsonb, boolean) from public, anon;
grant execute on function public.builder_report(jsonb), public.builder_save(uuid, text, jsonb, boolean) to authenticated;
