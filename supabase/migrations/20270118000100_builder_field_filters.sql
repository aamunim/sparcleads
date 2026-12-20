-- D269: own fields in the Report Builder, the rest of D262. A many-choice (multi_select) field can group too:
-- a row with two choices counts under each, while the total still counts it once. And the builder filters by own
-- choice, many-choice and yes/no fields: `filters.fields` = {"field:<record>.<key>": ["<option key>" | "true" | "false", ...]};
-- a row is kept when its value (or one of its choices) is among those picked, for every field given.

-- ---------------------------------------------------------------------------
-- Which own fields fit (adds multi_select)
-- ---------------------------------------------------------------------------

create or replace function private.builder_field_ok(p_institution_id uuid, p_source text, p_dim text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select p_dim ~ '^field:(lead|student|payment)\.[a-z][a-z0-9_]{1,39}$'
       and case split_part(substr(p_dim, 7), '.', 1)
               when 'lead' then true
               when 'student' then p_source in ('admissions', 'payments')
               else p_source = 'payments' end
       and exists (select 1 from public.custom_field_defs d
                   where d.institution_id = p_institution_id and d.entity = split_part(substr(p_dim, 7), '.', 1)
                     and d.key = split_part(substr(p_dim, 7), '.', 2) and d.archived_at is null
                     and d.type in ('dropdown', 'multi_select', 'yes_no'))
$$;

-- The own fields the builder can group and filter by: [{dim, entity, type, label_en, label_bn, options}].
create or replace function public.builder_fields()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() or not public.can_see_reports() then
        raise exception 'Reports are not open to you. Ask an admin (Settings → Reports).' using errcode = '42501';
    end if;
    return coalesce((
        select jsonb_agg(jsonb_build_object('dim', 'field:' || d.entity || '.' || d.key, 'entity', d.entity, 'type', d.type,
            'label_en', d.label_en, 'label_bn', d.label_bn,
            'options', case when d.type = 'yes_no' then '[]'::jsonb else coalesce((
                select jsonb_agg(jsonb_build_object('key', o ->> 'key', 'label_en', o ->> 'label_en', 'label_bn', o ->> 'label_bn'))
                from jsonb_array_elements(case when jsonb_typeof(d.config -> 'options') = 'array' then d.config -> 'options' else '[]' end) o
                where coalesce(o ->> 'key', '') <> ''), '[]') end)
            order by case d.entity when 'lead' then 0 when 'student' then 1 else 2 end, d.sort, d.created_at, d.key)
        from public.custom_field_defs d
        where d.institution_id = inst and d.entity in ('lead', 'student', 'payment') and d.archived_at is null
          and d.type in ('dropdown', 'multi_select', 'yes_no')), '[]');
end
$$;

-- ---------------------------------------------------------------------------
-- Keys of a row: one, or one per choice of a many-choice field
-- ---------------------------------------------------------------------------

create or replace function private.builder_keys(p_dim text, ts timestamptz, p_tz text, p_stage uuid, p_course uuid, p_source uuid,
    p_campaign uuid, p_branch uuid, p_person uuid, p_extra text, p_custom jsonb)
returns setof text
language sql
immutable
set search_path = ''
as $$
    with v as (
        select case when p_dim like 'field:%'
            then p_custom -> split_part(substr(p_dim, 7), '.', 1) -> split_part(substr(p_dim, 7), '.', 2) end as x
    )
    select distinct e from v, jsonb_array_elements_text(v.x) e
    where jsonb_typeof(v.x) = 'array' and e <> ''
    union all
    select case when jsonb_typeof(v.x) = 'array' then null
                else private.builder_key(p_dim, ts, p_tz, p_stage, p_course, p_source, p_campaign, p_branch, p_person, p_extra, p_custom) end
    from v
    where jsonb_typeof(v.x) is distinct from 'array'
       or not exists (select 1 from jsonb_array_elements_text(v.x) e where e <> '')
$$;

-- Whether a row's own values pass the own-field filters ({dim: [wanted]}).
create or replace function private.builder_custom_ok(p_custom jsonb, ff jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
    select not exists (
        select 1 from jsonb_each(coalesce(ff, '{}')) e(dim, want)
        cross join lateral (select p_custom -> split_part(substr(e.dim, 7), '.', 1) -> split_part(substr(e.dim, 7), '.', 2) as x) c
        where not exists (
            select 1 from jsonb_array_elements_text(e.want) w
            where w in (select y from jsonb_array_elements_text(case when jsonb_typeof(c.x) = 'array' then c.x else '[]' end) y
                        union all
                        select c.x #>> '{}' where c.x is not null and jsonb_typeof(c.x) not in ('array', 'object', 'null'))))
$$;

-- ---------------------------------------------------------------------------
-- The report (replaces D262): many-choice keys, own-field filters, total once per row
-- ---------------------------------------------------------------------------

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
    ff jsonb := '{}';
    fe record;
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
    if (d1 is not null and not (d1 = any (array['stage', 'course', 'source', 'campaign', 'branch', 'person', 'detail'] || timed))
                           and not private.builder_field_ok(inst, src, d1))
       or (d2 is not null and not (d2 = any (array['stage', 'course', 'source', 'campaign', 'branch', 'person', 'detail'] || timed))
                           and not private.builder_field_ok(inst, src, d2))
       or (d1 is null and d2 is not null) or d1 = d2 then
        raise exception 'Choose different things to group by.' using errcode = '22023';
    end if;
    if 'detail' in (d1, d2) and src not in ('payments', 'calls', 'followups') then
        raise exception 'That grouping does not fit this source.' using errcode = '22023';
    end if;
    -- own-field filters (D269): up to 5 fields, each with 1–50 picked values
    if jsonb_typeof(p -> 'filters' -> 'fields') = 'object' then
        for fe in select key, value from jsonb_each(p -> 'filters' -> 'fields') loop
            if jsonb_typeof(fe.value) <> 'array' or jsonb_array_length(fe.value) > 50
               or exists (select 1 from jsonb_array_elements(fe.value) x where jsonb_typeof(x) <> 'string')
               or not private.builder_field_ok(inst, src, fe.key) then
                raise exception 'That own-field filter does not fit this source.' using errcode = '22023';
            end if;
            if jsonb_array_length(fe.value) > 0 then
                ff := ff || jsonb_build_object(fe.key, fe.value);
            end if;
        end loop;
        if (select count(*) from jsonb_object_keys(ff)) > 5 then
            raise exception 'Filter by up to 5 own fields.' using errcode = '22023';
        end if;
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

    with base as (
        select 'cur' as w, r.* from private.builder_rows(inst, src, t0, t1, f, interval '0') r
        where private.builder_custom_ok(r.custom, ff)
        union all
        select 'old', r.* from private.builder_rows(inst, src, t0 - interval '1 year', t1 - interval '1 year', f, interval '1 year') r
        where prev and private.builder_custom_ok(r.custom, ff)
    ), ex as (
        select b.w, a.k as k1, c.k as k2, b.val, b.ok, b.days
        from base b
        cross join lateral private.builder_keys(d1, b.ts, tz, b.stage_id, b.course_id, b.source_id, b.campaign_id, b.branch_id,
            b.person, b.extra, b.custom) a(k)
        cross join lateral private.builder_keys(d2, b.ts, tz, b.stage_id, b.course_id, b.source_id, b.campaign_id, b.branch_id,
            b.person, b.extra, b.custom) c(k)
        where d1 is not null
    ), agg as (
        select w, k1, k2, count(*) as n,
            case meas
                when 'count' then count(*)::numeric
                when 'sum' then sum(val)
                when 'avg' then round(avg(val), 2)
                when 'rate' then round(100.0 * count(*) filter (where ok) / nullif(count(*), 0), 1)
                when 'median_days' then round((percentile_cont(0.5) within group (order by days))::numeric, 1)
                when 'avg_days' then round(avg(days), 1)
            end as v
        from ex group by w, k1, k2
    ), tot as (
        -- the total counts each row once, even when a many-choice field put it under several groups
        select w, count(*) as n,
            case meas
                when 'count' then count(*)::numeric
                when 'sum' then sum(val)
                when 'avg' then round(avg(val), 2)
                when 'rate' then round(100.0 * count(*) filter (where ok) / nullif(count(*), 0), 1)
                when 'median_days' then round((percentile_cont(0.5) within group (order by days))::numeric, 1)
                when 'avg_days' then round(avg(days), 1)
            end as v
        from base group by w
    ), keys as (
        select k1, k2 from agg group by k1, k2
    ), rows as (
        select k.k1, k.k2, c.n, c.v, o.n as pn, o.v as pv
        from keys k
        left join agg c on c.w = 'cur' and c.k1 is not distinct from k.k1 and c.k2 is not distinct from k.k2
        left join agg o on o.w = 'old' and o.k1 is not distinct from k.k1 and o.k2 is not distinct from k.k2
    ), ranked as (
        select r.*, row_number() over (order by
            case when d1 = any (timed) then r.k1 end, coalesce(r.v, 0) desc, r.k1, r.k2) as rn,
            count(*) over () as total_rows
        from rows r
    )
    select jsonb_build_object(
        'source', src, 'measure', meas, 'group_by', to_jsonb(array_remove(array[d1, d2], null)),
        'from', d_from, 'to', d_to, 'prev_year', prev,
        'filters', f || case when ff = '{}' then '{}' else jsonb_build_object('fields', ff) end,
        'total', jsonb_build_object(
            'n', coalesce((select n from tot where w = 'cur'), 0),
            'v', (select v from tot where w = 'cur'),
            'pn', case when prev then coalesce((select n from tot where w = 'old'), 0) end,
            'pv', (select v from tot where w = 'old')),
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

revoke all on function private.builder_keys(text, timestamptz, text, uuid, uuid, uuid, uuid, uuid, uuid, text, jsonb),
    private.builder_custom_ok(jsonb, jsonb) from public, anon, authenticated;
