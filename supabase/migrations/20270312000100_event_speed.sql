-- Speed to lead waits for the event (D358, §6.5.5): staff at a stall were told to call a visitor 15 minutes after the
-- capture, while the event was still on and its first calls were planned for the next working day.

create or replace function private.speed_waiting(p_institution_id uuid, p_minutes integer, p_step text, p_working boolean)
returns table (lead_id uuid, owner uuid, name text)
language sql
stable
security definer
set search_path = ''
as $$
    select l.id, l.assigned_to, l.name
    from public.leads l
    join public.pipeline_stages s on s.id = l.stage_id and s.kind = 'open'
    left join public.events e on e.id = l.event_id
    -- a lead met at an event waits for the event's end and two hours, and for its planned first call
    cross join lateral (select greatest(l.created_at,
        case when e.id is not null then least(e.end_at, e.closed_at) + interval '2 hours' end,
        case when e.id is not null then (select max(f.due_at) from public.follow_ups f
                                         where f.lead_id = l.id and f.status = 'pending') end) as start) c
    where l.institution_id = p_institution_id and l.assigned_to is not null
      and l.deleted_at is null and l.merged_into is null and l.banked_at is null
      and l.last_contacted_at is null
      and l.created_at > now() - interval '10 days'
      and c.start > now() - case when p_working then interval '10 days' else interval '3 days' end
      and case when p_working then c.start <= now() - make_interval(mins => p_minutes)
                                   and private.working_minutes(p_institution_id, c.start, now()) >= p_minutes
               else c.start <= now() - make_interval(mins => p_minutes) end
      and not exists (select 1 from public.call_logs g where g.lead_id = l.id)
      and not exists (select 1 from public.lead_speed_alerts a where a.institution_id = p_institution_id
                      and a.lead_id = l.id and a.step = p_step)
      and exists (select 1 from public.memberships m where m.institution_id = p_institution_id
                  and m.user_id = l.assigned_to and m.status = 'active')
$$;
