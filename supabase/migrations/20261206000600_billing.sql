-- 8-F: billing for the institution's subscription to the platform (§8.5): checkout invoices with coupons and VAT, a public
-- billing page, gateway-ready payment settlement (no keys; like D160), bank transfer confirmed by the platform,
-- renewals and trial notices, manual adjustments. D215.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

-- lint: platform-table coupons
create table public.coupons (
    id uuid primary key default gen_random_uuid(),
    code text not null unique check (code ~ '^[A-Z0-9]{4,20}$'),
    kind text not null check (kind in ('percent', 'fixed')),
    value numeric(12, 2) not null check (value > 0),
    -- how many invoices it applies to per institution; null = forever
    months integer check (months between 1 and 120),
    plans text[],
    valid_from timestamptz,
    valid_to timestamptz,
    max_total integer check (max_total > 0),
    new_only boolean not null default false,
    active boolean not null default true,
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    check (kind <> 'percent' or value <= 100)
);
alter table public.coupons enable row level security;
revoke all on public.coupons from anon, authenticated;

create table public.invoices (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    number text not null unique,
    kind text not null default 'subscription' check (kind in ('subscription', 'renewal', 'manual')),
    plan_version_id uuid references public.plan_versions (id),
    period text not null default 'monthly' check (period in ('monthly', 'yearly')),
    period_start timestamptz,
    period_end timestamptz,
    lines jsonb not null default '[]',
    subtotal numeric(12, 2) not null default 0,
    discount numeric(12, 2) not null default 0,
    vat_rate numeric(5, 2) not null default 0,
    vat_amount numeric(12, 2) not null default 0,
    total numeric(12, 2) not null default 0,
    coupon_id uuid references public.coupons (id) on delete set null,
    status text not null default 'open' check (status in ('draft', 'open', 'paid', 'void', 'uncollectible')),
    due_at timestamptz,
    paid_at timestamptz,
    buyer jsonb not null default '{}',
    seller jsonb not null default '{}',
    -- the public billing page /billing/<token>
    pay_token text not null unique default private.random_token(),
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now()
);
create index invoices_inst_idx on public.invoices (institution_id, created_at desc);
create index invoices_open_idx on public.invoices (status, due_at) where status = 'open';

create table public.billing_payments (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    invoice_id uuid not null references public.invoices (id) on delete cascade,
    method text not null check (method in ('bkash', 'nagad', 'card', 'bank', 'manual')),
    gateway text,
    gateway_ref text unique,
    amount numeric(12, 2) not null check (amount >= 0),
    status text not null default 'pending' check (status in ('pending', 'succeeded', 'failed', 'refunded')),
    failure_reason text check (length(failure_reason) <= 300),
    -- a second payment for a paid invoice: kept as credit, never a second period
    duplicate boolean not null default false,
    confirmed_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    settled_at timestamptz
);
create index billing_payments_invoice_idx on public.billing_payments (invoice_id);

-- lint: platform-table invoice_counters
create table private.invoice_counters (
    year integer primary key,
    n integer not null default 0
);
alter table private.invoice_counters enable row level security;
revoke all on private.invoice_counters from public, anon, authenticated;

alter table public.invoices enable row level security;
alter table public.billing_payments enable row level security;
revoke all on public.invoices, public.billing_payments from anon, authenticated;
create policy invoices_select on public.invoices for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('billing.view')));
create policy billing_payments_select on public.billing_payments for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('billing.view')));
grant select on public.invoices, public.billing_payments to authenticated;

-- ---------------------------------------------------------------------------
-- Helpers. Settings live in platform_config 'billing': {vat_pct, seller: {name, address, bin}, bank: "how to pay",
-- gateways: ["bkash", "nagad", "card"]} — gateways are listed only once their keys are in server secrets.
-- ---------------------------------------------------------------------------

create or replace function private.billing_cfg()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((select value from public.platform_config where key = 'billing'), '{}')
$$;

create or replace function private.invoice_number()
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    y integer := extract(year from now() at time zone 'Asia/Dhaka')::int;
    n integer;
begin
    insert into private.invoice_counters (year, n) values (y, 1)
    on conflict (year) do update set n = private.invoice_counters.n + 1
    returning private.invoice_counters.n into n;
    return format('INV-%s-%s', y, lpad(n::text, 5, '0'));
end
$$;

-- A coupon for this plan and institution, or an exception with the reason.
create or replace function private.coupon_for(p_code text, p_plan text, p_institution uuid)
returns public.coupons
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    c public.coupons;
    used integer;
begin
    select * into c from public.coupons where code = upper(btrim(p_code));
    if c.id is null or not c.active or (c.valid_from is not null and c.valid_from > now()) or (c.valid_to is not null and c.valid_to < now()) then
        raise exception 'This code is not valid.' using errcode = '22023';
    end if;
    if c.plans is not null and cardinality(c.plans) > 0 and not (p_plan = any (c.plans)) then
        raise exception 'This code is not valid for this plan.' using errcode = '22023';
    end if;
    if c.max_total is not null and (select count(distinct institution_id) from public.invoices where coupon_id = c.id and status = 'paid') >= c.max_total then
        raise exception 'This code has been used up.' using errcode = '22023';
    end if;
    select count(*) into used from public.invoices where coupon_id = c.id and institution_id = p_institution and status = 'paid';
    if c.months is not null and used >= c.months then
        raise exception 'This code has already been used.' using errcode = '22023';
    end if;
    if c.new_only and used = 0 and exists (select 1 from public.invoices where institution_id = p_institution and status = 'paid') then
        raise exception 'This code is for new customers.' using errcode = '22023';
    end if;
    return c;
end
$$;

-- Price, discount, VAT and total for a plan version and period (৳, whole taka).
create or replace function private.billing_amounts(p_version public.plan_versions, p_period text, p_coupon public.coupons)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    price numeric := coalesce(case when p_period = 'yearly' then p_version.price_yearly_bdt else p_version.price_monthly_bdt end, 0);
    disc numeric := 0;
    vat numeric := coalesce((private.billing_cfg() ->> 'vat_pct')::numeric, 0);
    net numeric;
begin
    if p_coupon.id is not null then
        disc := round(case when p_coupon.kind = 'percent' then price * p_coupon.value / 100 else least(p_coupon.value, price) end);
    end if;
    net := price - disc;
    return jsonb_build_object('subtotal', price, 'discount', disc, 'vat_rate', vat, 'vat_amount', round(net * vat / 100),
        'total', net + round(net * vat / 100),
        'coupon', case when p_coupon.id is not null then jsonb_build_object('code', p_coupon.code,
            'text', case when p_coupon.kind = 'percent' then trim(to_char(p_coupon.value, 'FM999')) || ' % off' else '৳' || p_coupon.value || ' off' end
                || case when p_coupon.months is null then '' when p_coupon.months = 1 then ' once' else format(' for %s payments', p_coupon.months) end) end);
end
$$;

create or replace function private.invoice_json(i public.invoices)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', i.id, 'number', i.number, 'kind', i.kind, 'period', i.period, 'period_start', i.period_start,
        'period_end', i.period_end, 'lines', i.lines, 'subtotal', i.subtotal, 'discount', i.discount, 'vat_rate', i.vat_rate,
        'vat_amount', i.vat_amount, 'total', i.total, 'status', i.status, 'due_at', i.due_at, 'paid_at', i.paid_at,
        'created_at', i.created_at,
        'plan', (select p.name_en from public.plan_versions v join public.plans p on p.id = v.plan_id where v.id = i.plan_version_id),
        'pay_path', case when i.status = 'open' then '/billing/' || i.pay_token end)
$$;

-- Makes an open invoice for a plan and period.
create or replace function private.invoice_create(p_institution uuid, p_kind text, p_version public.plan_versions, p_period text,
    p_coupon public.coupons, p_start timestamptz, p_buyer jsonb)
returns public.invoices
language plpgsql
security definer
set search_path = ''
as $$
declare
    amt jsonb := private.billing_amounts(p_version, p_period, p_coupon);
    pname text := (select name_en from public.plans where id = p_version.plan_id);
    i public.invoices;
begin
    insert into public.invoices (institution_id, number, kind, plan_version_id, period, period_start, period_end, lines,
        subtotal, discount, vat_rate, vat_amount, total, coupon_id, due_at, buyer, seller, created_by)
    values (p_institution, private.invoice_number(), p_kind, p_version.id, p_period, p_start,
        p_start + case when p_period = 'yearly' then interval '1 year' else interval '1 month' end,
        jsonb_build_array(jsonb_build_object('text', pname || ' · ' || p_period, 'amount', amt -> 'subtotal'))
            || case when (amt ->> 'discount')::numeric > 0
                    then jsonb_build_array(jsonb_build_object('text', 'Discount ' || (amt #>> '{coupon,code}'), 'amount', -(amt ->> 'discount')::numeric))
                    else '[]'::jsonb end,
        (amt ->> 'subtotal')::numeric, (amt ->> 'discount')::numeric, (amt ->> 'vat_rate')::numeric, (amt ->> 'vat_amount')::numeric,
        (amt ->> 'total')::numeric, p_coupon.id, greatest(p_start, now() + interval '7 days'),
        coalesce(p_buyer, '{}') || jsonb_build_object('institution', (select name from public.institutions where id = p_institution)),
        coalesce(private.billing_cfg() -> 'seller', '{}'), auth.uid())
    returning * into i;
    return i;
end
$$;

-- An invoice is paid: the plan and period are set and a lapsed institution is active again (§1.27.6).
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
    until_ timestamptz;
begin
    update public.invoices set status = 'paid', paid_at = now() where id = p_invoice and status = 'open' returning * into i;
    if i.id is null then
        return;
    end if;
    select * into inst from public.institutions where id = i.institution_id;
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

-- ---------------------------------------------------------------------------
-- The institution (More → Plan and usage → Billing)
-- ---------------------------------------------------------------------------

create or replace function public.billing_status()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst public.institutions;
begin
    if public.current_institution_id() is null or not public.has_permission('billing.view') then
        raise exception 'You can''t see billing.' using errcode = '42501';
    end if;
    select * into inst from public.institutions where id = public.current_institution_id();
    return jsonb_build_object(
        'status', inst.status, 'paid_until', inst.paid_until, 'trial_ends_at', inst.trial_ends_at,
        'can_manage', public.has_permission('billing.manage'),
        'invoices', (select coalesce(jsonb_agg(private.invoice_json(i) order by i.created_at desc), '[]')
                     from (select * from public.invoices where institution_id = inst.id and status <> 'draft'
                           order by created_at desc limit 24) i),
        'payments', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'invoice', i.number, 'method', p.method,
                        'amount', p.amount, 'status', p.status, 'reference', p.gateway_ref, 'at', coalesce(p.settled_at, p.created_at))
                        order by p.created_at desc), '[]')
                     from public.billing_payments p join public.invoices i on i.id = p.invoice_id where p.institution_id = inst.id),
        'plans', (select coalesce(jsonb_agg(jsonb_build_object('key', p.key, 'name_en', p.name_en, 'name_bn', p.name_bn,
                        'monthly', v.price_monthly_bdt, 'yearly', v.price_yearly_bdt, 'limits', v.limits) order by p.sort), '[]')
                  from public.plans p
                  cross join lateral (select * from public.plan_versions pv where pv.plan_id = p.id order by pv.version desc limit 1) v
                  where p.public and p.key <> 'trial' and (v.price_monthly_bdt is not null or v.price_yearly_bdt is not null)));
end
$$;

create or replace function public.billing_quote(p_plan text, p_period text, p_coupon text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v public.plan_versions;
    c public.coupons;
begin
    if not public.has_permission('billing.manage') then
        raise exception 'Only the owner can pay or change the plan.' using errcode = '42501';
    end if;
    select pv.* into v from public.plan_versions pv join public.plans p on p.id = pv.plan_id
    where p.key = p_plan and p.public order by pv.version desc limit 1;
    if v.id is null then
        raise exception 'Unknown plan.' using errcode = 'P0002';
    end if;
    if nullif(btrim(p_coupon), '') is not null then
        c := private.coupon_for(p_coupon, p_plan, public.current_institution_id());
    end if;
    return private.billing_amounts(v, case when p_period = 'yearly' then 'yearly' else 'monthly' end, c);
end
$$;

-- Makes the invoice and returns where to pay it. An earlier open checkout invoice is voided.
create or replace function public.billing_checkout(p_plan text, p_period text, p_coupon text default null, p_buyer jsonb default '{}')
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v public.plan_versions;
    c public.coupons;
    i public.invoices;
    buyer jsonb;
begin
    if inst is null or not public.has_permission('billing.manage') then
        raise exception 'Only the owner can pay or change the plan.' using errcode = '42501';
    end if;
    select pv.* into v from public.plan_versions pv join public.plans p on p.id = pv.plan_id
    where p.key = p_plan and p.public order by pv.version desc limit 1;
    if v.id is null then
        raise exception 'Unknown plan.' using errcode = 'P0002';
    end if;
    if coalesce(case when p_period = 'yearly' then v.price_yearly_bdt else v.price_monthly_bdt end, 0) <= 0 then
        raise exception 'This plan has no price for that period. Contact us.' using errcode = '22023';
    end if;
    if nullif(btrim(p_coupon), '') is not null then
        c := private.coupon_for(p_coupon, p_plan, inst);
    end if;
    buyer := jsonb_strip_nulls(jsonb_build_object('legal_name', left(nullif(btrim(p_buyer ->> 'legal_name'), ''), 160),
        'address', left(nullif(btrim(p_buyer ->> 'address'), ''), 300), 'bin', left(nullif(btrim(p_buyer ->> 'bin'), ''), 30),
        'email', left(nullif(btrim(p_buyer ->> 'email'), ''), 120), 'phone', left(nullif(btrim(p_buyer ->> 'phone'), ''), 20)));
    update public.invoices set status = 'void' where institution_id = inst and status = 'open' and kind = 'subscription';
    i := private.invoice_create(inst, 'subscription', v, case when p_period = 'yearly' then 'yearly' else 'monthly' end, c,
        greatest(coalesce((select paid_until from public.institutions where id = inst), now()), now()), buyer);
    perform private.audit(inst, 'billing.checkout', 'invoice', i.id::text, null,
        jsonb_build_object('number', i.number, 'plan', p_plan, 'period', i.period, 'total', i.total));
    return private.invoice_json(i);
end
$$;

-- The public billing page (anon): the invoice by its token, how to pay, and nothing else.
create or replace function public.billing_page(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    i public.invoices;
    cfg jsonb := private.billing_cfg();
begin
    select * into i from public.invoices where pay_token = p_token and status in ('open', 'paid');
    if i.id is null then
        return null;
    end if;
    return private.invoice_json(i) - 'pay_path' || jsonb_build_object(
        'institution', (select name from public.institutions where id = i.institution_id),
        'seller', i.seller, 'buyer', i.buyer - 'phone' - 'email',
        'gateways', coalesce(cfg -> 'gateways', '[]'), 'bank', cfg ->> 'bank',
        'pending', exists (select 1 from public.billing_payments p where p.invoice_id = i.id and p.status = 'pending'));
end
$$;

-- ---------------------------------------------------------------------------
-- Settlement (service role only): called by billing-webhook/<gateway> after it re-queries the gateway.
-- Idempotent by gateway_ref; a second payment for a paid invoice is kept as a duplicate (credit), never a second period.
-- ---------------------------------------------------------------------------

create or replace function public.billing_payment_settle(p_token text, p_method text, p_gateway text, p_ref text, p_status text,
    p_amount numeric, p_reason text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    i public.invoices;
    p public.billing_payments;
begin
    if p_status not in ('pending', 'succeeded', 'failed') or nullif(btrim(p_ref), '') is null then
        raise exception 'Bad settlement.' using errcode = '22023';
    end if;
    select * into i from public.invoices where pay_token = p_token for update;
    if i.id is null then
        raise exception 'Unknown invoice.' using errcode = 'P0002';
    end if;
    select * into p from public.billing_payments where gateway_ref = p_ref for update;
    if p.id is not null and p.status = 'succeeded' then
        return jsonb_build_object('payment', p.id, 'status', p.status, 'again', true);
    end if;
    if p.id is null then
        insert into public.billing_payments (institution_id, invoice_id, method, gateway, gateway_ref, amount, status, failure_reason)
        values (i.institution_id, i.id, p_method, p_gateway, p_ref, coalesce(p_amount, 0), p_status, left(p_reason, 300))
        returning * into p;
    else
        update public.billing_payments set status = p_status, amount = coalesce(p_amount, amount), failure_reason = left(p_reason, 300)
        where id = p.id returning * into p;
    end if;
    if p_status = 'succeeded' then
        update public.billing_payments set settled_at = now(),
            duplicate = i.status = 'paid' or coalesce(p_amount, 0) < i.total
        where id = p.id returning * into p;
        if i.status = 'open' and coalesce(p_amount, 0) >= i.total then
            perform private.invoice_paid(i.id);
        end if;
    elsif p_status = 'failed' then
        perform private.billing_notice(i.institution_id, 'pay-failed-' || p_ref, jsonb_build_object(
            'en', jsonb_build_object('title', 'Payment failed', 'body', coalesce(left(p_reason, 120), 'The payment did not go through. Nothing was charged.')),
            'bn', jsonb_build_object('title', 'পেমেন্ট হয়নি', 'body', coalesce(left(p_reason, 120), 'পেমেন্ট সম্পন্ন হয়নি। কোনো টাকা কাটা হয়নি।'))));
    end if;
    return jsonb_build_object('payment', p.id, 'status', p.status, 'duplicate', p.duplicate,
        'invoice_status', (select status from public.invoices where id = i.id));
end
$$;

-- ---------------------------------------------------------------------------
-- Daily (02:25 Dhaka): trial reminders at 7, 3 and 1 days; renewal invoices 7 days before paid_until.
-- ---------------------------------------------------------------------------

create or replace function private.billing_daily()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    r record;
    v public.plan_versions;
    i public.invoices;
    d integer;
    n integer := 0;
begin
    for r in select id, trial_ends_at from public.institutions
             where status = 'trial' and not is_practice and trial_ends_at between now() and now() + interval '7 days 1 hour' loop
        d := ceil(extract(epoch from r.trial_ends_at - now()) / 86400)::int;
        if d in (7, 3, 1) then
            perform private.billing_notice(r.id, 'trial-' || d, jsonb_build_object(
                'en', jsonb_build_object('title', format('Your trial ends in %s day%s', d, case when d = 1 then '' else 's' end),
                    'body', 'Choose a plan under More → Plan and usage to keep working.'),
                'bn', jsonb_build_object('title', format('আপনার ট্রায়াল %s দিনে শেষ হবে', d),
                    'body', 'কাজ চালু রাখতে More → প্ল্যান ও ব্যবহার থেকে একটি প্ল্যান বেছে নিন।')));
            n := n + 1;
        end if;
    end loop;
    for r in select s.institution_id, s.plan_version_id, s.period, i2.paid_until from public.subscriptions s
             join public.institutions i2 on i2.id = s.institution_id
             where i2.status in ('active', 'past_due') and not i2.is_practice
               and i2.paid_until between now() and now() + interval '7 days'
               and not exists (select 1 from public.invoices x where x.institution_id = s.institution_id and x.kind = 'renewal'
                               and x.period_start = i2.paid_until and x.status in ('open', 'paid')) loop
        select * into v from public.plan_versions where id = r.plan_version_id;
        continue when coalesce(case when r.period = 'yearly' then v.price_yearly_bdt else v.price_monthly_bdt end, 0) <= 0;
        i := private.invoice_create(r.institution_id, 'renewal', v, r.period, null, r.paid_until, '{}');
        update public.invoices set due_at = r.paid_until where id = i.id;
        perform private.billing_notice(r.institution_id, 'renewal-' || i.number, jsonb_build_object(
            'en', jsonb_build_object('title', format('Your plan renews on %s', to_char(r.paid_until at time zone 'Asia/Dhaka', 'DD Mon')),
                'body', format('Pay ৳%s under More → Plan and usage.', i.total)),
            'bn', jsonb_build_object('title', format('%s তারিখে প্ল্যান নবায়ন', to_char(r.paid_until at time zone 'Asia/Dhaka', 'DD Mon')),
                'body', format('More → প্ল্যান ও ব্যবহার থেকে ৳%s পরিশোধ করুন।', i.total))));
        n := n + 1;
    end loop;
    return n;
end
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('billing-renewals', '25 20 * * *', 'select private.billing_daily()');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Platform console (platform.billing)
-- ---------------------------------------------------------------------------

create or replace function public.platform_invoices(p_status text default null, p_institution uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.billing') then
        raise exception 'You don''t have permission to see billing.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(private.invoice_json(i) || jsonb_build_object('institution_id', i.institution_id,
                'institution', (select name from public.institutions where id = i.institution_id),
                'payments', (select coalesce(jsonb_agg(jsonb_build_object('method', p.method, 'amount', p.amount, 'status', p.status,
                    'reference', p.gateway_ref, 'duplicate', p.duplicate)), '[]') from public.billing_payments p where p.invoice_id = i.id))
                order by i.created_at desc), '[]')
            from (select * from public.invoices where (p_status is null or status = p_status)
                    and (p_institution is null or institution_id = p_institution) order by created_at desc limit 200) i);
end
$$;

-- A bank transfer or other manual payment, confirmed by platform staff.
create or replace function public.platform_billing_confirm(p_invoice uuid, p_reference text, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    i public.invoices;
begin
    if not public.has_platform_permission('platform.billing') then
        raise exception 'You don''t have permission to confirm payments.' using errcode = '42501';
    end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 or length(btrim(coalesce(p_reference, ''))) < 3 then
        raise exception 'Write the bank reference and a reason.' using errcode = '22023';
    end if;
    select * into i from public.invoices where id = p_invoice;
    if i.id is null or i.status <> 'open' then
        raise exception 'Only an open invoice can be marked paid.' using errcode = '22023';
    end if;
    insert into public.billing_payments (institution_id, invoice_id, method, gateway, gateway_ref, amount, status, confirmed_by, settled_at)
    values (i.institution_id, i.id, 'bank', 'manual', 'bank:' || btrim(p_reference), i.total, 'succeeded', auth.uid(), now());
    perform private.platform_audit_write('billing.confirm', i.institution_id, btrim(p_reason), null,
        jsonb_build_object('invoice', i.number, 'reference', btrim(p_reference), 'total', i.total));
    perform private.invoice_paid(i.id);
end
$$;

-- extend_trial / extend_period (days), void (write off an open invoice).
create or replace function public.platform_billing_adjust(p_institution uuid, p_kind text, p_days integer, p_reason text,
    p_invoice uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst public.institutions;
    after_ jsonb;
begin
    if not public.has_platform_permission('platform.billing') then
        raise exception 'You don''t have permission to adjust billing.' using errcode = '42501';
    end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then
        raise exception 'Write a reason.' using errcode = '22023';
    end if;
    select * into inst from public.institutions where id = p_institution;
    if inst.id is null then
        raise exception 'Institution not found.' using errcode = 'P0002';
    end if;
    if p_kind in ('extend_trial', 'extend_period') and coalesce(p_days, 0) not between 1 and 366 then
        raise exception 'Days must be 1 to 366.' using errcode = '22023';
    end if;
    if p_kind = 'extend_trial' then
        update public.institutions set trial_ends_at = greatest(coalesce(trial_ends_at, now()), now()) + make_interval(days => p_days)
        where id = p_institution returning jsonb_build_object('trial_ends_at', trial_ends_at) into after_;
        if inst.status in ('grace', 'read_only') and inst.paid_until is null then
            perform private.set_institution_status(p_institution, 'trial', 'trial_extended');
        end if;
    elsif p_kind = 'extend_period' then
        update public.institutions set paid_until = greatest(coalesce(paid_until, now()), now()) + make_interval(days => p_days)
        where id = p_institution returning jsonb_build_object('paid_until', paid_until) into after_;
        update public.subscriptions set renews_at = (select paid_until from public.institutions where id = p_institution)
        where institution_id = p_institution;
        if inst.status in ('past_due', 'grace', 'read_only') then
            perform private.set_institution_status(p_institution, 'active', 'period_extended');
        end if;
    elsif p_kind = 'void' then
        update public.invoices set status = 'uncollectible' where id = p_invoice and institution_id = p_institution and status = 'open'
        returning jsonb_build_object('invoice', number, 'status', status) into after_;
        if after_ is null then
            raise exception 'Only an open invoice of this institution can be written off.' using errcode = '22023';
        end if;
    else
        raise exception 'Unknown adjustment.' using errcode = '22023';
    end if;
    perform private.platform_audit_write('billing.' || p_kind, p_institution, btrim(p_reason),
        jsonb_build_object('trial_ends_at', inst.trial_ends_at, 'paid_until', inst.paid_until, 'status', inst.status), after_);
    return after_;
end
$$;

create or replace function public.platform_coupons()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.billing') then
        raise exception 'You don''t have permission to see coupons.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(to_jsonb(c) - 'created_by' || jsonb_build_object(
                'used', (select count(*) from public.invoices i where i.coupon_id = c.id and i.status = 'paid')) order by c.created_at desc), '[]')
            from public.coupons c);
end
$$;

create or replace function public.platform_coupon_save(p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    c public.coupons;
begin
    if not public.has_platform_permission('platform.billing') then
        raise exception 'You don''t have permission to change coupons.' using errcode = '42501';
    end if;
    insert into public.coupons (code, kind, value, months, plans, valid_from, valid_to, max_total, new_only, active, created_by)
    values (upper(btrim(p ->> 'code')), p ->> 'kind', (p ->> 'value')::numeric, (p ->> 'months')::int,
        case when jsonb_typeof(p -> 'plans') = 'array' and jsonb_array_length(p -> 'plans') > 0
             then array(select jsonb_array_elements_text(p -> 'plans')) end,
        (p ->> 'valid_from')::timestamptz, (p ->> 'valid_to')::timestamptz, (p ->> 'max_total')::int,
        coalesce((p ->> 'new_only')::boolean, false), coalesce((p ->> 'active')::boolean, true), auth.uid())
    on conflict (code) do update set active = excluded.active, valid_to = excluded.valid_to, max_total = excluded.max_total
    returning * into c;
    perform private.platform_audit_write('coupon.save', null, null, null, to_jsonb(c) - 'created_by');
    return c.id;
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke all on function private.billing_cfg(), private.invoice_number(), private.coupon_for(text, text, uuid),
    private.billing_amounts(public.plan_versions, text, public.coupons), private.invoice_json(public.invoices),
    private.invoice_create(uuid, text, public.plan_versions, text, public.coupons, timestamptz, jsonb), private.invoice_paid(uuid),
    private.billing_daily() from public, anon, authenticated;
revoke all on function public.billing_status(), public.billing_quote(text, text, text), public.billing_checkout(text, text, text, jsonb),
    public.billing_page(text), public.billing_payment_settle(text, text, text, text, text, numeric, text), public.platform_invoices(text, uuid),
    public.platform_billing_confirm(uuid, text, text), public.platform_billing_adjust(uuid, text, integer, text, uuid),
    public.platform_coupons(), public.platform_coupon_save(jsonb) from public, anon, authenticated;
grant execute on function public.billing_status(), public.billing_quote(text, text, text), public.billing_checkout(text, text, text, jsonb),
    public.platform_invoices(text, uuid), public.platform_billing_confirm(uuid, text, text),
    public.platform_billing_adjust(uuid, text, integer, text, uuid), public.platform_coupons(), public.platform_coupon_save(jsonb)
    to authenticated;
grant execute on function public.billing_page(text) to anon, authenticated;
grant execute on function public.billing_payment_settle(text, text, text, text, text, numeric, text) to service_role;
