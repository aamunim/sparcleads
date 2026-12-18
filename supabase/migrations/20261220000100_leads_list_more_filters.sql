-- Leads part ঘ (D237): leads_list learns the Admitted, Not Now reason, Batch, Papers and Campus visit
-- filters (§2.5), and each row carries its papers count for the 📄 badge (§2.4, `lead_cards.papers_from`).
-- The rest of the function is unchanged from 20261205001600_ai_chance.sql.

create or replace function public.leads_list(p jsonb default '{}')
returns jsonb
language plpgsql
stable
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    q text := public.search_clean(p ->> 'q');
    digits text;
    w text := 'l.institution_id = $2';
    ord text;
    lim integer := least(greatest(coalesce((p ->> 'limit')::int, 30), 1), 100);
    off integer := greatest(coalesce((p ->> 'offset')::int, 0), 0);
    closed text := coalesce(p ->> 'closed', 'auto');
    rows jsonb;
    total integer;
    today date := (now() at time zone tz)::date;
begin
    if not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    w := w || ' and l.deleted_at is null and l.merged_into is null and l.banked_at is null';
    -- search: text fields, and numbers from 3 digits up; closed leads always included
    if q is not null then
        digits := regexp_replace(regexp_replace(q, '[^0-9]', '', 'g'), '^(00)?880', '0');
        w := w || ' and (l.name ilike ''%%'' || $3 || ''%%'' or l.guardian_name ilike ''%%'' || $3 || ''%%''
            or l.email ilike ''%%'' || $3 || ''%%'' or l.area ilike ''%%'' || $3 || ''%%''
            or l.whatsapp_username ilike ''%%'' || ltrim($3, ''@'') || ''%%''';
        if length(digits) >= 3 then
            w := w || ' or l.phone like ''%%'' || $4 || ''%%'' or l.alt_phone like ''%%'' || $4 || ''%%''
                or l.extra_phones_text like ''%%'' || $4 || ''%%'' or l.guardian_phone like ''%%'' || $4 || ''%%''
                or replace(l.whatsapp_number, ''+'', '''') like ''%%'' || ltrim($4, ''0'') || ''%%''';
        end if;
        if coalesce((p ->> 'notes_too')::boolean, false) and length(q) >= 2 then
            w := w || ' or l.notes ilike ''%%'' || $3 || ''%%''';
        end if;
        w := w || ')';
    end if;
    -- closed leads are hidden unless searching, filtering by stage, or asked for
    if closed = 'only' then
        w := w || ' and l.closed_at is not null';
    elsif closed = 'auto' and q is null and p -> 'stage_ids' is null and p -> 'ids' is null
          and p -> 'admitted' is null and p -> 'lost_reason_ids' is null and p -> 'papers' is null
          and p -> 'batch_ids' is null and jsonb_typeof(p -> 'added') is distinct from 'string' then
        w := w || ' and l.closed_at is null';
    end if;
    if jsonb_typeof(p -> 'stage_ids') = 'array' then
        w := w || ' and l.stage_id in (select (jsonb_array_elements_text($1 -> ''stage_ids''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'source_ids') = 'array' then
        w := w || ' and l.source_id in (select (jsonb_array_elements_text($1 -> ''source_ids''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'campaign_ids') = 'array' then
        w := w || ' and l.campaign_id in (select (jsonb_array_elements_text($1 -> ''campaign_ids''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'lead_type_ids') = 'array' then
        w := w || ' and l.lead_type_id in (select (jsonb_array_elements_text($1 -> ''lead_type_ids''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'course_ids') = 'array' then
        w := w || ' and l.course_ids && array(select (jsonb_array_elements_text($1 -> ''course_ids''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'ids') = 'array' then
        w := w || ' and l.id in (select (jsonb_array_elements_text($1 -> ''ids''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'tag_ids') = 'array' then
        w := w || ' and exists (select 1 from public.lead_tags t where t.lead_id = l.id
            and t.tag_id in (select (jsonb_array_elements_text($1 -> ''tag_ids''))::uuid))';
    end if;
    if jsonb_typeof(p -> 'created_by') = 'array' then
        w := w || ' and l.created_by in (select (jsonb_array_elements_text($1 -> ''created_by''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'assigned_to') = 'array' then
        w := w || ' and (l.assigned_to in (select (x)::uuid from jsonb_array_elements_text($1 -> ''assigned_to'') x where x <> ''none'')
            or ($1 -> ''assigned_to'' ? ''none'' and l.assigned_to is null))';
    end if;
    if jsonb_typeof(p -> 'ratings') = 'array' then
        w := w || ' and (l.rating in (select jsonb_array_elements_text($1 -> ''ratings'')) or ($1 -> ''ratings'' ? ''none'' and l.rating is null))';
    end if;
    -- 🔮 AI levels (hot / warm / cold); the chance rows are only readable to people who may see the chance
    if jsonb_typeof(p -> 'ai_levels') = 'array' then
        w := w || ' and ch.level in (select jsonb_array_elements_text($1 -> ''ai_levels''))';
    end if;
    -- dates are local days of the institution, both ends counted
    if jsonb_typeof(p -> 'next_call') = 'string' then
        w := w || case p ->> 'next_call'
            when 'overdue' then ' and l.next_follow_up_at < now()'
            when 'today' then ' and (l.next_follow_up_at at time zone $5)::date = $6'
            when 'tomorrow' then ' and (l.next_follow_up_at at time zone $5)::date = $6 + 1'
            when 'week' then ' and (l.next_follow_up_at at time zone $5)::date between $6 and $6 + 7'
            when 'not_set' then ' and l.next_follow_up_at is null'
            else '' end;
    elsif jsonb_typeof(p -> 'next_call') = 'object' then
        w := w || ' and (l.next_follow_up_at at time zone $5)::date between ($1 #>> ''{next_call,from}'')::date and ($1 #>> ''{next_call,to}'')::date';
    end if;
    if jsonb_typeof(p -> 'added') = 'string' then
        w := w || case p ->> 'added'
            when 'today' then ' and (l.created_at at time zone $5)::date = $6'
            when '7d' then ' and (l.created_at at time zone $5)::date >= $6 - 6'
            when '30d' then ' and (l.created_at at time zone $5)::date >= $6 - 29'
            when 'month' then ' and date_trunc(''month'', l.created_at at time zone $5) = date_trunc(''month'', $6::timestamp)'
            else '' end;
    elsif jsonb_typeof(p -> 'added') = 'object' then
        w := w || ' and (l.created_at at time zone $5)::date between ($1 #>> ''{added,from}'')::date and ($1 #>> ''{added,to}'')::date';
    end if;
    if jsonb_typeof(p -> 'last_contacted') = 'string' then
        w := w || case p ->> 'last_contacted'
            when 'never' then ' and l.last_contacted_at is null'
            when 'today' then ' and (l.last_contacted_at at time zone $5)::date = $6'
            when '7d' then ' and (l.last_contacted_at at time zone $5)::date >= $6 - 6'
            when 'no_7d' then ' and (l.last_contacted_at is null or (l.last_contacted_at at time zone $5)::date < $6 - 6)'
            when 'no_30d' then ' and (l.last_contacted_at is null or (l.last_contacted_at at time zone $5)::date < $6 - 29)'
            else '' end;
    elsif jsonb_typeof(p -> 'last_contacted') = 'object' then
        w := w || ' and (l.last_contacted_at at time zone $5)::date between ($1 #>> ''{last_contacted,from}'')::date and ($1 #>> ''{last_contacted,to}'')::date';
    end if;
    w := w || case p ->> 'contact_by'
        when 'has_phone' then ' and l.phone is not null'
        when 'wa_only' then ' and l.phone is null'
        when 'wa_number' then ' and l.whatsapp_number is not null'
        when 'wa_username' then ' and l.whatsapp_username is not null'
        else '' end;
    -- D237: admitted (still admitted: not cancelled), Not Now reason, batch, papers, campus visit
    if jsonb_typeof(p -> 'admitted') = 'string' then
        w := w || ' and l.admitted_at is not null and l.cancelled_at is null' || case p ->> 'admitted'
            when 'this_month' then ' and date_trunc(''month'', l.admitted_at at time zone $5) = date_trunc(''month'', $6::timestamp)'
            when 'last_month' then ' and date_trunc(''month'', l.admitted_at at time zone $5) = date_trunc(''month'', $6::timestamp) - interval ''1 month'''
            when '30d' then ' and (l.admitted_at at time zone $5)::date >= $6 - 29'
            when 'year' then ' and date_trunc(''year'', l.admitted_at at time zone $5) = date_trunc(''year'', $6::timestamp)'
            else '' end;
    elsif jsonb_typeof(p -> 'admitted') = 'object' then
        w := w || ' and l.admitted_at is not null and l.cancelled_at is null
            and (l.admitted_at at time zone $5)::date between ($1 #>> ''{admitted,from}'')::date and ($1 #>> ''{admitted,to}'')::date';
    end if;
    if jsonb_typeof(p -> 'lost_reason_ids') = 'array' then
        w := w || ' and l.lost_reason_id in (select (jsonb_array_elements_text($1 -> ''lost_reason_ids''))::uuid)';
    end if;
    if jsonb_typeof(p -> 'batch_ids') = 'array' then
        w := w || ' and l.admitted_at is not null and l.cancelled_at is null
            and l.admitted_batch_id in (select (jsonb_array_elements_text($1 -> ''batch_ids''))::uuid)';
    end if;
    -- papers: open and admitted leads only (Not Now and cancelled left out)
    if jsonb_typeof(p -> 'papers') = 'string' and p ->> 'papers' in ('all', 'missing', 'none', 'originals', 'no_place') then
        w := w || ' and l.cancelled_at is null and (l.closed_at is null or l.admitted_at is not null)' || case p ->> 'papers'
            when 'all' then ' and pc.required > 0 and pc.missing = 0'
            when 'missing' then ' and pc.missing > 0 and pc.received > 0'
            when 'none' then ' and pc.required > 0 and pc.received = 0'
            when 'originals' then ' and exists (select 1 from public.lead_papers lp where lp.lead_id = l.id
                and lp.status = ''received'' and lp.copy_type = ''original'' and lp.returned_at is null)'
            else ' and exists (select 1 from public.lead_papers lp where lp.lead_id = l.id and lp.status = ''received''
                and lp.kept_at is null) and not exists (select 1 from public.lead_paper_folders pf where pf.lead_id = l.id)' end;
    end if;
    if jsonb_typeof(p -> 'visit') = 'string' then
        w := w || case p ->> 'visit'
            when 'planned' then ' and exists (select 1 from public.lead_visits lv where lv.lead_id = l.id and lv.status = ''planned''
                and lv.planned_at >= now())'
            when 'today' then ' and exists (select 1 from public.lead_visits lv where lv.lead_id = l.id and lv.status = ''planned''
                and (lv.planned_at at time zone $5)::date = $6)'
            when 'overdue' then ' and exists (select 1 from public.lead_visits lv where lv.lead_id = l.id and lv.status = ''planned''
                and lv.planned_at < now())'
            when 'visited' then ' and exists (select 1 from public.lead_visits lv where lv.lead_id = l.id and lv.status = ''visited'')'
            when 'missed' then ' and exists (select 1 from public.lead_visits lv where lv.lead_id = l.id and lv.status = ''missed'')
                and not exists (select 1 from public.lead_visits lv where lv.lead_id = l.id and lv.status = ''visited'')'
            when 'never' then ' and not exists (select 1 from public.lead_visits lv where lv.lead_id = l.id and lv.status <> ''cancelled'')'
            else '' end;
    end if;
    if coalesce((p ->> 'starred')::boolean, false) then
        w := w || ' and exists (select 1 from public.lead_stars s where s.lead_id = l.id and s.user_id = auth.uid())';
    end if;
    -- every sort ends with id, so pages are stable
    ord := case p ->> 'sort'
        when 'newest' then 'l.created_at desc, l.id'
        when 'oldest' then 'l.created_at, l.id'
        when 'name' then 'lower(l.name), l.created_at desc, l.id'
        when 'not_contacted_longest' then 'l.last_contacted_at nulls first, l.created_at, l.id'
        when 'recently_contacted' then 'l.last_contacted_at desc nulls last, l.id'
        when 'score' then 'l.score desc nulls last, l.next_follow_up_at nulls last, l.id'
        when 'ai_chance' then 'ch.chance desc nulls last, l.next_follow_up_at nulls last, l.id'
        when 'ai_call_first' then 'ch.level_rank desc nulls last, l.last_contacted_at nulls first, l.id'
        when 'ai_rising' then '(ch.chance - ch.prev_chance) desc nulls last, ch.chance desc nulls last, l.id'
        when 'ai_falling' then '(ch.chance - ch.prev_chance) nulls last, ch.chance nulls last, l.id'
        when 'ai_lowest' then 'ch.chance nulls last, l.id'
        else 'l.next_follow_up_at nulls last, l.created_at desc, l.id' end;
    if coalesce((p ->> 'recent')::boolean, false) then
        w := w || ' and v.viewed_at is not null';
        ord := 'v.viewed_at desc, l.id';
    end if;

    execute format($q$
        select coalesce(jsonb_agg(r order by n), '[]'), max(total)::int from (
            select row_number() over (order by %2$s) as n, count(*) over () as total,
                jsonb_build_object('id', l.id, 'name', l.name, 'phone', l.phone, 'whatsapp_number', l.whatsapp_number,
                    'whatsapp_username', l.whatsapp_username, 'stage_id', l.stage_id, 'rating', l.rating, 'score', l.score,
                    'assigned_to', l.assigned_to, 'source_id', l.source_id, 'course_ids', l.course_ids,
                    'next_follow_up_at', l.next_follow_up_at, 'last_contacted_at', l.last_contacted_at,
                    'created_at', l.created_at, 'closed_at', l.closed_at, 'version', l.version,
                    'ai_chance', ch.chance, 'ai_level', ch.level,
                    'papers', case when l.cancelled_at is null and (l.closed_at is null or l.admitted_at is not null)
                        and pc.required > 0 then jsonb_build_object('required', pc.required, 'received', pc.received) end,
                    'admitted_at', l.admitted_at,
                    'starred', exists (select 1 from public.lead_stars s where s.lead_id = l.id and s.user_id = auth.uid()),
                    'match', case when $3 is null then null
                        when l.name ilike '%%' || $3 || '%%' then 'name'
                        when length($4) >= 3 and (l.phone like '%%' || $4 || '%%') then 'phone'
                        when length($4) >= 3 and (l.alt_phone like '%%' || $4 || '%%' or l.extra_phones_text like '%%' || $4 || '%%')
                            then 'other_phone'
                        when l.guardian_name ilike '%%' || $3 || '%%' or l.guardian_phone like '%%' || $4 || '%%' then 'guardian'
                        when l.whatsapp_username ilike '%%' || ltrim($3, '@') || '%%' or l.whatsapp_number like '%%' || $4 || '%%'
                            then 'whatsapp'
                        when l.email ilike '%%' || $3 || '%%' then 'email'
                        when l.area ilike '%%' || $3 || '%%' then 'area'
                        else 'notes' end) as r
            from public.leads l
            left join public.lead_views v on v.lead_id = l.id and v.user_id = auth.uid()
            left join public.lead_chances ch on ch.lead_id = l.id and ch.chance is not null
            left join lateral (
                select count(*) filter (where coalesce(lp.status, '') <> 'not_needed')::int as required,
                       count(*) filter (where lp.status = 'received')::int as received,
                       count(*) filter (where lp.status is null)::int as missing
                from public.admission_papers ap
                left join public.lead_papers lp on lp.institution_id = l.institution_id and lp.lead_id = l.id and lp.paper_id = ap.id
                where ap.institution_id = l.institution_id and ap.is_active and ap.is_required
                  and (cardinality(ap.course_ids) = 0 or ap.course_ids && case when l.admitted_course_id is not null
                       then array[l.admitted_course_id] else l.course_ids end)) pc on true
            where %1$s
            order by %2$s
            offset %3$s limit %4$s) x
        $q$, w, ord, off, lim)
        using p, inst, q, coalesce(digits, ''), tz, today
        into rows, total;
    return jsonb_build_object('rows', rows, 'total', coalesce(total, 0), 'offset', off, 'limit', lim);
end
$$;

