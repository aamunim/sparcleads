-- The change log puts one action on many leads on one line (D356, §2.22, closes D120). Lines written by one save share
-- their time, person and action; from two leads up they become one line with the count and the first 50 leads.
-- Lines with a button of their own (a deleted note to bring back, a merge to undo) stay apart.
-- activity_feed stays as it is for apps from before this.

create function public.activity_groups(p_from date, p_to date, p_user uuid default null, p_kinds text[] default null,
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
              and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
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
revoke execute on function public.activity_groups(date, date, uuid, text[], text, timestamptz, bigint) from public, anon;
grant execute on function public.activity_groups(date, date, uuid, text[], text, timestamptz, bigint) to authenticated;
