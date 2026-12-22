-- D320: events side by side, and the institution's name on the printed QR poster (§6.5.3 D, §6.5.6).

create or replace function public.events_compare(p_year integer default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not (private.events_can('report') or private.events_can('manage')) then
        raise exception 'You cannot see event reports.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'years', (select coalesce(jsonb_agg(y order by y desc), '[]')
                  from (select distinct extract(year from start_at at time zone 'Asia/Dhaka')::int as y
                        from public.events where institution_id = inst) g),
        'rows', (
            select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'name', r.name, 'start_at', r.start_at,
                'total', r.total, 'new', r.new, 'met_again', r.total - r.new, 'qr', r.qr, 'contacted', r.contacted, 'admitted', r.admitted,
                'cost', r.cost, 'cost_per_lead', case when r.total > 0 then round(r.cost / r.total, 2) end,
                'cost_per_admission', case when r.admitted > 0 then round(r.cost / r.admitted, 2) end) order by r.start_at desc), '[]')
            from (
                -- the same counting as event_report
                select e.id, e.name, e.start_at, coalesce(c.cost, e.cost) as cost, n.*
                from public.events e
                left join public.campaigns c on c.id = e.campaign_id and c.cost > 0
                cross join lateral (
                    select count(*) as total, count(*) filter (where x.is_new) as new, count(*) filter (where x.channel = 'qr') as qr,
                        count(*) filter (where x.is_new and l.deleted_at is null
                            and exists (select 1 from public.call_logs k where k.lead_id = l.id)) as contacted,
                        count(distinct x.lead_id) filter (where x.is_new and l.admitted_at is not null and l.cancelled_at is null
                            and l.deleted_at is null) as admitted
                    from public.lead_events x join public.leads l on l.id = x.lead_id
                    where x.event_id = e.id) n
                where e.institution_id = inst and e.start_at <= now() + interval '1 hour'
                  and (p_year is null or extract(year from e.start_at at time zone 'Asia/Dhaka') = p_year)
                order by e.start_at desc limit 50) r));
end
$$;
revoke all on function public.events_compare(integer) from public, anon;
grant execute on function public.events_compare(integer) to authenticated;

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
        'institution', (select jsonb_strip_nulls(jsonb_build_object('id', i.id, 'name', i.name, 'name_bn', i.name_bn,
                'accent', b.v ->> 'accent_color', 'logo_path', b.v ->> 'logo_path'))
            from public.institutions i, (select coalesce(private.setting(e.institution_id, 'branding'), '{}') as v) b
            where i.id = e.institution_id),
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
