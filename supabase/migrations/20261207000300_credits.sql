-- 8-I: credit wallets and top-ups (§8.5.8). SMS and AI credits are lots: each grant (monthly included credits of the
-- plan, a bought pack, a staff adjustment) has what is left and when it expires; use takes from the lot that expires
-- first. Wallets hold the balance for quick reads. Credits are only spent on the platform's own SMS or AI, which the
-- platform does not offer yet: private.credit_use() is the hook for that. D218.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

alter table public.plan_versions add column included_credits jsonb not null default '{}';

-- lint: platform-table credit_packs
create table public.credit_packs (
    id uuid primary key default gen_random_uuid(),
    key text not null unique check (key ~ '^[a-z][a-z0-9_]{1,30}$'),
    kind text not null check (kind in ('sms', 'ai')),
    credits integer not null check (credits between 1 and 10000000),
    price_bdt numeric(12, 2) not null check (price_bdt > 0),
    name_en text not null check (length(name_en) between 1 and 60),
    name_bn text not null check (length(name_bn) between 1 and 60),
    active boolean not null default true,
    sort integer not null default 0,
    updated_at timestamptz not null default now()
);
alter table public.credit_packs enable row level security;
revoke all on public.credit_packs from anon, authenticated;

create table public.credit_wallets (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    kind text not null check (kind in ('sms', 'ai')),
    balance integer not null default 0 check (balance >= 0),
    -- the balance right after the last grant: the low-credit alert compares with it
    reference integer not null default 0,
    -- the last alert sent: 20 (low) or 0 (empty); cleared when the balance rises again
    alerted integer,
    included_at timestamptz,
    updated_at timestamptz not null default now(),
    primary key (institution_id, kind)
);

create table public.credit_ledger (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    kind text not null check (kind in ('sms', 'ai')),
    delta integer not null,
    reason text not null check (reason in ('included', 'topup', 'usage', 'adjustment', 'expiry')),
    ref text check (length(ref) <= 120),
    -- lots (delta > 0): what is left and when it runs out
    remaining integer check (remaining >= 0),
    expires_at timestamptz,
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now()
);
create index credit_ledger_inst_idx on public.credit_ledger (institution_id, kind, created_at desc);
create index credit_ledger_lots_idx on public.credit_ledger (institution_id, kind, expires_at) where remaining > 0;

alter table public.invoices drop constraint invoices_kind_check;
alter table public.invoices add constraint invoices_kind_check check (kind in ('subscription', 'renewal', 'manual', 'topup'));
alter table public.invoices add column pack_id uuid references public.credit_packs (id) on delete set null;

alter table public.credit_wallets enable row level security;
alter table public.credit_ledger enable row level security;
revoke all on public.credit_wallets, public.credit_ledger from anon, authenticated;
create policy credit_wallets_select on public.credit_wallets for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('billing.view')));
create policy credit_ledger_select on public.credit_ledger for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('billing.view')));
grant select on public.credit_wallets, public.credit_ledger to authenticated;

-- ---------------------------------------------------------------------------
-- Lots
-- ---------------------------------------------------------------------------

-- Adds a lot (or, for a negative adjustment, takes credits) and keeps the wallet in step.
create or replace function private.credit_add(p_inst uuid, p_kind text, p_delta integer, p_reason text, p_ref text,
    p_expires timestamptz)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    bal integer;
begin
    if p_delta = 0 then
        return (select balance from public.credit_wallets where institution_id = p_inst and kind = p_kind);
    end if;
    insert into public.credit_wallets (institution_id, kind) values (p_inst, p_kind) on conflict do nothing;
    perform 1 from public.credit_wallets where institution_id = p_inst and kind = p_kind for update;
    if p_delta > 0 then
        insert into public.credit_ledger (institution_id, kind, delta, reason, ref, remaining, expires_at, created_by)
        values (p_inst, p_kind, p_delta, p_reason, left(p_ref, 120), p_delta, p_expires, auth.uid());
        update public.credit_wallets set balance = balance + p_delta, reference = balance + p_delta,
            alerted = null, updated_at = now()
        where institution_id = p_inst and kind = p_kind returning balance into bal;
        return bal;
    end if;
    return private.credit_take(p_inst, p_kind, -p_delta, p_reason, p_ref);
end
$$;

-- Takes n credits from the lots that expire first. Raises 22023 when the wallet has fewer.
create or replace function private.credit_take(p_inst uuid, p_kind text, p_n integer, p_reason text, p_ref text)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    lot record;
    left_ integer := p_n;
    take integer;
    w public.credit_wallets;
    low integer := private.platform_number('low_balance_pct', 20);
begin
    select * into w from public.credit_wallets where institution_id = p_inst and kind = p_kind for update;
    if w.institution_id is null or w.balance < p_n then
        raise exception 'Not enough % credit (needs %, have %).', p_kind, p_n, coalesce(w.balance, 0) using errcode = '22023';
    end if;
    for lot in select id, remaining from public.credit_ledger
               where institution_id = p_inst and kind = p_kind and remaining > 0 and (expires_at is null or expires_at > now())
               order by expires_at nulls last, created_at for update loop
        exit when left_ = 0;
        take := least(lot.remaining, left_);
        update public.credit_ledger set remaining = remaining - take where id = lot.id;
        left_ := left_ - take;
    end loop;
    insert into public.credit_ledger (institution_id, kind, delta, reason, ref, created_by)
    values (p_inst, p_kind, -p_n, p_reason, left(p_ref, 120), auth.uid());
    update public.credit_wallets set balance = balance - p_n, updated_at = now()
    where institution_id = p_inst and kind = p_kind returning * into w;
    -- low-credit alerts at the setting's percent and at 0, each once until the balance rises again
    if w.balance = 0 and coalesce(w.alerted, 100) > 0 then
        update public.credit_wallets set alerted = 0 where institution_id = p_inst and kind = p_kind;
        perform private.billing_notice(p_inst, 'credit-empty-' || p_kind || '-' || to_char(now(), 'YYYYMMDDHH24MI'), jsonb_build_object(
            'en', jsonb_build_object('title', case p_kind when 'sms' then 'SMS credit used up' else 'AI credit used up' end,
                'body', 'Top up under More → Plan and usage.'),
            'bn', jsonb_build_object('title', case p_kind when 'sms' then 'SMS ক্রেডিট শেষ' else 'AI ক্রেডিট শেষ' end,
                'body', 'More → প্ল্যান ও ব্যবহার থেকে টপ-আপ করুন।')));
    elsif w.reference > 0 and w.balance * 100 < w.reference * low and w.alerted is null then
        update public.credit_wallets set alerted = low where institution_id = p_inst and kind = p_kind;
        perform private.billing_notice(p_inst, 'credit-low-' || p_kind || '-' || to_char(now(), 'YYYYMMDDHH24MI'), jsonb_build_object(
            'en', jsonb_build_object('title', case p_kind when 'sms' then 'SMS credit is low' else 'AI credit is low' end,
                'body', format('%s left. Top up under More → Plan and usage.', w.balance)),
            'bn', jsonb_build_object('title', case p_kind when 'sms' then 'SMS ক্রেডিট কম' else 'AI ক্রেডিট কম' end,
                'body', format('%s বাকি। More → প্ল্যান ও ব্যবহার থেকে টপ-আপ করুন।', w.balance))));
    end if;
    return w.balance;
end
$$;

-- The hook for the platform's own SMS and AI (§8.5.8): true and spent, or false when the wallet is short (the caller
-- keeps the SMS queued or shows "AI credit used up").
create or replace function private.credit_use(p_inst uuid, p_kind text, p_n integer, p_ref text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform private.credit_take(p_inst, p_kind, p_n, 'usage', p_ref);
    return true;
exception when sqlstate '22023' then
    return false;
end
$$;

-- Daily: expire lots that ran out, and give each subscribed institution its plan's included credits once a month
-- (included credits don't carry over: the old included lot expires when the new one comes).
create or replace function private.credits_daily()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    lot record;
    r record;
    k text;
    n integer := 0;
begin
    for lot in select id, institution_id, kind, remaining, reason from public.credit_ledger
               where remaining > 0 and expires_at is not null and expires_at <= now() for update loop
        update public.credit_ledger set remaining = 0 where id = lot.id;
        insert into public.credit_ledger (institution_id, kind, delta, reason, ref)
        values (lot.institution_id, lot.kind, -lot.remaining, 'expiry', lot.reason);
        update public.credit_wallets set balance = greatest(balance - lot.remaining, 0),
            reference = greatest(reference - lot.remaining, 0), updated_at = now()
        where institution_id = lot.institution_id and kind = lot.kind;
        n := n + 1;
    end loop;
    for r in select s.institution_id, v.included_credits from public.subscriptions s
             join public.plan_versions v on v.id = s.plan_version_id
             join public.institutions i on i.id = s.institution_id
             where i.status in ('trial', 'active', 'past_due') and not i.is_practice and v.included_credits <> '{}' loop
        foreach k in array array['sms', 'ai'] loop
            continue when coalesce((r.included_credits ->> k)::int, 0) <= 0;
            continue when exists (select 1 from public.credit_wallets w where w.institution_id = r.institution_id and w.kind = k
                                  and w.included_at > now() - interval '1 month');
            -- the previous month's included lot ends now
            update public.credit_ledger set expires_at = now() where institution_id = r.institution_id and kind = k
                and reason = 'included' and remaining > 0;
            perform private.credit_expire_now(r.institution_id, k);
            perform private.credit_add(r.institution_id, k, (r.included_credits ->> k)::int, 'included', to_char(now(), 'YYYY-MM'),
                now() + interval '1 month' + interval '1 day');
            update public.credit_wallets set included_at = now() where institution_id = r.institution_id and kind = k;
            n := n + 1;
        end loop;
    end loop;
    return n;
end
$$;

create or replace function private.credit_expire_now(p_inst uuid, p_kind text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    lot record;
begin
    for lot in select id, remaining, reason from public.credit_ledger
               where institution_id = p_inst and kind = p_kind and remaining > 0 and expires_at <= now() for update loop
        update public.credit_ledger set remaining = 0 where id = lot.id;
        insert into public.credit_ledger (institution_id, kind, delta, reason, ref) values (p_inst, p_kind, -lot.remaining, 'expiry', lot.reason);
        update public.credit_wallets set balance = greatest(balance - lot.remaining, 0), reference = greatest(reference - lot.remaining, 0)
        where institution_id = p_inst and kind = p_kind;
    end loop;
end
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('credits-daily', '15 20 * * *', 'select private.credits_daily()');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Buying a pack: an invoice of kind topup; paying it adds the lot. invoice_paid gains the topup branch.
-- ---------------------------------------------------------------------------

create or replace function private.invoice_paid(p_invoice uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    i public.invoices;
    v public.plan_versions;
    inst public.institutions;
    pk public.credit_packs;
    until_ timestamptz;
begin
    update public.invoices set status = 'paid', paid_at = now() where id = p_invoice and status = 'open' returning * into i;
    if i.id is null then
        return;
    end if;
    select * into inst from public.institutions where id = i.institution_id;
    if i.kind = 'topup' then
        select * into pk from public.credit_packs where id = i.pack_id;
        perform private.credit_add(i.institution_id, pk.kind, pk.credits, 'topup', i.number,
            now() + make_interval(months => private.platform_number('credit_expiry_months', 12)));
        perform private.billing_notice(i.institution_id, 'paid-' || i.number, jsonb_build_object(
            'en', jsonb_build_object('title', '✅ Credit added', 'body', format('%s · %s %s credits', i.number, pk.credits, upper(pk.kind))),
            'bn', jsonb_build_object('title', '✅ ক্রেডিট যোগ হয়েছে', 'body', format('%s · %s %s ক্রেডিট', i.number, pk.credits, upper(pk.kind)))));
        perform private.platform_audit_write('billing.paid', i.institution_id, null, null,
            jsonb_build_object('invoice', i.number, 'total', i.total, 'pack', pk.key));
        return;
    end if;
    if i.plan_version_id is not null then
        select * into v from public.plan_versions where id = i.plan_version_id;
        until_ := greatest(coalesce(inst.paid_until, now()), now())
            + case when i.period = 'yearly' then interval '1 year' else interval '1 month' end;
        update public.institutions set paid_until = until_ where id = i.institution_id;
        insert into public.subscriptions (institution_id, plan_version_id, period, renews_at)
        values (i.institution_id, v.id, i.period, until_)
        on conflict (institution_id) do update set plan_version_id = excluded.plan_version_id, period = excluded.period,
            renews_at = excluded.renews_at, changed_at = now();
        insert into public.institution_modules (institution_id, module_key, enabled, plan_allowed)
        select i.institution_id, m.key, m.default_on, v.modules is null or m.key = any (v.modules) or m.is_core
        from public.modules m
        on conflict (institution_id, module_key) do update set plan_allowed = excluded.plan_allowed;
    end if;
    if inst.status in ('trial', 'past_due', 'grace', 'read_only') then
        perform private.set_institution_status(i.institution_id, 'active', 'paid');
    end if;
    perform private.billing_notice(i.institution_id, 'paid-' || i.number, jsonb_build_object(
        'en', jsonb_build_object('title', '✅ Payment received', 'body', format('%s · ৳%s · until %s', i.number, i.total,
            to_char(coalesce(until_, inst.paid_until) at time zone 'Asia/Dhaka', 'DD Mon YYYY'))),
        'bn', jsonb_build_object('title', '✅ পেমেন্ট পাওয়া গেছে', 'body', format('%s · ৳%s · %s পর্যন্ত', i.number, i.total,
            to_char(coalesce(until_, inst.paid_until) at time zone 'Asia/Dhaka', 'DD Mon YYYY')))));
    perform private.platform_audit_write('billing.paid', i.institution_id, null, null,
        jsonb_build_object('invoice', i.number, 'total', i.total, 'until', until_));
end
$$;

create or replace function public.credit_topup_checkout(p_pack text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    pk public.credit_packs;
    vat numeric := coalesce((private.billing_cfg() ->> 'vat_pct')::numeric, 0);
    i public.invoices;
begin
    if inst is null or not public.has_permission('billing.manage') then
        raise exception 'Only the owner can buy credits.' using errcode = '42501';
    end if;
    select * into pk from public.credit_packs where key = p_pack and active;
    if pk.id is null then
        raise exception 'Unknown pack.' using errcode = 'P0002';
    end if;
    insert into public.invoices (institution_id, number, kind, pack_id, lines, subtotal, discount, vat_rate, vat_amount, total,
        due_at, buyer, seller, created_by)
    values (inst, private.invoice_number(), 'topup', pk.id,
        jsonb_build_array(jsonb_build_object('text', pk.name_en || ' · ' || pk.credits || ' ' || upper(pk.kind) || ' credits', 'amount', pk.price_bdt)),
        pk.price_bdt, 0, vat, round(pk.price_bdt * vat / 100), pk.price_bdt + round(pk.price_bdt * vat / 100),
        now() + interval '7 days', jsonb_build_object('institution', (select name from public.institutions where id = inst)),
        coalesce(private.billing_cfg() -> 'seller', '{}'), auth.uid())
    returning * into i;
    perform private.audit(inst, 'billing.topup', 'invoice', i.id::text, null, jsonb_build_object('number', i.number, 'pack', pk.key));
    return private.invoice_json(i);
end
$$;

-- What the app shows under Plan and usage → Credits.
create or replace function public.credits_status()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.has_permission('billing.view') then
        raise exception 'You can''t see billing.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'wallets', (select coalesce(jsonb_agg(jsonb_build_object('kind', k, 'balance', coalesce(w.balance, 0),
                        'reference', coalesce(w.reference, 0),
                        'next_expiry', (select min(l.expires_at) from public.credit_ledger l where l.institution_id = inst and l.kind = k
                                        and l.remaining > 0 and l.expires_at > now()),
                        'included', (select (v.included_credits ->> k)::int from public.subscriptions s
                                     join public.plan_versions v on v.id = s.plan_version_id where s.institution_id = inst))
                        order by k), '[]')
                    from unnest(array['ai', 'sms']) k left join public.credit_wallets w on w.institution_id = inst and w.kind = k),
        'packs', (select coalesce(jsonb_agg(jsonb_build_object('key', p.key, 'kind', p.kind, 'credits', p.credits, 'price', p.price_bdt,
                        'name_en', p.name_en, 'name_bn', p.name_bn) order by p.kind, p.sort, p.credits), '[]')
                  from public.credit_packs p where p.active),
        'ledger', (select coalesce(jsonb_agg(jsonb_build_object('kind', l.kind, 'delta', l.delta, 'reason', l.reason, 'ref', l.ref,
                        'at', l.created_at) order by l.created_at desc), '[]')
                   from (select * from public.credit_ledger where institution_id = inst order by created_at desc limit 30) l),
        'can_manage', public.has_permission('billing.manage'));
end
$$;

-- ---------------------------------------------------------------------------
-- Console (platform.billing / platform.plans)
-- ---------------------------------------------------------------------------

create or replace function public.platform_credit_adjust(p_institution uuid, p_kind text, p_delta integer, p_reason text)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    bal integer;
begin
    if not public.has_platform_permission('platform.billing') then
        raise exception 'You don''t have permission to adjust billing.' using errcode = '42501';
    end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then
        raise exception 'Write a reason.' using errcode = '22023';
    end if;
    if p_kind not in ('sms', 'ai') or coalesce(p_delta, 0) = 0 or abs(p_delta) > 10000000 then
        raise exception 'Give a kind and a number of credits.' using errcode = '22023';
    end if;
    bal := private.credit_add(p_institution, p_kind, p_delta, 'adjustment', left(btrim(p_reason), 120),
        case when p_delta > 0 then now() + make_interval(months => private.platform_number('credit_expiry_months', 12)) end);
    perform private.platform_audit_write('billing.credits', p_institution, btrim(p_reason), null,
        jsonb_build_object('kind', p_kind, 'delta', p_delta, 'balance', bal));
    return bal;
end
$$;

create or replace function public.platform_credit_packs()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.plans') then
        raise exception 'You don''t have permission.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(to_jsonb(p) || jsonb_build_object(
                'sold', (select count(*) from public.invoices i where i.pack_id = p.id and i.status = 'paid')) order by p.kind, p.sort, p.credits), '[]')
            from public.credit_packs p);
end
$$;

create or replace function public.platform_credit_pack_save(p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    pk public.credit_packs;
begin
    if not public.has_platform_permission('platform.plans') then
        raise exception 'You don''t have permission.' using errcode = '42501';
    end if;
    insert into public.credit_packs (key, kind, credits, price_bdt, name_en, name_bn, active, sort)
    values (p ->> 'key', p ->> 'kind', (p ->> 'credits')::int, (p ->> 'price_bdt')::numeric, btrim(p ->> 'name_en'),
            btrim(p ->> 'name_bn'), coalesce((p ->> 'active')::boolean, true), coalesce((p ->> 'sort')::int, 0))
    on conflict (key) do update set credits = excluded.credits, price_bdt = excluded.price_bdt, name_en = excluded.name_en,
        name_bn = excluded.name_bn, active = excluded.active, sort = excluded.sort, updated_at = now()
    returning * into pk;
    perform private.platform_audit_write('credit_pack.save', null, null, null, to_jsonb(pk));
    return pk.id;
end
$$;

-- The monthly included credits of a plan's latest version (a pricing detail, not a new version).
create or replace function public.platform_plan_credits(p_key text, p_sms integer, p_ai integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    v public.plan_versions;
begin
    if not public.has_platform_permission('platform.plans') then
        raise exception 'You don''t have permission.' using errcode = '42501';
    end if;
    if coalesce(p_sms, 0) < 0 or coalesce(p_ai, 0) < 0 then
        raise exception 'Credits can''t be negative.' using errcode = '22023';
    end if;
    select pv.* into v from public.plan_versions pv join public.plans pl on pl.id = pv.plan_id where pl.key = p_key
    order by pv.version desc limit 1;
    if v.id is null then
        raise exception 'Unknown plan.' using errcode = 'P0002';
    end if;
    update public.plan_versions set included_credits = jsonb_strip_nulls(jsonb_build_object('sms', nullif(p_sms, 0), 'ai', nullif(p_ai, 0)))
    where id = v.id;
    perform private.platform_audit_write('plan.credits', null, null, jsonb_build_object('plan', p_key, 'credits', v.included_credits),
        jsonb_build_object('plan', p_key, 'sms', p_sms, 'ai', p_ai));
end
$$;

-- Credits of one institution for the console's billing section.
create or replace function public.platform_institution_credits(p_institution uuid)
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
        'wallets', (select coalesce(jsonb_object_agg(kind, balance), '{}') from public.credit_wallets where institution_id = p_institution),
        'ledger', (select coalesce(jsonb_agg(jsonb_build_object('kind', l.kind, 'delta', l.delta, 'reason', l.reason, 'ref', l.ref,
                        'at', l.created_at) order by l.created_at desc), '[]')
                   from (select * from public.credit_ledger where institution_id = p_institution order by created_at desc limit 20) l));
end
$$;


-- The console's plan list shows the included credits; a new version of a plan keeps them unless it sets its own.
create or replace function public.platform_plans()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not (public.has_platform_permission('platform.plans') or public.has_platform_permission('platform.institutions.read')) then
        raise exception 'You don''t have permission to see plans.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'key', p.key, 'name_en', p.name_en, 'name_bn', p.name_bn,
                'public', p.public, 'version', v.version, 'version_id', v.id, 'price_monthly_bdt', v.price_monthly_bdt,
                'price_yearly_bdt', v.price_yearly_bdt, 'limits', v.limits, 'modules', v.modules, 'included_credits', v.included_credits,
                'subscribers', (select count(*) from public.subscriptions s join public.plan_versions pv on pv.id = s.plan_version_id
                                where pv.plan_id = p.id)) order by p.sort), '[]')
            from public.plans p
            cross join lateral (select * from public.plan_versions pv where pv.plan_id = p.id order by pv.version desc limit 1) v);
end
$$;

create or replace function private.plan_version_credits_trigger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.included_credits = '{}' then
        new.included_credits := coalesce((select v.included_credits from public.plan_versions v where v.plan_id = new.plan_id
                                          order by v.version desc limit 1), '{}');
    end if;
    return new;
end
$$;

create trigger plan_versions_keep_credits before insert on public.plan_versions
    for each row execute function private.plan_version_credits_trigger();

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke all on function private.credit_add(uuid, text, integer, text, text, timestamptz), private.credit_take(uuid, text, integer, text, text),
    private.credit_use(uuid, text, integer, text), private.credits_daily(), private.credit_expire_now(uuid, text),
    private.plan_version_credits_trigger() from public, anon, authenticated;
revoke all on function public.credit_topup_checkout(text), public.credits_status(), public.platform_credit_adjust(uuid, text, integer, text),
    public.platform_credit_packs(), public.platform_credit_pack_save(jsonb), public.platform_plan_credits(text, integer, integer),
    public.platform_institution_credits(uuid) from public, anon;
grant execute on function public.credit_topup_checkout(text), public.credits_status(), public.platform_credit_adjust(uuid, text, integer, text),
    public.platform_credit_packs(), public.platform_credit_pack_save(jsonb), public.platform_plan_credits(text, integer, integer),
    public.platform_institution_credits(uuid) to authenticated;
