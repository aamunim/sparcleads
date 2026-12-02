-- 2-O: the WhatsApp calls screen (§2.41 6.3) and the WhatsApp report card (§2.41 6.7, the original
-- keys). Opens tracking (wa_opens, the funnel) waits for the back-from-WhatsApp sheet. Decision D126.

-- Whose WhatsApp entries a person may count in reports: everyone (settings.manage, leads.view_all,
-- reports.view_all), their team and themselves (Team Leads), or only themselves.
create or replace function private.report_people(p_institution_id uuid)
returns uuid[]
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if public.has_permission('settings.manage') or public.has_permission('leads.view_all') or public.has_permission('reports.view_all') then
        return (select coalesce(array_agg(m.user_id), '{}') from public.memberships m where m.institution_id = p_institution_id);
    end if;
    if public.has_permission('leads.view_team') or public.has_permission('reports.view_team') then
        return (select coalesce(array_agg(m.user_id), '{}') || array[auth.uid()] from public.memberships m
                where m.institution_id = p_institution_id and m.team_lead_id = auth.uid());
    end if;
    return array[auth.uid()];
end
$$;

-- The rows of /whatsapp: newest first, 40 a page (before = the last called_at), only leads the person
-- may see. p_kind: all | calls | messages.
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
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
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

-- The "💬 WhatsApp" report card (§6.7 original keys).
create or replace function public.whatsapp_report(p_from date, p_to date, p_user uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    people uuid[];
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    people := private.report_people(inst);
    if p_user is not null then
        if not p_user = any (people) then
            raise exception 'You can see only your own report.' using errcode = '42501';
        end if;
        people := array[p_user];
    end if;
    return (
        with base as (
            select c.* from public.call_logs c
            where c.institution_id = inst and c.channel = 'whatsapp' and c.deleted_at is null and c.user_id = any (people)
              and c.called_at >= (p_from::timestamp at time zone tz) and c.called_at < ((p_to + 1)::timestamp at time zone tz)
        )
        select jsonb_build_object(
            'totals', jsonb_build_object(
                'calls', count(*) filter (where media <> 'message'),
                'outgoing', count(*) filter (where media <> 'message' and direction = 'outgoing'),
                'incoming', count(*) filter (where media <> 'message' and direction = 'incoming'),
                'video', count(*) filter (where media = 'video'),
                'connected', count(*) filter (where media <> 'message' and outcome = 'connected'),
                'talk_sec', coalesce(sum(duration_sec) filter (where media <> 'message' and outcome = 'connected'), 0),
                'missed', count(*) filter (where media <> 'message' and direction in ('missed', 'rejected')),
                'messages_sent', count(*) filter (where media = 'message' and direction = 'outgoing'),
                'messages_received', count(*) filter (where media = 'message' and direction = 'incoming'),
                'leads', count(distinct lead_id)),
            'people', coalesce((
                select jsonb_agg(jsonb_build_object('user_id', p.user_id, 'full_name', private.person_name(p.user_id),
                    'calls', p.calls, 'connected', p.connected, 'talk_sec', p.talk_sec, 'messages', p.messages, 'leads', p.leads)
                    order by p.calls + p.messages desc)
                from (select b.user_id, count(*) filter (where media <> 'message') as calls,
                             count(*) filter (where media <> 'message' and outcome = 'connected') as connected,
                             coalesce(sum(duration_sec) filter (where media <> 'message' and outcome = 'connected'), 0) as talk_sec,
                             count(*) filter (where media = 'message') as messages, count(distinct lead_id) as leads
                      from base b group by b.user_id) p), '[]'),
            'sees_others', cardinality(people) > 1 or p_user is not null and p_user <> auth.uid())
        from base);
end
$$;

revoke execute on function private.report_people(uuid) from public, anon, authenticated;
revoke execute on function public.whatsapp_log(date, date, text, timestamptz), public.whatsapp_report(date, date, uuid) from public, anon;
grant execute on function public.whatsapp_log(date, date, text, timestamptz), public.whatsapp_report(date, date, uuid) to authenticated;
