-- Applicant feedback report (§2.59 9; decisions D243): Reports → Applicant feedback. For a period of
-- local days: requests sent, answered, the answer rate and average, the 1–5 counts, the average of the
-- period before, day by day, by host and by kind, why requests were skipped, and the answers with
-- comments. Scope follows the other reports: everyone for admins and report viewers, the team for team
-- leads, otherwise one's own visits; answers show a lead only when the person may see that lead.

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
                      where public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
                      order by (a.rating <= 2) desc, a.submitted_at desc
                      limit 200) t), '[]'))
    );
end
$$;
revoke execute on function public.feedback_report(date, date, uuid) from public, anon;
grant execute on function public.feedback_report(date, date, uuid) to authenticated;
