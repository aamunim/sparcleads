-- 2-A2: the Leads tab on the server (§2.4–§2.6, §2.10.2 item 3, §2.11, §2.18): one list RPC with
-- search, filters, sorts and pages; the duplicate check over the whole institution; adding a number
-- to an existing lead; stars, recently opened, saved filters, who added. Decisions D63–D66.

-- ---------------------------------------------------------------------------
-- Stars, views, saved filters
-- ---------------------------------------------------------------------------

create table public.lead_stars (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    created_at timestamptz not null default now(),
    primary key (user_id, lead_id)
);
create table public.lead_views (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    viewed_at timestamptz not null default now(),
    primary key (user_id, lead_id)
);
create index lead_views_recent_idx on public.lead_views (institution_id, user_id, viewed_at desc);
create table public.saved_filters (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    owner_id uuid not null references auth.users (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 40),
    filters jsonb not null check (jsonb_typeof(filters) = 'object' and pg_column_size(filters) <= 8192),
    is_shared boolean not null default false,
    sort_order integer not null default 0,
    created_at timestamptz not null default now()
);

alter table public.lead_stars enable row level security;
alter table public.lead_views enable row level security;
alter table public.saved_filters enable row level security;
create policy lead_stars_own on public.lead_stars for select to authenticated
    using (institution_id = (select public.current_institution_id()) and user_id = (select auth.uid()));
create policy lead_views_own on public.lead_views for select to authenticated
    using (institution_id = (select public.current_institution_id()) and user_id = (select auth.uid()));
create policy saved_filters_select on public.saved_filters for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and (owner_id = (select auth.uid()) or is_shared));
revoke all on public.lead_stars, public.lead_views, public.saved_filters from anon, authenticated;
grant select on public.lead_stars, public.lead_views, public.saved_filters to authenticated;

-- ⭐ on / off; only on a lead the person can see.
create or replace function public.star_lead(p_lead_id uuid, p_on boolean)
returns void
language plpgsql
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
        raise exception 'This lead no longer exists.' using errcode = 'P0002';
    end if;
    if p_on then
        insert into public.lead_stars (institution_id, user_id, lead_id) values (inst, auth.uid(), p_lead_id) on conflict do nothing;
    else
        delete from public.lead_stars where user_id = auth.uid() and lead_id = p_lead_id;
    end if;
end
$$;

-- 👀 the lead page calls this when it opens; the list's "Recent" reads it.
create or replace function public.touch_lead(p_lead_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
    insert into public.lead_views (institution_id, user_id, lead_id)
    select l.institution_id, auth.uid(), l.id from public.leads l
    where l.id = p_lead_id and l.institution_id = public.current_institution_id() and public.is_active_member()
      and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
    on conflict (user_id, lead_id) do update set viewed_at = now()
$$;

-- Saved filters: own ones always; sharing and changing shared ones needs settings.manage.
create or replace function public.saved_filter_save(p_id uuid, p_name text, p_filters jsonb, p_shared boolean default false)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    f public.saved_filters;
    v_id uuid;
begin
    if not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    if p_shared and not public.has_permission('settings.manage') then
        raise exception 'Only admins can share a filter.' using errcode = '42501';
    end if;
    p_filters := p_filters - array['sort'];   -- sorts are never stored (§2.5)
    if p_id is null then
        if (select count(*) from public.saved_filters where institution_id = inst and owner_id = auth.uid()) >= 50 then
            raise exception 'At most 50 saved filters.' using errcode = '54000';
        end if;
        insert into public.saved_filters (institution_id, owner_id, name, filters, is_shared)
        values (inst, auth.uid(), btrim(p_name), p_filters, p_shared) returning id into v_id;
        return v_id;
    end if;
    select * into f from public.saved_filters where id = p_id and institution_id = inst;
    if f.id is null or (f.owner_id <> auth.uid() and not (f.is_shared and public.has_permission('settings.manage'))) then
        raise exception 'This filter no longer exists.' using errcode = 'P0002';
    end if;
    update public.saved_filters set name = btrim(p_name), filters = p_filters, is_shared = p_shared where id = p_id;
    return p_id;
end
$$;

create or replace function public.saved_filter_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    delete from public.saved_filters
    where id = p_id and institution_id = public.current_institution_id()
      and (owner_id = auth.uid() or (is_shared and public.has_permission('settings.manage')));
end
$$;

-- ---------------------------------------------------------------------------
-- Duplicates while typing (§2.10.2 item 3) and "Add number" (§2.11)
-- ---------------------------------------------------------------------------

-- Searches every lead of this institution (never another), but returns only enough to warn.
create or replace function public.find_leads_by_contact(p_phone text default null, p_whatsapp text default null,
    p_username text default null, p_exclude uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    ph text := public.bd_mobile(p_phone);
    wa text := public.normalize_wa_number(p_whatsapp);
    un text := nullif(lower(regexp_replace(btrim(coalesce(p_username, '')), '^@', '')), '');
begin
    if not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    if ph is null and wa is null and un is null then
        return '[]';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object(
            'id', l.id, 'name', l.name, 'phone', coalesce(l.phone, l.whatsapp_number, '@' || l.whatsapp_username),
            'stage', s.name, 'owner', p.full_name, 'matched', x.matched,
            'can_open', public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at))
            order by l.created_at)
        from (select l.id, case
                    when ph is not null and (l.phone = ph or l.alt_phone = ph or l.guardian_phone = ph or ph = any (l.extra_phones)
                                             or l.whatsapp_number = ph) then 'phone'
                    when wa is not null and (l.whatsapp_number = wa or l.phone = wa) then 'whatsapp'
                    when un is not null and l.whatsapp_username = un then 'username' end as matched
              from public.leads l
              where l.institution_id = inst and l.deleted_at is null and l.merged_into is null
                and (l.id is distinct from p_exclude)
                and ((ph is not null and (l.phone = ph or l.alt_phone = ph or l.guardian_phone = ph or ph = any (l.extra_phones)
                                          or l.whatsapp_number = ph))
                     or (wa is not null and (l.whatsapp_number = wa or l.phone = wa))
                     or (un is not null and l.whatsapp_username = un))
              order by l.created_at limit 5) x
        join public.leads l on l.id = x.id
        join public.pipeline_stages s on s.id = l.stage_id
        left join public.profiles p on p.id = l.assigned_to), '[]');
end
$$;

-- "➕ Add number": the number becomes one of that lead's extra numbers (§2.10.2).
create or replace function public.add_lead_phone(p_lead_id uuid, p_phone text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    ph text := public.bd_mobile(p_phone);
begin
    if ph is null then
        raise exception 'Enter a valid Bangladesh mobile number (01XXXXXXXXX).' using errcode = '22023';
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = inst for update;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'This lead no longer exists.' using errcode = 'P0002';
    end if;
    if not public.can_write() then
        raise exception 'You can''t change this now.' using errcode = '42501';
    end if;
    if ph = l.phone or ph = l.alt_phone or ph = any (l.extra_phones) then
        return;
    end if;
    perform set_config('app.lead_system_write', 'on', true);
    update public.leads set extra_phones = extra_phones || ph where id = p_lead_id;
    perform set_config('app.lead_system_write', 'off', true);
end
$$;

-- Who added leads, for the "Added by" chip (§2.4.6): myself first; all for view_all; my team.
create or replace function public.lead_creators()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(jsonb_agg(jsonb_build_object('id', m.user_id, 'name', p.full_name, 'active', m.status = 'active')
                              order by (m.user_id = auth.uid()) desc, p.full_name), '[]')
    from public.memberships m left join public.profiles p on p.id = m.user_id
    where m.institution_id = public.current_institution_id() and public.is_active_member()
      and (m.user_id = auth.uid() or public.has_permission('leads.view_all')
           or (public.has_permission('leads.view_team') and m.team_lead_id = auth.uid()))
$$;

-- ---------------------------------------------------------------------------
-- The list (§2.4–§2.6)
-- ---------------------------------------------------------------------------

-- Search text: Bangla digits to English, % , ( ) * " to spaces, trimmed.
create or replace function public.search_clean(p_text text)
returns text
language sql
immutable
set search_path = ''
as $$
    select nullif(btrim(regexp_replace(translate(coalesce(p_text, ''), '০১২৩৪৫৬৭৮৯%,()*"', '0123456789      '), '\s+', ' ', 'g')), '')
$$;

-- One page of the Leads tab. p: {q, notes_too, closed (auto|include|only), stage_ids, tag_ids, assigned_to
-- (uuids and/or "none"), source_ids, course_ids, campaign_ids, lead_type_ids, ratings (hot|warm|cold|none),
-- next_call (overdue|today|tomorrow|week|not_set|{from,to}), added ({from,to} or today|7d|30d|month),
-- last_contacted (never|today|7d|no_7d|no_30d|{from,to}), created_by, contact_by
-- (has_phone|wa_only|wa_number|wa_username), starred, recent, ids, sort, offset, limit (≤ 100)}.
-- Runs as the caller, so the leads' row security decides what is seen.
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
    elsif closed = 'auto' and q is null and p -> 'stage_ids' is null and p -> 'ids' is null then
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
            where %1$s
            order by %2$s
            offset %3$s limit %4$s) x
        $q$, w, ord, off, lim)
        using p, inst, q, coalesce(digits, ''), tz, today
        into rows, total;
    return jsonb_build_object('rows', rows, 'total', coalesce(total, 0), 'offset', off, 'limit', lim);
end
$$;

-- Counts for the Next-call groups (§2.4 item 13): overdue, today, tomorrow, this week, later, not set.
create or replace function public.leads_next_call_counts()
returns jsonb
language sql
stable
set search_path = ''
as $$
    with t as (select coalesce((select time_zone from public.institutions where id = public.current_institution_id()), 'Asia/Dhaka') as tz),
    d as (select (now() at time zone t.tz)::date as today, t.tz from t)
    select jsonb_build_object(
        'overdue', count(*) filter (where l.next_follow_up_at < now()),
        'today', count(*) filter (where l.next_follow_up_at >= now() and (l.next_follow_up_at at time zone d.tz)::date = d.today),
        'tomorrow', count(*) filter (where (l.next_follow_up_at at time zone d.tz)::date = d.today + 1),
        'this_week', count(*) filter (where (l.next_follow_up_at at time zone d.tz)::date between d.today + 2 and d.today + 7),
        'later', count(*) filter (where (l.next_follow_up_at at time zone d.tz)::date > d.today + 7),
        'not_set', count(*) filter (where l.next_follow_up_at is null))
    from public.leads l, d
    where l.institution_id = public.current_institution_id() and l.deleted_at is null and l.merged_into is null
      and l.banked_at is null and l.closed_at is null
$$;

revoke execute on function public.star_lead(uuid, boolean), public.touch_lead(uuid),
    public.saved_filter_save(uuid, text, jsonb, boolean), public.saved_filter_delete(uuid),
    public.find_leads_by_contact(text, text, text, uuid), public.add_lead_phone(uuid, text), public.lead_creators(),
    public.leads_list(jsonb), public.leads_next_call_counts()
    from public, anon;
grant execute on function public.star_lead(uuid, boolean), public.touch_lead(uuid),
    public.saved_filter_save(uuid, text, jsonb, boolean), public.saved_filter_delete(uuid),
    public.find_leads_by_contact(text, text, text, uuid), public.add_lead_phone(uuid, text), public.lead_creators(),
    public.leads_list(jsonb), public.leads_next_call_counts()
    to authenticated;
grant execute on function public.search_clean(text) to anon, authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
