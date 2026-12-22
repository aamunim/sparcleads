-- Rollback of D358: the clock starts when the lead is added, for leads from events too.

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
    where l.institution_id = p_institution_id and l.assigned_to is not null
      and l.deleted_at is null and l.merged_into is null and l.banked_at is null
      and l.last_contacted_at is null
      and l.created_at > now() - case when p_working then interval '10 days' else interval '3 days' end
      and case when p_working then l.created_at <= now() - make_interval(mins => p_minutes)
                                   and private.working_minutes(p_institution_id, l.created_at, now()) >= p_minutes
               else l.created_at <= now() - make_interval(mins => p_minutes) end
      and not exists (select 1 from public.call_logs c where c.lead_id = l.id)
      and not exists (select 1 from public.lead_speed_alerts a where a.institution_id = p_institution_id
                      and a.lead_id = l.id and a.step = p_step)
      and exists (select 1 from public.memberships m where m.institution_id = p_institution_id
                  and m.user_id = l.assigned_to and m.status = 'active')
$$;
