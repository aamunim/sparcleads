-- 2-E1: duplicates, merge, unmerge and extra numbers (§2.11): duplicate groups by number hash within
-- the institution, "not the same person", the merge preview, merging 2–11 leads into one with the
-- chosen values, undo within 30 days, and the stricter "Add a number". Decisions D87–D90.

create table public.lead_duplicate_ignores (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_a uuid not null references public.leads (id) on delete cascade,
    lead_b uuid not null references public.leads (id) on delete cascade,
    created_by uuid references auth.users (id),
    created_at timestamptz not null default now(),
    primary key (lead_a, lead_b),
    check (lead_a < lead_b)
);

create table public.lead_merges (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    main_lead_id uuid not null references public.leads (id) on delete cascade,
    other_ids uuid[] not null,
    main_before jsonb not null,
    main_after jsonb not null,
    moved jsonb not null default '{}',
    merged_by uuid references auth.users (id),
    merged_at timestamptz not null default now(),
    undone_at timestamptz,
    undone_by uuid references auth.users (id)
);
create index lead_merges_main_idx on public.lead_merges (main_lead_id, merged_at desc);

alter table public.lead_duplicate_ignores enable row level security;
alter table public.lead_merges enable row level security;
create policy lead_duplicate_ignores_select on public.lead_duplicate_ignores for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('leads.merge')));
create policy lead_merges_select on public.lead_merges for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('leads.merge')));
revoke all on public.lead_duplicate_ignores, public.lead_merges from anon, authenticated;
grant select on public.lead_duplicate_ignores, public.lead_merges to authenticated;

-- Every number hash of a lead: phone, alt, WhatsApp number and extra numbers.
create or replace function private.lead_hashes(l public.leads)
returns text[]
language sql
immutable
set search_path = ''
as $$
    select array(select distinct h from unnest(array[l.phone_hash, l.alt_phone_hash,
        case when l.whatsapp_number ~ '^01[3-9][0-9]{8}$' then private.sha256_hex(l.whatsapp_number) end] || l.extra_phone_hashes) h
        where h is not null)
$$;

-- Possible duplicates (§2.11.1): groups of visible leads sharing a number, 50 a page, groups whose
-- every pair was marked "not the same" left out.
create or replace function public.lead_duplicate_groups(p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.has_permission('leads.merge') then
        raise exception 'You are not allowed to merge leads. Ask an admin (Settings → Roles).' using errcode = '42501';
    end if;
    return (
        with v as (
            select l.* from public.leads l
            where l.institution_id = inst and l.deleted_at is null and l.merged_into is null and l.banked_at is null
              and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
        ), hv as (
            select v.id, h from v cross join lateral unnest(private.lead_hashes(v)) h
        ), g as (
            select h, array_agg(distinct id order by id) as ids from hv group by h having count(distinct id) > 1
        ), groups as (
            select distinct on (ids) ids, h from g
            where exists (select 1 from unnest(ids) a, unnest(ids) b
                          where a < b and not exists (select 1 from public.lead_duplicate_ignores i where i.lead_a = a and i.lead_b = b))
            order by ids, h
        ), paged as (
            select * from groups order by ids offset greatest(p_offset, 0) limit 50
        )
        select jsonb_build_object(
            'total', (select count(*) from groups),
            'groups', coalesce((select jsonb_agg(jsonb_build_object(
                'number', (select coalesce(l.phone, l.alt_phone) from public.leads l where l.id = p.ids[1]),
                'leads', (select jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name, 'phone', l.phone, 'alt_phone', l.alt_phone,
                              'stage', s.name, 'owner', pr.full_name, 'created_at', l.created_at) order by l.created_at)
                          from public.leads l join public.pipeline_stages s on s.id = l.stage_id
                          left join public.profiles pr on pr.id = l.assigned_to where l.id = any (p.ids))))
                from paged p), '[]')));
end
$$;

-- "Not the same person": every pair of the group stops showing, for everyone in the institution.
create or replace function public.lead_duplicates_ignore(p_ids uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.can_write() or not public.has_permission('leads.merge') then
        raise exception 'You are not allowed to merge leads. Ask an admin (Settings → Roles).' using errcode = '42501';
    end if;
    insert into public.lead_duplicate_ignores (institution_id, lead_a, lead_b, created_by)
    select inst, a.id, b.id, auth.uid()
    from public.leads a join public.leads b on a.id < b.id
    where a.id = any (p_ids) and b.id = any (p_ids) and a.institution_id = inst and b.institution_id = inst
    on conflict do nothing;
end
$$;

-- The lead page's duplicate warning: other visible leads sharing a number with this one.
create or replace function public.lead_duplicates_of(p_lead_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'name', o.name, 'phone', o.phone)), '[]')
    from public.leads l join public.leads o on o.institution_id = l.institution_id and o.id <> l.id
    where l.id = p_lead_id and l.institution_id = public.current_institution_id() and public.is_active_member()
      and o.deleted_at is null and o.merged_into is null and o.banked_at is null
      and private.lead_hashes(l) && private.lead_hashes(o)
      and not exists (select 1 from public.lead_duplicate_ignores i where i.lead_a = least(l.id, o.id) and i.lead_b = greatest(l.id, o.id))
      and public.lead_visible(o.institution_id, o.assigned_to, o.created_by, o.course_ids, o.deleted_at, o.merged_into, o.banked_at)
$$;

-- The lead's next call mirrors its pending follow-up (after rows moved between leads).
create or replace function private.refresh_next_call(p_lead uuid)
returns void
language sql
security definer
set search_path = ''
as $$
    select set_config('app.lead_system_write', 'on', true);
    update public.leads set next_follow_up_at = (select f.due_at from public.follow_ups f where f.lead_id = p_lead and f.status = 'pending')
    where id = p_lead;
    select set_config('app.lead_system_write', 'off', true);
$$;

-- Fields whose value the merge screen lets the person pick from one of the leads.
create or replace function private.merge_fields()
returns text[]
language sql
immutable
set search_path = ''
as $$
    select array['stage_id', 'assigned_to', 'source_id', 'rating', 'email', 'guardian_name', 'guardian_phone', 'guardian_relation',
                 'referred_by', 'lead_type_id', 'campaign_id']
$$;

-- Checks and locks the leads of a merge; returns them main first.
create or replace function private.merge_check(p_main uuid, p_others uuid[])
returns setof public.leads
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    n integer;
    won integer;
    main_kind text;
begin
    if not public.can_write() or not public.has_permission('leads.merge') then
        raise exception 'You are not allowed to merge leads. Ask an admin (Settings → Roles).' using errcode = '42501';
    end if;
    if coalesce(cardinality(p_others), 0) not between 1 and 10 or p_main = any (p_others) then
        raise exception 'Choose 2 to 11 different leads.' using errcode = '22023';
    end if;
    select count(*) into n from public.leads l
    where l.id = any (p_others || p_main) and l.institution_id = inst and l.deleted_at is null and l.merged_into is null
      and l.banked_at is null and public.can_edit_lead(inst, l.assigned_to)
      and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at);
    if n <> cardinality(p_others) + 1 then
        raise exception 'You can only merge leads you can see and change (or a lead was merged already).' using errcode = '42501';
    end if;
    select count(*) filter (where s.kind = 'won'), max(s.kind) filter (where l.id = p_main) into won, main_kind
    from public.leads l join public.pipeline_stages s on s.id = l.stage_id where l.id = any (p_others || p_main);
    if won > 1 then
        raise exception 'More than one of these leads is admitted. They can''t be merged.' using errcode = '55000';
    end if;
    if won = 1 and main_kind <> 'won' then
        raise exception 'Keep the admitted lead as the main one.' using errcode = '55000';
    end if;
    return query select * from public.leads where id = any (p_others || p_main)
        order by (id = p_main) desc, created_at for update;
end
$$;

-- What a merge would move (§2.11.2 summary).
create or replace function public.merge_preview(p_main uuid, p_others uuid[])
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform private.merge_check(p_main, p_others);
    return jsonb_build_object(
        'calls', (select count(*) from public.call_logs where lead_id = any (p_others) and deleted_at is null),
        'follow_ups', (select count(*) from public.follow_ups where lead_id = any (p_others) and status = 'pending'),
        'stars', (select count(*) from public.lead_stars where lead_id = any (p_others)),
        'differs', (
            select coalesce(jsonb_object_agg(f, vals), '{}') from (
                select f, jsonb_agg(jsonb_build_object('lead_id', l.id, 'value', to_jsonb(l) -> f) order by l.id = p_main desc, l.created_at) as vals
                from unnest(private.merge_fields()) f, public.leads l where l.id = any (p_others || p_main)
                group by f having count(distinct coalesce(to_jsonb(l) ->> f, '')) > 1) d));
end
$$;

-- Merge (§2.11.2): rows move to the main lead, links are copied, numbers and notes are collected,
-- the chosen values apply, the others hide with merged_into. p_fields: {field: lead id to take it from}.
create or replace function public.merge_leads(p_main uuid, p_others uuid[], p_fields jsonb default '{}')
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_leads public.leads[];
    main public.leads;
    o public.leads;
    f text;
    src uuid;
    v_before jsonb;
    moved jsonb := '{}';
    numbers text[] := '{}';
    notes text;
    sets text := '';
    v_id uuid;
    who uuid;
begin
    select array_agg(x) into v_leads from private.merge_check(p_main, p_others) x;
    main := v_leads[1];
    v_before := to_jsonb(main) - 'institution_id';
    -- chosen values must come from one of the leads
    for f, src in select key, (value #>> '{}')::uuid from jsonb_each(coalesce(p_fields, '{}')) loop
        if not f = any (private.merge_fields()) then
            raise exception 'Unknown field: %', f using errcode = '22023';
        end if;
        if not src = any (p_others || p_main) then
            raise exception 'Choose a value from one of the leads.' using errcode = '22023';
        end if;
        if src <> p_main then
            sets := sets || format(', %I = (select %I from public.leads where id = %L)', f, f, src);
        end if;
    end loop;
    -- numbers: each lead's phone, alt and WhatsApp number, then extras; notes joined with the lead's name
    notes := main.notes;
    foreach o in array v_leads[2:] loop
        numbers := numbers || array_remove(array[o.phone, o.alt_phone,
            case when o.whatsapp_number ~ '^01[3-9][0-9]{8}$' then o.whatsapp_number end], null) || o.extra_phones;
        if o.notes is not null then
            notes := concat_ws(E'\n\n', notes, '— ' || o.name || ': ' || o.notes);
        end if;
    end loop;
    -- move what can move back later
    moved := jsonb_build_object(
        'call_logs', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'lead', lead_id)), '[]') from public.call_logs where lead_id = any (p_others)),
        'follow_ups', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'lead', lead_id, 'status', status)), '[]')
                       from public.follow_ups where lead_id = any (p_others)),
        'stars', (select coalesce(jsonb_agg(jsonb_build_object('user', user_id, 'lead', lead_id)), '[]') from public.lead_stars
                  where lead_id = any (p_others)),
        'courses', (select coalesce(jsonb_agg(distinct course_id), '[]') from public.lead_courses
                    where lead_id = any (p_others) and course_id not in (select course_id from public.lead_courses where lead_id = p_main)),
        'tags', (select coalesce(jsonb_agg(distinct tag_id), '[]') from public.lead_tags
                 where lead_id = any (p_others) and tag_id not in (select tag_id from public.lead_tags where lead_id = p_main)));
    perform set_config('app.call_admin', 'on', true);
    update public.call_logs set lead_id = p_main where lead_id = any (p_others);
    perform set_config('app.call_admin', 'off', true);
    -- a next call moves only when the main lead has none
    if exists (select 1 from public.follow_ups where lead_id = p_main and status = 'pending') then
        update public.follow_ups set status = 'cancelled', completed_at = now(), completed_by = auth.uid()
        where lead_id = any (p_others) and status = 'pending';
    end if;
    update public.follow_ups f2 set lead_id = p_main
    where f2.lead_id = any (p_others)
      and not (f2.status = 'pending' and exists (select 1 from public.follow_ups x where x.lead_id = p_main and x.status = 'pending'));
    insert into public.lead_stars (institution_id, user_id, lead_id)
    select inst, user_id, p_main from public.lead_stars where lead_id = any (p_others) on conflict do nothing;
    delete from public.lead_stars where lead_id = any (p_others);
    insert into public.lead_courses (lead_id, course_id, institution_id)
    select p_main, c::uuid, inst from jsonb_array_elements_text(moved -> 'courses') c on conflict do nothing;
    insert into public.lead_tags (lead_id, tag_id, institution_id)
    select p_main, t::uuid, inst from jsonb_array_elements_text(moved -> 'tags') t on conflict do nothing;

    -- the main lead's new values; the usual edit guards step aside for this one change
    perform set_config('app.lead_system_write', 'on', true);
    perform set_config('app.pipeline_action', 'on', true);
    execute format('update public.leads set extra_phones = extra_phones || $1, notes = $2,
                    course_ids = array(select course_id from public.lead_courses where lead_id = $3 order by added_at)%s where id = $3', sets)
        using numbers, left(notes, 20000), p_main;
    update public.leads set merged_into = p_main, merged_at = now() where id = any (p_others);
    perform set_config('app.pipeline_action', 'off', true);
    perform set_config('app.lead_system_write', 'off', true);
    -- the last contact and next call follow the moved rows
    perform private.refresh_last_contacted(p_main);
    perform private.refresh_next_call(p_main);

    insert into public.lead_merges (institution_id, main_lead_id, other_ids, main_before, main_after, moved, merged_by)
    values (inst, p_main, p_others, v_before, (select to_jsonb(l) - 'institution_id' from public.leads l where l.id = p_main), moved, auth.uid())
    returning id into v_id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, p_main, auth.uid(), 'merged', jsonb_build_object('merge_id', v_id, 'others', to_jsonb(p_others),
        'names', (select jsonb_agg(name) from public.leads where id = any (p_others))));
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    select inst, id, auth.uid(), 'merged_away', jsonb_build_object('merge_id', v_id, 'into', p_main) from public.leads where id = any (p_others);
    -- the previous owners hear about it
    for who in select distinct assigned_to from public.leads where id = any (p_others) and assigned_to is not null and assigned_to <> auth.uid() loop
        perform private.notify_i18n(inst, who, 'lead_merged',
            jsonb_build_object(
                'en', jsonb_build_object('title', '🔗 Leads merged', 'body',
                    (select string_agg(name, ', ') from public.leads where id = any (p_others) and assigned_to = who) || '''s lead was merged into '
                    || main.name || ' by ' || coalesce((select full_name from public.profiles where id = auth.uid()), 'an admin')),
                'bn', jsonb_build_object('title', '🔗 লিড একত্র করা হয়েছে', 'body',
                    (select string_agg(name, ', ') from public.leads where id = any (p_others) and assigned_to = who) || '-এর লিড '
                    || main.name || '-এর সাথে একত্র করা হয়েছে')),
            jsonb_build_object('lead_id', p_main), 'merged:' || v_id || ':' || who, false);
    end loop;
    return v_id;
end
$$;

-- Undo within 30 days (§2.11.3): settings.manage, or leads.edit_all with leads.merge (D89).
create or replace function public.unmerge_lead(p_merge_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    m public.lead_merges;
    main public.leads;
    f text;
    restore_sets text := '';
begin
    if not public.can_write() or not (public.has_permission('settings.manage')
                                      or (public.has_permission('leads.edit_all') and public.has_permission('leads.merge'))) then
        raise exception 'Only an admin can undo a merge.' using errcode = '42501';
    end if;
    select * into m from public.lead_merges where id = p_merge_id and institution_id = inst for update;
    if m.id is null or m.undone_at is not null then
        raise exception 'This merge is not found or was undone already.' using errcode = 'P0002';
    end if;
    if m.merged_at < now() - interval '30 days' then
        raise exception 'A merge can be undone for 30 days only.' using errcode = '55000';
    end if;
    select * into main from public.leads where id = m.main_lead_id for update;
    if main.merged_into is not null or main.deleted_at is not null or main.banked_at is not null then
        raise exception 'The main lead was merged into another lead, deleted or sent to the Lead Bank since. Bring it back first.'
            using errcode = '55000';
    end if;
    -- moved rows go back
    perform set_config('app.call_admin', 'on', true);
    update public.call_logs c set lead_id = (e ->> 'lead')::uuid
    from jsonb_array_elements(m.moved -> 'call_logs') e where c.id = (e ->> 'id')::uuid;
    perform set_config('app.call_admin', 'off', true);
    update public.follow_ups f2 set lead_id = (e ->> 'lead')::uuid, status = e ->> 'status',
        completed_at = case when e ->> 'status' = 'pending' then null else f2.completed_at end
    from jsonb_array_elements(m.moved -> 'follow_ups') e where f2.id = (e ->> 'id')::uuid
      and (e ->> 'status' <> 'pending' or not exists (select 1 from public.follow_ups p where p.lead_id = (e ->> 'lead')::uuid and p.status = 'pending'));
    insert into public.lead_stars (institution_id, user_id, lead_id)
    select inst, (e ->> 'user')::uuid, (e ->> 'lead')::uuid from jsonb_array_elements(m.moved -> 'stars') e on conflict do nothing;
    -- copied links come off, but the lead keeps at least one course
    delete from public.lead_tags where lead_id = main.id and tag_id in (select t::uuid from jsonb_array_elements_text(m.moved -> 'tags') t);
    delete from public.lead_courses where lead_id = main.id
      and course_id in (select c::uuid from jsonb_array_elements_text(m.moved -> 'courses') c)
      and (select count(*) from public.lead_courses where lead_id = main.id) > 1;
    -- the main lead's fields go back, unless someone changed them after the merge
    foreach f in array private.merge_fields() || array['extra_phones', 'notes'] loop
        if to_jsonb(main) -> f is not distinct from m.main_after -> f and m.main_before -> f is distinct from m.main_after -> f then
            if f = 'stage_id' and (select kind from public.pipeline_stages where id = main.stage_id) <> 'open' then
                continue;
            end if;
            restore_sets := restore_sets || format(', %I = r.%I', f, f);
        end if;
    end loop;
    perform set_config('app.lead_system_write', 'on', true);
    perform set_config('app.pipeline_action', 'on', true);
    execute format('update public.leads t set course_ids = array(select course_id from public.lead_courses where lead_id = $2 order by added_at)%s
                    from jsonb_populate_record(null::public.leads, $1) r where t.id = $2', restore_sets)
        using m.main_before, main.id;
    update public.leads set merged_into = null, merged_at = null where id = any (m.other_ids);
    perform set_config('app.pipeline_action', 'off', true);
    perform set_config('app.lead_system_write', 'off', true);
    perform private.refresh_last_contacted(main.id);
    perform private.refresh_last_contacted(u), private.refresh_next_call(u) from unnest(m.other_ids) u;
    perform private.refresh_next_call(main.id);
    update public.lead_merges set undone_at = now(), undone_by = auth.uid() where id = m.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, main.id, auth.uid(), 'unmerged', jsonb_build_object('merge_id', m.id, 'others', to_jsonb(m.other_ids)));
end
$$;

-- "➕ Add number" (§2.11.4 with additions): editable lead, not already on it, at most 10 extras;
-- returns the name of another lead that has the number, for the toast.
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
        raise exception 'Not a valid mobile number.' using errcode = '22023';
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = inst for update;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'This lead no longer exists.' using errcode = 'P0002';
    end if;
    if not public.can_edit_lead(inst, l.assigned_to) then
        raise exception 'You can''t change this lead.' using errcode = '42501';
    end if;
    if ph = l.phone or ph = l.alt_phone or ph = any (l.extra_phones) then
        raise exception 'This number is already on this lead.' using errcode = '55000';
    end if;
    if cardinality(l.extra_phones) >= 10 then
        raise exception 'At most 10 more numbers.' using errcode = '54000';
    end if;
    update public.leads set extra_phones = extra_phones || ph where id = p_lead_id;
end
$$;

revoke execute on function public.lead_duplicate_groups(integer), public.lead_duplicates_ignore(uuid[]), public.lead_duplicates_of(uuid),
    public.merge_preview(uuid, uuid[]), public.merge_leads(uuid, uuid[], jsonb), public.unmerge_lead(uuid) from public, anon;
grant execute on function public.lead_duplicate_groups(integer), public.lead_duplicates_ignore(uuid[]), public.lead_duplicates_of(uuid),
    public.merge_preview(uuid, uuid[]), public.merge_leads(uuid, uuid[], jsonb), public.unmerge_lead(uuid) to authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
