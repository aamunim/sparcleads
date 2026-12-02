-- 2-L: deleted leads with restore (§2.21 review additions) and the change log (§2.22): the feed by
-- period, person, kind chip and search, paged by (created_at, id), with the chip counts.
-- Decisions D118–D120.

-- ---------------------------------------------------------------------------
-- Setting: may Team Leads see the change log? (§2.22 "when Settings → Team activity allows it")
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('change_log',
     '{"type": "object", "additionalProperties": false, "properties": {"team_leads": {"type": "boolean"}}}',
     '{"team_leads": true}',
     'Team Leads can open the change log (§2.22).', 'settings.manage');

create index lead_activity_feed_idx on public.lead_activity (institution_id, created_at desc, id desc);

-- ---------------------------------------------------------------------------
-- 🗑 Deleted leads (§2.21 additions): leads.delete; banked and merged leads are not listed
-- ---------------------------------------------------------------------------

create or replace function public.deleted_leads(p_q text default null, p_offset integer default 0)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    q text := nullif(btrim(coalesce(p_q, '')), '');
    qphone text := nullif(regexp_replace(coalesce(p_q, ''), '\D', '', 'g'), '');
begin
    if inst is null or not public.is_active_member() or not public.has_permission('leads.delete') then
        raise exception 'You do not have permission to delete or restore leads.' using errcode = '42501';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object(
            'id', l.id, 'name', l.name, 'phone', l.phone, 'deleted_at', l.deleted_at,
            'deleted_by', (select nullif(btrim(full_name), '') from public.profiles where id = l.deleted_by))
            order by l.deleted_at desc, l.id)
        from (select * from public.leads l
              where l.institution_id = inst and l.deleted_at is not null and l.banked_at is null and l.merged_into is null
                and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
                and (q is null or l.name ilike '%' || q || '%'
                     or (qphone is not null and length(qphone) >= 4 and l.phone like '%' || right(qphone, 10) || '%'))
              order by l.deleted_at desc, l.id
              offset greatest(coalesce(p_offset, 0), 0) limit 30) l), '[]');
end
$$;

-- Restore up to 200. A lead whose owner is no longer active comes back Unassigned (D118).
create or replace function public.restore_leads(p_ids uuid[])
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    restored integer;
    unassigned integer;
begin
    if inst is null or not public.can_write() or not public.has_permission('leads.delete') then
        raise exception 'You do not have permission to delete or restore leads.' using errcode = '42501';
    end if;
    if cardinality(coalesce(p_ids, '{}')) > 200 then
        raise exception 'At most 200 at a time.' using errcode = '54000';
    end if;
    perform set_config('app.lead_reassign_bypass', 'on', true);
    update public.leads l set assigned_to = null, assignment_method = null
    where l.institution_id = inst and l.id = any (p_ids) and l.deleted_at is not null and l.banked_at is null
      and l.merged_into is null and l.assigned_to is not null
      and not exists (select 1 from public.memberships m where m.institution_id = inst and m.user_id = l.assigned_to and m.status = 'active');
    get diagnostics unassigned = row_count;
    perform set_config('app.lead_reassign_bypass', 'off', true);
    update public.leads set deleted_at = null, deleted_by = null
    where institution_id = inst and id = any (p_ids) and deleted_at is not null and banked_at is null and merged_into is null;
    get diagnostics restored = row_count;
    return jsonb_build_object('restored', restored, 'unassigned', unassigned);
end
$$;

-- ---------------------------------------------------------------------------
-- Change log (§2.22)
-- ---------------------------------------------------------------------------

-- The chip of a timeline action.
create or replace function private.change_kind(p_action text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case
        when p_action in ('stage', 'stage_changed', 'lost', 'reopened') then 'stage'
        when p_action in ('tag_added', 'tag_removed') then 'tag'
        when p_action in ('call_logged', 'double_call', 'call_lock_override') then 'call'
        when p_action in ('note_added', 'note_edited') then 'note'
        when p_action like 'follow_up_%' then 'next_call'
        when p_action in ('assigned', 'shared_whatsapp') or p_action like 'handover_%' then 'assign'
        when p_action in ('rating', 'rating_changed') then 'rating'
        when p_action in ('fields', 'details_changed', 'fields_changed', 'course_added', 'course_removed') then 'details'
        when p_action like 'visit_%' then 'visit'
        when p_action in ('call_deleted', 'call_note_deleted', 'note_deleted', 'entry_restored') then 'removed_entry'
        when p_action in ('created', 're_enquiry', 'deleted', 'restored', 'bank_returned', 'bank_pulled', 'web_form') then 'added'
        when p_action in ('merged', 'merged_away', 'unmerged') then 'merged'
        else 'other'
    end
$$;

-- Who may open it: view_all or settings.manage, or Team Leads (leads.view_team) when allowed.
create or replace function private.change_log_can(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.is_active_member() and (public.has_permission('leads.view_all') or public.has_permission('settings.manage')
        or (public.has_permission('leads.view_team')
            and coalesce((private.setting(p_institution_id, 'change_log') ->> 'team_leads')::boolean, true)))
$$;

-- The lines of a period (dates in the institution's time zone), newest first, 50 a page.
create or replace function public.activity_feed(p_from date, p_to date, p_user uuid default null, p_kinds text[] default null,
    p_q text default null, p_before_at timestamptz default null, p_before_id bigint default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    q text := nullif(btrim(coalesce(p_q, '')), '');
begin
    if inst is null or not private.change_log_can(inst) then
        raise exception 'Only admins and Team Leads can see the change log. (Settings → Team activity)' using errcode = '42501';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object(
            'id', a.id, 'at', a.created_at, 'user_id', a.user_id,
            'user', (select nullif(btrim(full_name), '') from public.profiles where id = a.user_id),
            'action', a.action, 'kind', private.change_kind(a.action), 'details', a.details,
            'lead_id', a.lead_id, 'lead', a.lead_name,
            'can_restore', a.action in ('call_deleted', 'call_note_deleted', 'note_deleted')
                           and public.has_permission('leads.edit_all') and not (a.details ? 'restored_at'))
            order by a.created_at desc, a.id desc)
        from (select a.*, l.name as lead_name
              from public.lead_activity a
              join public.leads l on l.id = a.lead_id
              where a.institution_id = inst
                and a.created_at >= (p_from::timestamp at time zone tz)
                and a.created_at < ((p_to + 1)::timestamp at time zone tz)
                and (p_user is null or a.user_id = p_user)
                and (p_kinds is null or private.change_kind(a.action) = any (p_kinds))
                and (q is null or l.name ilike '%' || q || '%' or a.details::text ilike '%' || q || '%')
                and (p_before_at is null or (a.created_at, a.id) < (p_before_at, coalesce(p_before_id, 9223372036854775807)))
                and l.merged_into is null and l.banked_at is null
                and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
              order by a.created_at desc, a.id desc
              limit 50) a), '[]');
end
$$;

-- The chip numbers for the same period, person and search.
create or replace function public.activity_counts(p_from date, p_to date, p_user uuid default null, p_q text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    q text := nullif(btrim(coalesce(p_q, '')), '');
begin
    if inst is null or not private.change_log_can(inst) then
        raise exception 'Only admins and Team Leads can see the change log. (Settings → Team activity)' using errcode = '42501';
    end if;
    return coalesce((select jsonb_object_agg(k, n) from (
        select private.change_kind(a.action) as k, count(*) as n
        from public.lead_activity a
        join public.leads l on l.id = a.lead_id
        where a.institution_id = inst
          and a.created_at >= (p_from::timestamp at time zone tz)
          and a.created_at < ((p_to + 1)::timestamp at time zone tz)
          and (p_user is null or a.user_id = p_user)
          and (q is null or l.name ilike '%' || q || '%' or a.details::text ilike '%' || q || '%')
          and l.merged_into is null and l.banked_at is null
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
        group by 1) c), '{}');
end
$$;

-- The people for "Whose changes?": active members.
create or replace function public.change_log_people()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not private.change_log_can(inst) then
        raise exception 'Only admins and Team Leads can see the change log. (Settings → Team activity)' using errcode = '42501';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object('user_id', m.user_id,
            'name', coalesce(nullif(btrim(p.full_name), ''), 'Member')) order by p.full_name)
        from public.memberships m left join public.profiles p on p.id = m.user_id
        where m.institution_id = inst and m.status = 'active'), '[]');
end
$$;

revoke execute on function private.change_kind(text), private.change_log_can(uuid) from public, anon, authenticated;
revoke execute on function public.deleted_leads(text, integer), public.restore_leads(uuid[]),
    public.activity_feed(date, date, uuid, text[], text, timestamptz, bigint), public.activity_counts(date, date, uuid, text),
    public.change_log_people() from public, anon;
grant execute on function public.deleted_leads(text, integer), public.restore_leads(uuid[]),
    public.activity_feed(date, date, uuid, text[], text, timestamptz, bigint), public.activity_counts(date, date, uuid, text),
    public.change_log_people() to authenticated;
