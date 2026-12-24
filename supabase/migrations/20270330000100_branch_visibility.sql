-- A member who works in some branches sees the leads of those branches and the leads with no branch (D385, continues D95, D289).
-- Until now only the classes of a lead decided. Everything that asks "may this person see this lead?" is told the lead's branch,
-- so the functions below change in that one call only.

-- The branches a scope allows, or null for no limit.
create function private.scope_branches(p_scope jsonb)
returns uuid[]
language sql
immutable
set search_path = ''
as $$
    select case when jsonb_typeof(p_scope -> 'branch_ids') = 'array'
                then array(select x::uuid from jsonb_array_elements_text(p_scope -> 'branch_ids') x) end
$$;

-- May this member see leads of this branch? The owner always.
create function private.user_sees_branch(p_institution_id uuid, p_user uuid, p_branch_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select p_branch_id is null or not exists (
        select 1 from public.memberships m
        where m.institution_id = p_institution_id and m.user_id = p_user and m.role_key <> 'owner'
          and not p_branch_id = any (coalesce(private.scope_branches(m.scope), array[p_branch_id])))
$$;

create function public.lead_visible(
    p_institution_id uuid, p_assigned_to uuid, p_created_by uuid, p_course_ids uuid[], p_deleted_at timestamptz,
    p_merged_into uuid, p_banked_at timestamptz, p_branch_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    -- coalesce: an unassigned lead makes some tests null, and null must mean "no"
    select coalesce((p_deleted_at is null or public.has_permission('leads.delete'))
       and p_merged_into is null
       and (p_banked_at is null or public.has_permission('settings.manage'))
       and (public.has_permission('leads.view_all')
            or (p_assigned_to = auth.uid())
            or (public.has_permission('leads.view_team') and private.in_my_team(p_institution_id, p_assigned_to))
            or private.leads_shared(p_institution_id)
            or p_created_by = auth.uid()
            or (p_assigned_to is null and coalesce((private.assignment_policy(p_institution_id) ->> 'see_unassigned')::boolean, false)))
       and (private.my_course_scope(p_institution_id) is null
            or p_course_ids && private.my_course_scope(p_institution_id)
            or (cardinality(p_course_ids) = 0 and (public.has_permission('settings.manage') or p_created_by = auth.uid())))
       -- somebody who works in some branches: those, and leads with no branch (D385)
       and (p_branch_id is null or private.user_sees_branch(p_institution_id, auth.uid(), p_branch_id)), false)
$$;

revoke execute on function public.lead_visible(uuid, uuid, uuid, uuid[], timestamptz, uuid, timestamptz, uuid) from public, anon;
grant execute on function public.lead_visible(uuid, uuid, uuid, uuid[], timestamptz, uuid, timestamptz, uuid) to authenticated, service_role;


alter policy external_applications_select on public.external_applications using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)));
alter policy fee_discounts_select on public.fee_discounts using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)));
alter policy fee_payments_select on public.fee_payments using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)));
alter policy lead_external_ids_select on public.lead_external_ids using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)));
alter policy lead_guardians_select on public.lead_guardians using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)));
alter policy lead_negotiations_select on public.lead_negotiations using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)));
alter policy lead_workflow_steps_select on public.lead_workflow_steps using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)));
alter policy leads_select on public.leads using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and public.lead_visible(institution_id, assigned_to, created_by, course_ids, deleted_at, merged_into, banked_at, branch_id));
alter policy lottery_entries_select on public.lottery_entries using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)));
alter policy negotiation_events_select on public.negotiation_events using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)));
alter policy payment_links_select on public.payment_links using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)));
alter policy test_marks_select on public.test_marks using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)));
alter policy waitlist_entries_select on public.waitlist_entries using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)));

create or replace function private.ai_chance_lead(p_lead_id uuid)
returns public.leads
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    l public.leads;
begin
    if not public.ai_chance_can_view() then
        raise exception 'You cannot see the AI chance.' using errcode = '42501';
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = public.current_institution_id();
    if not found or not public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at,
                                            l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return l;
end
$$;

create or replace function private.builder_rows(p_institution_id uuid, p_source text, t0 timestamptz, t1 timestamptz, f jsonb,
    p_shift interval)
returns table (ts timestamptz, stage_id uuid, course_id uuid, source_id uuid, campaign_id uuid, branch_id uuid, person uuid,
    extra text, val numeric, ok boolean, days numeric, custom jsonb)
language sql
stable
security definer
set search_path = ''
as $$
    with v as (
        select l.* from public.leads l
        where l.institution_id = p_institution_id and l.deleted_at is null and l.merged_into is null
          and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
          and private.lead_matches(l, f - 'stage_ids' - 'user_ids' - 'event_ids')
          and (not (f ? 'stage_ids') or l.stage_id::text in (select jsonb_array_elements_text(f -> 'stage_ids')))
          -- met at one of these events, the first time or later, as the event's own list counts (D366)
          and (not (f ? 'event_ids') or exists (select 1 from public.lead_events e where e.institution_id = p_institution_id
              and e.lead_id = l.id and e.event_id::text in (select jsonb_array_elements_text(f -> 'event_ids'))))
    ), r as (
        select l.created_at as ts, l.stage_id, coalesce(l.pipeline_course_id, l.course_ids[1]) as course_id, l.source_id, l.campaign_id,
            l.branch_id, l.assigned_to as person, null::text as extra, 1::numeric as val,
            (l.admitted_at is not null and l.cancelled_at is null) as ok,
            case when l.admitted_at is not null and l.cancelled_at is null
                then round((extract(epoch from l.admitted_at - l.created_at) / 86400)::numeric, 1) end as days,
            jsonb_build_object('lead', l.custom, 'student', l.student_custom) as custom
        from v l where p_source = 'leads' and l.created_at >= t0 and l.created_at < t1
        union all
        select l.admitted_at, l.stage_id, coalesce(l.admitted_course_id, l.pipeline_course_id), l.source_id, l.campaign_id, l.branch_id,
            coalesce(l.admitted_by, l.assigned_to), null, 1, true,
            round((extract(epoch from l.admitted_at - l.created_at) / 86400)::numeric, 1),
            jsonb_build_object('lead', l.custom, 'student', l.student_custom)
        from v l where p_source = 'admissions' and l.admitted_at >= t0 and l.admitted_at < t1 and l.cancelled_at is null
        union all
        select p.paid_at, l.stage_id, coalesce(p.course_id, l.admitted_course_id), l.source_id, l.campaign_id, l.branch_id,
            p.received_by, p.method, case when p.kind = 'refund' then -p.amount else p.amount end, p.kind = 'payment', null,
            jsonb_build_object('lead', l.custom, 'student', l.student_custom, 'payment', p.custom)
        from public.fee_payments p join v l on l.id = p.lead_id
        where p_source = 'payments' and p.institution_id = p_institution_id and p.voided_at is null
          and p.paid_at >= t0 and p.paid_at < t1
        union all
        select c.called_at, l.stage_id, coalesce(l.pipeline_course_id, l.course_ids[1]), l.source_id, l.campaign_id, l.branch_id,
            c.user_id, c.outcome, round(coalesce(c.duration_sec, 0) / 60.0, 2), c.outcome = 'connected', null,
            jsonb_build_object('lead', l.custom)
        from public.call_logs c join v l on l.id = c.lead_id
        where p_source = 'calls' and c.institution_id = p_institution_id and c.deleted_at is null and c.outcome <> 'message'
          and c.called_at >= t0 and c.called_at < t1
        union all
        select u.due_at, l.stage_id, coalesce(l.pipeline_course_id, l.course_ids[1]), l.source_id, l.campaign_id, l.branch_id,
            coalesce(u.completed_by, l.assigned_to), u.status, 1, u.status = 'done',
            case when u.completed_at is not null then round((extract(epoch from u.completed_at - u.due_at) / 86400)::numeric, 1) end,
            jsonb_build_object('lead', l.custom)
        from public.follow_ups u join v l on l.id = u.lead_id
        where p_source = 'followups' and u.institution_id = p_institution_id and u.due_at >= t0 and u.due_at < t1
    )
    select r.ts + p_shift, r.stage_id, r.course_id, r.source_id, r.campaign_id, r.branch_id, r.person, r.extra, r.val, r.ok, r.days, r.custom
    from r
    where not (f ? 'user_ids') or r.person::text in (select jsonb_array_elements_text(f -> 'user_ids'))
$$;

create or replace function private.bulk_editable(p_ids uuid[])
returns setof public.leads
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if cardinality(coalesce(p_ids, '{}')) > 2000 then
        raise exception 'At most 2,000 leads at a time.' using errcode = '54000';
    end if;
    return query
        select l.* from public.leads l
        where l.institution_id = inst and l.id = any (p_ids) and l.deleted_at is null and l.merged_into is null
          and l.banked_at is null
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
          and public.can_edit_lead(inst, l.assigned_to);
end
$$;

create or replace function private.call_lead(p_lead uuid)
returns public.leads
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    if not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    select * into l from public.leads where id = p_lead and institution_id = inst;
    if l.id is null or l.deleted_at is not null or l.merged_into is not null
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return l;
end
$$;

create or replace function private.export_ids(p_filters jsonb)
returns setof uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    f jsonb := coalesce(p_filters, '{}');
    v_view jsonb;
    v_ids uuid[];
begin
    if not public.has_permission('leads.export') then
        raise exception 'Your role cannot export leads.' using errcode = '42501';
    end if;
    if (f ->> 'from' is not null and f ->> 'from' !~ '^\d{4}-\d{2}-\d{2}$') or (f ->> 'to' is not null and f ->> 'to' !~ '^\d{4}-\d{2}-\d{2}$') then
        raise exception 'Dates must look like 2026-01-31.' using errcode = '22023';
    end if;
    -- the leads a saved view shows in the Leads list (D336). This runs with the server's rights, so the view must be one the
    -- person may use, an AI level counts only for people who may see it, and whose leads they are is checked below as always
    if f ->> 'view_id' is not null then
        v_view := private.view_filters((f ->> 'view_id')::uuid);
        if v_view is null then
            raise exception 'The list view is gone, or no longer shared with you. Choose another.' using errcode = 'P0002';
        end if;
    -- or what the Leads page of the website shows right now (D347), with the same three rules
    elsif jsonb_typeof(f -> 'list') = 'object' then
        v_view := (f -> 'list') - 'ids' - 'ids_only' - 'limit' - 'offset' - 'group' - 'recent' - 'sort';
    end if;
    if v_view is not null then
        if not public.ai_chance_can_view() then
            v_view := v_view - 'ai_levels';
        end if;
        v_ids := array(select (x #>> '{}')::uuid from jsonb_array_elements(
            public.leads_list(v_view || '{"ids_only": true, "limit": 20001}') -> 'ids') x);
    end if;
    return query
    select l.id from public.leads l
    where l.institution_id = inst and l.deleted_at is null and l.merged_into is null
      and (v_ids is null or l.id = any (v_ids))
      and (f ->> 'stage_id' is null or l.stage_id = (f ->> 'stage_id')::uuid)
      and (f ->> 'source_id' is null or l.source_id = (f ->> 'source_id')::uuid)
      and (f ->> 'assigned_to' is null or l.assigned_to = (f ->> 'assigned_to')::uuid)
      and (f ->> 'from' is null or l.created_at >= ((f ->> 'from')::date::timestamp at time zone tz))
      and (f ->> 'to' is null or l.created_at < (((f ->> 'to')::date + 1)::timestamp at time zone tz))
      and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
    order by l.created_at desc, l.id;
end
$$;

create or replace function private.fee_lead(p_lead_id uuid)
returns public.leads
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    if not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = inst for update;
    if l.id is null or l.deleted_at is not null or l.merged_into is not null
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return l;
end
$$;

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
      and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id);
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

create or replace function private.my_file(p_id uuid)
returns public.lead_files
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    f public.lead_files;
begin
    select x.* into f from public.lead_files x join public.leads l on l.id = x.lead_id
    where x.id = p_id and x.institution_id = inst and x.deleted_at is null and public.is_active_member()
      and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
      and (x.uploaded_by = auth.uid() or private.files_view_all(inst));
    if f.id is null then
        raise exception 'File not found, or you may not open it.' using errcode = 'P0002';
    end if;
    return f;
end
$$;

create or replace function private.not_now_base(p_institution_id uuid, p_from date, p_to date)
returns table (id uuid, name text, reason_id uuid, sub_reason_id uuid, competitor_id uuid, competitor_text text,
               source_id uuid, assigned_to uuid, course_id uuid, lost_at timestamptz, days_open integer)
language sql
stable
security definer
set search_path = ''
as $$
    select l.id, l.name, l.lost_reason_id, l.lost_sub_reason_id, l.lost_competitor_id, l.lost_competitor_text,
           l.source_id, l.assigned_to, l.course_ids[1], l.lost_at,
           greatest(0, (l.lost_at::date - l.created_at::date))::integer
    from public.leads l
    join public.institutions i on i.id = l.institution_id
    where l.institution_id = p_institution_id and l.lost_reason_id is not null and l.deleted_at is null and l.merged_into is null
      and l.lost_at >= (p_from::timestamp at time zone i.time_zone) and l.lost_at < ((p_to + 1)::timestamp at time zone i.time_zone)
      and public.lead_visible(p_institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
$$;

create or replace function private.pipeline_lead(p_lead uuid)
returns public.leads
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    if not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    select * into l from public.leads where id = p_lead and institution_id = inst for update;
    if l.id is null or l.deleted_at is not null or l.merged_into is not null
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    if not public.can_edit_lead(inst, l.assigned_to) then
        raise exception 'You can''t change this lead.' using errcode = '42501';
    end if;
    return l;
end
$$;

create or replace function private.referral_lead_hint(p_institution_id uuid, p_phone text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('exists', true,
        'id', case when public.lead_visible(p_institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into,
                                            l.banked_at, l.branch_id) then l.id end,
        'name', case when public.lead_visible(p_institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into,
                                              l.banked_at, l.branch_id) then l.name end,
        'assignee', (select p.full_name from public.profiles p where p.id = l.assigned_to),
        'referrer', (select r.name from public.referrers r where r.id = l.referred_by_referrer_id))
    from public.leads l
    where l.institution_id = p_institution_id and l.deleted_at is null and l.merged_into is null
      and (l.phone = p_phone or l.alt_phone = p_phone or p_phone = any (l.extra_phones))
    order by l.created_at limit 1
$$;

create or replace function private.sms_ai_group_rows(p_institution_id uuid, p_skip integer)
returns table (key text, lead_id uuid, skipped boolean, course_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
    with t as (select z as tz, (now() at time zone z)::date as today from private.inst_tz(p_institution_id) z),
    b as materialized (
        select l.id, l.admitted_at, l.cancelled_at, l.lost_at, l.created_at, l.last_contacted_at, l.rating,
            (l.next_follow_up_at at time zone t.tz)::date as next_day, t.today, t.tz,
            coalesce(l.admitted_course_id, l.pipeline_course_id, l.course_ids[1]) as course_id,
            coalesce(st.kind, 'open') as kind, coalesce(st.kind, 'open') = 'open' and l.closed_at is null as active,
            l.admitted_at is not null and l.cancelled_at is null as admitted,
            p_skip > 0 and exists (select 1 from public.sms_messages m where m.lead_id = l.id and m.status in ('queued', 'sending', 'sent')
                and m.created_at > now() - make_interval(days => p_skip)) as skipped
        from public.leads l cross join t
        left join public.pipeline_stages st on st.id = l.stage_id
        where l.institution_id = p_institution_id and l.deleted_at is null and l.merged_into is null
          and coalesce(public.bd_mobile(l.phone), public.bd_mobile(l.alt_phone)) is not null
          and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
    )
    select g.key, b.id, b.skipped, b.course_id
    from b cross join lateral (values
        ('call_today', b.active and b.next_day = b.today),
        ('call_late', b.active and b.next_day < b.today),
        ('new_not_called', b.active and b.created_at > now() - interval '3 days' and b.last_contacted_at is null),
        ('quiet_14', b.active and coalesce(b.last_contacted_at, b.created_at) < now() - interval '14 days'),
        ('visit_soon', b.active and exists (select 1 from public.lead_visits v where v.lead_id = b.id and v.status = 'planned'
            and v.planned_at > now() and (v.planned_at at time zone b.tz)::date <= b.today + 1)),
        ('hot', b.active and (b.rating = 'hot' or (public.ai_chance_can_view() and exists (select 1 from public.lead_chances c
            where c.lead_id = b.id and c.level = 'hot')))),
        ('papers_missing', b.admitted and private.papers_missing(b.id) > 0),
        ('new_students', b.admitted and b.admitted_at > now() - interval '7 days'),
        ('not_now_1_6m', b.kind = 'lost' and b.lost_at < now() - interval '1 month' and b.lost_at > now() - interval '6 months')
    ) as g(key, yes)
    where g.yes
$$;

create or replace function private.sms_lead_rows(p_institution_id uuid, p jsonb)
returns table (
    lead_id uuid, name text, phone text, alt_used boolean, raw_phone text, alt_phone text, visible boolean,
    in_group boolean, got_before boolean, created_at timestamptz, stopped text,
    course text, stage text, student_ref text, fee_due numeric, owner text, owner_phone text)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    grp text := coalesce(p ->> 'group', 'active');
    ids uuid[];
    lim integer := coalesce((private.sms_cfg(p_institution_id) ->> 'max_per_send')::int, 5000);
    q text := nullif(btrim(p ->> 'q'), '');
    stages uuid[];
    courses uuid[];
    mine boolean := coalesce((p ->> 'mine')::boolean, false);
    excl uuid[];
    flt jsonb := case when jsonb_typeof(p -> 'filter') = 'object' and p -> 'filter' <> '{}' then p -> 'filter' end;
    fids uuid[];
begin
    if grp not in ('active', 'not_now', 'admitted') then
        raise exception 'Choose Active, Not Now or Admitted.' using errcode = '22023';
    end if;
    if jsonb_typeof(p -> 'ids') = 'array' then
        ids := (select array_agg(distinct (e #>> '{}')::uuid) from jsonb_array_elements(p -> 'ids') e);
        if coalesce(cardinality(ids), 0) = 0 then
            return;
        end if;
    end if;
    if jsonb_typeof(p -> 'stage_ids') = 'array' then
        stages := (select array_agg((e #>> '{}')::uuid) from jsonb_array_elements(p -> 'stage_ids') e);
    end if;
    if jsonb_typeof(p -> 'course_ids') = 'array' then
        courses := (select array_agg((e #>> '{}')::uuid) from jsonb_array_elements(p -> 'course_ids') e);
    end if;
    if jsonb_typeof(p -> 'exclude') = 'array' then
        excl := (select array_agg((e #>> '{}')::uuid) from jsonb_array_elements(p -> 'exclude') e);
    end if;
    -- the filters of the Leads list (D312). This runs with the server's rights, so an AI level counts only for people
    -- who may see it; whose leads they are is checked below as always
    if ids is null and flt is not null then
        if not public.ai_chance_can_view() then
            flt := flt - 'ai_levels';
        end if;
        fids := array(select (e #>> '{}')::uuid from jsonb_array_elements(
            public.leads_list(flt || jsonb_build_object('ids_only', true, 'closed', 'all', 'limit', 20001)) -> 'ids') e);
    end if;
    return query
    with base as (
        select l.*, st.kind as stage_kind, st.name as stage_name,
            public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) as vis,
            public.bd_mobile(l.phone) as m1, public.bd_mobile(l.alt_phone) as m2
        from public.leads l
        left join public.pipeline_stages st on st.id = l.stage_id
        where l.institution_id = p_institution_id and l.deleted_at is null and l.merged_into is null
          and (ids is null or l.id = any (ids))
          and (fids is null or l.id = any (fids))
          and (excl is null or not (l.id = any (excl)))
          and (ids is not null or (
                (q is null or l.name ilike '%' || q || '%' or l.phone like '%' || q || '%' or l.alt_phone like '%' || q || '%')
            and (stages is null or l.stage_id = any (stages))
            and (courses is null or l.course_ids && courses or l.admitted_course_id = any (courses))
            and (not mine or l.assigned_to = auth.uid())
            and case grp
                when 'admitted' then l.admitted_at is not null and l.cancelled_at is null
                when 'not_now' then st.kind = 'lost'
                else coalesce(st.kind, 'open') = 'open' and l.closed_at is null end))
        order by l.created_at desc
        limit lim + 1
    )
    select b.id, b.name, coalesce(b.m1, b.m2), b.m1 is null and b.m2 is not null, b.phone, b.alt_phone, b.vis,
        case grp
            when 'admitted' then b.admitted_at is not null and b.cancelled_at is null
            when 'not_now' then b.stage_kind = 'lost'
            else coalesce(b.stage_kind, 'open') = 'open' and b.closed_at is null end,
        exists (select 1 from public.sms_messages s where s.lead_id = b.id and s.status = 'sent'),
        b.created_at,
        case when coalesce(b.m1, b.m2) is null then null else private.sms_gate_peek(p_institution_id, coalesce(b.m1, b.m2)) end,
        c.name, b.stage_name, b.student_ref,
        case when b.admitted_at is not null then b.fee_due end,
        o.full_name, coalesce(o.phone, o.whatsapp_number)
    from base b
    left join public.courses c on c.id = coalesce(b.admitted_course_id, b.pipeline_course_id, b.course_ids[1])
    left join public.profiles o on o.id = b.assigned_to;
end
$$;

create or replace function private.visit_lead(p_lead uuid)
returns public.leads
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    if not public.is_active_member() or not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    select * into l from public.leads where id = p_lead and institution_id = inst for update;
    if l.id is null or l.deleted_at is not null or l.merged_into is not null
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return l;
end
$$;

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
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
        group by 1) c), '{}');
end
$$;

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
                and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
              order by a.created_at desc, a.id desc
              limit 50) a), '[]');
end
$$;

create or replace function public.activity_groups(p_from date, p_to date, p_user uuid default null, p_kinds text[] default null,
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
    fix boolean;
begin
    if inst is null or not private.change_log_can(inst) then
        raise exception 'Only admins and Team Leads can see the change log. (Settings → Team activity)' using errcode = '42501';
    end if;
    fix := public.has_permission('leads.edit_all');
    return coalesce((
        with seen as (
            select a.id, a.created_at, a.user_id, a.action, a.details, a.lead_id, l.name,
                a.action in ('call_deleted', 'call_note_deleted', 'note_deleted', 'merged', 'merged_away', 'unmerged') as alone
            from public.lead_activity a
            join public.leads l on l.id = a.lead_id
            where a.institution_id = inst
              and a.created_at >= (p_from::timestamp at time zone tz)
              and a.created_at < ((p_to + 1)::timestamp at time zone tz)
              and (p_before_at is null or a.created_at <= p_before_at)
              and (p_user is null or a.user_id = p_user)
              and (p_kinds is null or private.change_kind(a.action) = any (p_kinds))
              and (q is null or l.name ilike '%' || q || '%' or a.details::text ilike '%' || q || '%')
              and l.merged_into is null and l.banked_at is null
              and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
        ), marked as (
            select s.*, case when s.alone or min(s.lead_id::text) over w = max(s.lead_id::text) over w then s.id else 0 end as part
            from seen s
            window w as (partition by s.created_at, s.user_id, s.action)
        ), lines as (
            select max(m.id) as id, m.created_at, m.user_id, m.action, m.part, count(distinct m.lead_id) as n,
                (array_agg(m.details order by m.id desc))[1] as details,
                (array_agg(m.lead_id order by m.id desc))[1] as lead_id,
                (array_agg(m.name order by m.id desc))[1] as lead
            from marked m
            group by m.created_at, m.user_id, m.action, m.part
            having p_before_at is null or (m.created_at, max(m.id)) < (p_before_at, coalesce(p_before_id, 9223372036854775807))
            order by m.created_at desc, max(m.id) desc
            limit 50
        )
        select jsonb_agg(jsonb_build_object(
            'id', g.id, 'at', g.created_at, 'user_id', g.user_id,
            'user', (select nullif(btrim(p.full_name), '') from public.profiles p where p.id = g.user_id),
            'action', g.action, 'kind', private.change_kind(g.action),
            'details', case when g.n = 1 then g.details end,
            'lead_id', g.lead_id, 'lead', g.lead, 'n', g.n,
            'leads', case when g.n > 1 then (
                select jsonb_agg(jsonb_build_object('id', x.lead_id, 'name', x.name) order by x.name, x.lead_id)
                from (select distinct m.lead_id, m.name from marked m
                      where m.created_at = g.created_at and m.user_id is not distinct from g.user_id
                        and m.action = g.action and m.part = 0
                      order by m.name, m.lead_id limit 50) x) end,
            'can_restore', g.n = 1 and g.action in ('call_deleted', 'call_note_deleted', 'note_deleted')
                           and fix and not (g.details ? 'restored_at'))
            order by g.created_at desc, g.id desc)
        from lines g), '[]');
end
$$;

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
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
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
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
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

create or replace function public.ai_chance_request_many(p_lead_ids uuid[], p_force boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    used integer;
    queued integer := 0;
    same integer := 0;
    closed integer := 0;
    l public.leads;
    tz text;
begin
    if not public.ai_chance_can_view() then
        raise exception 'You cannot see the AI chance.' using errcode = '42501';
    end if;
    if not private.ai_chance_ready(inst) then
        raise exception 'The AI chance is not set up. An admin can set it up in Settings → AI.' using errcode = '22023';
    end if;
    if coalesce(cardinality(p_lead_ids), 0) = 0 then
        return jsonb_build_object('queued', 0, 'same_today', 0, 'closed', 0);
    end if;
    if cardinality(p_lead_ids) > 50 then
        raise exception 'Pick at most 50 leads at a time.' using errcode = '22023';
    end if;
    select coalesce(sum(r.leads), 0) into used from public.ai_chance_requests r
    where r.user_id = auth.uid() and r.many and r.created_at > now() - interval '1 hour';
    select time_zone into tz from public.institutions where id = inst;
    for l in select * from public.leads where id = any (p_lead_ids) and institution_id = inst loop
        continue when not public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at,
                                              l.merged_into, l.banked_at, l.branch_id);
        if l.closed_at is not null or l.deleted_at is not null then
            closed := closed + 1;
            continue;
        end if;
        if not coalesce(p_force, false) and exists (
            select 1 from public.lead_chances c where c.lead_id = l.id and c.done_at is not null
              and (c.done_at at time zone tz)::date = (now() at time zone tz)::date
              and not private.ai_chance_changed(l.id, c.done_at)) then
            same := same + 1;
            continue;
        end if;
        if used + queued >= 100 then
            raise exception 'You can ask the AI about 100 leads an hour. Try again later.' using errcode = '54000';
        end if;
        perform private.ai_chance_enqueue(inst, l.id, 'check', now(), auth.uid());
        queued := queued + 1;
    end loop;
    if queued > 0 then
        insert into public.ai_chance_requests (institution_id, user_id, leads, many) values (inst, auth.uid(), queued, true);
        perform private.ai_kick(true);
    end if;
    return jsonb_build_object('queued', queued, 'same_today', same, 'closed', closed);
end
$$;

create or replace function public.applicant_feedback_settings()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    def public.setting_definitions;
    cur public.app_settings;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    select * into def from public.setting_definitions where key = 'applicant_feedback';
    select * into cur from public.app_settings where institution_id = inst and key = 'applicant_feedback';
    return jsonb_build_object(
        'value', def.default_value || coalesce(cur.value, '{}'::jsonb),
        'version', coalesce(cur.version, 0),
        'can_edit', public.has_permission('settings.manage'),
        'sms_ready', private.sms_ready(inst) is not null and coalesce((private.sms_cfg(inst) ->> 'enabled')::boolean, false),
        'email_ready', private.email_ready(inst) is not null and coalesce((private.email_cfg(inst) ->> 'enabled')::boolean, false),
        'link_ready', exists (select 1 from private.platform_config where key = 'web_host'),
        'summary', (
            select jsonb_build_object(
                'sent', count(*) filter (where r.status in ('sent', 'answered')),
                'answered', count(*) filter (where r.status = 'answered'),
                'average', round(avg(r.rating), 1),
                'counts', jsonb_build_array(
                    count(*) filter (where r.rating = 1), count(*) filter (where r.rating = 2), count(*) filter (where r.rating = 3),
                    count(*) filter (where r.rating = 4), count(*) filter (where r.rating = 5)))
            from public.applicant_feedback_requests r
            where r.institution_id = inst and r.created_at > now() - interval '30 days'),
        'latest', coalesce((
            select jsonb_agg(x order by x ->> 'at' desc)
            from (
                select jsonb_strip_nulls(jsonb_build_object('lead_id', l.id, 'lead', l.name, 'rating', r.rating,
                    'comment', r.comment, 'contact_ok', r.contact_ok, 'at', r.submitted_at)) as x
                from public.applicant_feedback_requests r
                join public.leads l on l.id = r.lead_id
                where r.institution_id = inst and r.status = 'answered'
                  and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
                order by r.submitted_at desc
                limit 5) t), '[]'::jsonb));
end
$$;

create or replace function public.cancel_follow_up(p_lead_id uuid)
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
    if l.id is null or not public.can_write()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    update public.follow_ups set status = 'cancelled', completed_at = now(), completed_by = auth.uid()
    where lead_id = p_lead_id and status = 'pending';
end
$$;

create or replace function public.compare_drilldown(p_user uuid, p_metric text, p_from date, p_to date, p_offset integer default 0,
    p_filters jsonb default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := private.inst_tz(public.current_institution_id());
    t0 timestamptz;
    t1 timestamptz;
    lim integer := 100;
    res jsonb;
    flt jsonb := private.report_filters(public.current_institution_id(), p_filters);
begin
    if not public.compare_can(p_user) then
        raise exception 'You may not see this person''s work.' using errcode = '42501';
    end if;
    if p_metric = 'fees' and not public.compare_money() then
        raise exception 'You may not see money in reports.' using errcode = '42501';
    end if;
    perform private.check_period(p_from, p_to);
    t0 := p_from::timestamp at time zone tz;
    t1 := (p_to + 1)::timestamp at time zone tz;
    p_offset := greatest(coalesce(p_offset, 0), 0);

    with recs as (
        select c.lead_id, c.called_at as at, concat_ws(' · ', c.channel, c.outcome,
                case when c.duration_sec > 0 then c.duration_sec || 's' end) as detail, null::numeric as amount
        from public.call_logs c
        where p_metric in ('calls', 'connected', 'talk_sec', 'avg_call_sec', 'wa_calls', 'wa_messages', 'calls_per_admission')
          and c.institution_id = inst and c.user_id = p_user and c.deleted_at is null and c.called_at >= t0 and c.called_at < t1
          and case p_metric
                when 'wa_calls' then c.channel = 'whatsapp' and c.outcome <> 'message'
                when 'wa_messages' then c.outcome = 'message'
                when 'connected' then c.channel = 'phone' and c.outcome = 'connected'
                when 'talk_sec' then c.channel = 'phone' and c.outcome = 'connected'
                when 'avg_call_sec' then c.channel = 'phone' and c.outcome = 'connected'
                else c.channel = 'phone' and c.outcome <> 'message' end
        union all
        select x.lead_id, x.created_at, x.action, null
        from public.lead_activity x
        where p_metric in ('stage_moves', 'notes', 'visits_done', 'admitted')
          and x.institution_id = inst and x.user_id = p_user and x.created_at >= t0 and x.created_at < t1
          and case p_metric when 'stage_moves' then x.action = 'stage' when 'notes' then x.action in ('note', 'note_added')
                            when 'visits_done' then x.action = 'visit_done' else x.action = 'admitted' end
        union all
        select l.id, l.created_at, 'lead', null
        from public.leads l
        where p_metric in ('leads_added', 'response_min')
          and l.institution_id = inst and l.deleted_at is null and l.created_at >= t0 and l.created_at < t1
          and case when p_metric = 'leads_added' then l.created_by = p_user else l.assigned_to = p_user end
        union all
        select h.lead_id, h.changed_at, st.name, null
        from public.lead_stage_history h join public.pipeline_stages st on st.id = h.to_stage_id
        where p_metric = 'not_now' and h.institution_id = inst and h.changed_by = p_user and h.changed_at >= t0 and h.changed_at < t1
          and st.kind = 'lost'
        union all
        select f.lead_id, f.completed_at, coalesce(f.note, ''), null
        from public.follow_ups f
        where p_metric = 'followups_done' and f.institution_id = inst and f.completed_by = p_user and f.status = 'done'
          and f.completed_at >= t0 and f.completed_at < t1
        union all
        select f.lead_id, f.paid_at, f.kind || ' · ' || f.receipt_no, case when f.kind = 'refund' then -f.amount else f.amount end
        from public.fee_payments f
        where p_metric = 'fees' and f.institution_id = inst and f.received_by = p_user and f.voided_at is null
          and f.paid_at >= t0 and f.paid_at < t1
    ), seen as (
        select r.*, l.name from recs r join public.leads l on l.id = r.lead_id
        where public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
          and private.lead_matches(l, flt)
    )
    select jsonb_build_object(
        'count', (select count(*) from seen),
        'items', coalesce((select jsonb_agg(jsonb_build_object('lead_id', s.lead_id, 'name', s.name, 'at', s.at, 'detail', s.detail,
                    'amount', s.amount) order by s.at desc)
                from (select * from seen order by at desc offset p_offset limit lim) s), '[]'),
        'more', (select count(*) from seen) > p_offset + lim)
    into res;
    return res;
end
$$;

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
                and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
                and (q is null or l.name ilike '%' || q || '%'
                     or (qphone is not null and length(qphone) >= 4 and l.phone like '%' || right(qphone, 10) || '%'))
              order by l.deleted_at desc, l.id
              offset greatest(coalesce(p_offset, 0), 0) limit 30) l), '[]');
end
$$;

create or replace function public.discount_queue()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_limit numeric := private.discount_limit(inst, auth.uid());
begin
    if not public.can_use_fees() then
        raise exception 'Fee negotiation is turned off for you. Ask an admin.' using errcode = '42501';
    end if;
    return jsonb_build_object('limit', v_limit, 'rows', coalesce((
        select jsonb_agg(jsonb_build_object('id', d.id, 'lead_id', l.id, 'lead', l.name, 'fee_name', d.fee_name,
                'amount', d.amount, 'kind', d.kind, 'value', d.value, 'percent_after', d.percent_after,
                'course', c.name, 'course_bn', c.name_bn, 'full', (private.neg_numbers(d.negotiation_id) ->> 'full')::numeric,
                'reason', d.reason, 'note', d.note, 'by', p.full_name, 'at', d.requested_at, 'mine', d.requested_by = auth.uid(),
                'can_approve', v_limit >= d.percent_after and public.can_write(),
                'can_reject', v_limit > 0 and public.can_write())
            order by d.requested_at)
        from public.fee_discounts d
        join public.leads l on l.id = d.lead_id
        join public.courses c on c.id = d.course_id
        left join public.profiles p on p.id = d.requested_by
        where d.institution_id = inst and d.status = 'pending'
          and not exists (select 1 from public.approval_requests ar where ar.subject_kind = 'discount' and ar.subject_id = d.id and ar.status = 'pending') and l.deleted_at is null and l.merged_into is null
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)), '[]'));
end
$$;

create or replace function public.discounts_to_answer()
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select case when not public.can_use_fees() then 0 else (
        select count(*)::int from public.fee_discounts d join public.leads l on l.id = d.lead_id
        where d.institution_id = public.current_institution_id() and d.status = 'pending'
          and not exists (select 1 from public.approval_requests ar where ar.subject_kind = 'discount' and ar.subject_id = d.id and ar.status = 'pending')
          and d.requested_by is distinct from auth.uid()
          and private.discount_limit(d.institution_id, auth.uid()) >= d.percent_after
          and l.deleted_at is null and l.merged_into is null
          and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id))
    end
$$;

create or replace function public.document_issue(p_doc_type text, p_lead_id uuid, p_ref uuid default null, p_language text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if p_doc_type not in ('receipt', 'refund_receipt', 'offer_letter', 'admission_confirmation', 'admit_card',
                          'waitlist_letter', 'seat_offer_letter') then
        raise exception 'Unknown document type.' using errcode = '22023';
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = inst and deleted_at is null and merged_into is null;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return private.document_make(l.id, p_doc_type, p_ref, p_language);
end
$$;

create or replace function public.due_follow_ups(p_scope text default 'mine', p_offset integer default 0, p_limit integer default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    end_of_today timestamptz := ((now() at time zone tz)::date + 1)::timestamp at time zone tz;
    assignment_on boolean := coalesce((private.setting(inst, 'assignment') ->> 'enabled')::boolean, true);
begin
    if not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    return (
        with due as (
            select f.*, l.name, l.phone, l.rating, l.stage_id, l.assigned_to
            from public.follow_ups f join public.leads l on l.id = f.lead_id
            where f.institution_id = inst and f.status = 'pending' and f.due_at < end_of_today
              and l.deleted_at is null and l.merged_into is null
              and (l.closed_at is null or f.purpose = 'revive')
              and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
              and (p_scope = 'all' or (assignment_on and (l.assigned_to = auth.uid() or (l.assigned_to is null and f.created_by = auth.uid())))
                   or (not assignment_on and f.created_by = auth.uid()))
        )
        select jsonb_build_object(
            'today', (select count(*) from due where due_at >= now()),
            'late', (select count(*) from due where due_at < now()),
            'rows', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'lead_id', d.lead_id, 'name', d.name, 'phone', d.phone,
                        'rating', d.rating, 'stage_id', d.stage_id, 'due_at', d.due_at, 'note', d.note, 'purpose', d.purpose,
                        'late', d.due_at < now()) order by d.n)
                     from (select due.*, row_number() over (order by (due.purpose = 'missed_call') desc nulls last,
                                                                     (due.purpose = 'revive') desc nulls last, due.due_at) as n
                           from due
                           order by n offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 50)) d), '[]')));
end
$$;

create or replace function public.email_send(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    cfg jsonb := private.email_cfg(public.current_institution_id());
    prov uuid := private.email_ready(public.current_institution_id());
    l public.leads;
    t public.message_templates;
    v_to text;
    v_cc text;
    v_subject text := btrim(coalesce(p ->> 'subject', ''));
    v_body text := btrim(coalesce(p ->> 'body', ''));
    v_cat text;
    pt uuid;
    gate jsonb;
    wait timestamptz;
    today_start timestamptz;
    mid bigint;
    files jsonb;
begin
    if not public.email_can_send() then
        raise exception 'Email is off for this institution. An admin sets it in Settings → Email.' using errcode = '42501';
    end if;
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    select * into l from public.leads where id = nullif(p ->> 'lead_id', '')::uuid and institution_id = inst;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
       or not public.can_edit_lead(inst, l.assigned_to) then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    if nullif(p ->> 'template_id', '') is not null then
        select * into t from public.message_templates
        where id = (p ->> 'template_id')::uuid and institution_id = inst and is_active and 'email' = any (channels)
          and (is_shared or owner_id = auth.uid());
        if t.id is null then
            raise exception 'Choose an email template.' using errcode = '22023';
        end if;
    elsif not coalesce((cfg ->> 'free_text')::boolean, true) and not public.has_permission('settings.manage') then
        raise exception 'Choose a template; writing without one is off.' using errcode = '22023';
    end if;
    files := private.email_files_pick(inst, p -> 'files');
    v_to := private.email_norm(coalesce(nullif(p ->> 'to', ''), l.email));
    if v_to is null then
        raise exception 'Add a recipient.' using errcode = '22023';
    end if;
    if v_subject = '' then
        raise exception 'The subject is empty.' using errcode = '22023';
    end if;
    if length(v_subject) > 150 or length(v_body) not between 1 and 20000 then
        raise exception 'Keep the subject to 150 letters and the message to 20,000.' using errcode = '22023';
    end if;
    if exists (select 1 from public.email_suppressions s where s.institution_id = inst and s.email = v_to
               and (s.until is null or s.until > now())) then
        raise exception 'Emails to % bounced or were marked as spam, so they are stopped.', v_to using errcode = '22023';
    end if;
    if coalesce((p ->> 'cc_me')::boolean, false) then
        v_cc := private.email_norm((select u.email from auth.users u where u.id = auth.uid()));
    end if;
    v_cat := coalesce(t.category, nullif(p ->> 'category', ''), 'other');
    pt := private.contact_point(inst, 'email', v_to, true);
    gate := private.message_reserve(inst, pt, 'email', private.email_class(v_cat), case when t.id is null then 'api' else 'template' end,
        null, 'email', now());
    if not coalesce((gate ->> 'allow')::boolean, false) then
        raise exception '%', case gate ->> 'reason'
            when 'opted_out' then 'This address asked not to get these emails.'
            when 'no_consent' then 'This address has not agreed to get these emails.'
            when 'freq_cap' then 'This address got too many messages lately. Try again later.'
            else 'Emails to this address are blocked.' end using errcode = '22023';
    end if;
    wait := nullif(gate ->> 'not_before', '')::timestamptz;
    -- over the daily limit, it waits for tomorrow
    today_start := date_trunc('day', now() at time zone private.inst_tz(inst)) at time zone private.inst_tz(inst);
    if (select count(*) from public.email_messages m where m.institution_id = inst and not m.is_test
            and m.status in ('queued', 'sending', 'sent') and m.created_at >= today_start)
       >= coalesce((cfg ->> 'daily_cap')::int, 500) then
        wait := greatest(coalesce(wait, now()), today_start + interval '1 day');
    end if;
    insert into public.email_messages (institution_id, lead_id, template_id, provider_id, category, to_email, cc_email, subject, body,
        ledger_id, not_before, created_by, attachments)
    values (inst, l.id, t.id, prov, v_cat, v_to, v_cc, v_subject, v_body, (gate ->> 'ledger_id')::bigint, wait, auth.uid(), files)
    returning id into mid;
    if t.id is not null then
        update public.message_templates set use_count = use_count + 1, last_used_at = now() where id = t.id;
    end if;
    return jsonb_build_object('id', mid, 'status', 'queued', 'not_before', wait);
end
$$;

create or replace function public.external_apps_list(p_portal text default null, p_result text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return jsonb_build_object('can_import', public.has_permission('portal.manage') and public.can_write(),
        'rows', coalesce((select jsonb_agg(private.external_app_row(a) || jsonb_build_object('lead', l.name, 'phone', l.phone)
                order by a.deadline_on nulls last, a.updated_at desc)
            from public.external_applications a join public.leads l on l.id = a.lead_id
            where a.institution_id = inst and (p_portal is null or a.portal = p_portal) and (p_result is null or a.result = p_result)
              and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
            limit 500), '[]'));
end
$$;

create or replace function public.feedback_report(p_from date, p_to date, p_user uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text;
    people uuid[];
    everyone boolean;
    t0 timestamptz;
    t1 timestamptz;
    p0 timestamptz;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    perform private.check_period(p_from, p_to);
    tz := private.inst_tz(inst);
    people := private.report_people(inst);
    everyone := public.has_permission('settings.manage') or public.has_permission('leads.view_all')
        or public.has_permission('reports.view_all');
    if p_user is not null then
        if not p_user = any (people) then
            raise exception 'You can see only your own report.' using errcode = '42501';
        end if;
        people := array[p_user];
        everyone := false;
    end if;
    t0 := p_from::timestamp at time zone tz;
    t1 := (p_to + 1)::timestamp at time zone tz;
    p0 := t0 - (t1 - t0);
    return (
        with r as (
            -- requests of the scope; a request without a host counts only for those who see everyone
            select f.*, (f.submitted_at at time zone tz)::date as answer_day
            from public.applicant_feedback_requests f
            where f.institution_id = inst
              and (f.host_user_id = any (people) or (f.host_user_id is null and everyone))
              and f.created_at >= p0 - interval '30 days'
        ), sent as (
            select * from r where r.sent_at >= t0 and r.sent_at < t1
        ), ans as (
            select * from r where r.status = 'answered' and r.submitted_at >= t0 and r.submitted_at < t1
        )
        select jsonb_build_object(
            'from', p_from, 'to', p_to,
            'sent', (select count(*) from sent),
            'answered_of_sent', (select count(*) from sent where status = 'answered'),
            'expired', (select count(*) from sent where status = 'sent' and expires_at < now()),
            'answered', (select count(*) from ans),
            'average', (select round(avg(rating), 1) from ans),
            'before', (select round(avg(rating), 1) from r
                       where r.status = 'answered' and r.submitted_at >= p0 and r.submitted_at < t0),
            'low', (select count(*) from ans where rating <= 2),
            'contact_ok', (select count(*) from ans where contact_ok),
            'comments_n', (select count(*) from ans where btrim(coalesce(comment, '')) <> ''),
            'counts', (select jsonb_build_array(count(*) filter (where rating = 1), count(*) filter (where rating = 2),
                           count(*) filter (where rating = 3), count(*) filter (where rating = 4),
                           count(*) filter (where rating = 5)) from ans),
            'days', coalesce((select jsonb_agg(jsonb_build_object('day', d.day, 'answered', d.n, 'average', d.avg) order by d.day)
                from (select answer_day as day, count(*) as n, round(avg(rating), 1) as avg from ans group by answer_day) d), '[]'),
            'hosts', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('user_id', h.host_user_id,
                    'name', (select p.full_name from public.profiles p where p.id = h.host_user_id),
                    'sent', h.sent, 'answered', h.n, 'average', h.avg, 'low', h.low)) order by h.n desc, h.avg desc nulls last)
                from (select x.host_user_id,
                             count(*) filter (where x.s) as sent,
                             count(*) filter (where x.a) as n,
                             round(avg(x.rating) filter (where x.a), 1) as avg,
                             count(*) filter (where x.a and x.rating <= 2) as low
                      from (select host_user_id, rating, true as s, false as a from sent
                            union all select host_user_id, rating, false, true from ans) x
                      group by x.host_user_id) h), '[]'),
            'kinds', coalesce((select jsonb_agg(jsonb_build_object('kind', k.kind, 'answered', k.n, 'average', k.avg) order by k.n desc)
                from (select kind, count(*) as n, round(avg(rating), 1) as avg from ans group by kind) k), '[]'),
            'skipped', coalesce((select jsonb_agg(jsonb_build_object('reason', s.reason, 'n', s.n) order by s.n desc)
                from (select coalesce(skip_reason, 'other') as reason, count(*) as n from r
                      where r.status = 'skipped' and r.created_at >= t0 and r.created_at < t1 group by 1) s), '[]'),
            'answers', coalesce((select jsonb_agg(x order by x ->> 'at' desc)
                from (select jsonb_strip_nulls(jsonb_build_object('lead_id', l.id, 'lead', l.name, 'rating', a.rating,
                        'comment', nullif(btrim(coalesce(a.comment, '')), ''), 'contact_ok', a.contact_ok, 'at', a.submitted_at,
                        'kind', a.kind, 'host', (select p.full_name from public.profiles p where p.id = a.host_user_id))) as x
                      from ans a
                      join public.leads l on l.id = a.lead_id
                      where public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
                      order by (a.rating <= 2) desc, a.submitted_at desc
                      limit 200) t), '[]'))
    );
end
$$;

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
            'can_open', public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id))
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

create or replace function public.hand_over_leads(
    p_lead_ids uuid[], p_to uuid, p_note text default null, p_tasks jsonb default '[]', p_urgent boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    me uuid := auth.uid();
    note text := left(nullif(btrim(coalesce(p_note, '')), ''), 500);
    tasks jsonb := '[]';
    t jsonb;
    t_title text;
    t_due timestamptz;
    extras boolean;
    batch uuid := gen_random_uuid();
    l public.leads;
    lid uuid;
    hid uuid;
    done_ids uuid[] := '{}';
    ho_ids uuid[] := '{}';
    skipped jsonb := '[]';
    giver text := private.person_name(auth.uid());
    to_name text := private.person_name(p_to);
    n_tasks integer;
    lines text := '';
    first_lead public.leads;
    texts jsonb;
begin
    if not public.is_active_member() or not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if not coalesce((private.assignment_policy(inst) ->> 'enabled')::boolean, true) then
        raise exception 'Lead assignment is turned off in Settings.' using errcode = '42501';
    end if;
    if p_to is null or not exists (select 1 from public.memberships m where m.institution_id = inst and m.user_id = p_to
                                   and m.status = 'active') then
        raise exception 'You cannot give leads to this person.' using errcode = '42501';
    end if;
    if cardinality(coalesce(p_lead_ids, '{}')) = 0 then
        raise exception 'Choose at least one lead.' using errcode = '22023';
    end if;
    if cardinality(p_lead_ids) > 500 then
        raise exception 'At most 500 leads at a time.' using errcode = '22023';
    end if;
    -- tidy the tasks: trimmed titles, empty ones dropped, order kept, at most 10, due times ahead
    if jsonb_typeof(coalesce(p_tasks, '[]')) <> 'array' then
        raise exception 'Tasks must be a list.' using errcode = '22023';
    end if;
    for t in select value from jsonb_array_elements(coalesce(p_tasks, '[]')) loop
        t_title := left(btrim(coalesce(case when jsonb_typeof(t) = 'string' then t #>> '{}' else t ->> 'title' end, '')), 200);
        continue when t_title = '';
        t_due := case when jsonb_typeof(t) = 'object' then nullif(t ->> 'due_at', '')::timestamptz end;
        if t_due is not null and t_due < now() - interval '1 minute' then
            raise exception 'Pick a time later than now.' using errcode = '22023';
        end if;
        tasks := tasks || jsonb_build_array(jsonb_build_object('title', t_title, 'due_at', t_due));
    end loop;
    n_tasks := jsonb_array_length(tasks);
    if n_tasks > 10 then
        raise exception 'At most 10 tasks.' using errcode = '22023';
    end if;
    extras := n_tasks > 0 or note is not null or coalesce(p_urgent, false);

    perform set_config('app.handover', 'on', true);
    perform set_config('app.lead_reassign_bypass', 'on', true);
    perform set_config('app.handover_note', coalesce(note, ''), true);
    perform set_config('app.handover_quiet', case when extras then 'on' else 'off' end, true);
    foreach lid in array (select array_agg(distinct x) from unnest(p_lead_ids) x) loop
        select * into l from public.leads where id = lid and institution_id = inst for update;
        if l.id is null or l.deleted_at is not null or l.merged_into is not null
           or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
            skipped := skipped || jsonb_build_array(jsonb_build_object('lead_id', lid, 'reason', 'not_found'));
            continue;
        end if;
        if l.assigned_to = p_to then
            skipped := skipped || jsonb_build_array(jsonb_build_object('lead_id', lid, 'name', l.name, 'reason', 'already_theirs'));
            continue;
        end if;
        if not private.user_sees_courses(inst, p_to, l.course_ids) then
            skipped := skipped || jsonb_build_array(jsonb_build_object('lead_id', lid, 'name', l.name, 'reason', 'courses',
                'message', to_name || ' cannot see leads of these courses.'));
            continue;
        end if;
        if not private.user_sees_branch(inst, p_to, l.branch_id) then
            skipped := skipped || jsonb_build_array(jsonb_build_object('lead_id', lid, 'name', l.name, 'reason', 'branch',
                'message', to_name || ' cannot see leads of this branch.'));
            continue;
        end if;
        update public.lead_handovers set status = 'cancelled', cancel_reason = 'handed_on', cancelled_at = now(), cancelled_by = me
        where lead_id = lid and status = 'open';
        update public.leads set assigned_to = p_to, assignment_method = 'manual' where id = lid;
        done_ids := done_ids || lid;
        if first_lead.id is null then
            first_lead := l;
        end if;
        if extras then
            insert into public.lead_handovers (institution_id, batch_id, lead_id, from_user, to_user, note, urgent)
            values (inst, batch, lid, me, p_to, note, coalesce(p_urgent, false))
            returning id into hid;
            insert into public.lead_handover_tasks (institution_id, handover_id, position, title, due_at)
            select inst, hid, o.n, o.v ->> 'title', (o.v ->> 'due_at')::timestamptz
            from jsonb_array_elements(tasks) with ordinality o(v, n);
            insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
            values (inst, lid, me, 'handover_created', jsonb_build_object('handover_id', hid, 'to', p_to, 'tasks', n_tasks,
                'urgent', coalesce(p_urgent, false), 'titles', (select coalesce(jsonb_agg(v ->> 'title'), '[]') from jsonb_array_elements(tasks) v)));
            ho_ids := ho_ids || hid;
        end if;
    end loop;
    perform set_config('app.handover_quiet', 'off', true);
    perform set_config('app.handover_note', '', true);
    perform set_config('app.lead_reassign_bypass', 'off', true);
    perform set_config('app.handover', 'off', true);

    -- one notice to the receiver for the whole call (the plain "gave you a lead" one is sent by the timeline trigger)
    if extras and cardinality(done_ids) > 0 and p_to is distinct from me then
        select coalesce(string_agg(E'\n• ' || (v ->> 'title') || coalesce(' (' || private.handover_when(inst, (v ->> 'due_at')::timestamptz) || ')', ''),
                                   '' order by n), '')
        into lines from jsonb_array_elements(tasks) with ordinality o(v, n) where n <= 3;
        if n_tasks > 3 then
            lines := lines || E'\n+' || (n_tasks - 3);
        end if;
        if cardinality(done_ids) = 1 then
            texts := jsonb_build_object(
                'en', jsonb_build_object('title', case when p_urgent then '🚨 ' else '👥 ' end || giver || ' gave you a lead'
                                                  || case when n_tasks > 0 then ' · ' || n_tasks || case when n_tasks = 1 then ' task' else ' tasks' end else '' end,
                                         'body', first_lead.name || coalesce(' · ' || first_lead.phone, '') || lines || coalesce(E'\n' || note, '')),
                'bn', jsonb_build_object('title', case when p_urgent then '🚨 ' else '👥 ' end || giver || ' আপনাকে একটি লিড দিয়েছেন'
                                                  || case when n_tasks > 0 then ' · ' || n_tasks || 'টি কাজ' else '' end,
                                         'body', first_lead.name || coalesce(' · ' || first_lead.phone, '') || lines || coalesce(E'\n' || note, '')));
            perform private.notify_i18n(inst, p_to, 'assigned', texts,
                jsonb_build_object('lead_id', done_ids[1], 'handover_id', ho_ids[1]), 'ho:' || ho_ids[1], coalesce(p_urgent, false));
        else
            texts := jsonb_build_object(
                'en', jsonb_build_object('title', case when p_urgent then '🚨 ' else '👥 ' end || giver || ' gave you ' || cardinality(done_ids) || ' leads'
                                                  || case when n_tasks > 0 then ' · ' || n_tasks || case when n_tasks = 1 then ' task' else ' tasks' end || ' each' else '' end,
                                         'body', 'Tap to see them.' || coalesce(E'\n' || note, '')),
                'bn', jsonb_build_object('title', case when p_urgent then '🚨 ' else '👥 ' end || giver || ' আপনাকে ' || cardinality(done_ids) || 'টি লিড দিয়েছেন'
                                                  || case when n_tasks > 0 then ' · প্রতিটিতে ' || n_tasks || 'টি কাজ' else '' end,
                                         'body', 'দেখতে চাপুন।' || coalesce(E'\n' || note, '')));
            perform private.notify_i18n(inst, p_to, 'assigned', texts,
                jsonb_build_object('lead_ids', to_jsonb(done_ids), 'handover_ids', to_jsonb(ho_ids)), 'ho-batch:' || batch, coalesce(p_urgent, false));
        end if;
    end if;
    return jsonb_build_object('done', cardinality(done_ids), 'done_ids', to_jsonb(done_ids), 'skipped', skipped,
                              'handover_ids', to_jsonb(ho_ids), 'batch_id', case when extras then batch end);
end
$$;

create or replace function public.lead_approvals(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return coalesce((select jsonb_agg(private.approval_row(r) order by r.requested_at)
        from public.approval_requests r where r.lead_id = l.id and r.status = 'pending'), '[]');
end
$$;

create or replace function public.lead_card_facts(p_lead_ids uuid[])
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    design jsonb;
    wanted text[];
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    design := private.setting(inst, 'lead_card_design');
    select coalesce(array_agg(d.key), '{}') into wanted
    from public.custom_field_defs d
    where d.institution_id = inst and d.entity = 'lead' and d.show_on_card and not d.is_sensitive and d.archived_at is null
      and 'field:' || d.key in (
          select jsonb_array_elements_text(design -> 'facts')
          union all
          select b ->> 'when' from jsonb_array_elements(design -> 'badges') b);
    -- what a formula on the card reads goes along: the app works the formula out
    with recursive reads (key) as (
        select unnest(wanted)
        union
        select x from reads r
        join public.custom_field_defs f on f.institution_id = inst and f.entity = 'lead' and f.key = r.key and f.type = 'formula'
        cross join lateral jsonb_array_elements_text(coalesce(f.config -> 'deps', '[]')) x
    )
    select coalesce(array_agg(r.key), '{}') into wanted
    from reads r join public.custom_field_defs f on f.institution_id = inst and f.entity = 'lead' and f.key = r.key and not f.is_sensitive;
    return coalesce((
        select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
            'lead_id', l.id,
            'assignee', p.full_name,
            'guardian', (select coalesce(g.name, g.phone) from public.lead_guardians g
                         where g.lead_id = l.id and g.institution_id = inst
                         order by g.is_primary desc, g.sort_order, g.created_at limit 1),
            'fee', case when l.fee_paid > 0 and l.fee_due is not null and l.fee_due <= 0 then 'paid' else l.fee_status end,
            'custom', (select jsonb_object_agg(c.key, c.value) from jsonb_each(l.custom) c where c.key = any (wanted)))))
        from public.leads l
        left join public.profiles p on p.id = l.assigned_to
        where l.institution_id = inst and l.id = any (p_lead_ids[1:300])
          and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
    ), '[]'::jsonb);
end
$$;

create or replace function public.lead_documents(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object('can_void', public.has_permission('settings.manage') and public.can_write(),
        'rows', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'doc_type', d.doc_type, 'number', d.number,
                'status', d.status, 'issued_at', d.issued_at, 'payment_id', d.payment_id, 'test_id', d.test_id,
                'issued_by', p.full_name) order by d.issued_at desc)
            from public.issued_documents d left join public.profiles p on p.id = d.issued_by
            where d.institution_id = inst and d.lead_id = l.id), '[]'));
end
$$;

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
              and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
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
      and public.lead_visible(o.institution_id, o.assigned_to, o.created_by, o.course_ids, o.deleted_at, o.merged_into, o.banked_at, o.branch_id)
$$;

create or replace function public.lead_emails(p_lead uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    l public.leads;
begin
    select * into l from public.leads where id = p_lead and institution_id = public.current_institution_id();
    if l.id is null or not public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at,
            l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object(
        'suppressed', exists (select 1 from public.email_suppressions s where s.institution_id = l.institution_id
            and s.email = private.email_norm(l.email) and (s.until is null or s.until > now())),
        'items', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'to', m.to_email, 'subject', m.subject, 'status', m.status, 'delivery', m.delivery,
                'opened_at', m.opened_at, 'clicked_at', m.clicked_at,
                'error', m.error, 'at', coalesce(m.sent_at, m.created_at), 'by', private.person_name(m.created_by)) order by m.id desc), '[]')
            from public.email_messages m where m.lead_id = p_lead));
end
$$;

create or replace function public.lead_fee(p_lead_id uuid)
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
    kind text;
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    cfg := private.fee_cfg(inst);
    kind := private.stage_kind(l.stage_id);
    return jsonb_build_object(
        'enabled', public.fees_on(),
        'can_use', public.can_use_fees(),
        'can_edit', public.can_write() and public.can_edit_lead(inst, l.assigned_to),
        'can_take', public.can_take_payment(),
        'can_void', public.can_void_payment(),
        'can_change_final', private.can_change_final(inst),
        'limit', private.discount_limit(inst, auth.uid()),
        'stage_kind', kind,
        'reasons', coalesce(cfg -> 'reasons', '[]'),
        'reason_required', coalesce((cfg ->> 'reason_required')::boolean, true),
        'valid_days', coalesce((cfg ->> 'valid_days')::int, 7),
        'methods', coalesce(cfg -> 'payments' -> 'methods', '[]'),
        'college_receipt', coalesce(cfg -> 'payments' ->> 'college_receipt', 'optional'),
        'backdate_days', case when private.fee_admin(inst, auth.uid()) then 3650
                              else coalesce((cfg -> 'payments' ->> 'backdate_days')::int, 7) end,
        'paid', private.lead_paid(l.id),
        'due', l.fee_due,
        'courses', coalesce((
            select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'name_bn', c.name_bn,
                    'total', (private.course_fee_list(c.id) ->> 'total')::numeric, 'mine', c.id = any (l.course_ids))
                order by (c.id = any (l.course_ids)) desc, c.sort_order, c.name)
            from public.courses c
            where c.institution_id = inst and c.is_active
              and exists (select 1 from public.course_fees f where f.course_id = c.id and f.is_active)), '[]'),
        'negotiations', coalesce((
            select jsonb_agg(jsonb_build_object('id', n.id, 'course_id', n.course_id, 'course', c.name, 'course_bn', c.name_bn,
                    'status', n.status, 'started_at', n.started_at, 'locked_at', n.locked_at,
                    'numbers', private.neg_numbers(n.id),
                    'paid', private.lead_paid(l.id, n.course_id),
                    'list_changed', n.status = 'locked'
                        and (private.course_fee_list(n.course_id) ->> 'total')::numeric is distinct from n.list_total,
                    'discounts', coalesce((
                        select jsonb_agg(jsonb_build_object('id', d.id, 'fee_name', d.fee_name, 'kind', d.kind, 'value', d.value,
                                'amount', d.amount, 'percent_after', d.percent_after, 'reason', d.reason, 'note', d.note,
                                'status', case when d.status = 'approved' and not private.discount_active(d) and n.status = 'open'
                                               then 'expired' else d.status end,
                                'requested_by', rq.full_name, 'requested_at', d.requested_at,
                                'decided_by', dc.full_name, 'decided_at', d.decided_at, 'decision_note', d.decision_note,
                                'expires_at', d.expires_at,
                                'can_cancel', d.status in ('pending', 'approved') and n.status = 'open'
                                    and (d.requested_by = auth.uid() or private.discount_limit(inst, auth.uid()) >= d.percent_after))
                            order by d.requested_at)
                        from public.fee_discounts d
                        left join public.profiles rq on rq.id = d.requested_by
                        left join public.profiles dc on dc.id = d.decided_by
                        where d.negotiation_id = n.id), '[]'),
                    'events', coalesce((
                        select jsonb_agg(jsonb_build_object('id', e.id, 'kind', e.kind, 'amount', e.amount, 'note', e.note,
                                'by', p.full_name, 'at', e.created_at) order by e.created_at)
                        from public.negotiation_events e left join public.profiles p on p.id = e.created_by
                        where e.negotiation_id = n.id), '[]'))
                order by (n.status = 'locked') desc, n.updated_at desc)
            from public.lead_negotiations n join public.courses c on c.id = n.course_id
            where n.lead_id = l.id), '[]'),
        'payments', coalesce((
            select jsonb_agg(jsonb_build_object('id', p.id, 'kind', p.kind, 'receipt_no', p.receipt_no, 'amount', p.amount,
                    'method', p.method, 'txn_id', p.txn_id, 'college_receipt_no', p.college_receipt_no, 'paid_at', p.paid_at,
                    'note', p.note, 'received_by', rb.full_name, 'course', c.name, 'voided_at', p.voided_at,
                    'voided_by', vb.full_name, 'void_reason', p.void_reason)
                order by p.paid_at desc, p.created_at desc)
            from public.fee_payments p
            left join public.profiles rb on rb.id = p.received_by
            left join public.profiles vb on vb.id = p.voided_by
            left join public.courses c on c.id = p.course_id
            where p.lead_id = l.id), '[]'));
end
$$;

create or replace function public.lead_files_list(p_lead uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    d private.drives;
    everyone boolean;
    admin boolean := public.has_permission('settings.manage');
    courses uuid[];
begin
    select * into l from public.leads where id = p_lead and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    if not private.files_on(inst) then
        return jsonb_build_object('on', false);
    end if;
    select * into d from private.drives where tenant_id = inst;
    everyone := private.files_view_all(inst);
    courses := private.paper_courses(l.id);
    return jsonb_build_object(
        'on', true,
        'drive', d.state,
        'folder', inst || '/' || l.id || '/files',
        'can_add', public.can_write() and l.deleted_at is null,
        'papers', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'name_bn', p.name_bn,
                'rule', private.paper_rule(p),
                'has_file', exists (select 1 from public.lead_files f where f.lead_id = l.id and f.paper_id = p.id and f.deleted_at is null))
                order by p.sort_order, p.name)
            from public.admission_papers p
            where p.institution_id = inst and p.is_active and (cardinality(p.course_ids) = 0 or p.course_ids && courses)), '[]')
            -- own fields that take a file (D383) are chosen like a paper; the student's once admitted
            || coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'name', o.label_en, 'name_bn', o.label_bn, 'field', o.key,
                'rule', case when o.type = 'photo' then '{"accept": "image"}'::jsonb end,
                'has_file', exists (select 1 from public.lead_files f where f.lead_id = l.id and f.field_id = o.id and f.deleted_at is null))
                order by o.entity, o.sort, o.created_at)
            from public.custom_field_defs o
            where o.institution_id = inst and o.type in ('file', 'photo') and o.archived_at is null
              and (o.entity = 'lead' or (o.entity = 'student' and l.admitted_at is not null and l.cancelled_at is null))), '[]'),
        'files', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'mime', f.mime, 'size_bytes', f.size_bytes,
                'paper', coalesce(p.name, o.label_en), 'paper_bn', coalesce(p.name_bn, o.label_bn),
                'field', o.key, 'field_of', o.entity, 'at', f.created_at, 'by', pr.full_name,
                'state', case when f.storage_path is not null then case when f.tries >= 8 then 'failed' else 'waiting' end
                              when f.drive_account <> d.account then 'elsewhere' else 'saved' end,
                'can_delete', public.can_write() and (f.uploaded_by = auth.uid() or admin)) order by f.created_at desc)
            from (select * from public.lead_files where lead_id = l.id and deleted_at is null and (uploaded_by = auth.uid() or everyone)
                  order by created_at desc limit 200) f
            left join public.admission_papers p on p.id = f.paper_id
            left join public.custom_field_defs o on o.id = f.field_id
            left join public.profiles pr on pr.id = f.uploaded_by), '[]'));
end
$$;

create or replace function public.lead_files_zip(p_lead uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    d private.drives;
    out jsonb;
    n integer;
    bytes bigint;
begin
    select * into l from public.leads where id = p_lead and institution_id = inst;
    if l.id is null or not public.is_active_member() or not private.files_on(inst)
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    select * into d from private.drives where tenant_id = inst;
    select jsonb_agg(to_jsonb(x) - 'size' order by x.folder, x.name), count(*), sum(x.size) into out, n, bytes from (
        select f.id, 'file' as kind, f.name, case when f.paper_id is not null then 'Papers' else 'Others' end as folder, null as path,
            f.size_bytes as size
        from public.lead_files f where f.lead_id = l.id and f.deleted_at is null
          and (f.uploaded_by = auth.uid() or private.files_view_all(inst)) and (f.storage_path is not null or f.drive_account = d.account)
        union all
        select m.id, 'voice', to_char(m.created_at at time zone coalesce(i.time_zone, 'Asia/Dhaka'), 'YYYY-MM-DD HH24.MI') || '.m4a', 'Voice notes',
            m.storage_path, m.size_bytes
        from public.lead_media m join public.institutions i on i.id = m.institution_id where m.lead_id = l.id and m.deleted_at is null) x;
    if n = 0 then
        raise exception 'There are no files.' using errcode = 'P0002';
    end if;
    if n > 60 or bytes > 62914560 then
        raise exception 'Too many files (%) for one ZIP. The most is 60 files and 60 MB.', n using errcode = '22023';
    end if;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'files_downloaded', jsonb_build_object('count', n));
    return jsonb_build_object('name', private.lead_folder_name(l), 'files', out);
end
$$;

create or replace function public.lead_get(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    select * into l from public.leads where id = p_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        -- a merged lead opens the lead it went into
        if l.merged_into is not null then
            return jsonb_build_object('redirect', l.merged_into);
        end if;
        raise exception 'This lead no longer exists.' using errcode = 'P0002';
    end if;
    return jsonb_build_object(
        'lead', to_jsonb(l) - 'institution_id',
        'courses', coalesce((select jsonb_agg(c.course_id order by c.added_at) from public.lead_courses c where c.lead_id = p_id), '[]'),
        'tags', coalesce((select jsonb_agg(t.tag_id) from public.lead_tags t where t.lead_id = p_id), '[]'),
        'activity', coalesce((select jsonb_agg(jsonb_build_object('action', a.action, 'details', a.details, 'at', a.created_at,
                                  'by', p.full_name) order by a.created_at desc, a.id desc)
                              from (select * from public.lead_activity where lead_id = p_id order by created_at desc, id desc limit 50) a
                              left join public.profiles p on p.id = a.user_id), '[]'),
        'can_edit', public.can_edit_lead(inst, l.assigned_to),
        'can_delete', public.can_write() and public.has_permission('leads.delete'),
        'can_assign', public.can_write() and public.has_permission('leads.assign'));
end
$$;

create or replace function public.lead_guardians(p_lead_id uuid)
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
    phones text[];
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    cfg := '{"model": "self", "max_guardians": 4}'::jsonb || coalesce(private.setting(inst, 'applicant'), '{}');
    phones := array(select phone from public.lead_guardians where lead_id = l.id and phone is not null);
    return jsonb_build_object(
        'model', cfg ->> 'model',
        'max', (cfg ->> 'max_guardians')::int,
        'can_edit', public.can_write() and public.can_edit_lead(inst, l.assigned_to) and l.deleted_at is null,
        'guardians', coalesce((select jsonb_agg(private.guardian_row(g) order by g.is_primary desc, g.sort_order, g.created_at)
            from public.lead_guardians g where g.lead_id = l.id), '[]'),
        'siblings', case when cardinality(phones) = 0 then '[]'::jsonb else coalesce((
            select jsonb_agg(jsonb_build_object('id', o.id, 'name', o.name, 'admitted', o.admitted_at is not null,
                    'stage', st.name, 'stage_bn', st.name_bn, 'stage_kind', st.kind,
                    'course', (select name from public.courses where id = coalesce(o.admitted_course_id, o.course_ids[1])),
                    'student_ref', o.student_ref)
                order by o.admitted_at desc nulls last, o.created_at desc)
            from public.leads o
            left join public.pipeline_stages st on st.id = o.stage_id
            where o.institution_id = inst and o.id <> l.id and o.deleted_at is null and o.merged_into is null
              and (o.phone = any (phones)
                   or exists (select 1 from public.lead_guardians x where x.lead_id = o.id and x.phone = any (phones)))
              and public.lead_visible(inst, o.assigned_to, o.created_by, o.course_ids, o.deleted_at, o.merged_into, o.banked_at, o.branch_id)
            limit 20), '[]') end);
end
$$;

create or replace function public.lead_media_add_ok(p_name text)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    part text[] := string_to_array(p_name, '/');
    ok boolean;
begin
    if inst is null or not public.can_write() or cardinality(part) not in (3, 4) or part[1] <> inst::text or part[2] !~ '^[0-9a-f-]{36}$' then
        return false;
    end if;
    if cardinality(part) = 3 then
        ok := part[3] ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\.m4a$' and private.voice_on(inst);
    else
        ok := part[3] = 'files' and part[4] ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\.[a-z0-9]{1,5}$' and private.files_on(inst);
    end if;
    return ok and exists (
        select 1 from public.leads l where l.id = private.media_lead(part[2]::uuid) and l.deleted_at is null
          and (public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
               or (cardinality(part) = 3 and private.lead_given_away(l.id))));
exception when invalid_text_representation then
    return false;
end
$$;

create or replace function public.lead_media_file_ok(p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.is_active_member() and exists (
        select 1 from public.lead_media m join public.leads l on l.id = m.lead_id
        where m.storage_path = p_name and m.institution_id = public.current_institution_id() and m.deleted_at is null
          and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id))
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
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    courses := private.paper_courses(l.id);
    return (
        with x as (
            select p.*, lp.status, lp.copy_type, lp.kept_at, lp.note, lp.received_at, lp.returned_at,
                rb.full_name as received_name, tb.full_name as returned_name, f.files,
                p.is_active and (cardinality(p.course_ids) = 0 or p.course_ids && courses) as applies
            from public.admission_papers p
            left join public.lead_papers lp on lp.lead_id = l.id and lp.paper_id = p.id
            left join public.profiles rb on rb.id = lp.received_by
            left join public.profiles tb on tb.id = lp.returned_by
            left join lateral (select jsonb_agg(jsonb_build_object('id', y.id, 'name', y.name, 'mime', y.mime, 'size', y.size_bytes,
                    'path', y.storage_path, 'status', y.status, 'reason', y.reject_reason, 'at', y.created_at,
                    'by', (select pr.full_name from public.profiles pr where pr.id = y.reviewed_by)) order by y.created_at desc) as files
                from public.lead_paper_files y where y.lead_id = l.id and y.paper_id = p.id and y.status <> 'uploading') f on true
            where p.institution_id = inst
        )
        select jsonb_build_object(
            'kept_at', (select kept_at from public.lead_paper_folders where lead_id = l.id),
            'required', count(*) filter (where x.applies and x.is_required and coalesce(x.status, '') <> 'not_needed'),
            'received', count(*) filter (where x.applies and x.is_required and x.status = 'received'),
            'missing', count(*) filter (where x.applies and x.is_required and x.status is null),
            'files_waiting', (select count(*) from public.lead_paper_files y where y.lead_id = l.id and y.status = 'waiting'),
            'can_edit', public.can_write() and public.can_edit_lead(inst, l.assigned_to),
            'papers', coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'name_bn', x.name_bn,
                    'description', x.description, 'is_required', x.is_required, 'applies', x.applies,
                    'status', x.status, 'copy_type', x.copy_type, 'kept_at', x.kept_at, 'note', x.note,
                    'received_at', x.received_at, 'received_by', x.received_name,
                    'returned_at', x.returned_at, 'returned_by', x.returned_name, 'files', coalesce(x.files, '[]'))
                order by (not x.applies), x.sort_order, x.name)
                filter (where x.applies or x.status is not null or x.files is not null), '[]'))
        from x);
end
$$;

create or replace function public.lead_pipeline(p_lead_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'history', coalesce((select jsonb_agg(jsonb_build_object('from', h.from_stage_id, 'to', h.to_stage_id, 'at', h.changed_at,
                                'note', h.note, 'by', p.full_name) order by h.changed_at desc, h.id desc)
                             from (select * from public.lead_stage_history where lead_id = l.id order by changed_at desc, id desc limit 50) h
                             left join public.profiles p on p.id = h.changed_by), '[]'),
        'follow_up', (select jsonb_build_object('id', f.id, 'due_at', f.due_at, 'note', f.note, 'purpose', f.purpose)
                      from public.follow_ups f where f.lead_id = l.id and f.status = 'pending'),
        'lost', case when l.lost_at is not null then jsonb_build_object('at', l.lost_at, 'note', l.lost_note,
                    'reason', (select name from public.lost_reasons where id = l.lost_reason_id),
                    'by', (select full_name from public.profiles where id = l.lost_by)) end,
        'year', (select jsonb_build_object('id', y.id, 'name', y.name, 'status', y.status)
                 from public.academic_years y where y.id = l.academic_year_id),
        'admission', case when l.admitted_at is not null or l.cancelled_at is not null then jsonb_build_object(
                    'admitted_at', l.admitted_at,
                    'by', (select full_name from public.profiles where id = l.admitted_by),
                    'course', (select name from public.courses where id = l.admitted_course_id),
                    'course_id', l.admitted_course_id,
                    'batch', (select name from public.batches where id = l.admitted_batch_id),
                    'section', (select name from public.batch_sections where id = l.admitted_section_id),
                    'student_ref', l.student_ref,
                    'note', l.admission_note,
                    'cancelled_at', l.cancelled_at,
                    'cancel_reason', l.cancel_reason,
                    'cancel_note', l.cancel_note,
                    'cancelled_by', (select full_name from public.profiles where id = l.cancelled_by)) end,
        'can_admit', public.can_mark_admitted() and public.can_edit_lead(l.institution_id, l.assigned_to),
        'can_cancel', public.can_cancel_admission() and public.can_edit_lead(l.institution_id, l.assigned_to))
    from public.leads l
    where l.id = p_lead_id and l.institution_id = public.current_institution_id() and public.is_active_member()
      and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
$$;

create or replace function public.lead_referrer(p_lead uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    select * into l from public.leads where id = p_lead and institution_id = inst;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
       or not private.module_enabled(inst, 'referrals') then
        return null;
    end if;
    return jsonb_build_object(
        'referrer', (select jsonb_build_object('id', r.id, 'name', r.name) from public.referrers r where r.id = l.referred_by_referrer_id),
        'can_view', private.referrals_can('view'),
        'can_set', private.referrals_can('manage') and public.can_edit_lead(inst, l.assigned_to));
end
$$;

create or replace function public.lead_selection(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object(
        'can_edit', public.can_edit_lead(inst, l.assigned_to) and public.can_write() and l.deleted_at is null,
        'lotteries', coalesce((select jsonb_agg(jsonb_build_object('entry_id', e.id, 'lottery_id', lt.id, 'name', lt.name,
                'status', lt.status, 'serial', e.serial, 'quota', e.quota, 'won_quota', e.won_quota,
                'result', case when lt.status in ('published', 'closed') then e.result else 'pending' end,
                'wait_no', case when lt.status in ('published', 'closed') then e.wait_no end, 'confirm_by', e.confirm_by)
                order by lt.created_at desc)
            from public.lottery_entries e join public.lotteries lt on lt.id = e.lottery_id where e.lead_id = l.id), '[]'),
        'tests', coalesce((select jsonb_agg(jsonb_build_object('test_id', t.id, 'name', t.name, 'held_at', coalesce(sl.starts_at, t.held_at),
                'centre', coalesce(sl.place, t.centre), 'self_booked', m.self_booked, 'answer', oa.answer, 'answer_at', oa.answered_at,
                'answer_name', oa.typed_name, 'answer_reason', oa.reason, 'room', m.room, 'admit_card_no', m.admit_card_no, 'marks', m.marks, 'absent', m.absent,
                'total_marks', t.total_marks, 'status', t.status,
                'merit', (select x from public.merit_lists ml, jsonb_array_elements(ml.list) x
                          where ml.test_id = t.id and ml.is_current and x ->> 'lead_id' = l.id::text),
                'offer_until', (select ml.offer_until from public.merit_lists ml where ml.test_id = t.id and ml.is_current))
                order by coalesce(sl.starts_at, t.held_at) desc nulls first)
            from public.test_marks m join public.admission_tests t on t.id = m.test_id
                left join public.test_slots sl on sl.id = m.slot_id
                left join public.offer_answers oa on oa.test_id = m.test_id and oa.lead_id = m.lead_id
            where m.lead_id = l.id), '[]'),
        'applications', coalesce((select jsonb_agg(private.external_app_row(a) order by a.created_at)
            from public.external_applications a where a.lead_id = l.id), '[]'));
end
$$;

create or replace function public.lead_share_info(p_ids uuid[])
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.share_check(p_ids);
begin
    return coalesce((select jsonb_agg(jsonb_build_object(
            'id', l.id, 'name', l.name,
            'phones', (select coalesce(jsonb_agg(distinct p), '[]') from unnest(array[l.phone, l.alt_phone] || l.extra_phones) p where p is not null),
            'whatsapp', nullif(l.whatsapp_number, l.phone),
            'whatsapp_username', l.whatsapp_username,
            'course', (select c.name from public.courses c where c.id = coalesce(l.pipeline_course_id, l.course_ids[1])),
            'stage', (select s.name from public.pipeline_stages s where s.id = l.stage_id),
            'stage_bn', (select coalesce(s.name_bn, s.name) from public.pipeline_stages s where s.id = l.stage_id),
            'source', (select s.name from public.lead_sources s where s.id = l.source_id),
            'area', l.area,
            'guardian', nullif(concat_ws(' · ', l.guardian_name, l.guardian_relation, l.guardian_phone), ''),
            'next_call_at', l.next_follow_up_at,
            'last_note', left(btrim(regexp_replace(l.notes, '\s+', ' ', 'g')), 200),
            'assigned_to', private.person_name(l.assigned_to))
            order by array_position(p_ids, l.id))
        from public.leads l
        where l.institution_id = inst and l.id = any (p_ids) and l.deleted_at is null and l.merged_into is null
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)), '[]');
end
$$;

create or replace function public.lead_sms_list(p_lead uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    l public.leads;
begin
    select * into l from public.leads where id = p_lead and institution_id = public.current_institution_id();
    if l.id is null or not public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at,
            l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    return (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'batch_id', m.batch_id, 'body', m.body, 'status', m.status,
            'sender', b.sender_text, 'at', coalesce(m.done_at, m.created_at), 'by', private.person_name(b.created_by))
            order by m.id desc), '[]')
        from public.sms_messages m join public.sms_batches b on b.id = m.batch_id
        where m.lead_id = p_lead);
end
$$;

create or replace function public.lead_visits_of(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object(
        'enabled', private.visits_on(inst),
        'visits', coalesce((
            select jsonb_agg(jsonb_build_object(
                'id', v.id, 'status', v.status, 'planned_at', v.planned_at, 'visited_at', v.visited_at, 'note', v.note,
                'by', (select nullif(btrim(full_name), '') from public.profiles where id = coalesce(v.updated_by, v.created_by)),
                'updated_at', v.updated_at)
                order by (v.status = 'planned') desc, coalesce(v.visited_at, v.planned_at, v.updated_at) desc)
            from public.lead_visits v where v.lead_id = l.id), '[]'));
end
$$;

create or replace function public.lead_voice_notes(p_lead uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    cfg jsonb := private.setting(inst, 'voice_notes');
    l public.leads;
begin
    select * into l from public.leads where id = p_lead and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object(
        'folder', inst || '/' || l.id,
        'can_record', public.can_write() and l.deleted_at is null and private.voice_on(inst),
        'transcripts', private.transcripts_on(inst),
        'max_minutes', coalesce((cfg ->> 'max_minutes')::int, 10),
        'notes', coalesce((
            select jsonb_agg(jsonb_build_object('id', m.id, 'path', m.storage_path, 'context', m.context, 'call_id', m.call_id,
                       'duration_sec', m.duration_sec, 'size_bytes', m.size_bytes, 'at', m.created_at, 'by', p.full_name,
                       'transcript', m.transcript_status, 'segments', coalesce(m.segments, '[]'),
                       'can_delete', public.can_write() and (m.uploaded_by = auth.uid() or public.has_permission('settings.manage')))
                   order by m.created_at desc)
            from (select * from public.lead_media where lead_id = l.id and kind = 'voice' and deleted_at is null
                  order by created_at desc limit 200) m
            left join public.profiles p on p.id = m.uploaded_by), '[]'));
end
$$;

create or replace function public.lead_wa_summary(p_lead uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := private.inst_tz(inst);
    l public.leads;
    fix_all boolean := public.has_permission('leads.edit_all');
begin
    select * into l from public.leads where id = p_lead and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return (
        with o as (
            select * from public.wa_opens where lead_id = l.id and opened_at > now() - interval '60 days'
        )
        select jsonb_build_object(
            'opens', (select count(*) from o),
            'sent', (select count(*) from o where result = 'sent'),
            'called', (select count(*) from o where result = 'called'),
            'estimated', (select count(*) from o where estimated_sent),
            'replies', (select count(*) from public.call_logs c
                        where c.lead_id = l.id and c.deleted_at is null and c.channel = 'whatsapp' and c.direction = 'incoming'
                          and c.media = 'message'
                          and exists (select 1 from o where o.opened_at <= c.called_at and c.called_at < o.opened_at + interval '7 days')),
            'days', coalesce((
                select jsonb_agg(d order by d ->> 'day' desc, d ->> 'last_at' desc)
                from (
                    select jsonb_strip_nulls(jsonb_build_object(
                        'day', (o.opened_at at time zone tz)::date, 'user_id', o.user_id,
                        'user_name', (select p.full_name from public.profiles p where p.id = o.user_id),
                        'opens', count(*), 'sent', count(*) filter (where o.result = 'sent'),
                        'called', count(*) filter (where o.result = 'called'),
                        'estimated', count(*) filter (where o.estimated_sent),
                        'unknown', count(*) filter (where o.result = 'unknown'),
                        'sources', to_jsonb(array_agg(distinct o.source)),
                        'templates', (select jsonb_agg(distinct jsonb_build_object('id', t.id, 'name', t.name))
                                      from public.message_templates t where t.id = any (array_agg(o.template_id))),
                        'first_at', min(o.opened_at), 'last_at', max(o.opened_at))) as d
                    from o
                    where o.user_id = auth.uid() or public.can_see_activity(o.user_id)
                    group by (o.opened_at at time zone tz)::date, o.user_id) x), '[]'::jsonb),
            'unsure', coalesce((
                select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', o.id, 'at', o.opened_at, 'source', o.source,
                    'template', (select t.name from public.message_templates t where t.id = o.template_id),
                    'with_text', o.with_text, 'estimated', o.estimated_sent)) order by o.opened_at desc)
                from (select * from o where o.result = 'unknown' and (o.user_id = auth.uid() or fix_all)
                      order by o.opened_at desc limit 50) o), '[]'::jsonb))
    );
end
$$;

create or replace function public.lead_waitlist(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    e public.waitlist_entries;
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    select * into e from public.waitlist_entries where lead_id = l.id and status in ('waiting', 'offered');
    return case when e.id is null then null else private.waitlist_row(e) || jsonb_build_object('can_edit', public.can_mark_admitted()) end;
end
$$;

create or replace function public.leads_by_numbers(p_phones text[])
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Not signed in to an institution.' using errcode = '42501';
    end if;
    if coalesce(array_length(p_phones, 1), 0) > 1000 then
        raise exception 'At most 1000 numbers at a time.' using errcode = '22023';
    end if;
    return coalesce((
        with n as (
            select distinct p.phone, private.sha256_hex(p.phone) as h
            from (select public.normalize_bd_phone(x) as phone from unnest(coalesce(p_phones, '{}')) x) p
            where p.phone is not null
        )
        select jsonb_agg(jsonb_build_object('phone', m.phone, 'lead_id', m.id, 'name', m.name) order by m.phone)
        from (
            select distinct on (n.phone) n.phone, l.id, l.name
            from n join public.leads l on l.institution_id = inst
                and (l.phone_hash = n.h or l.alt_phone_hash = n.h or n.h = any (l.extra_phone_hashes))
            where public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
            order by n.phone, l.updated_at desc
        ) m
    ), '[]'::jsonb);
end
$$;

create or replace function public.leads_said(p_words text)
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
    select distinct m.lead_id from public.lead_media m join public.leads l on l.id = m.lead_id
    where public.is_active_member() and m.institution_id = public.current_institution_id() and m.deleted_at is null
      and length(p_words) >= 2 and m.transcript ilike '%' || p_words || '%'
      and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
$$;

create or replace function public.log_lead_share(p_ids uuid[], p_to_user uuid default null, p_fields text[] default '{}')
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.share_check(p_ids);
    n integer;
    total integer := cardinality(coalesce(p_ids, '{}'));
begin
    if not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    select inst, l.id, auth.uid(), 'shared_whatsapp', jsonb_build_object(
        'to_user', p_to_user, 'to_name', private.person_name(p_to_user), 'fields', to_jsonb(coalesce(p_fields, '{}')), 'count', total)
    from public.leads l
    where l.institution_id = inst and l.id = any (p_ids) and l.deleted_at is null and l.merged_into is null
      and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id);
    get diagnostics n = row_count;
    return n;
end
$$;

create or replace function public.lottery_entries_add(p_id uuid, p_rows jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    lt public.lotteries := private.lottery_manage(p_id);
    r jsonb;
    l public.leads;
    v_serial text;
    n integer := 0;
begin
    perform private.lottery_entries_changed(lt);
    for r in select value from jsonb_array_elements(coalesce(p_rows, '[]')) loop
        select * into l from public.leads where id = (r ->> 'lead_id')::uuid and institution_id = inst
            and deleted_at is null and merged_into is null;
        if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
            raise exception 'Lead not found.' using errcode = 'P0002';
        end if;
        if exists (select 1 from public.lottery_entries where lottery_id = lt.id and lead_id = l.id) then
            continue;
        end if;
        v_serial := nullif(btrim(coalesce(r ->> 'serial', '')), '');
        if v_serial is null then
            v_serial := (select coalesce(max(serial::int), 0) + 1 from public.lottery_entries
                         where lottery_id = lt.id and serial ~ '^[0-9]{1,9}$')::text;
        end if;
        if v_serial !~ '^[A-Za-z0-9/-]{1,30}$' then
            raise exception 'A serial has letters, digits, / or - only.' using errcode = '22023';
        end if;
        if exists (select 1 from public.lottery_entries where lottery_id = lt.id and serial = v_serial) then
            raise exception 'Serial % is already used.', v_serial using errcode = '23505';
        end if;
        if r ->> 'quota' is not null and not exists (select 1 from jsonb_array_elements(lt.quotas) q where q ->> 'key' = r ->> 'quota') then
            raise exception 'Unknown quota.' using errcode = '22023';
        end if;
        insert into public.lottery_entries (institution_id, lottery_id, lead_id, serial, quota)
        values (inst, lt.id, l.id, v_serial, r ->> 'quota');
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, l.id, auth.uid(), 'lottery_entered', jsonb_build_object('lottery_id', lt.id, 'lottery', lt.name, 'serial', v_serial));
        n := n + 1;
    end loop;
    return n;
end
$$;

create or replace function public.lottery_get(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    lt public.lotteries;
begin
    select * into lt from public.lotteries where id = p_id and institution_id = inst;
    if lt.id is null or not public.is_active_member() then
        raise exception 'Lottery not found.' using errcode = 'P0002';
    end if;
    return private.lottery_row(lt) || jsonb_build_object(
        'can_manage', public.has_permission('lottery.manage') and public.can_write(),
        'entries', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'lead_id', e.lead_id, 'lead', l.name,
                'phone', l.phone, 'serial', e.serial, 'quota', e.quota, 'result', e.result, 'won_quota', e.won_quota,
                'draw_position', e.draw_position, 'wait_no', e.wait_no, 'confirm_by', e.confirm_by)
                order by e.draw_position nulls last, e.wait_no nulls last, e.serial)
            from public.lottery_entries e join public.leads l on l.id = e.lead_id
            where e.lottery_id = lt.id
              and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)), '[]'),
        'draws', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'seed', d.seed, 'algorithm', d.algorithm,
                'entries_hash', d.entries_hash, 'reason', d.reason, 'drawn_at', d.drawn_at, 'drawn_by', p.full_name,
                'superseded_at', d.superseded_at) order by d.drawn_at desc)
            from public.lottery_draws d left join public.profiles p on p.id = d.drawn_by where d.lottery_id = lt.id), '[]'));
end
$$;

create or replace function public.my_lead_directory(p_ids uuid[] default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.can_sync_calls() then
        return '[]';
    end if;
    return coalesce((
        with l as (
            select l.*, s.kind, s.name as stage_name
            from public.leads l join public.pipeline_stages s on s.id = l.stage_id
            where l.institution_id = inst and l.deleted_at is null and l.merged_into is null
              and (p_ids is null or l.id = any (p_ids))
              and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
            order by l.updated_at desc limit 10000
        ), keys as (
            select l.id, h.k from l cross join lateral unnest(array_remove(
                array[l.phone_hash, l.alt_phone_hash,
                      case when l.whatsapp_number is not null then private.sha256_hex(l.whatsapp_number) end,
                      case when l.whatsapp_username is not null then 'u:' || l.whatsapp_username end] || l.extra_phone_hashes, null)) as h(k)
        )
        select jsonb_agg(jsonb_build_object('hash', k.k, 'lead_id', l.id, 'name', l.name, 'rating', l.rating,
            'stage', case l.kind when 'won' then '🎓 Admitted' when 'lost' then '✕ Not Now' || coalesce(' · ' || r.name, '')
                                 when 'cancelled' then 'Admission cancelled' else l.stage_name end,
            'course', (select c.name from public.courses c where c.id = coalesce(l.pipeline_course_id, l.course_ids[1])),
            'last_note', left(l.notes, 120), 'next_call', l.next_follow_up_at,
            'owner', (select p.full_name from public.profiles p where p.id = l.assigned_to)))
        from keys k join l on l.id = k.id left join public.lost_reasons r on r.id = l.lost_reason_id), '[]');
end
$$;

create or replace function public.optouts_export(p_channel text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    full_numbers boolean := public.has_permission('consent.manage');
    rows jsonb;
begin
    if not public.has_permission('consent.view') or not public.has_permission('data.export') then
        raise exception 'You don''t have permission to export this list.' using errcode = '42501';
    end if;
    if p_channel is not null and p_channel not in ('sms', 'whatsapp', 'email') then
        raise exception 'Unknown channel.' using errcode = '22023';
    end if;
    rows := coalesce((select jsonb_agg(jsonb_build_object(
            'kind', x.kind, 'channel', x.channel, 'status', x.status, 'method', x.last_method, 'at', x.updated_at,
            'value', case when full_numbers then x.value_norm
                          else private.mask_target(case x.kind when 'email' then 'email' else 'phone' end, x.value_norm) end,
            'lead_name', l.name)
            order by x.updated_at desc)
        from (select c.*, p.kind, p.value_norm from public.contact_consent c join public.contact_points p on p.id = c.contact_point_id
              where c.institution_id = inst and c.status in ('opted_out', 'opted_out_all')
                and (p_channel is null or c.channel = p_channel)
              order by c.updated_at desc limit 20000) x
        left join lateral (
            select le.name from public.leads le
            where le.institution_id = inst and x.kind <> 'email' and x.value_norm is not null
              and le.phone_hash = private.sha256_hex(x.value_norm) and le.deleted_at is null and le.merged_into is null
              and public.lead_visible(le.institution_id, le.assigned_to, le.created_by, le.course_ids, le.deleted_at,
                                      le.merged_into, le.banked_at, le.branch_id)
            order by le.created_at desc limit 1) l on true), '[]');
    insert into public.audit_log (institution_id, actor_id, action, object_kind, after)
    values (inst, auth.uid(), 'optouts.export', 'contact_consent',
            jsonb_build_object('count', jsonb_array_length(rows), 'channel', p_channel, 'full_numbers', full_numbers));
    return rows;
end
$$;

create or replace function public.optouts_list(p_channel text default null, p_before timestamptz default null, p_limit integer default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    full_numbers boolean := public.has_permission('consent.manage');
begin
    if not public.has_permission('consent.view') then
        raise exception 'You don''t have permission to see consent.' using errcode = '42501';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object(
            'contact_point_id', x.contact_point_id, 'kind', x.kind, 'channel', x.channel, 'status', x.status,
            'method', x.last_method, 'at', x.updated_at,
            'value', case when full_numbers then x.value_norm
                          else private.mask_target(case x.kind when 'email' then 'email' else 'phone' end, x.value_norm) end,
            'lead_id', l.id, 'lead_name', l.name)
            order by x.updated_at desc)
        from (select c.*, p.kind, p.value_norm from public.contact_consent c join public.contact_points p on p.id = c.contact_point_id
              where c.institution_id = inst and c.status in ('opted_out', 'opted_out_all')
                and (p_channel is null or c.channel = p_channel) and (p_before is null or c.updated_at < p_before)
              order by c.updated_at desc limit least(greatest(p_limit, 1), 50)) x
        left join lateral (
            select le.id, le.name from public.leads le
            where le.institution_id = inst and x.kind <> 'email' and x.value_norm is not null
              and le.phone_hash = private.sha256_hex(x.value_norm) and le.deleted_at is null and le.merged_into is null
              and public.lead_visible(le.institution_id, le.assigned_to, le.created_by, le.course_ids, le.deleted_at,
                                      le.merged_into, le.banked_at, le.branch_id)
            order by le.created_at desc limit 1) l on true), '[]');
end
$$;

create or replace function public.paper_file_ok(p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.is_active_member() and exists (
        select 1 from public.lead_paper_files f join public.leads l on l.id = f.lead_id
        where f.storage_path = p_name and f.institution_id = public.current_institution_id() and f.status <> 'uploading'
          and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id))
$$;

create or replace function public.payment_fields(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return coalesce((select jsonb_object_agg(p.id, p.custom) from public.fee_payments p
                     where p.lead_id = l.id and p.custom <> '{}'::jsonb), '{}');
end
$$;

create or replace function public.payment_receipt(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    pay public.fee_payments;
    l public.leads;
    cfg jsonb := private.fee_cfg(inst);
    brand jsonb := coalesce(private.setting(inst, 'message_templates') -> 'institute', '{}');
    n public.lead_negotiations;
    v_paid numeric;
begin
    select * into pay from public.fee_payments where id = p_id and institution_id = inst;
    if pay.id is null then
        raise exception 'Payment not found.' using errcode = 'P0002';
    end if;
    select * into l from public.leads where id = pay.lead_id;
    if not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Payment not found.' using errcode = 'P0002';
    end if;
    select * into n from public.lead_negotiations where lead_id = l.id and course_id = pay.course_id;
    -- as of this receipt: this and earlier live payments
    select coalesce(sum(case when x.kind = 'payment' then x.amount else -x.amount end), 0) into v_paid
    from public.fee_payments x
    where x.lead_id = l.id and x.voided_at is null and (x.paid_at, x.created_at) <= (pay.paid_at, pay.created_at);
    return jsonb_build_object(
        'fields', coalesce(cfg -> 'payments' -> 'fields', '[]'),
        'footer', coalesce(cfg -> 'payments' ->> 'footer', 'Thank you.'),
        'institute', coalesce(nullif(brand ->> 'name', ''), (select name from public.institutions where id = inst)),
        'address', brand ->> 'address', 'phone', brand ->> 'phone',
        'kind', pay.kind, 'receipt_no', pay.receipt_no, 'void', pay.voided_at is not null, 'void_reason', pay.void_reason,
        'paid_at', pay.paid_at, 'student', l.name, 'student_ref', l.student_ref,
        'course', (select name from public.courses where id = pay.course_id),
        'batch', (select name from public.batches where id = l.admitted_batch_id),
        'amount', pay.amount, 'method', pay.method, 'txn_id', pay.txn_id, 'college_receipt_no', pay.college_receipt_no,
        'note', pay.note, 'received_by', (select full_name from public.profiles where id = pay.received_by),
        'total', case when n.id is not null then (private.neg_numbers(n.id) ->> 'final')::numeric end,
        'paid_so_far', v_paid,
        'due', case when n.id is not null then greatest((private.neg_numbers(n.id) ->> 'final')::numeric - v_paid, 0) end);
end
$$;

create or replace function public.recent_contact(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    cfg jsonb := private.setting(inst, 'double_call');
    win integer := least(greatest(coalesce((cfg ->> 'minutes')::int, 30), 1), 1440);
    own boolean := coalesce((cfg ->> 'own')::boolean, false);
    l public.leads;
    c record;
    n record;
    pick text;
begin
    if not coalesce((cfg ->> 'enabled')::boolean, true) then
        return null;
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        return null;
    end if;
    select cl.called_at, cl.user_id, p.full_name, cl.outcome, cl.duration_sec, cl.channel, cl.direction into c
    from public.call_logs cl left join public.profiles p on p.id = cl.user_id
    where cl.lead_id = l.id and cl.deleted_at is null and cl.called_at > now() - make_interval(mins => win)
      and (own or cl.user_id <> auth.uid())
      and (cl.channel = 'phone' or (cl.channel = 'whatsapp' and coalesce((cfg ->> 'count_whatsapp')::boolean, false)))
      and (coalesce((cfg ->> 'count_attempts')::boolean, false) or cl.outcome in ('connected', 'message'))
    order by cl.called_at desc limit 1;
    if coalesce((cfg ->> 'count_notes')::boolean, true) then
        select a.created_at, a.user_id, p.full_name into n
        from public.lead_activity a left join public.profiles p on p.id = a.user_id
        where a.lead_id = l.id and a.action in ('note_added', 'voice_added') and a.created_at > now() - make_interval(mins => win)
          and (own or a.user_id <> auth.uid())
        order by a.created_at desc limit 1;
    end if;
    pick := case when c.called_at is null and n.created_at is null then null
                 when n.created_at is null or (c.called_at is not null and c.called_at >= n.created_at) then 'call'
                 else 'note' end;
    if pick is null then
        return null;
    end if;
    return jsonb_build_object(
        'kind', pick,
        'at', case pick when 'call' then c.called_at else n.created_at end,
        'user_id', case pick when 'call' then c.user_id else n.user_id end,
        'user_name', case pick when 'call' then c.full_name else n.full_name end,
        'minutes_ago', floor(extract(epoch from now() - case pick when 'call' then c.called_at else n.created_at end) / 60)::int,
        'window', win,
        'last_note', left(l.notes, 140),
        'call', case when c.called_at is not null then jsonb_build_object('at', c.called_at, 'user_name', c.full_name, 'outcome', c.outcome,
                    'duration_sec', c.duration_sec, 'channel', c.channel, 'direction', c.direction) end,
        'log_anyway', coalesce((cfg ->> 'log_anyway')::boolean, true));
end
$$;

create or replace function public.referrer_get(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    r public.referrers;
    rewards boolean := private.referrals_can('rewards');
begin
    if not private.referrals_can('view') then
        raise exception 'You don''t have access to Referrals.' using errcode = '42501';
    end if;
    select * into r from public.referrers where id = p_id and institution_id = inst;
    if r.id is null then
        raise exception 'This referrer no longer exists.' using errcode = 'P0002';
    end if;
    return jsonb_build_object(
        'id', r.id, 'name', r.name, 'phone', r.phone, 'whatsapp', r.whatsapp, 'email', r.email,
        'course_id', r.course_id, 'course', (select name from public.courses where id = r.course_id),
        'course_bn', (select name_bn from public.courses where id = r.course_id),
        'course_name_old', r.course_name_old, 'session', r.session, 'passing_year', r.passing_year, 'student_ref', r.student_ref,
        'notes', r.notes, 'ref_code', r.ref_code, 'deleted', r.deleted_at is not null,
        'lead', (select jsonb_build_object('id', l.id, 'name', l.name) from public.leads l where l.id = r.lead_id
                 and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)),
        'can_manage', private.referrals_can('manage'),
        'can_rewards', rewards,
        'counts', jsonb_build_object(
            'referrals', (select count(*) from public.referrals where referrer_id = r.id),
            'leads', (select count(*) from public.leads where referred_by_referrer_id = r.id and deleted_at is null and merged_into is null),
            'admitted', (select count(*) from public.leads where referred_by_referrer_id = r.id and deleted_at is null
                         and merged_into is null and admitted_at is not null),
            'reward_due', case when rewards then (select coalesce(sum(amount), 0) from public.referral_rewards
                                                  where referrer_id = r.id and status = 'due') end),
        'referrals', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'phone', x.phone,
                'course', co.name, 'course_bn', co.name_bn, 'status', x.status, 'reject_reason', x.reject_reason,
                'channel', x.channel, 'created_at', x.created_at, 'lead_id', x.lead_id) order by x.created_at desc), '[]')
            from (select * from public.referrals where referrer_id = r.id order by created_at desc limit 100) x
            left join public.courses co on co.id = x.course_id),
        -- leads credited to this referrer (also those linked from the lead page), newest first
        'leads', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name,
                'course', co.name, 'course_bn', co.name_bn, 'admitted_at', l.admitted_at,
                'visible', public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id),
                'thanked', exists (select 1 from public.referrer_events e where e.referrer_id = r.id and e.kind = 'thanked'
                                   and e.data ->> 'lead_id' = l.id::text)) order by l.created_at desc), '[]')
            from (select * from public.leads where referred_by_referrer_id = r.id and deleted_at is null and merged_into is null
                  order by created_at desc limit 100) l
            left join public.courses co on co.id = coalesce(l.admitted_course_id, l.pipeline_course_id)),
        'rewards', case when rewards then (select coalesce(jsonb_agg(jsonb_build_object('id', w.id, 'kind', w.kind, 'tier_at', w.tier_at,
                'amount', w.amount, 'status', w.status, 'flagged', w.flagged, 'paid_at', w.paid_at, 'method', w.method, 'note', w.note,
                'created_at', w.created_at, 'lead', l.name, 'course', co.name, 'course_bn', co.name_bn) order by w.created_at desc), '[]')
            from public.referral_rewards w left join public.leads l on l.id = w.lead_id left join public.courses co on co.id = w.course_id
            where w.referrer_id = r.id) end,
        'history', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'kind', e.kind, 'body', e.body, 'data', e.data,
                'by', p.full_name, 'at', e.happened_at) order by e.happened_at desc, e.id desc), '[]')
            from (select * from public.referrer_events where referrer_id = r.id order by happened_at desc, id desc limit 100) e
            left join public.profiles p on p.id = e.by_user));
end
$$;

create or replace function public.rule_test(p jsonb, p_lead uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    inst uuid := private.rules_need();
    l public.leads;
    r public.rules;
    a jsonb;
    b jsonb;
    steps jsonb := '[]';
    fail text;
    once integer;
    yes boolean;
begin
    select * into l from public.leads where id = p_lead and institution_id = inst and deleted_at is null and merged_into is null;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    perform private.rule_check_def(inst, jsonb_build_object('name', coalesce(nullif(btrim(p ->> 'name'), ''), 'Test'),
        'trigger', p -> 'trigger', 'conditions', coalesce(p -> 'conditions', '[]'), 'actions', coalesce(p -> 'actions', '[]'),
        'limits', coalesce(p -> 'limits', '{}')), true);
    if nullif(p ->> 'id', '') is not null then
        select * into r from public.rules where id = (p ->> 'id')::uuid and institution_id = inst;
    end if;
    r.id := coalesce(r.id, gen_random_uuid());
    r.institution_id := inst;
    r.name := coalesce(nullif(btrim(p ->> 'name'), ''), 'Test');
    r.trigger := p -> 'trigger';
    r.conditions := coalesce(p -> 'conditions', '[]');
    r.actions := coalesce(p -> 'actions', '[]');
    r.limits := coalesce(p -> 'limits', '{}');
    r.rr_index := coalesce(r.rr_index, 0);
    r.msg_count := coalesce(r.msg_count, 0);
    fail := private.rule_conditions_fail(r.conditions, l);
    once := coalesce((r.limits ->> 'once_days')::int, 0);
    if fail is null and once > 0 and exists (select 1 from public.rule_runs x where x.rule_id = r.id and x.lead_id = l.id
                                            and x.status = 'done' and x.ran_at > now() - make_interval(days => once)) then
        return jsonb_build_object('lead', l.name, 'skipped', 'once', 'steps', '[]');
    end if;
    if fail is not null then
        return jsonb_build_object('lead', l.name, 'skipped', 'condition', 'condition', fail, 'steps', '[]');
    end if;
    for a in select value from jsonb_array_elements(r.actions) loop
        if a ->> 'type' = 'wait' then
            steps := steps || private.rule_step('wait', 'would', null,
                to_char(private.rule_wait_until(a) at time zone private.inst_tz(inst), 'YYYY-MM-DD HH24:MI'));
        elsif a ->> 'type' = 'branch' then
            yes := private.rule_branch_ok(a, l);
            steps := steps || private.rule_step('branch', 'would', case when yes then 'yes' else 'no' end, null);
            for b in select value from jsonb_array_elements(coalesce(a -> case when yes then 'then' else 'else' end, '[]')) loop
                steps := steps || private.rule_do(r, l.id, b, true);
            end loop;
        else
            steps := steps || private.rule_do(r, l.id, a, true);
        end if;
    end loop;
    return jsonb_build_object('lead', l.name, 'steps', steps);
end
$$;

create or replace function public.schedule_follow_up(p_lead_id uuid, p_due_at timestamptz, p_note text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    kind text;
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst for update;
    if l.id is null or l.deleted_at is not null or not public.can_write()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    select s.kind into kind from public.pipeline_stages s where s.id = l.stage_id;
    if kind in ('won', 'cancelled') then
        raise exception 'This lead is closed. Reopen it first.' using errcode = '55000';
    end if;
    if p_due_at < now() - interval '5 minutes' then
        raise exception 'The next call must be in the future.' using errcode = '22023';
    end if;
    if p_due_at > now() + interval '2 years' then
        raise exception 'Pick a date within 2 years.' using errcode = '22023';
    end if;
    if length(coalesce(p_note, '')) > 500 then
        raise exception 'The note is too long (500 letters at most).' using errcode = '22023';
    end if;
    return private.schedule_follow_up(inst, p_lead_id, p_due_at, p_note, case when kind = 'lost' then 'revive' end, auth.uid());
end
$$;

create or replace function public.set_lead_referrer(p_lead uuid, p_referrer uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    rname text;
begin
    select * into l from public.leads where id = p_lead and institution_id = inst for update;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'This lead no longer exists.' using errcode = 'P0002';
    end if;
    if not public.can_write() or not private.referrals_can('manage') or not public.can_edit_lead(inst, l.assigned_to) then
        raise exception 'Only people who manage referrals can change who referred a lead.' using errcode = '42501';
    end if;
    if p_referrer is not null and not exists (select 1 from public.referrers where id = p_referrer and institution_id = inst
            and deleted_at is null) then
        raise exception 'Unknown referrer.' using errcode = '22023';
    end if;
    if l.referred_by_referrer_id is not distinct from p_referrer then
        return;
    end if;
    perform private.lead_set_referrer(l.id, p_referrer);
    select name into rname from public.referrers where id = p_referrer;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'referral', jsonb_build_object('referrer_id', p_referrer, 'referrer', rname,
        'before', l.referred_by_referrer_id, 'set', true));
    if p_referrer is not null then
        perform private.referrer_log(p_referrer, 'referral_credited', l.name, jsonb_build_object('lead_id', l.id));
    end if;
end
$$;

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
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'This lead no longer exists.' using errcode = 'P0002';
    end if;
    if p_on then
        insert into public.lead_stars (institution_id, user_id, lead_id) values (inst, auth.uid(), p_lead_id) on conflict do nothing;
    else
        delete from public.lead_stars where user_id = auth.uid() and lead_id = p_lead_id;
    end if;
end
$$;

create or replace function public.start_call_lock(p_lead_id uuid, p_channel text default 'phone', p_force boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    cfg jsonb := private.setting(inst, 'call_lock');
    l public.leads;
    held public.call_locks;
    can_override boolean;
begin
    if not coalesce((cfg ->> 'enabled')::boolean, true) or (p_channel = 'whatsapp' and not coalesce((cfg ->> 'whatsapp')::boolean, false))
       or auth.uid() is null then
        return jsonb_build_object('ok', true);
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        return jsonb_build_object('ok', true);
    end if;
    delete from public.call_locks where institution_id = inst and lead_id = l.id and expires_at < now();
    select * into held from public.call_locks where institution_id = inst and lead_id = l.id and user_id <> auth.uid() for update;
    if held.lead_id is not null then
        can_override := cfg ->> 'mode' = 'warn' or private.call_lock_can_override(inst);
        if not (p_force and can_override) then
            return jsonb_build_object('ok', false, 'mode', coalesce(cfg ->> 'mode', 'block'), 'by', held.user_id,
                'by_name', (select full_name from public.profiles where id = held.user_id),
                'minutes', floor(extract(epoch from now() - held.started_at) / 60)::int, 'channel', held.channel,
                'can_override', can_override);
        end if;
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, l.id, auth.uid(), 'call_lock_override', jsonb_build_object('other', held.user_id,
            'other_name', (select full_name from public.profiles where id = held.user_id)));
    end if;
    delete from public.call_locks where user_id = auth.uid() and institution_id = inst;
    insert into public.call_locks (institution_id, lead_id, user_id, channel, expires_at)
    values (inst, l.id, auth.uid(), p_channel, now() + make_interval(mins => least(greatest(coalesce((cfg ->> 'minutes')::int, 15), 3), 60)))
    on conflict (institution_id, lead_id) do update set user_id = excluded.user_id, channel = excluded.channel, source = 'app',
        started_at = now(), expires_at = excluded.expires_at;
    return jsonb_build_object('ok', true);
end
$$;

create or replace function public.student_fields(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object('values', l.student_custom,
        'can_edit', public.can_write() and public.can_edit_lead(inst, l.assigned_to) and l.deleted_at is null);
end
$$;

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
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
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
                'next_follow_up_at', n.next_follow_up_at,
                'guardian', coalesce(n.guardian_name, n.guardian_phone),
                'whatsapp_number', n.whatsapp_number, 'whatsapp_username', n.whatsapp_username, 'papers_missing', private.papers_missing(n.id),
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
      and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id);
    return out || jsonb_build_object(
        'seats', coalesce((select jsonb_agg(jsonb_build_object('batch_id', b.id, 'course', c.name, 'batch', b.name,
                    'taken', private.batch_taken(b.id), 'capacity', b.seat_capacity)
                order by c.sort_order, c.name, b.sort_order, b.name)
            from public.batches b join public.courses c on c.id = b.course_id
            where b.institution_id = inst and b.is_active and c.is_active and b.seat_capacity is not null
              and b.status <> 'closed'), '[]'),
        'years', coalesce((select jsonb_agg(jsonb_build_object('id', y.id, 'name', y.name || coalesce(' · ' || v.name, ''), 'status', y.status,
                    'is_current', y.is_current) order by y.start_date desc)
            from public.academic_years y left join public.institution_levels v on v.id = y.level_id
            where y.institution_id = inst and y.status <> 'archived'), '[]'));
end
$$;

create or replace function public.sync_phone_calls(p_device_id text, p_calls jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    me uuid := auth.uid();
    cfg jsonb := private.setting(inst, 'call_sync');
    c jsonb;
    dir text;
    lead uuid;
    hand uuid;
    added integer := 0;
    matched integer := 0;
    held integer := 0;
    ignored integer := 0;
    v_at timestamptz;
begin
    if not public.can_sync_calls() or not public.can_write() then
        raise exception 'Call log sync is not turned on for you.' using errcode = '42501';
    end if;
    if coalesce(p_device_id, '') = '' or jsonb_typeof(p_calls) <> 'array' or jsonb_array_length(p_calls) > 200 then
        raise exception 'Send at most 200 calls with this phone''s id.' using errcode = '22023';
    end if;
    for c in select * from jsonb_array_elements(p_calls) loop
        dir := c ->> 'direction';
        v_at := (c ->> 'called_at')::timestamptz;
        if dir not in ('outgoing', 'incoming', 'missed', 'rejected') or coalesce(c ->> 'hash', '') !~ '^[0-9a-f]{64}$'
           or coalesce(c ->> 'id', '') = '' or v_at is null or v_at > now() + interval '5 minutes'
           or (dir <> 'outgoing' and not coalesce((cfg ->> 'incoming')::boolean, true))
           or exists (select 1 from public.call_logs where user_id = me and device_id = p_device_id and device_call_id = c ->> 'id') then
            ignored := ignored + 1;
            continue;
        end if;
        select l.id into lead from public.leads l
        where l.institution_id = inst and l.deleted_at is null and l.merged_into is null
          and (l.phone_hash = c ->> 'hash' or l.alt_phone_hash = c ->> 'hash' or (c ->> 'hash') = any (l.extra_phone_hashes))
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
        order by l.updated_at desc limit 1;
        if lead is null then
            if coalesce((cfg ->> 'hold_calls')::boolean, true)
               and v_at > now() - make_interval(days => greatest(coalesce((cfg ->> 'hold_days')::int, 15), 1)) then
                insert into public.held_calls (institution_id, user_id, device_id, device_call_id, phone_hash, direction, duration_sec,
                    called_at, sim_label)
                values (inst, me, p_device_id, c ->> 'id', c ->> 'hash', dir, (c ->> 'duration_sec')::int, v_at, left(c ->> 'sim', 60))
                on conflict do nothing;
                held := held + 1;
            else
                ignored := ignored + 1;
            end if;
            continue;
        end if;
        -- a hand-written call by me within ±10 minutes takes the phone's details
        select id into hand from public.call_logs
        where lead_id = lead and user_id = me and device_call_id is null and channel = 'phone' and deleted_at is null
          and called_at between v_at - interval '10 minutes' and v_at + interval '10 minutes'
        order by abs(extract(epoch from called_at - v_at)) limit 1;
        if hand is not null then
            update public.call_logs set device_id = p_device_id, device_call_id = c ->> 'id', duration_sec = (c ->> 'duration_sec')::int,
                direction = dir, sim_label = left(c ->> 'sim', 60), phone_verified = true
            where id = hand;
            matched := matched + 1;
            continue;
        end if;
        insert into public.call_logs (institution_id, lead_id, user_id, called_at, outcome, duration_sec, direction, source, channel,
            device_id, device_call_id, sim_label, phone_verified)
        values (inst, lead, me, v_at,
            private.phone_outcome(dir, (c ->> 'duration_sec')::int, coalesce((cfg ->> 'connected_min_sec')::int, 5)),
            (c ->> 'duration_sec')::int, dir, 'phone', 'phone', p_device_id, c ->> 'id', left(c ->> 'sim', 60), true)
        on conflict (user_id, device_id, device_call_id) where device_call_id is not null do nothing;
        added := added + 1;
    end loop;
    return jsonb_build_object('added', added, 'matched', matched, 'held', held, 'ignored', ignored);
end
$$;

create or replace function public.team_lost(p_from date, p_to date, p_limit integer default 300)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text;
    t0 timestamptz;
    t1 timestamptz;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    perform private.check_period(p_from, p_to);
    tz := private.inst_tz(inst);
    t0 := p_from::timestamp at time zone tz;
    t1 := (p_to + 1)::timestamp at time zone tz;
    return (
        with moves as (
            select h.id, h.changed_by, h.changed_at, h.note, l.id as lead_id, l.name as lead, ls.kind <> 'lost' as reopened,
                rs.name as reason, rs.name_bn as reason_bn
            from public.lead_stage_history h
            join public.pipeline_stages st on st.id = h.to_stage_id and st.kind = 'lost'
            join public.leads l on l.id = h.lead_id
            join public.pipeline_stages ls on ls.id = l.stage_id
            left join public.lost_reasons rs on rs.id = l.lost_reason_id
            where h.institution_id = inst and h.changed_at >= t0 and h.changed_at < t1 and h.changed_by is not null
              and public.can_see_activity(h.changed_by)
              and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
        )
        select jsonb_build_object('total', (select count(*) from moves),
            'shown', least((select count(*) from moves), greatest(coalesce(p_limit, 300), 1)),
            'rows', coalesce((select jsonb_agg(jsonb_build_object('user_id', x.changed_by, 'name', coalesce(pr.full_name, '—'),
                    'lead_id', x.lead_id, 'lead', x.lead, 'at', x.changed_at, 'note', x.note, 'reason', x.reason, 'reason_bn', x.reason_bn,
                    'reopened', x.reopened) order by x.changed_at desc)
                from (select * from moves order by changed_at desc limit greatest(coalesce(p_limit, 300), 1)) x
                left join public.profiles pr on pr.id = x.changed_by), '[]'))
    );
end
$$;

create or replace function public.template_context(p_lead_id uuid)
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
    ins jsonb;
    me public.profiles;
    inst_name text;
    pt uuid;
    gate_wa jsonb := '{"allow": true}';
    gate_sms jsonb := '{"allow": true}';
    course record;
    batch record;
    neg public.lead_negotiations;
    fee_course uuid;
    fee_items jsonb;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    select * into l from public.leads x where x.id = p_lead_id and x.institution_id = inst and x.deleted_at is null
        and x.merged_into is null
        and public.lead_visible(inst, x.assigned_to, x.created_by, x.course_ids, x.deleted_at, x.merged_into, x.banked_at, x.branch_id);
    if l.id is null then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    cfg := private.setting(inst, 'message_templates');
    ins := coalesce(cfg -> 'institute', '{}');
    select * into me from public.profiles where id = auth.uid();
    select coalesce(nullif(btrim(i.name), ''), '') into inst_name from public.institutions i where i.id = inst;
    -- the admitted course first, else the course in the pipeline, else the first one asked about
    fee_course := coalesce(l.admitted_course_id, l.pipeline_course_id, l.course_ids[1]);
    select c.name, c.name_bn into course from public.courses c
    where c.id = fee_course and c.institution_id = inst;
    select b.name, b.start_date into batch from public.batches b where b.id = l.admitted_batch_id and b.institution_id = inst;
    -- the fee list: a locked negotiation's lines, else the course's own fee lines (admission-time money only)
    select * into neg from public.lead_negotiations n
    where n.lead_id = l.id and n.course_id = fee_course and n.status = 'locked';
    if neg.id is not null and jsonb_typeof(neg.list_items) = 'array' then
        fee_items := (select coalesce(jsonb_agg(jsonb_build_object('name', e ->> 'name', 'amount', (e ->> 'amount')::numeric)), '[]')
                      from jsonb_array_elements(neg.list_items) e);
    else
        fee_items := (select coalesce(jsonb_agg(jsonb_build_object('name', f.name, 'amount', f.amount) order by f.sort_order, f.name), '[]')
                      from public.course_fees f where f.course_id = fee_course and f.institution_id = inst and f.is_active);
    end if;
    if l.phone is not null then
        pt := private.contact_point(inst, 'phone', l.phone, false);
        if pt is not null then
            gate_wa := private.can_message(inst, pt, 'whatsapp', 'transactional', now());
            gate_sms := private.can_message(inst, pt, 'sms', 'transactional', now());
        end if;
    end if;
    return jsonb_build_object(
        'lead', jsonb_build_object('id', l.id, 'name', l.name, 'phone', l.phone, 'whatsapp_number', l.whatsapp_number,
            'whatsapp_username', l.whatsapp_username),
        'values', jsonb_build_object(
            'name', l.name,
            'first_name', split_part(btrim(l.name), ' ', 1),
            'course', course.name,
            'course_bn', coalesce(course.name_bn, course.name),
            'visit_at', (select v.planned_at from public.lead_visits v where v.lead_id = l.id and v.status = 'planned'
                         order by v.planned_at limit 1),
            'next_call_at', l.next_follow_up_at,
            'my_name', coalesce(nullif(btrim(me.full_name), ''), ''),
            'my_phone', coalesce(me.whatsapp_number, ''),
            'institute', coalesce(nullif(btrim(ins ->> 'name'), ''), inst_name),
            'address', coalesce(ins ->> 'address', ''),
            'map_link', coalesce(ins ->> 'map_link', ''),
            'office_phone', coalesce(ins ->> 'phone', ''),
            'time_zone', (select i.time_zone from public.institutions i where i.id = inst),
            'batch', batch.name,
            'batch_start', batch.start_date,
            'fee_items', fee_items,
            'full_fee', l.fee_full,
            'discount', l.fee_discount,
            'final_fee', l.fee_final,
            'paid', case when l.fee_paid > 0 then l.fee_paid end,
            'fee_due', case when l.admitted_at is not null and l.cancelled_at is null then l.fee_due end,
            'papers_missing', (select coalesce(jsonb_agg(coalesce(nullif(p.name_bn, ''), p.name) order by p.sort_order, p.name), '[]')
                from public.admission_papers p
                where p.institution_id = inst and p.is_active and p.is_required
                  and (cardinality(p.course_ids) = 0 or p.course_ids && private.paper_courses(l.id, null))
                  and not exists (select 1 from public.lead_papers lp where lp.lead_id = l.id and lp.paper_id = p.id)),
            'papers_missing_en', (select coalesce(jsonb_agg(p.name order by p.sort_order, p.name), '[]')
                from public.admission_papers p
                where p.institution_id = inst and p.is_active and p.is_required
                  and (cardinality(p.course_ids) = 0 or p.course_ids && private.paper_courses(l.id, null))
                  and not exists (select 1 from public.lead_papers lp where lp.lead_id = l.id and lp.paper_id = p.id)),
            'student_id', case when l.cancelled_at is null then l.student_ref end,
            'section', (select s.name from public.batch_sections s where s.id = l.admitted_section_id)),
        'consent', jsonb_build_object('whatsapp', gate_wa, 'sms', gate_sms));
end
$$;

create or replace function public.templates_list(p_channel text default null, p_lead_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    me uuid := auth.uid();
    cfg jsonb;
    courses uuid[];
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    cfg := private.setting(inst, 'message_templates');
    if p_lead_id is not null then
        select l.course_ids || coalesce(array[l.pipeline_course_id], '{}') into courses from public.leads l
        where l.id = p_lead_id and l.institution_id = inst
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id);
        if not found then
            raise exception 'Lead not found.' using errcode = 'P0002';
        end if;
    end if;
    return jsonb_build_object(
        'enabled', coalesce((cfg ->> 'enabled')::boolean, true),
        'tap', coalesce(cfg ->> 'tap', 'sheet'),
        'can_use', private.can_use_templates(inst, me),
        'can_manage', public.has_permission('settings.manage'),
        'settings', case when public.has_permission('settings.manage') then cfg end,
        'templates', case when private.can_use_templates(inst, me) or public.has_permission('settings.manage') then
            coalesce((select jsonb_agg(private.template_row(t) order by
                    case when p_lead_id is null then 0 else -t.use_count end, not t.is_shared, t.sort_order, lower(t.name))
                from public.message_templates t
                where t.institution_id = inst and (t.is_shared or t.owner_id = me)
                  and (p_lead_id is null or (t.is_active
                       and (p_channel is null or p_channel = any (t.channels))
                       and (cardinality(t.course_ids) = 0 or t.course_ids && courses)))), '[]')
            else '[]' end);
end
$$;

create or replace function public.test_candidates_add(p_test_id uuid, p_lead_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    t public.admission_tests := private.test_manage(p_test_id);
    l public.leads;
    v_next integer;
    n integer := 0;
begin
    if t.status <> 'draft' then
        raise exception 'The merit list is published. Unpublish it to add candidates.' using errcode = '55000';
    end if;
    select coalesce(max(substring(admit_card_no from length(t.card_prefix) + 1)::int), 0) into v_next
    from public.test_marks where test_id = t.id and substring(admit_card_no from length(t.card_prefix) + 1) ~ '^[0-9]{1,9}$';
    for l in select * from public.leads where id = any (p_lead_ids) and institution_id = inst
             and deleted_at is null and merged_into is null order by name, id loop
        if not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
            raise exception 'Lead not found.' using errcode = 'P0002';
        end if;
        continue when exists (select 1 from public.test_marks where test_id = t.id and lead_id = l.id);
        v_next := v_next + 1;
        insert into public.test_marks (institution_id, test_id, lead_id, admit_card_no)
        values (inst, t.id, l.id, t.card_prefix || lpad(v_next::text, 4, '0'));
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, l.id, auth.uid(), 'test_registered', jsonb_build_object('test_id', t.id, 'test', t.name,
            'admit_card_no', t.card_prefix || lpad(v_next::text, 4, '0')));
        n := n + 1;
    end loop;
    if t.capacity is not null and (select count(*) from public.test_marks where test_id = t.id) > t.capacity
       or jsonb_array_length(t.rooms) > 0
          and (select count(*) from public.test_marks where test_id = t.id and slot_id is null) > (select sum((r ->> 'seats')::int) from jsonb_array_elements(t.rooms) r) then
        raise exception 'The test is full.' using errcode = '55000';
    end if;
    perform private.test_seat(t.id);
    return n;
end
$$;

create or replace function public.test_get(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    t public.admission_tests;
    v_merit jsonb;
begin
    select * into t from public.admission_tests where id = p_id and institution_id = inst;
    if t.id is null or not public.is_active_member() then
        raise exception 'Test not found.' using errcode = 'P0002';
    end if;
    select list into v_merit from public.merit_lists where test_id = t.id and is_current;
    return private.test_row(t) || jsonb_build_object(
        'can_manage', public.has_permission('tests.manage') and public.can_write(),
        'can_mark', (public.has_permission('tests.marks_entry') or public.has_permission('tests.manage')) and public.can_write(),
        'candidates', coalesce((select jsonb_agg(jsonb_build_object('lead_id', m.lead_id, 'lead', l.name, 'phone', l.phone,
                'admit_card_no', m.admit_card_no, 'room', m.room, 'marks', m.marks, 'absent', m.absent,
                'slot_at', sl.starts_at, 'self_booked', m.self_booked, 'answer', oa.answer,
                'rank', r.rank, 'status', x ->> 'status', 'wait_no', (x ->> 'wait_no')::int)
                order by r.rank nulls last, length(m.admit_card_no), m.admit_card_no)
            from public.test_marks m
            join public.leads l on l.id = m.lead_id
            left join public.test_slots sl on sl.id = m.slot_id
            left join public.offer_answers oa on oa.test_id = m.test_id and oa.lead_id = m.lead_id
            left join private.test_rank(t.id) r on r.lead_id = m.lead_id
            left join lateral (select y from jsonb_array_elements(coalesce(v_merit, '[]')) y where y ->> 'lead_id' = m.lead_id::text) z(x) on true
            where m.test_id = t.id
              and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)), '[]'));
end
$$;

create or replace function public.today_visits()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    day_end timestamptz := (((now() at time zone tz)::date + 1)::timestamp) at time zone tz;
begin
    if not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return coalesce((
        select jsonb_agg(jsonb_build_object('lead_id', l.id, 'name', l.name, 'phone', l.phone, 'at', v.planned_at,
                                            'late', v.planned_at < now(), 'note', v.note) order by v.planned_at)
        from public.lead_visits v join public.leads l on l.id = v.lead_id
        where v.institution_id = inst and v.status = 'planned' and v.planned_at < day_end
          and l.deleted_at is null and l.merged_into is null
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)), '[]');
end
$$;

create or replace function public.touch_lead(p_lead_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
    insert into public.lead_views (institution_id, user_id, lead_id)
    select l.institution_id, auth.uid(), l.id from public.leads l
    where l.id = p_lead_id and l.institution_id = public.current_institution_id() and public.is_active_member()
      and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
    on conflict (user_id, lead_id) do update set viewed_at = now()
$$;

create or replace function public.update_lead(p_id uuid, p_changes jsonb, p_version integer,
    p_course_ids uuid[] default null, p_tag_ids uuid[] default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    bad text;
    sets text;
begin
    select * into l from public.leads where id = p_id and institution_id = inst for update;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'This lead no longer exists.' using errcode = 'P0002';
    end if;
    if not public.can_edit_lead(inst, l.assigned_to) then
        raise exception 'You cannot change this lead.' using errcode = '42501';
    end if;
    if l.version <> p_version then
        return jsonb_build_object('conflict', true, 'current', to_jsonb(l) - 'institution_id',
            'by', (select p.full_name from public.lead_activity a join public.profiles p on p.id = a.user_id
                   where a.lead_id = p_id order by a.created_at desc, a.id desc limit 1));
    end if;
    select string_agg(k, ', ') into bad from jsonb_object_keys(p_changes) k where not k = any (private.lead_writable_columns());
    if bad is not null then
        raise exception 'Unknown field: %', bad using errcode = '22023';
    end if;
    if p_changes ? 'stage_id' and (select kind from public.pipeline_stages where id = (p_changes ->> 'stage_id')::uuid) <> 'open' then
        raise exception 'Admitted and Not Now are set from the lead page.' using errcode = '22023';
    end if;
    perform private.lead_check_refs(inst, p_changes);
    select string_agg(format('%I = r.%I', k, k), ', ') into sets from jsonb_object_keys(p_changes) k;
    if sets is not null then
        execute format('update public.leads t set %s from jsonb_populate_record(null::public.leads, $1) r where t.id = $2', sets)
            using p_changes, p_id;
    end if;
    if p_course_ids is not null then
        perform private.lead_set_courses(inst, p_id, p_course_ids, true);
    end if;
    if p_tag_ids is not null then
        perform private.lead_set_tags(inst, p_id, p_tag_ids);
    end if;
    return jsonb_build_object('ok', true, 'version', (select version from public.leads where id = p_id));
end
$$;

create or replace function public.waitlist_close(p_id uuid, p_status text, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    e public.waitlist_entries;
    l public.leads;
begin
    if not public.can_mark_admitted() then
        raise exception 'You can''t change the waitlist.' using errcode = '42501';
    end if;
    if p_status not in ('removed', 'declined') then
        raise exception 'Unknown status.' using errcode = '22023';
    end if;
    select * into e from public.waitlist_entries where id = p_id and institution_id = inst for update;
    if e.id is null or e.status not in ('waiting', 'offered') then
        raise exception 'This entry is no longer on the waitlist.' using errcode = 'P0002';
    end if;
    select * into l from public.leads where id = e.lead_id;
    if not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'This entry is no longer on the waitlist.' using errcode = 'P0002';
    end if;
    update public.waitlist_entries set status = p_status, closed_at = now(), closed_by = auth.uid(),
        close_note = nullif(left(btrim(coalesce(p_note, '')), 300), '')
    where id = e.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, e.lead_id, auth.uid(), 'waitlist_' || p_status, jsonb_build_object('batch_id', e.batch_id, 'note', p_note));
    if e.status = 'offered' and e.batch_id is not null then
        perform private.waitlist_offer_next(e.batch_id);
    end if;
end
$$;

create or replace function public.waitlist_list(p_year_id uuid default null, p_course_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return jsonb_build_object('can_edit', public.can_mark_admitted(),
        'rows', coalesce((select jsonb_agg(private.waitlist_row(e)
                order by c.sort_order, c.name, b.name nulls last, e.status desc, e.priority desc, e.added_at, e.id)
            from public.waitlist_entries e
            join public.leads l on l.id = e.lead_id
            left join public.courses c on c.id = e.course_id
            left join public.batches b on b.id = e.batch_id
            where e.institution_id = inst and e.status in ('waiting', 'offered')
              and (p_year_id is null or e.academic_year_id is not distinct from p_year_id)
              and (p_course_id is null or e.course_id = p_course_id)
              and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)), '[]'));
end
$$;

create or replace function public.whatsapp_log(p_from date, p_to date, p_kind text default 'all', p_before timestamptz default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    rows jsonb;
    summary jsonb;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if coalesce(p_kind, 'all') not in ('all', 'calls', 'messages') then
        raise exception 'Unknown kind.' using errcode = '22023';
    end if;
    with base as (
        select c.*, l.name as lead_name, coalesce(l.phone, l.whatsapp_number, '@' || l.whatsapp_username) as contact
        from public.call_logs c
        join public.leads l on l.id = c.lead_id
        where c.institution_id = inst and c.channel = 'whatsapp' and c.deleted_at is null
          and c.called_at >= (p_from::timestamp at time zone tz) and c.called_at < ((p_to + 1)::timestamp at time zone tz)
          and l.deleted_at is null and l.merged_into is null
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
          and (coalesce(p_kind, 'all') = 'all' or (p_kind = 'messages') = (c.media = 'message'))
    )
    select
        (select coalesce(jsonb_agg(jsonb_build_object(
                'id', b.id, 'at', b.called_at, 'lead_id', b.lead_id, 'lead', b.lead_name, 'contact', b.contact,
                'user', private.person_name(b.user_id), 'direction', b.direction, 'media', b.media, 'outcome', b.outcome,
                'duration_sec', b.duration_sec, 'notes', b.notes,
                'can_delete', b.source = 'app' and b.device_call_id is null and private.can_delete_entry(b.user_id, b.created_at))
                order by b.called_at desc, b.id), '[]')
         from (select * from base where p_before is null or called_at < p_before order by called_at desc, id limit 40) b),
        jsonb_build_object(
            'calls', (select count(*) from base where media <> 'message'),
            'connected', (select count(*) from base where media <> 'message' and outcome = 'connected'),
            'messages', (select count(*) from base where media = 'message'))
    into rows, summary;
    return jsonb_build_object('rows', rows, 'summary', summary);
end
$$;

create or replace function public.workflow_bulk(p_ids uuid[], p_step text, p_dry boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    steps jsonb := private.wf_steps(inst);
    s jsonb;
    l public.leads;
    miss jsonb;
    ready uuid[] := '{}';
    n_already integer := 0;
    n_skipped integer := 0;
    reasons jsonb := '{}';
    k text;
    v_id uuid;
begin
    select x into s from jsonb_array_elements(steps) x where x ->> 'key' = p_step;
    if s is null then
        raise exception 'Unknown step.' using errcode = '22023';
    end if;
    if not public.can_write() or not private.wf_actor(inst, auth.uid(), s) then
        raise exception 'The Admission Officer does these steps.' using errcode = '42501';
    end if;
    if cardinality(coalesce(p_ids, '{}')) > 500 then
        raise exception 'At most 500 at a time.' using errcode = '22023';
    end if;
    foreach v_id in array coalesce(p_ids, '{}') loop
        select * into l from public.leads where id = v_id and institution_id = inst;
        if l.id is null or l.deleted_at is not null or l.merged_into is not null or l.admitted_at is null
           or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
            n_skipped := n_skipped + 1;
        elsif exists (select 1 from public.lead_workflow_steps w where w.lead_id = l.id and w.step_key = p_step) then
            n_already := n_already + 1;
        else
            miss := private.wf_check(l.id, s, steps);
            if jsonb_array_length(miss) = 0 then
                ready := ready || l.id;
            else
                k := miss -> 0 ->> 'kind';
                reasons := reasons || jsonb_build_object(k, coalesce((reasons ->> k)::int, 0) + 1);
            end if;
        end if;
    end loop;
    if not p_dry then
        foreach v_id in array ready loop
            perform public.workflow_do(v_id, p_step, null, '{}');
        end loop;
    end if;
    return jsonb_build_object('ready', cardinality(ready), 'already', n_already, 'skipped', n_skipped, 'blocked', reasons,
        'applied', not p_dry);
end
$$;

create or replace function public.workflow_card(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    steps jsonb;
    cfg jsonb;
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    cfg := private.wf_cfg(inst);
    steps := private.wf_steps(inst);
    return jsonb_build_object(
        'enabled', jsonb_array_length(steps) > 0,
        'admitted', l.admitted_at is not null,
        'confirmed_at', l.wf_confirmed_at,
        'can_act', public.can_officer(),
        'external_ids', coalesce((
            select jsonb_agg(jsonb_build_object('key', e ->> 'key', 'label', e ->> 'label', 'label_bn', e ->> 'label_bn',
                    'value', (select x.value from public.lead_external_ids x where x.lead_id = l.id and x.key = e ->> 'key')))
            from jsonb_array_elements(coalesce(cfg -> 'external_ids', '[]')) e), '[]'),
        'steps', coalesce((
            select jsonb_agg(jsonb_build_object('key', s ->> 'key', 'label', s ->> 'label', 'label_bn', s ->> 'label_bn',
                    'icon', s ->> 'icon', 'undo_reason', coalesce((s ->> 'undo_reason')::boolean, true),
                    'needs_ids', coalesce((select jsonb_agg(r ->> 'id') from jsonb_array_elements(coalesce(s -> 'requires', '[]')) r
                                           where r ->> 'kind' = 'external_id'), '[]'),
                    'done_at', w.done_at, 'done_by', p.full_name, 'note', w.note,
                    'missing', case when w.id is null then private.wf_check(l.id, s, steps) else '[]' end,
                    'can_act', private.wf_actor(inst, auth.uid(), s) and public.can_write())
                order by i)
            from jsonb_array_elements(steps) with ordinality e(s, i)
            left join public.lead_workflow_steps w on w.lead_id = l.id and w.step_key = s ->> 'key'
            left join public.profiles p on p.id = w.done_by), '[]'));
end
$$;

create or replace function private.rule_do(r public.rules, p_lead uuid, a jsonb, p_dry boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := r.institution_id;
    l public.leads;
    ty text := a ->> 'type';
    kind text;
    who uuid;
    tm uuid[];
    t public.message_templates;
    pt uuid;
    gate jsonb;
    phone text;
    body text;
    s public.sms_senders;
    prov uuid;
    bid uuid;
    course text;
    tok text;
    host text;
    stage text;
    texts jsonb;
    lim integer := coalesce((r.limits ->> 'max_messages')::int, 500);
    today date := (now() at time zone private.inst_tz(r.institution_id))::date;
    ok text := case when p_dry then 'would' else 'done' end;
begin
    select * into l from public.leads where id = p_lead;
    select st.kind, st.name into kind, stage from public.pipeline_stages st where st.id = l.stage_id;

    if ty = 'next_call' then
        if kind in ('won', 'cancelled') then
            return private.rule_step(ty, 'skipped', 'closed', null);
        end if;
        if not p_dry then
            perform private.schedule_follow_up(inst, l.id, private.rule_due(inst, a), a ->> 'note', case when kind = 'lost' then 'revive' end, null);
        end if;
        return private.rule_step(ty, ok, null, to_char(private.rule_due(inst, a) at time zone private.inst_tz(inst), 'YYYY-MM-DD HH24:MI'));

    elsif ty = 'stage' then
        if kind <> 'open' then
            return private.rule_step(ty, 'skipped', 'closed', null);
        end if;
        if l.stage_id = (a ->> 'stage_id')::uuid then
            return private.rule_step(ty, 'skipped', 'same', null);
        end if;
        select st.name into stage from public.pipeline_stages st
        where st.id = (a ->> 'stage_id')::uuid and st.institution_id = inst and st.kind = 'open' and st.is_active;
        if stage is null then
            return private.rule_step(ty, 'error', 'stage_gone', null);
        end if;
        if not p_dry then
            update public.leads set stage_id = (a ->> 'stage_id')::uuid where id = l.id;
        end if;
        return private.rule_step(ty, ok, null, stage);

    elsif ty = 'assign' then
        if not coalesce((private.assignment_policy(inst) ->> 'enabled')::boolean, true) then
            return private.rule_step(ty, 'skipped', 'assign_off', null);
        end if;
        if a ->> 'to' = 'user' then
            who := (select m.user_id from public.memberships m where m.institution_id = inst and m.status = 'active'
                    and m.user_id = (a ->> 'user_id')::uuid);
        else
            select array_agg(tmm.user_id order by tmm.user_id) into tm
            from public.team_members tmm join public.memberships m on m.institution_id = tmm.institution_id and m.user_id = tmm.user_id
            join public.teams g on g.id = tmm.team_id
            where tmm.team_id = (a ->> 'team_id')::uuid and tmm.institution_id = inst and tmm.valid_to is null
              and m.status = 'active' and g.archived_at is null and private.user_sees_branch(inst, m.user_id, l.branch_id);
            if coalesce(cardinality(tm), 0) > 0 then
                if a ->> 'to' = 'round_robin' then
                    who := tm[(r.rr_index % cardinality(tm)) + 1];
                    if not p_dry then
                        update public.rules set rr_index = rr_index + 1 where id = r.id;
                    end if;
                else
                    select u into who from unnest(tm) u
                    order by (select count(*) from public.leads x join public.pipeline_stages xs on xs.id = x.stage_id
                              where x.institution_id = inst and x.assigned_to = u and x.deleted_at is null and xs.kind = 'open'), u
                    limit 1;
                end if;
            end if;
        end if;
        -- never to somebody who could not open it (D385)
        if who is null or not private.user_sees_branch(inst, who, l.branch_id) then
            return private.rule_step(ty, 'error', 'nobody', null);
        end if;
        if l.assigned_to = who then
            return private.rule_step(ty, 'skipped', 'same', private.person_name(who));
        end if;
        if not p_dry then
            update public.leads set assigned_to = who, assignment_method = 'rule' where id = l.id;
        end if;
        return private.rule_step(ty, ok, null, private.person_name(who));

    elsif ty in ('tag_add', 'tag_remove') then
        if not exists (select 1 from public.tags g where g.id = (a ->> 'tag_id')::uuid and g.institution_id = inst) then
            return private.rule_step(ty, 'error', 'tag_gone', null);
        end if;
        if (ty = 'tag_add') = exists (select 1 from public.lead_tags x where x.lead_id = l.id and x.tag_id = (a ->> 'tag_id')::uuid) then
            return private.rule_step(ty, 'skipped', 'same', (select name from public.tags where id = (a ->> 'tag_id')::uuid));
        end if;
        if not p_dry then
            if ty = 'tag_add' then
                insert into public.lead_tags (lead_id, tag_id, institution_id) values (l.id, (a ->> 'tag_id')::uuid, inst)
                on conflict do nothing;
            else
                delete from public.lead_tags where lead_id = l.id and tag_id = (a ->> 'tag_id')::uuid;
            end if;
        end if;
        return private.rule_step(ty, ok, null, (select name from public.tags where id = (a ->> 'tag_id')::uuid));

    elsif ty = 'field' then
        if a ->> 'key' = 'rating' then
            if l.rating is not distinct from a ->> 'value' then
                return private.rule_step(ty, 'skipped', 'same', null);
            end if;
            if not p_dry then
                update public.leads set rating = a ->> 'value' where id = l.id;
            end if;
        else
            if not exists (select 1 from public.custom_field_defs f where f.institution_id = inst and f.entity = 'lead'
                           and f.key = a ->> 'key' and f.archived_at is null) then
                return private.rule_step(ty, 'error', 'field_gone', null);
            end if;
            if l.custom ->> (a ->> 'key') is not distinct from a ->> 'value' then
                return private.rule_step(ty, 'skipped', 'same', null);
            end if;
            if not p_dry then
                update public.leads set custom = custom || jsonb_build_object(a ->> 'key', a -> 'value') where id = l.id;
            end if;
        end if;
        return private.rule_step(ty, ok, null, a ->> 'value');

    elsif ty in ('sms', 'email', 'self_link') then
        if ty = 'self_link' then
            -- the applicant's own page (D355): the same link staff send, by SMS, as a service message
            host := (select value from private.platform_config where key = 'web_host');
            if host is null or not private.module_enabled(inst, 'self_service') then
                return private.rule_step(ty, 'error', 'self_off', null);
            end if;
            if l.cancelled_at is not null or (l.admitted_at is not null and l.admitted_at < now() - interval '30 days') then
                return private.rule_step(ty, 'skipped', 'closed', null);
            end if;
            -- a new link would switch off the one the family already has
            if exists (select 1 from public.self_service_links k where k.institution_id = inst and k.lead_id = l.id
                       and k.for_phone is null and k.revoked_at is null and k.expires_at > now()) then
                return private.rule_step(ty, 'skipped', 'has_link', null);
            end if;
            tok := private.random_token();
            t.category := 'transactional';
            t.body := left((select coalesce(nullif(btrim(private.setting(inst, 'branding') ->> 'short_name'), ''), i.name)
                            from public.institutions i where i.id = inst), 60) || ': আপনার আবেদনের পাতা https://' || host || '/a/';
        else
            select * into t from public.message_templates m
            where m.id = nullif(a ->> 'template_id', '')::uuid and m.institution_id = inst and m.is_active and ty = any (m.channels);
            if t.id is null then
                return private.rule_step(ty, 'error', 'template_gone', null);
            end if;
        end if;
        if r.msg_day = today and r.msg_count >= lim then
            return private.rule_step(ty, 'skipped', 'day_limit', t.name);
        end if;
        select c.name into course from public.courses c where c.id = coalesce(l.admitted_course_id, l.pipeline_course_id, l.course_ids[1]);
        body := private.sms_fill(t.body, l.name, course, stage, l.student_ref,
            case when l.admitted_at is not null then l.fee_due end, private.person_name(l.assigned_to),
            (select coalesce(p.phone, p.whatsapp_number) from public.profiles p where p.id = l.assigned_to));
        if ty = 'self_link' then
            body := t.body || tok;
        end if;
        if ty in ('sms', 'self_link') then
            prov := private.sms_ready(inst);
            if prov is null or not coalesce((private.sms_cfg(inst) ->> 'enabled')::boolean, false)
               or not private.module_enabled(inst, 'sms') then
                return private.rule_step(ty, 'error', 'sms_off', t.name);
            end if;
            select * into s from public.sms_senders where institution_id = inst and provider_id = prov and is_active
            order by is_default desc, created_at limit 1;
            if s.id is null then
                return private.rule_step(ty, 'error', 'sms_off', t.name);
            end if;
            phone := coalesce(public.bd_mobile(l.phone), public.bd_mobile(l.alt_phone));
            if phone is null then
                return private.rule_step(ty, 'skipped', 'no_number', t.name);
            end if;
            if p_dry then
                gate := jsonb_build_object('reason', private.sms_gate_peek(inst, phone));
                pt := private.contact_point(inst, 'phone', phone, false);
                if ty = 'self_link' and (pt is not null or gate ->> 'reason' is distinct from 'blocked') then
                    -- the page is a service message, so the rules for promotion do not count
                    gate := case when pt is null then '{}'
                                 else private.can_message(inst, pt, 'sms', 'transactional', now()) end;
                end if;
                if gate ->> 'reason' is not null then
                    return private.rule_step(ty, 'skipped', gate ->> 'reason', t.name);
                end if;
                return private.rule_step(ty, ok, null, t.name);
            end if;
            pt := private.contact_point(inst, 'phone', phone, true);
            gate := private.message_reserve(inst, pt, 'sms', private.email_class(t.category), 'automation', r.id::text, 'rule', now());
            if not coalesce((gate ->> 'allow')::boolean, false) then
                return private.rule_step(ty, 'skipped', coalesce(gate ->> 'reason', 'blocked'), t.name);
            end if;
            body := left(body, 1600);
            if ty = 'self_link' then
                insert into public.self_service_links (institution_id, lead_id, token_hash, expires_at)
                values (inst, l.id, private.sha256_hex(tok),
                    now() + make_interval(days => (private.self_cfg(inst) ->> 'expiry_days')::int));
            end if;
            select b.id into bid from public.sms_batches b
            where b.rule_id = r.id and b.status = 'sending' and b.provider_id = prov and b.sender_ref = s.id
              and b.created_at >= (today::timestamp at time zone private.inst_tz(inst))
            order by b.created_at desc limit 1;
            if bid is null then
                insert into public.sms_batches (institution_id, audience, name, message, sender_ref, sender_text, sender_kind, provider_id, rule_id)
                values (inst, 'rule', left(r.name, 80), left(t.body, 1000), s.id, s.sender_id, s.kind, prov, r.id)
                returning id into bid;
            end if;
            insert into public.sms_messages (institution_id, batch_id, lead_id, name, phone, body, parts, ledger_id, not_before)
            values (inst, bid, l.id, left(l.name, 120), phone, body, public.sms_parts(body), (gate ->> 'ledger_id')::bigint,
                nullif(gate ->> 'not_before', '')::timestamptz);
            update public.sms_batches set total = total + 1 where id = bid;
        else
            prov := private.email_ready(inst);
            if prov is null or not coalesce((private.email_cfg(inst) ->> 'enabled')::boolean, false) then
                return private.rule_step(ty, 'error', 'email_off', t.name);
            end if;
            phone := private.email_norm(l.email);
            if phone is null then
                return private.rule_step(ty, 'skipped', 'no_email', t.name);
            end if;
            if exists (select 1 from public.email_suppressions x where x.institution_id = inst and x.email = phone
                       and (x.until is null or x.until > now())) then
                return private.rule_step(ty, 'skipped', 'bounced', t.name);
            end if;
            pt := private.contact_point(inst, 'email', phone, not p_dry);
            if p_dry then
                gate := case when pt is null then jsonb_build_object('allow', true)
                             else private.can_message(inst, pt, 'email', private.email_class(t.category), now()) end;
                if not coalesce((gate ->> 'allow')::boolean, false) then
                    return private.rule_step(ty, 'skipped', coalesce(gate ->> 'reason', 'blocked'), t.name);
                end if;
                return private.rule_step(ty, ok, null, t.name);
            end if;
            gate := private.message_reserve(inst, pt, 'email', private.email_class(t.category), 'automation', r.id::text, 'rule', now());
            if not coalesce((gate ->> 'allow')::boolean, false) then
                return private.rule_step(ty, 'skipped', coalesce(gate ->> 'reason', 'blocked'), t.name);
            end if;
            insert into public.email_messages (institution_id, lead_id, template_id, provider_id, category, to_email, subject, body,
                ledger_id, not_before)
            values (inst, l.id, t.id, prov, t.category, phone, left(coalesce(nullif(btrim(t.subject), ''), t.name), 150), left(body, 20000),
                (gate ->> 'ledger_id')::bigint, nullif(gate ->> 'not_before', '')::timestamptz);
        end if;
        if not p_dry then
            update public.rules set msg_count = case when msg_day = today then msg_count + 1 else 1 end, msg_day = today where id = r.id;
            update public.message_templates set use_count = use_count + 1, last_used_at = now() where id = t.id;
        end if;
        return private.rule_step(ty, ok, null, t.name);

    elsif ty in ('notify', 'escalate') then
        if ty = 'escalate' or a ->> 'to' = 'team_lead' then
            if l.assigned_to is null then
                return private.rule_step(ty, 'error', 'no_owner', null);
            end if;
            tm := array_remove(array[private.rule_team_lead(inst, l.assigned_to)], null);
            if cardinality(tm) = 0 then
                return private.rule_step(ty, 'error', 'no_team_lead', null);
            end if;
        elsif a ->> 'to' = 'owner' then
            if l.assigned_to is null then
                return private.rule_step(ty, 'error', 'no_owner', null);
            end if;
            tm := array[l.assigned_to];
        elsif a ->> 'to' = 'user' then
            tm := array(select m.user_id from public.memberships m where m.institution_id = inst and m.status = 'active'
                        and m.user_id = (a ->> 'user_id')::uuid);
        else
            tm := array(select m.user_id from public.memberships m where m.institution_id = inst and m.status = 'active'
                        and m.role_key in ('owner', 'admin'));
        end if;
        if coalesce(cardinality(tm), 0) = 0 then
            return private.rule_step(ty, 'error', 'nobody', null);
        end if;
        if not p_dry then
            texts := jsonb_build_object(
                'en', jsonb_build_object('title', '⚙️ ' || case when ty = 'escalate' then 'Needs you: ' else '' end || l.name,
                    'body', coalesce(nullif(btrim(a ->> 'text'), ''), 'Rule "' || r.name || '"')),
                'bn', jsonb_build_object('title', '⚙️ ' || case when ty = 'escalate' then 'আপনাকে দেখতে হবে: ' else '' end || l.name,
                    'body', coalesce(nullif(btrim(a ->> 'text'), ''), 'নিয়ম "' || r.name || '"')));
            perform private.notify_i18n(inst, u, 'rule_notify', texts, jsonb_build_object('lead_id', l.id, 'rule_id', r.id),
                'rule:' || r.id || ':' || l.id || ':' || u || ':' || extract(epoch from now())::bigint, ty = 'escalate')
            from unnest(tm) u;
        end if;
        return private.rule_step(ty, ok, null, (select string_agg(private.person_name(u), ', ') from unnest(tm) u));
    end if;
    return private.rule_step(ty, 'error', 'unknown', null);
exception when others then
    return private.rule_step(ty, 'error', 'failed', left(sqlerrm, 200));
end
$$;

create or replace function public.supervisor_tasks(p_user uuid default null, p_limit integer default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sup_require();
    who uuid := coalesce(p_user, auth.uid());
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    today date := (now() at time zone tz)::date;
    day_end_ timestamptz := ((today + 1)::timestamp at time zone tz);
    day_start timestamptz := (today::timestamp at time zone tz);
    golden integer := (private.supervisor_setting(inst) ->> 'golden_score')::int;
begin
    if not public.sup_can_see(who) then
        raise exception 'You cannot see this person.' using errcode = '42501';
    end if;
    return (with t as (
        select 1 as prio, 'follow_up' as kind, l.id, l.name, f.due_at as at, f.note as why, f.due_at < now() as late, l.course_ids, l.branch_id
        from public.follow_ups f join public.leads l on l.id = f.lead_id
        where f.institution_id = inst and f.status = 'pending' and f.due_at < day_end_ and f.due_at > now() - interval '14 days'
          and l.assigned_to = who and private.sup_open_lead(l)
        union all
        select 2, 'new', l.id, l.name, l.created_at, null, false, l.course_ids, l.branch_id
        from public.leads l
        where l.institution_id = inst and l.assigned_to = who and private.sup_open_lead(l)
          and coalesce(l.call_attempts, 0) = 0 and l.last_contacted_at is null and l.created_at > now() - interval '14 days'
        union all
        select 3, 'visit', l.id, l.name, v.planned_at, v.note, false, l.course_ids, l.branch_id
        from public.lead_visits v join public.leads l on l.id = v.lead_id
        where v.institution_id = inst and v.status = 'planned' and v.planned_at >= day_start and v.planned_at < day_end_
          and l.assigned_to = who and l.deleted_at is null
        union all
        select 4, 'golden', l.id, l.name, l.last_contacted_at, null, false, l.course_ids, l.branch_id
        from public.leads l
        left join public.lead_chances ch on ch.lead_id = l.id
        where l.institution_id = inst and l.assigned_to = who and private.sup_open_lead(l)
          and (coalesce(l.score, 0) >= golden or l.rating = 'hot' or ch.level = 'hot')
          and coalesce(l.last_contacted_at, l.created_at) < now() - interval '2 days'
          and not exists (select 1 from public.follow_ups f where f.lead_id = l.id and f.status = 'pending' and f.due_at > now())
    ), one as (
        -- a lead once, at its most important reason
        select distinct on (id) * from t
        where private.user_sees_courses(inst, auth.uid(), course_ids) and private.user_sees_branch(inst, auth.uid(), branch_id)
        order by id, prio, at
    )
    select coalesce(jsonb_agg(jsonb_build_object('kind', kind, 'lead_id', id, 'name', name, 'at', at, 'why', why, 'late', late,
                                                 'answer_hour', private.sup_answer_hour(id, tz))
                              order by prio, at nulls last), '[]')
    from (select * from one order by prio, at nulls last limit least(greatest(coalesce(p_limit, 50), 1), 200)) x);
end
$$;

drop function public.lead_visible(uuid, uuid, uuid, uuid[], timestamptz, uuid, timestamptz);

-- Nobody moves a lead to a branch they do not work in, or gives it to somebody who could not open it.
create function private.leads_branch()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.branch_id is null or auth.uid() is null or current_setting('app.lead_system_write', true) = 'on' then
        return new;
    end if;
    if (tg_op = 'INSERT' or new.branch_id is distinct from old.branch_id)
       and not private.user_sees_branch(new.institution_id, auth.uid(), new.branch_id) then
        raise exception 'Pick a branch you work in.' using errcode = '42501';
    end if;
    if new.assignment_method = 'manual' and (tg_op = 'INSERT' or new.assigned_to is distinct from old.assigned_to)
       and coalesce(current_setting('app.lead_reassign_bypass', true), '') <> 'on'
       and not private.user_sees_branch(new.institution_id, new.assigned_to, new.branch_id) then
        raise exception 'This person cannot see leads of this branch.' using errcode = '42501';
    end if;
    return new;
end
$$;

-- after leads_1_assign, which decides whose the lead is
create trigger leads_1_branch before insert or update of branch_id, assigned_to on public.leads
    for each row execute function private.leads_branch();

revoke all on function private.scope_branches(jsonb), private.user_sees_branch(uuid, uuid, uuid), private.leads_branch()
    from public, anon, authenticated;
