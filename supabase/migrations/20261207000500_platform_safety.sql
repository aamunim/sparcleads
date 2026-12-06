-- 8-K: four-eyes delete-now, break-glass access, and the nightly platform stats (spec §8.4.2, §8.4.5, §8.4.10).
--  * Deleting an institution at once needs two platform admins with `platform.delete`: one asks (typing the name,
--    with a reason), another approves within 48 hours; then the institution is deleted with its certificate.
--  * Break-glass: emergency view or fix access without the owner's yes. Off until a Platform owner turns it on;
--    then `platform.break_glass` opens one hour, the owners get an urgent notice and it is audited.
--  * `platform_daily_stats`: one row per Dhaka day (cron `platform-stats`, 02:35 Dhaka) so the dashboard shows
--    revenue and growth over time without scanning everything.

insert into public.permissions (key, group_key, label_en, label_bn, owner_only, platform_only) values
    ('platform.break_glass', 'platform', 'Break-glass access', 'জরুরি অ্যাক্সেস', false, true)
on conflict (key) do nothing;

insert into public.platform_config (key, value) values ('break_glass_enabled', 'false') on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- Four-eyes delete
-- ---------------------------------------------------------------------------

-- lint: platform-table platform_delete_requests
create table public.platform_delete_requests (
    id uuid primary key default gen_random_uuid(),
    target_institution_id uuid not null references public.institutions (id) on delete cascade,
    reason text not null check (length(btrim(reason)) between 10 and 500),
    status text not null default 'pending' check (status in ('pending', 'done', 'rejected', 'cancelled')),
    requested_by uuid references auth.users (id) on delete set null,
    requested_at timestamptz not null default now(),
    expires_at timestamptz not null default now() + interval '48 hours',
    decided_by uuid references auth.users (id) on delete set null,
    decided_at timestamptz,
    decision_note text check (length(decision_note) <= 500),
    certificate_id uuid
);
create unique index platform_delete_requests_one_pending on public.platform_delete_requests (target_institution_id)
    where status = 'pending';
alter table public.platform_delete_requests enable row level security;
revoke all on public.platform_delete_requests from public, anon, authenticated;

create or replace function private.delete_request_json(r public.platform_delete_requests)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', r.id, 'institution_id', r.target_institution_id,
        'institution', (select name from public.institutions where id = r.target_institution_id), 'reason', r.reason,
        'state', case when r.status = 'pending' and r.expires_at <= now() then 'expired' else r.status end,
        'requested_by', (select coalesce(a.full_name, 'Platform admin') from public.platform_admins a where a.user_id = r.requested_by),
        'mine', r.requested_by = auth.uid(), 'requested_at', r.requested_at, 'expires_at', r.expires_at,
        'decided_by', (select coalesce(a.full_name, 'Platform admin') from public.platform_admins a where a.user_id = r.decided_by),
        'decided_at', r.decided_at, 'decision_note', r.decision_note, 'certificate_id', r.certificate_id)
$$;

create or replace function public.platform_delete_request(p_institution uuid, p_name_confirm text, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst public.institutions;
    r public.platform_delete_requests;
begin
    if not public.has_platform_permission('platform.delete') then
        raise exception 'You don''t have permission to delete institutions.' using errcode = '42501';
    end if;
    select * into inst from public.institutions where id = p_institution;
    if inst.id is null or inst.status in ('deleting', 'deleted') then
        raise exception 'This institution is already gone.' using errcode = 'P0002';
    end if;
    if btrim(coalesce(p_name_confirm, '')) <> inst.name then
        raise exception 'Type the institution''s name exactly to confirm.' using errcode = '22023';
    end if;
    if length(btrim(coalesce(p_reason, ''))) < 10 then
        raise exception 'Give a reason of at least 10 characters.' using errcode = '22023';
    end if;
    -- an expired request makes way for a new one
    update public.platform_delete_requests set status = 'cancelled', decision_note = 'expired'
    where target_institution_id = p_institution and status = 'pending' and expires_at <= now();
    if exists (select 1 from public.platform_delete_requests where target_institution_id = p_institution and status = 'pending') then
        raise exception 'A delete request for this institution is already waiting.' using errcode = '23505';
    end if;
    insert into public.platform_delete_requests (target_institution_id, reason, requested_by)
    values (p_institution, btrim(p_reason), auth.uid())
    returning * into r;
    perform private.platform_audit_write('institution.delete_requested', p_institution, r.reason, null,
        jsonb_build_object('request', r.id, 'expires_at', r.expires_at));
    return private.delete_request_json(r);
end
$$;

-- The second admin. Approving deletes at once (an export still running blocks it).
create or replace function public.platform_delete_decide(p_request uuid, p_approve boolean, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    r public.platform_delete_requests;
    cert uuid;
begin
    if not public.has_platform_permission('platform.delete') then
        raise exception 'You don''t have permission to delete institutions.' using errcode = '42501';
    end if;
    select * into r from public.platform_delete_requests where id = p_request for update;
    if r.id is null or r.status <> 'pending' then
        raise exception 'This request is no longer waiting.' using errcode = 'P0002';
    end if;
    if r.expires_at <= now() then
        raise exception 'This request expired after 48 hours. Ask again.' using errcode = '22023';
    end if;
    if not p_approve then
        update public.platform_delete_requests set status = case when r.requested_by = auth.uid() then 'cancelled' else 'rejected' end,
            decided_by = auth.uid(), decided_at = now(), decision_note = left(btrim(p_note), 500)
        where id = r.id returning * into r;
        perform private.platform_audit_write('institution.delete_' || r.status, r.target_institution_id, p_note, null,
            jsonb_build_object('request', r.id));
        return private.delete_request_json(r);
    end if;
    if r.requested_by = auth.uid() then
        raise exception 'Another platform admin has to approve this.' using errcode = '42501';
    end if;
    if exists (select 1 from public.export_jobs j where j.institution_id = r.target_institution_id and j.status in ('queued', 'running')) then
        raise exception 'An export is running for this institution. Wait for it to finish.' using errcode = '55006';
    end if;
    perform private.platform_audit_write('institution.delete_approved', r.target_institution_id, coalesce(p_note, r.reason), null,
        jsonb_build_object('request', r.id, 'requested_by', r.requested_by));
    cert := private.tenant_delete(r.target_institution_id, r.requested_by);
    update public.platform_delete_requests set status = 'done', decided_by = auth.uid(), decided_at = now(),
        decision_note = left(btrim(p_note), 500), certificate_id = cert
    where id = r.id returning * into r;
    return private.delete_request_json(r);
end
$$;

create or replace function public.platform_delete_requests()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.delete') then
        raise exception 'You don''t have permission to delete institutions.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(private.delete_request_json(r) order by r.requested_at desc), '[]')
            from (select * from public.platform_delete_requests order by requested_at desc limit 50) r);
end
$$;

-- ---------------------------------------------------------------------------
-- Break-glass
-- ---------------------------------------------------------------------------

alter table public.support_grants add column break_glass boolean not null default false;

-- Only a Platform owner turns it on or off, with a reason.
create or replace function public.platform_break_glass_set(p_on boolean, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    was boolean := coalesce((select (value #>> '{}')::boolean from public.platform_config where key = 'break_glass_enabled'), false);
begin
    if not (public.is_platform_admin() and exists (select 1 from public.platform_admins where user_id = auth.uid() and role = 'owner')) then
        raise exception 'Only a Platform owner can change break-glass.' using errcode = '42501';
    end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then
        raise exception 'Give a reason.' using errcode = '22023';
    end if;
    insert into public.platform_config (key, value) values ('break_glass_enabled', to_jsonb(coalesce(p_on, false)))
    on conflict (key) do update set value = excluded.value;
    perform private.platform_audit_write('settings.break_glass', null, btrim(p_reason), jsonb_build_object('on', was),
        jsonb_build_object('on', coalesce(p_on, false)));
end
$$;

-- Emergency access for one hour, no request to the owner; the owners are told at once and it is audited.
create or replace function public.platform_break_glass(p_institution uuid, p_access text, p_reason text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    g public.support_grants;
    who uuid;
begin
    if not (public.has_platform_permission('platform.break_glass') and public.has_platform_permission('platform.support')) then
        raise exception 'You don''t have permission for break-glass access.' using errcode = '42501';
    end if;
    if not coalesce((select (value #>> '{}')::boolean from public.platform_config where key = 'break_glass_enabled'), false) then
        raise exception 'Break-glass is turned off.' using errcode = '42501';
    end if;
    if length(btrim(coalesce(p_reason, ''))) < 10 then
        raise exception 'Give a reason of at least 10 characters.' using errcode = '22023';
    end if;
    if not exists (select 1 from public.institutions where id = p_institution and status not in ('deleting', 'deleted')) then
        raise exception 'Unknown institution.' using errcode = 'P0002';
    end if;
    insert into public.support_grants (institution_id, requested_by, purpose, access, act_as_role, hours, status, decided_by, decided_at,
        ends_at, break_glass)
    values (p_institution, auth.uid(), left(btrim(p_reason), 300), case when p_access = 'fix' then 'fix' else 'view' end, 'admin', 1,
        'allowed', auth.uid(), now(), now() + interval '1 hour', true)
    returning * into g;
    for who in select ms.user_id from public.memberships ms where ms.institution_id = p_institution and ms.status = 'active' and ms.role_key = 'owner' loop
        perform private.notify_i18n(p_institution, who, 'support_access',
            jsonb_build_object(
                'en', jsonb_build_object('title', '🚨 Emergency platform access', 'body',
                    format('Platform staff opened %s access for 1 hour: %s. You can end it under More → Support access.',
                        case g.access when 'fix' then 'view and fix' else 'view' end, g.purpose)),
                'bn', jsonb_build_object('title', '🚨 প্ল্যাটফর্মের জরুরি অ্যাক্সেস', 'body',
                    format('প্ল্যাটফর্ম কর্মী ১ ঘণ্টার জন্য %s অ্যাক্সেস খুলেছেন: %s। More → সাপোর্ট অ্যাক্সেস থেকে বন্ধ করতে পারবেন।',
                        case g.access when 'fix' then 'দেখা ও ঠিক করার' else 'দেখার' end, g.purpose))),
            jsonb_build_object('route', '/support-access'), 'support_access:' || g.id, true);
    end loop;
    perform private.audit(p_institution, 'support.break_glass', 'support_grant', g.id::text, null,
        jsonb_build_object('access', g.access, 'reason', g.purpose, 'ends_at', g.ends_at));
    perform private.platform_audit_write('support.break_glass', p_institution, g.purpose, null, private.support_grant_json(g));
    return g.id;
end
$$;

create or replace function public.platform_break_glass_status()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'enabled', coalesce((select (value #>> '{}')::boolean from public.platform_config where key = 'break_glass_enabled'), false),
        'can_change', public.is_platform_admin() and exists (select 1 from public.platform_admins where user_id = auth.uid() and role = 'owner'),
        'can_use', public.has_platform_permission('platform.break_glass') and public.has_platform_permission('platform.support'))
    where public.is_platform_admin()
$$;

-- ---------------------------------------------------------------------------
-- Nightly platform stats
-- ---------------------------------------------------------------------------

-- lint: platform-table platform_daily_stats
create table public.platform_daily_stats (
    day date primary key,
    institutions integer not null default 0,
    by_status jsonb not null default '{}',
    new_institutions integer not null default 0,
    paying integer not null default 0,
    mrr numeric(14, 2) not null default 0,
    collected numeric(14, 2) not null default 0,
    refunded numeric(14, 2) not null default 0,
    invoices_paid integer not null default 0,
    leads integer not null default 0,
    admissions integer not null default 0,
    sms_sent integer not null default 0,
    ai_runs integer not null default 0,
    ai_cost_usd numeric(12, 4) not null default 0,
    staff_active integer not null default 0,
    made_at timestamptz not null default now()
);
alter table public.platform_daily_stats enable row level security;
revoke all on public.platform_daily_stats from public, anon, authenticated;

-- One Dhaka day; run again it replaces the row. Practice spaces and demo leads are left out.
create or replace function private.platform_stats_day(p_day date)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    t0 timestamptz := p_day::timestamp at time zone 'Asia/Dhaka';
    t1 timestamptz := (p_day + 1)::timestamp at time zone 'Asia/Dhaka';
begin
    insert into public.platform_daily_stats as s (day, institutions, by_status, new_institutions, paying, mrr, collected, refunded,
        invoices_paid, leads, admissions, sms_sent, ai_runs, ai_cost_usd, staff_active, made_at)
    select p_day,
        (select count(*) from public.institutions where not is_practice and status <> 'deleted' and created_at < t1),
        (select coalesce(jsonb_object_agg(status, n), '{}') from (select status, count(*) n from public.institutions
                                                                 where not is_practice and created_at < t1 group by status) x),
        (select count(*) from public.institutions where not is_practice and created_at >= t0 and created_at < t1),
        m.paying, m.mrr,
        (select coalesce(sum(p.amount), 0) from public.billing_payments p where p.status in ('succeeded', 'refunded')
            and p.settled_at >= t0 and p.settled_at < t1),
        (select coalesce(sum(c.amount), 0) from public.credit_notes c where c.kind = 'refund' and c.created_at >= t0 and c.created_at < t1),
        (select count(*) from public.invoices i where i.status = 'paid' and i.paid_at >= t0 and i.paid_at < t1),
        (select count(*) from public.leads l where not l.is_demo and l.created_at >= t0 and l.created_at < t1),
        (select count(*) from public.leads l where not l.is_demo and l.admitted_at >= t0 and l.admitted_at < t1),
        (select count(*) from public.message_ledger g where g.channel = 'sms' and g.status = 'sent' and g.created_at >= t0 and g.created_at < t1),
        (select coalesce(sum(runs), 0) from public.ai_usage_daily where day = p_day),
        (select coalesce(sum(cost_usd), 0) from public.ai_usage_daily where day = p_day),
        (select count(distinct user_id) from public.app_sessions where last_seen_at >= t0 and last_seen_at < t1),
        now()
    from (select count(*) paying, coalesce(round(sum(case when s2.period = 'yearly' then coalesce(v.price_yearly_bdt, 0) / 12
                                                        else coalesce(v.price_monthly_bdt, 0) end)), 0) mrr
          from public.subscriptions s2 join public.plan_versions v on v.id = s2.plan_version_id
          join public.institutions i on i.id = s2.institution_id
          where i.status in ('active', 'past_due', 'grace') and not i.is_practice) m
    on conflict (day) do update set institutions = excluded.institutions, by_status = excluded.by_status,
        new_institutions = excluded.new_institutions, paying = excluded.paying, mrr = excluded.mrr, collected = excluded.collected,
        refunded = excluded.refunded, invoices_paid = excluded.invoices_paid, leads = excluded.leads, admissions = excluded.admissions,
        sms_sent = excluded.sms_sent, ai_runs = excluded.ai_runs, ai_cost_usd = excluded.ai_cost_usd, staff_active = excluded.staff_active,
        made_at = now();
end
$$;

-- The cron: yesterday (Dhaka), and any of the last 7 days still missing.
create or replace function private.platform_stats_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    d date;
    n integer := 0;
    today date := (now() at time zone 'Asia/Dhaka')::date;
begin
    for d in select g::date from generate_series(today - 7, today - 1, interval '1 day') g
             where g::date = today - 1 or not exists (select 1 from public.platform_daily_stats s where s.day = g::date) loop
        perform private.platform_stats_day(d);
        n := n + 1;
    end loop;
    return n;
end
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('platform-stats', '35 20 * * *', 'select private.platform_stats_tick()');
    end if;
end
$$;

-- Revenue for the dashboard tiles (§8.4.2): money in and out over the window, what is owed, and daily rows from
-- the stats table (today live).
create or replace function public.platform_revenue(p_days integer default 30)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    days_ integer := least(greatest(coalesce(p_days, 30), 1), 366);
    since date := (now() at time zone 'Asia/Dhaka')::date - days_;
begin
    if not (public.has_platform_permission('platform.billing') or public.has_platform_permission('platform.institutions.read')) then
        raise exception 'You don''t have permission.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'days', days_,
        'collected', (select coalesce(sum(p.amount), 0) from public.billing_payments p
                      where p.status in ('succeeded', 'refunded') and p.settled_at >= since::timestamp at time zone 'Asia/Dhaka'),
        'refunded', (select coalesce(sum(c.amount), 0) from public.credit_notes c
                     where c.kind = 'refund' and c.created_at >= since::timestamp at time zone 'Asia/Dhaka'),
        'written_off', (select coalesce(sum(c.amount), 0) from public.credit_notes c
                        where c.kind = 'write_off' and c.created_at >= since::timestamp at time zone 'Asia/Dhaka'),
        'open', (select jsonb_build_object('count', count(*), 'total', coalesce(sum(total), 0),
                        'overdue', count(*) filter (where due_at < now()), 'overdue_total', coalesce(sum(total) filter (where due_at < now()), 0))
                 from public.invoices where status = 'open'),
        'past_due', (select count(*) from public.institutions where status = 'past_due' and not is_practice),
        'mrr_then', (select s.mrr from public.platform_daily_stats s where s.day >= since order by s.day limit 1),
        'daily', (select coalesce(jsonb_agg(jsonb_build_object('day', s.day, 'mrr', s.mrr, 'collected', s.collected, 'refunded', s.refunded,
                        'paying', s.paying, 'new', s.new_institutions, 'staff_active', s.staff_active) order by s.day), '[]')
                  from public.platform_daily_stats s where s.day >= since));
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke all on function private.delete_request_json(public.platform_delete_requests), private.platform_stats_day(date),
    private.platform_stats_tick() from public, anon, authenticated;
revoke all on function public.platform_delete_request(uuid, text, text), public.platform_delete_decide(uuid, boolean, text),
    public.platform_delete_requests(), public.platform_break_glass_set(boolean, text), public.platform_break_glass(uuid, text, text),
    public.platform_break_glass_status(), public.platform_revenue(integer) from public, anon;
grant execute on function public.platform_delete_request(uuid, text, text), public.platform_delete_decide(uuid, boolean, text),
    public.platform_delete_requests(), public.platform_break_glass_set(boolean, text), public.platform_break_glass(uuid, text, text),
    public.platform_break_glass_status(), public.platform_revenue(integer) to authenticated;
