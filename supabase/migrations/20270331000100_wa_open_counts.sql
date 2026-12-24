-- WhatsApp opens in numbers (§2.41 6.6–6.7; D386, continues D242): my own day on Home, a person's page, and Reports.
-- An open alone is never a contact; "estimated" is an open with a text and no answer, away for 10 seconds or more.

-- Opens of a period, of one person or of everybody the caller may see the activity of. Numbers only, so a lead's name never shows.
create function public.wa_opens_report(p_from date, p_to date, p_user uuid default null)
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
    who uuid[];
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if p_user is not null and not public.can_see_activity(p_user) then
        raise exception 'Only admins and Team Leads can see team activity. (Settings → Team activity)' using errcode = '42501';
    end if;
    if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 366 then
        raise exception 'Choose dates up to a year apart.' using errcode = '22023';
    end if;
    tz := private.inst_tz(inst);
    t0 := p_from::timestamp at time zone tz;
    t1 := (p_to + 1)::timestamp at time zone tz;
    who := case when p_user is not null then array[p_user]
                else array(select m.user_id from public.memberships m where m.institution_id = inst and public.can_see_activity(m.user_id)) end;
    return (
        with o as materialized (
            select w.id, w.user_id, w.source, w.template_id, w.result, w.estimated_sent, (w.opened_at at time zone tz)::date as day,
                -- answered: a message came back within 7 days, before WhatsApp was opened for the lead again
                exists (select 1 from public.call_logs c
                        where c.lead_id = w.lead_id and c.deleted_at is null and c.channel = 'whatsapp' and c.media = 'message'
                          and c.direction = 'incoming' and c.called_at >= w.opened_at
                          and c.called_at < least(w.opened_at + interval '7 days', coalesce(
                              (select min(n.opened_at) from public.wa_opens n where n.lead_id = w.lead_id and n.opened_at > w.opened_at),
                              'infinity'::timestamptz))) as replied
            from public.wa_opens w
            where w.institution_id = inst and w.opened_at >= t0 and w.opened_at < t1 and w.user_id = any (who)
        ), n as (
            select grouping(user_id, day, source, template_id) as g, user_id, day, source, template_id,
                jsonb_build_object(
                    'opens', count(*), 'sent', count(*) filter (where result = 'sent'), 'called', count(*) filter (where result = 'called'),
                    'estimated', count(*) filter (where estimated_sent), 'unknown', count(*) filter (where result = 'unknown'),
                    'replied', count(*) filter (where replied)) as v,
                count(*) as cnt
            from o group by grouping sets ((), (user_id), (day), (source), (template_id))
        )
        select jsonb_build_object(
            'total', (select v from n where g = 15),
            'people', coalesce((select jsonb_agg(v || jsonb_build_object('key', user_id, 'name', private.person_name(user_id))
                                                 order by cnt desc, user_id) from n where g = 7), '[]'),
            'days', coalesce((select jsonb_agg(v || jsonb_build_object('key', day) order by day desc) from n where g = 11), '[]'),
            'sources', coalesce((select jsonb_agg(v || jsonb_build_object('key', source) order by cnt desc, source) from n where g = 13), '[]'),
            'templates', coalesce((select jsonb_agg(v || jsonb_build_object('key', t.id, 'name', t.name) order by cnt desc, t.name)
                                   from n join public.message_templates t on t.id = n.template_id where g = 14), '[]'))
    );
end
$$;

-- Home: my opens today, and mine of the last 7 days that nobody said the result of.
create function public.my_wa_today()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    today date;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    today := (now() at time zone private.inst_tz(inst))::date;
    return jsonb_build_object(
        'total', public.wa_opens_report(today, today, auth.uid()) -> 'total',
        'unsure', coalesce((
            select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', x.id, 'at', x.opened_at, 'source', x.source, 'lead', x.lead,
                       'template', x.template, 'with_text', x.with_text, 'estimated', x.estimated_sent)) order by x.opened_at desc)
            from (select w.*, l.name as lead, t.name as template
                  from public.wa_opens w join public.leads l on l.id = w.lead_id
                  left join public.message_templates t on t.id = w.template_id
                  where w.institution_id = inst and w.user_id = auth.uid() and w.result = 'unknown'
                    and w.opened_at > now() - interval '7 days'
                    and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at, l.branch_id)
                  order by w.opened_at desc limit 50) x), '[]'));
end
$$;

revoke execute on function public.wa_opens_report(date, date, uuid), public.my_wa_today() from public, anon;
grant execute on function public.wa_opens_report(date, date, uuid), public.my_wa_today() to authenticated;
