-- The console's "Needs attention" list says which institution: credit running out, webhooks that gave up, SMS that failed (§8.4.2, D329).

-- Institutions that use the platform's SMS or AI and are about to run out, or have: the same line as their own alert (D217, D321).
create function private.credits_low()
returns table (id uuid, name text, kind text, balance integer)
language sql
stable
security definer
set search_path = ''
as $$
    select i.id, i.name, k.kind, coalesce(w.balance, 0)
    from public.institutions i
    cross join (values ('sms'), ('ai')) k (kind)
    left join public.credit_wallets w on w.institution_id = i.id and w.kind = k.kind
    where not i.is_practice and i.status in ('trial', 'active', 'past_due', 'grace')
      and case k.kind when 'sms' then private.sms_platform_on(i.id) else private.ai_platform_on(i.id) end
      and (coalesce(w.balance, 0) = 0 or w.balance * 100 < w.reference * private.platform_number('low_balance_pct', 20))
$$;
revoke all on function private.credits_low() from public, anon, authenticated;

create or replace function public.platform_dashboard(p_days integer default 30)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    since timestamptz := now() - make_interval(days => least(greatest(coalesce(p_days, 30), 1), 366));
    cron_failures jsonb := '[]';
begin
    if not public.has_platform_permission('platform.institutions.read') then
        raise exception 'You don''t have permission.' using errcode = '42501';
    end if;
    if to_regclass('cron.job_run_details') is not null then
        execute $q$select coalesce(jsonb_agg(jsonb_build_object('job', j.jobname, 'failures', x.n) order by x.n desc), '[]')
                  from (select jobid, count(*) as n from cron.job_run_details
                        where status = 'failed' and start_time > now() - interval '24 hours' group by jobid) x
                  join cron.job j on j.jobid = x.jobid$q$ into cron_failures;
    end if;
    return jsonb_build_object(
        'days', extract(day from now() - since)::int,
        'institutions', (select jsonb_build_object(
                'total', count(*) filter (where status <> 'deleted'),
                'by_status', coalesce(jsonb_object_agg(status, n) filter (where status is not null), '{}'),
                'new', sum(new_n),
                'trials_ending', sum(ending_n))
            from (select status, count(*) as n, count(*) filter (where created_at >= since) as new_n,
                         count(*) filter (where status = 'trial' and trial_ends_at between now() and now() + interval '7 days') as ending_n
                  from public.institutions where not is_practice group by status) s),
        'revenue', (select jsonb_build_object(
                'mrr', coalesce(round(sum(case when s.period = 'yearly' then coalesce(v.price_yearly_bdt, 0) / 12
                                               else coalesce(v.price_monthly_bdt, 0) end)), 0),
                'paying', count(*))
            from public.subscriptions s join public.plan_versions v on v.id = s.plan_version_id
            join public.institutions i on i.id = s.institution_id
            where i.status in ('active', 'past_due', 'grace') and not i.is_practice),
        'usage', jsonb_build_object(
            'dau', (select count(distinct user_id) from public.app_sessions where last_seen_at > now() - interval '1 day'),
            'wau', (select count(distinct user_id) from public.app_sessions where last_seen_at > now() - interval '7 days'),
            'mau', (select count(distinct user_id) from public.app_sessions where last_seen_at > now() - interval '30 days'),
            'leads', (select count(*) from public.leads l where l.created_at >= since and not l.is_demo),
            'admissions', (select count(*) from public.leads l where l.admitted_at >= since and not l.is_demo),
            'sms', (select count(*) from public.message_ledger m where m.channel = 'sms' and m.status = 'sent' and m.created_at >= since),
            'ai_runs', (select coalesce(sum(runs), 0) from public.ai_usage_daily where day >= since::date),
            'ai_cost_usd', (select coalesce(round(sum(cost_usd), 2), 0) from public.ai_usage_daily where day >= since::date)),
        'health', jsonb_build_object(
            'cron_failures', cron_failures,
            'open_crashes', (select count(*) from public.crash_reports where status = 'open'),
            'open_topics', (select count(*) from public.feedback where status in ('new', 'seen', 'working')),
            'dead_webhooks_24h', (select count(*) from public.webhook_deliveries where status = 'dead' and done_at > now() - interval '24 hours'),
            'sms_failed', (select count(*) from public.message_ledger m where m.channel = 'sms' and m.status = 'failed' and m.created_at >= since),
            -- whose they are, the most first
            'dead_webhooks_of', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'n', x.n) order by x.n desc, x.name), '[]')
                from (select i.id, i.name, count(*) as n from public.webhook_deliveries w join public.institutions i on i.id = w.institution_id
                      where w.status = 'dead' and w.done_at > now() - interval '24 hours'
                      group by i.id, i.name order by n desc, i.name limit 5) x),
            'sms_failed_of', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'n', x.n) order by x.n desc, x.name), '[]')
                from (select i.id, i.name, count(*) as n from public.message_ledger m join public.institutions i on i.id = m.institution_id
                      where m.channel = 'sms' and m.status = 'failed' and m.created_at >= since
                      group by i.id, i.name order by n desc, i.name limit 5) x),
            'credits_low', (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'kind', x.kind, 'left', x.balance)
                    order by x.balance, x.name, x.kind), '[]') from private.credits_low() x)),
        'daily', (select coalesce(jsonb_agg(jsonb_build_object('day', d::date, 'institutions',
                    (select count(*) from public.institutions i where not i.is_practice and i.created_at >= d and i.created_at < d + interval '1 day'),
                    'leads', (select count(*) from public.leads l where not l.is_demo and l.created_at >= d and l.created_at < d + interval '1 day'))
                  order by d), '[]')
            from generate_series(date_trunc('day', since at time zone 'Asia/Dhaka') at time zone 'Asia/Dhaka', now(), interval '1 day') d)
    );
end
$$;
