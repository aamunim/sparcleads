-- 8-G: console settings, the full institutions list, internal notes and status history, and the support unread count
-- (§8.4.1, §8.4.3, §8.4.4, §8.4.8, §8.5.10). D216.

-- ---------------------------------------------------------------------------
-- Platform settings (§8.5.10): one page in the console instead of SQL. Each key lives in public.platform_config.
-- Billing and lifecycle keys need platform.billing; app keys need platform.flags. Every change is audited.
-- ---------------------------------------------------------------------------

insert into public.platform_config (key, value) values
    ('proration', '"day_based"'),
    ('credit_expiry_months', '12'),
    ('low_balance_pct', '20'),
    ('duplicate_payment', '"credit"'),
    ('past_due_days', '7')
on conflict (key) do nothing;

-- The keys the settings page knows: key, group (billing / app), kind.
create or replace function private.platform_setting_keys()
returns table (key text, grp text, kind text)
language sql
immutable
set search_path = ''
as $$
    values ('billing', 'billing', 'billing'),
           ('trial_days', 'billing', 'days'),
           ('trial_grace_days', 'billing', 'days'),
           ('grace_days', 'billing', 'days'),
           ('read_only_days', 'billing', 'days'),
           ('pending_deletion_days', 'billing', 'days'),
           ('past_due_days', 'billing', 'days'),
           ('proration', 'billing', 'proration'),
           ('credit_expiry_months', 'billing', 'months'),
           ('low_balance_pct', 'billing', 'percent'),
           ('duplicate_payment', 'billing', 'duplicate'),
           ('self_serve_signup', 'app', 'boolean'),
           ('max_institutions_per_person', 'app', 'count'),
           ('min_supported_version_code', 'app', 'version'),
           ('min_push_version_code', 'app', 'version')
$$;

-- Checks one value; returns it cleaned, or raises 22023 with a message for the form.
create or replace function private.platform_setting_clean(p_key text, p_kind text, p jsonb)
returns jsonb
language plpgsql
immutable
set search_path = ''
as $$
declare
    n numeric;
    lo numeric;
    hi numeric;
    g jsonb;
begin
    if p_kind in ('days', 'months', 'percent', 'count', 'version') then
        if jsonb_typeof(p) <> 'number' then
            raise exception '% must be a number.', p_key using errcode = '22023';
        end if;
        n := (p #>> '{}')::numeric;
        lo := case when p_kind in ('version', 'count', 'months') then 1 else 0 end;
        hi := case p_kind when 'days' then 365 when 'months' then 120 when 'percent' then 100 when 'count' then 100 else 100000000 end;
        if n <> trunc(n) or n < lo or n > hi then
            raise exception '% is out of range.', p_key using errcode = '22023';
        end if;
        return to_jsonb(n::int);
    elsif p_kind = 'boolean' then
        if jsonb_typeof(p) <> 'boolean' then
            raise exception '% must be on or off.', p_key using errcode = '22023';
        end if;
        return p;
    elsif p_kind = 'proration' then
        if p #>> '{}' not in ('day_based', 'none') then
            raise exception 'Proration is day_based or none.' using errcode = '22023';
        end if;
        return p;
    elsif p_kind = 'duplicate' then
        if p #>> '{}' not in ('credit', 'refund') then
            raise exception 'A second payment is kept as credit or refunded.' using errcode = '22023';
        end if;
        return p;
    elsif p_kind = 'billing' then
        if jsonb_typeof(p) <> 'object' then
            raise exception 'Billing settings are an object.' using errcode = '22023';
        end if;
        n := coalesce((p ->> 'vat_pct')::numeric, 0);
        if n < 0 or n > 50 then
            raise exception 'VAT is between 0 and 50 %%.' using errcode = '22023';
        end if;
        g := (select coalesce(jsonb_agg(distinct x), '[]') from jsonb_array_elements_text(coalesce(p -> 'gateways', '[]')) x
              where x in ('bkash', 'nagad', 'sslcommerz'));
        if length(coalesce(p ->> 'bank', '')) > 1000 then
            raise exception 'Bank details are at most 1000 characters.' using errcode = '22023';
        end if;
        return jsonb_strip_nulls(jsonb_build_object(
            'vat_pct', round(n, 2),
            'vat_text', left(nullif(btrim(p ->> 'vat_text'), ''), 200),
            'seller', jsonb_strip_nulls(jsonb_build_object(
                'name', left(nullif(btrim(p #>> '{seller,name}'), ''), 160),
                'address', left(nullif(btrim(p #>> '{seller,address}'), ''), 300),
                'bin', left(nullif(btrim(p #>> '{seller,bin}'), ''), 30),
                'email', left(nullif(btrim(p #>> '{seller,email}'), ''), 120),
                'phone', left(nullif(btrim(p #>> '{seller,phone}'), ''), 20))),
            'bank', nullif(btrim(p ->> 'bank'), ''),
            'gateways', g));
    end if;
    raise exception 'Unknown setting %.', p_key using errcode = '22023';
end
$$;

create or replace function public.platform_settings()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.is_platform_admin() then
        raise exception 'Platform access only.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'values', (select coalesce(jsonb_object_agg(k.key, c.value), '{}')
                   from private.platform_setting_keys() k join public.platform_config c on c.key = k.key),
        'updated', (select coalesce(jsonb_object_agg(k.key, jsonb_build_object('at', c.updated_at,
                        'by', (select coalesce(a.full_name, u.email::text) from auth.users u
                               left join public.platform_admins a on a.user_id = u.id where u.id = c.updated_by))), '{}')
                    from private.platform_setting_keys() k join public.platform_config c on c.key = k.key
                    where c.updated_by is not null),
        'can_billing', public.has_platform_permission('platform.billing'),
        'can_app', public.has_platform_permission('platform.flags'));
end
$$;

-- Saves the keys in p that changed. Unknown keys are refused; each group needs its permission.
create or replace function public.platform_settings_save(p jsonb, p_reason text)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    k record;
    v jsonb;
    was jsonb;
    changed integer := 0;
begin
    if not public.is_platform_admin() then
        raise exception 'Platform access only.' using errcode = '42501';
    end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then
        raise exception 'Give a reason.' using errcode = '22023';
    end if;
    if exists (select 1 from jsonb_object_keys(coalesce(p, '{}')) x where x not in (select key from private.platform_setting_keys())) then
        raise exception 'Unknown setting.' using errcode = '22023';
    end if;
    for k in select s.* from private.platform_setting_keys() s where p ? s.key loop
        if not public.has_platform_permission(case k.grp when 'billing' then 'platform.billing' else 'platform.flags' end) then
            raise exception 'You don''t have permission to change %.', k.key using errcode = '42501';
        end if;
        v := private.platform_setting_clean(k.key, k.kind, p -> k.key);
        select value into was from public.platform_config where key = k.key;
        if was is distinct from v then
            insert into public.platform_config (key, value, updated_by, updated_at) values (k.key, v, auth.uid(), now())
            on conflict (key) do update set value = excluded.value, updated_by = excluded.updated_by, updated_at = now();
            perform private.platform_audit_write('settings.update', null, left(btrim(p_reason), 300),
                jsonb_build_object('key', k.key, 'value', was), jsonb_build_object('key', k.key, 'value', v));
            changed := changed + 1;
        end if;
    end loop;
    return changed;
end
$$;

-- ---------------------------------------------------------------------------
-- Institutions list (§8.4.3): the columns, filters, paging and sorting; the same rows feed the CSV export.
-- Health (0–100) starts at 100 and loses: 30 when no staff used the app for 14 days, up to 20 for SMS failures in
-- 7 days, 15 for dead webhooks in 7 days, 10 for each full hard limit (at most 20) and 15 for open billing past due.
-- ---------------------------------------------------------------------------

create or replace function private.institution_row(i public.institutions)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    with m as (select private.plan_meters_of(i.id) as meters),
    x as (
        select
            (select max(s.last_seen_at) from public.app_sessions s where s.institution_id = i.id) as last_seen,
            (select count(*) from public.message_ledger l where l.institution_id = i.id and l.channel = 'sms' and l.status = 'sent'
                and l.created_at >= date_trunc('month', now() at time zone 'Asia/Dhaka') at time zone 'Asia/Dhaka') as sms_month,
            (select count(*) from public.message_ledger l where l.institution_id = i.id and l.channel = 'sms' and l.status = 'failed'
                and l.created_at > now() - interval '7 days') as sms_failed,
            (select coalesce(sum(a.runs), 0) from public.ai_usage_daily a where a.institution_id = i.id
                and a.day >= date_trunc('month', now() at time zone 'Asia/Dhaka')::date) as ai_month,
            (select count(*) from public.webhook_deliveries d where d.institution_id = i.id and d.status = 'dead'
                and d.done_at > now() - interval '7 days') as dead_hooks,
            (select u.email::text from auth.users u where u.id = i.account_owner_id) as owner_email,
            (select array_agg(distinct l.institution_type order by l.institution_type) from public.institution_levels l
                where l.institution_id = i.id) as types,
            (select jsonb_build_object('key', p.key, 'name', p.name_en) from public.subscriptions s
                join public.plan_versions v on v.id = s.plan_version_id join public.plans p on p.id = v.plan_id
                where s.institution_id = i.id) as plan
    )
    select jsonb_build_object(
        'id', i.id, 'short_id', left(i.id::text, 8), 'slug', i.slug, 'name', i.name, 'status', i.status,
        'types', coalesce(to_jsonb(x.types), '[]'), 'plan', x.plan,
        'owner', case when x.owner_email is not null then private.mask_target('email', x.owner_email)
                      when i.phone is not null then private.mask_target('phone', i.phone) end,
        'members', (select e from jsonb_array_elements(m.meters) e where e ->> 'meter' = 'members'),
        'open_leads', (select e from jsonb_array_elements(m.meters) e where e ->> 'meter' = 'open_leads'),
        'sms_month', x.sms_month, 'ai_month', x.ai_month, 'last_activity', x.last_seen,
        'created_at', i.created_at, 'trial_ends_at', i.trial_ends_at, 'paid_until', i.paid_until, 'web', i.web_enabled,
        'health', greatest(0, 100
            - case when x.last_seen is null or x.last_seen < now() - interval '14 days' then 30 else 0 end
            - least(20, x.sms_failed::int)
            - case when x.dead_hooks > 0 then 15 else 0 end
            - least(20, 10 * (select count(*)::int from jsonb_array_elements(m.meters) e
                               where e ->> 'level' = 'full' and e ->> 'mode' = 'hard'))
            - case when i.status = 'past_due' then 15 else 0 end))
    from m, x
$$;

-- p: {q, status, plan, type, created_from, created_to (dates, Dhaka), trial_ending (bool), health_below, web (bool),
--     sort (name | created | status | health | last_activity), desc (bool), page (1..), size (≤ 1000, export only over 50)}
create or replace function public.platform_institutions_list(p jsonb default '{}')
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    q text := nullif(btrim(p ->> 'q'), '');
    size integer := least(greatest(coalesce((p ->> 'size')::int, 50), 1), 1000);
    pg integer := greatest(coalesce((p ->> 'page')::int, 1), 1);
    srt text := coalesce(p ->> 'sort', 'created');
    rows jsonb;
begin
    if not public.has_platform_permission('platform.institutions.read') then
        raise exception 'Platform access only.' using errcode = '42501';
    end if;
    if size > 50 and not public.has_platform_permission('platform.export') then
        raise exception 'You don''t have permission to export.' using errcode = '42501';
    end if;
    with base as (
        select private.institution_row(i) as r
        from public.institutions i
        where not i.is_practice and i.status <> 'deleted'
          and (p ->> 'status' is null or p ->> 'status' = '' or i.status = p ->> 'status')
          and (q is null or i.name ilike '%' || q || '%' or i.slug ilike '%' || q || '%' or i.id::text like q || '%'
               or exists (select 1 from auth.users u where u.id = i.account_owner_id and u.email ilike q)
               or i.phone = q)
          and (coalesce(p ->> 'created_from', '') = '' or i.created_at >= ((p ->> 'created_from')::date::timestamp at time zone 'Asia/Dhaka'))
          and (coalesce(p ->> 'created_to', '') = ''
               or i.created_at < ((p ->> 'created_to')::date::timestamp at time zone 'Asia/Dhaka') + interval '1 day')
          and (coalesce((p ->> 'trial_ending')::boolean, false) = false
               or (i.status = 'trial' and i.trial_ends_at between now() and now() + interval '7 days'))
          and (coalesce((p ->> 'web')::boolean, false) = false or i.web_enabled)
    ), f as (
        select r from base
        where (coalesce(p ->> 'plan', '') = '' or r #>> '{plan,key}' = p ->> 'plan')
          and (coalesce(p ->> 'type', '') = '' or r -> 'types' ? (p ->> 'type'))
          and (coalesce(p ->> 'health_below', '') = '' or (r ->> 'health')::int < (p ->> 'health_below')::int)
    )
    select jsonb_build_object('total', (select count(*) from f), 'page', pg, 'size', size,
        'rows', coalesce((select jsonb_agg(r) from (
            select r from f
            order by
                case when srt = 'name' and coalesce((p ->> 'desc')::boolean, false) = false then lower(r ->> 'name') end,
                case when srt = 'name' and coalesce((p ->> 'desc')::boolean, false) then lower(r ->> 'name') end desc,
                case when srt = 'status' then r ->> 'status' end,
                case when srt = 'health' then (r ->> 'health')::int end,
                case when srt = 'last_activity' then r ->> 'last_activity' end desc nulls last,
                (r ->> 'created_at')::timestamptz desc
            offset (pg - 1) * size limit size) s), '[]'))
    into rows;
    return rows;
end
$$;

-- ---------------------------------------------------------------------------
-- Internal notes (platform only, ≤2000) and the status history timeline (§8.4.4 Overview).
-- ---------------------------------------------------------------------------

-- lint: platform-table platform_notes
create table public.platform_notes (
    id uuid primary key default gen_random_uuid(),
    target_institution_id uuid not null references public.institutions (id) on delete cascade,
    body text not null check (length(body) between 1 and 2000),
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now()
);
create index platform_notes_inst_idx on public.platform_notes (target_institution_id, created_at desc);
alter table public.platform_notes enable row level security;
revoke all on public.platform_notes from public, anon, authenticated;

create or replace function public.platform_note_add(p_institution uuid, p_body text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    nid uuid;
begin
    if not public.has_platform_permission('platform.institutions.read') then
        raise exception 'Platform access only.' using errcode = '42501';
    end if;
    if length(btrim(coalesce(p_body, ''))) = 0 then
        raise exception 'Write the note.' using errcode = '22023';
    end if;
    insert into public.platform_notes (target_institution_id, body, created_by)
    values (p_institution, left(btrim(p_body), 2000), auth.uid()) returning id into nid;
    perform private.platform_audit_write('note.add', p_institution, null, null, jsonb_build_object('note', nid));
    return nid;
end
$$;

-- Notes, the status timeline and the platform actions on this institution.
create or replace function public.platform_institution_overview(p_institution uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.institutions.read') then
        raise exception 'Platform access only.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'row', (select private.institution_row(i) from public.institutions i where i.id = p_institution),
        'notes', (select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'body', n.body, 'at', n.created_at,
                    'by', (select coalesce(a.full_name, u.email::text) from auth.users u
                           left join public.platform_admins a on a.user_id = u.id where u.id = n.created_by)) order by n.created_at desc), '[]')
                  from public.platform_notes n where n.target_institution_id = p_institution),
        'status_history', (select coalesce(jsonb_agg(jsonb_build_object('at', l.at, 'from', l.before ->> 'status',
                    'to', l.after ->> 'status', 'reason', l.after ->> 'reason', 'by_platform', l.by_platform,
                    'by', (select coalesce(a.full_name, u.email::text) from auth.users u
                           left join public.platform_admins a on a.user_id = u.id where u.id = l.actor_id)) order by l.at desc), '[]')
                  from (select * from public.audit_log where institution_id = p_institution and action = 'institution.status_changed'
                        order by at desc limit 50) l),
        'platform_actions', (select coalesce(jsonb_agg(jsonb_build_object('at', a.at, 'action', a.action, 'reason', a.reason,
                    'by', (select coalesce(pa.full_name, u.email::text) from auth.users u
                           left join public.platform_admins pa on pa.user_id = u.id where u.id = a.actor_id)) order by a.at desc), '[]')
                  from (select * from public.platform_audit where target_institution_id = p_institution order by at desc limit 50) a));
end
$$;

-- ---------------------------------------------------------------------------
-- Support unread (§8.4.8): chats whose person wrote after every platform admin last read them.
-- ---------------------------------------------------------------------------

create or replace function public.platform_support_unread()
returns integer
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.inbox') and not public.has_platform_permission('platform.support') then
        return 0;
    end if;
    return (select count(*)::int from (
        select m.chat_user, max(m.created_at) as last_at from public.feedback_messages m
        where m.author = m.chat_user and not m.deleted group by m.chat_user) c
        where c.last_at > coalesce((select max(r.read_up_to) from public.feedback_reads r
                                    join public.platform_admins a on a.user_id = r.reader where r.chat_user = c.chat_user),
                                   '-infinity'));
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke all on function private.platform_setting_keys(), private.platform_setting_clean(text, text, jsonb),
    private.institution_row(public.institutions) from public, anon, authenticated;
revoke all on function public.platform_settings(), public.platform_settings_save(jsonb, text),
    public.platform_institutions_list(jsonb), public.platform_note_add(uuid, text), public.platform_institution_overview(uuid),
    public.platform_support_unread() from public, anon;
grant execute on function public.platform_settings(), public.platform_settings_save(jsonb, text),
    public.platform_institutions_list(jsonb), public.platform_note_add(uuid, text), public.platform_institution_overview(uuid),
    public.platform_support_unread() to authenticated;
