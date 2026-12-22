-- Undo D320.

create or replace function public.event_get(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    e public.events;
begin
    select * into e from public.events where id = p_id and institution_id = public.current_institution_id();
    if e.id is null or not private.event_visible(e.id) then
        raise exception 'This event is not available.' using errcode = 'P0002';
    end if;
    return to_jsonb(e) - 'institution_id' || jsonb_build_object(
        'live', private.event_live(e),
        'staff', (select coalesce(jsonb_agg(jsonb_build_object('id', s.user_id, 'name', p.full_name) order by p.full_name), '[]')
                  from public.event_staff s left join public.profiles p on p.id = s.user_id where s.event_id = e.id),
        'captured', (select count(*) from public.lead_events x where x.event_id = e.id),
        'mine', (select count(*) from public.lead_events x where x.event_id = e.id and x.captured_by = auth.uid()),
        'pool', (select count(*) from public.leads l where l.event_id = e.id and l.assigned_to is null and l.deleted_at is null),
        'can_manage', public.can_write() and private.events_can('manage'),
        'can_capture', public.can_write() and private.event_live(e) and (private.events_can('manage') or (private.events_can('capture')
            and exists (select 1 from public.event_staff s where s.event_id = e.id and s.user_id = auth.uid()))));
end
$$;

drop function public.events_compare(integer);
