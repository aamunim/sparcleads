-- 8-J: plan changes and dunning (spec §8.5.3, §8.5.7).
--  * An active, paid institution that picks a dearer plan for the same period pays the difference for the days left
--    (proration `day_based`, or the whole difference with `none`) and moves up at once; its paid period stays.
--  * A cheaper plan or another period is scheduled for the end of the paid period (the renewal invoice uses it), or
--    paid ahead (the plan changes when the paid period ends).
--  * Auto-renew can be turned off: no renewal invoice is made and the plan ends at the end of the paid period.
--  * Dunning: an unpaid period end goes to past_due (`past_due_days`), then grace, then read-only; each step tells
--    the owners once per period.

alter table public.subscriptions
    add column auto_renew boolean not null default true,
    add column next_plan_version_id uuid references public.plan_versions (id),
    add column next_period text check (next_period in ('monthly', 'yearly')),
    add column next_at timestamptz;

alter table public.invoices drop constraint invoices_kind_check;
alter table public.invoices add constraint invoices_kind_check check (kind in ('subscription', 'renewal', 'manual', 'topup', 'upgrade'));

-- ---------------------------------------------------------------------------
-- What picking a plan means right now
-- ---------------------------------------------------------------------------

-- mode: new (no paid period running: a new period from now), renew (the same plan and period: the next period),
-- upgrade (dearer, same period: pay the difference now), scheduled (cheaper or another period: at the period end).
create or replace function private.plan_change(p_institution uuid, p_version public.plan_versions, p_period text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst public.institutions;
    s public.subscriptions;
    cur public.plan_versions;
    cur_price numeric;
    new_price numeric;
    span interval;
    factor numeric;
begin
    select * into inst from public.institutions where id = p_institution;
    select * into s from public.subscriptions where institution_id = p_institution;
    if inst.status <> 'active' or inst.paid_until is null or inst.paid_until <= now() or s.institution_id is null then
        return jsonb_build_object('mode', 'new', 'effective_at', now());
    end if;
    select * into cur from public.plan_versions where id = s.plan_version_id;
    cur_price := coalesce(case when s.period = 'yearly' then cur.price_yearly_bdt else cur.price_monthly_bdt end, 0);
    new_price := coalesce(case when p_period = 'yearly' then p_version.price_yearly_bdt else p_version.price_monthly_bdt end, 0);
    if cur.plan_id = p_version.plan_id and s.period = p_period then
        return jsonb_build_object('mode', 'renew', 'effective_at', inst.paid_until);
    end if;
    if s.period = p_period and new_price > cur_price and cur_price > 0 then
        span := case when s.period = 'yearly' then interval '1 year' else interval '1 month' end;
        factor := case when coalesce((select value #>> '{}' from public.platform_config where key = 'proration'), 'day_based') = 'none' then 1
                       else least(1, extract(epoch from inst.paid_until - now()) / extract(epoch from inst.paid_until - (inst.paid_until - span))) end;
        return jsonb_build_object('mode', 'upgrade', 'effective_at', now(), 'until', inst.paid_until,
            'days_left', ceil(extract(epoch from inst.paid_until - now()) / 86400)::int,
            'difference', round((new_price - cur_price) * factor));
    end if;
    return jsonb_build_object('mode', 'scheduled', 'effective_at', inst.paid_until);
end
$$;

-- The amounts for an upgrade: the prorated difference, VAT on top; coupons don't apply.
create or replace function private.upgrade_amounts(p_change jsonb)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('subtotal', d, 'discount', 0, 'vat_rate', vat, 'vat_amount', round(d * vat / 100),
        'total', d + round(d * vat / 100), 'coupon', null)
    from (select (p_change ->> 'difference')::numeric d, coalesce((private.billing_cfg() ->> 'vat_pct')::numeric, 0) vat) x
$$;

create or replace function private.plan_version_for(p_plan text)
returns public.plan_versions
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    v public.plan_versions;
begin
    select pv.* into v from public.plan_versions pv join public.plans p on p.id = pv.plan_id
    where p.key = p_plan and p.public order by pv.version desc limit 1;
    if v.id is null then
        raise exception 'Unknown plan.' using errcode = 'P0002';
    end if;
    return v;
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
    inst uuid := public.current_institution_id();
    v public.plan_versions;
    c public.coupons;
    per text := case when p_period = 'yearly' then 'yearly' else 'monthly' end;
    ch jsonb;
begin
    if not public.has_permission('billing.manage') then
        raise exception 'Only the owner can pay or change the plan.' using errcode = '42501';
    end if;
    v := private.plan_version_for(p_plan);
    ch := private.plan_change(inst, v, per);
    if ch ->> 'mode' = 'upgrade' then
        return private.upgrade_amounts(ch) || jsonb_build_object('mode', 'upgrade', 'effective_at', ch -> 'effective_at',
            'days_left', ch -> 'days_left', 'until', ch -> 'until');
    end if;
    if nullif(btrim(p_coupon), '') is not null then
        c := private.coupon_for(p_coupon, p_plan, inst);
    end if;
    return private.billing_amounts(v, per, c) || jsonb_build_object('mode', ch ->> 'mode', 'effective_at', ch -> 'effective_at');
end
$$;

-- Makes the invoice and returns where to pay it. An earlier open checkout or upgrade invoice is voided. A cheaper
-- plan or another period can be paid ahead: the invoice starts at the end of the paid period and the plan changes then.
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
    per text := case when p_period = 'yearly' then 'yearly' else 'monthly' end;
    ch jsonb;
    amt jsonb;
    s public.subscriptions;
begin
    if inst is null or not public.has_permission('billing.manage') then
        raise exception 'Only the owner can pay or change the plan.' using errcode = '42501';
    end if;
    v := private.plan_version_for(p_plan);
    if coalesce(case when per = 'yearly' then v.price_yearly_bdt else v.price_monthly_bdt end, 0) <= 0 then
        raise exception 'This plan has no price for that period. Contact us.' using errcode = '22023';
    end if;
    ch := private.plan_change(inst, v, per);
    buyer := jsonb_strip_nulls(jsonb_build_object('legal_name', left(nullif(btrim(p_buyer ->> 'legal_name'), ''), 160),
        'address', left(nullif(btrim(p_buyer ->> 'address'), ''), 300), 'bin', left(nullif(btrim(p_buyer ->> 'bin'), ''), 30),
        'email', left(nullif(btrim(p_buyer ->> 'email'), ''), 120), 'phone', left(nullif(btrim(p_buyer ->> 'phone'), ''), 20)));
    update public.invoices set status = 'void' where institution_id = inst and status = 'open' and kind in ('subscription', 'upgrade');
    if ch ->> 'mode' = 'upgrade' then
        select * into s from public.subscriptions where institution_id = inst;
        amt := private.upgrade_amounts(ch);
        insert into public.invoices (institution_id, number, kind, plan_version_id, period, period_start, period_end, lines,
            subtotal, discount, vat_rate, vat_amount, total, due_at, buyer, seller, created_by)
        values (inst, private.invoice_number(), 'upgrade', v.id, s.period, now(), (ch ->> 'until')::timestamptz,
            jsonb_build_array(jsonb_build_object('text', format('Upgrade to %s · %s days left', (select name_en from public.plans where id = v.plan_id),
                ch ->> 'days_left'), 'amount', amt -> 'subtotal')),
            (amt ->> 'subtotal')::numeric, 0, (amt ->> 'vat_rate')::numeric, (amt ->> 'vat_amount')::numeric, (amt ->> 'total')::numeric,
            least(now() + interval '7 days', (ch ->> 'until')::timestamptz),
            buyer || jsonb_build_object('institution', (select name from public.institutions where id = inst)),
            coalesce(private.billing_cfg() -> 'seller', '{}'), auth.uid())
        returning * into i;
    else
        if nullif(btrim(p_coupon), '') is not null then
            c := private.coupon_for(p_coupon, p_plan, inst);
        end if;
        i := private.invoice_create(inst, 'subscription', v, per, c,
            greatest(coalesce((select paid_until from public.institutions where id = inst), now()), now()), buyer);
    end if;
    perform private.audit(inst, 'billing.checkout', 'invoice', i.id::text, null,
        jsonb_build_object('number', i.number, 'plan', p_plan, 'period', i.period, 'total', i.total, 'kind', i.kind));
    return private.invoice_json(i);
end
$$;

-- A cheaper plan or another period from the end of the paid period. An open renewal for that date is voided so
-- the next renewal run makes it again with the new plan.
create or replace function public.billing_plan_schedule(p_plan text, p_period text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v public.plan_versions;
    per text := case when p_period = 'yearly' then 'yearly' else 'monthly' end;
    ch jsonb;
    s public.subscriptions;
begin
    if inst is null or not public.has_permission('billing.manage') then
        raise exception 'Only the owner can pay or change the plan.' using errcode = '42501';
    end if;
    v := private.plan_version_for(p_plan);
    if coalesce(case when per = 'yearly' then v.price_yearly_bdt else v.price_monthly_bdt end, 0) <= 0 then
        raise exception 'This plan has no price for that period. Contact us.' using errcode = '22023';
    end if;
    ch := private.plan_change(inst, v, per);
    if ch ->> 'mode' <> 'scheduled' then
        raise exception 'This change doesn''t need scheduling. Pay for it instead.' using errcode = '22023';
    end if;
    select * into s from public.subscriptions where institution_id = inst;
    update public.subscriptions set next_plan_version_id = v.id, next_period = per, next_at = (ch ->> 'effective_at')::timestamptz,
        auto_renew = true, changed_by = auth.uid(), changed_at = now()
    where institution_id = inst;
    update public.invoices set status = 'void'
    where institution_id = inst and kind = 'renewal' and status = 'open' and period_start = (ch ->> 'effective_at')::timestamptz;
    perform private.audit(inst, 'billing.plan_scheduled', 'subscription', inst::text,
        jsonb_build_object('plan_version', s.plan_version_id, 'period', s.period),
        jsonb_build_object('plan', p_plan, 'period', per, 'at', ch -> 'effective_at'));
    return jsonb_build_object('plan', p_plan, 'period', per, 'effective_at', ch -> 'effective_at');
end
$$;

create or replace function public.billing_plan_schedule_cancel()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    s public.subscriptions;
begin
    if inst is null or not public.has_permission('billing.manage') then
        raise exception 'Only the owner can pay or change the plan.' using errcode = '42501';
    end if;
    select * into s from public.subscriptions where institution_id = inst;
    if s.next_plan_version_id is null then
        return;
    end if;
    update public.subscriptions set next_plan_version_id = null, next_period = null, next_at = null, changed_by = auth.uid(), changed_at = now()
    where institution_id = inst;
    update public.invoices set status = 'void'
    where institution_id = inst and kind = 'renewal' and status = 'open' and period_start = s.next_at;
    perform private.audit(inst, 'billing.plan_schedule_cancelled', 'subscription', inst::text,
        jsonb_build_object('plan_version', s.next_plan_version_id, 'period', s.next_period), null);
end
$$;

-- Auto-renew off: the open renewal invoice is voided and the plan ends with the paid period. On again: the next
-- renewal run makes the invoice.
create or replace function public.billing_auto_renew(p_on boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    s public.subscriptions;
begin
    if inst is null or not public.has_permission('billing.manage') then
        raise exception 'Only the owner can pay or change the plan.' using errcode = '42501';
    end if;
    select * into s from public.subscriptions where institution_id = inst;
    if s.institution_id is null then
        raise exception 'There is no plan to renew.' using errcode = 'P0002';
    end if;
    if s.auto_renew = p_on then
        return;
    end if;
    update public.subscriptions set auto_renew = p_on, next_plan_version_id = case when p_on then next_plan_version_id end,
        next_period = case when p_on then next_period end, next_at = case when p_on then next_at end,
        changed_by = auth.uid(), changed_at = now()
    where institution_id = inst;
    if not p_on then
        update public.invoices set status = 'void' where institution_id = inst and kind = 'renewal' and status = 'open';
    end if;
    perform private.audit(inst, case when p_on then 'billing.auto_renew_on' else 'billing.auto_renew_off' end, 'subscription', inst::text,
        jsonb_build_object('auto_renew', s.auto_renew), jsonb_build_object('auto_renew', p_on));
    perform private.platform_audit_write(case when p_on then 'billing.auto_renew_on' else 'billing.auto_renew_off' end, inst, null, null, null);
end
$$;

-- ---------------------------------------------------------------------------
-- Paying: an upgrade moves the plan now and keeps the period; a period paid ahead with another plan waits for
-- its start.
-- ---------------------------------------------------------------------------

create or replace function private.subscription_apply(p_institution uuid, p_version uuid, p_period text, p_renews timestamptz)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    v public.plan_versions;
begin
    select * into v from public.plan_versions where id = p_version;
    insert into public.subscriptions (institution_id, plan_version_id, period, renews_at)
    values (p_institution, v.id, p_period, p_renews)
    on conflict (institution_id) do update set plan_version_id = excluded.plan_version_id, period = excluded.period,
        renews_at = excluded.renews_at, next_plan_version_id = null, next_period = null, next_at = null, changed_at = now();
    insert into public.institution_modules (institution_id, module_key, enabled, plan_allowed)
    select p_institution, m.key, m.default_on, v.modules is null or m.key = any (v.modules) or m.is_core
    from public.modules m
    on conflict (institution_id, module_key) do update set plan_allowed = excluded.plan_allowed;
end
$$;

create or replace function private.invoice_paid(p_invoice uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    i public.invoices;
    inst public.institutions;
    pk public.credit_packs;
    s public.subscriptions;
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
    select * into s from public.subscriptions where institution_id = i.institution_id;
    if i.kind = 'upgrade' then
        until_ := inst.paid_until;
        perform private.subscription_apply(i.institution_id, i.plan_version_id, coalesce(s.period, i.period), inst.paid_until);
    elsif i.plan_version_id is not null then
        until_ := greatest(coalesce(inst.paid_until, now()), now())
            + case when i.period = 'yearly' then interval '1 year' else interval '1 month' end;
        update public.institutions set paid_until = until_ where id = i.institution_id;
        if s.institution_id is not null and i.period_start > now() + interval '1 hour'
           and (s.plan_version_id <> i.plan_version_id or s.period <> i.period) then
            -- paid ahead for another plan: the current plan runs to the end of its period first
            update public.subscriptions set next_plan_version_id = i.plan_version_id, next_period = i.period, next_at = i.period_start,
                renews_at = until_, changed_at = now()
            where institution_id = i.institution_id;
        else
            perform private.subscription_apply(i.institution_id, i.plan_version_id, i.period, until_);
        end if;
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
        jsonb_build_object('invoice', i.number, 'kind', i.kind, 'total', i.total, 'until', until_));
end
$$;

-- ---------------------------------------------------------------------------
-- What the app shows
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
        'subscription', (select jsonb_build_object('plan', p.key, 'name_en', p.name_en, 'name_bn', p.name_bn, 'period', s.period,
                            'auto_renew', s.auto_renew, 'next_plan', np.key, 'next_name_en', np.name_en, 'next_name_bn', np.name_bn,
                            'next_period', s.next_period, 'next_at', s.next_at)
                         from public.subscriptions s
                         join public.plan_versions v on v.id = s.plan_version_id join public.plans p on p.id = v.plan_id
                         left join public.plan_versions nv on nv.id = s.next_plan_version_id left join public.plans np on np.id = nv.plan_id
                         where s.institution_id = inst.id),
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

-- ---------------------------------------------------------------------------
-- Renewals use the scheduled plan; none when auto-renew is off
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
    for r in select s.institution_id, coalesce(s.next_plan_version_id, s.plan_version_id) plan_version_id,
                    coalesce(s.next_period, s.period) period, i2.paid_until
             from public.subscriptions s
             join public.institutions i2 on i2.id = s.institution_id
             where i2.status = 'active' and not i2.is_practice and s.auto_renew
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

-- ---------------------------------------------------------------------------
-- Dunning in the hourly lifecycle (§8.5.7, §1.27.5)
-- ---------------------------------------------------------------------------

create or replace function private.subscription_lifecycle()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    r record;
    n integer := 0;
    grace integer := private.platform_number('grace_days', 14);
    trial_grace integer := private.platform_number('trial_grace_days', 7);
    read_only_days integer := private.platform_number('read_only_days', 30);
    pending_days integer := private.platform_number('pending_deletion_days', 7);
    past_due_days integer := private.platform_number('past_due_days', 7);
    tag text;
begin
    -- a plan paid ahead (or scheduled and paid) starts when its date comes
    for r in select s.institution_id, s.next_plan_version_id, s.next_period, i.paid_until from public.subscriptions s
             join public.institutions i on i.id = s.institution_id
             where s.next_at <= now() and s.next_plan_version_id is not null and i.paid_until > s.next_at
    loop
        perform private.subscription_apply(r.institution_id, r.next_plan_version_id, r.next_period, r.paid_until);
        n := n + 1;
    end loop;
    -- an upgrade nobody paid for lapses with the period it was for
    update public.invoices set status = 'void' where kind = 'upgrade' and status = 'open' and period_end <= now();

    -- trial ended → grace
    for r in select id from public.institutions where status = 'trial' and trial_ends_at <= now() loop
        perform private.set_institution_status(r.id, 'grace', 'trial_ended');
        perform private.billing_notice(r.id, 'grace-start',
            '{"en": {"title": "Your plan has ended", "body": "Renew soon to keep working without interruption."},
              "bn": {"title": "আপনার প্ল্যানের মেয়াদ শেষ", "body": "কাজ চালু রাখতে দ্রুত নবায়ন করুন।"}}');
        n := n + 1;
    end loop;
    -- the paid period ended: unpaid → past due; auto-renew off → straight to grace
    for r in select i.id, i.paid_until, coalesce(s.auto_renew, true) auto_renew from public.institutions i
             left join public.subscriptions s on s.institution_id = i.id
             where i.status = 'active' and i.paid_until <= now()
    loop
        tag := to_char(r.paid_until at time zone 'Asia/Dhaka', 'YYYYMMDD');
        if r.auto_renew then
            perform private.set_institution_status(r.id, 'past_due', 'unpaid');
            perform private.billing_notice(r.id, 'past-due-' || tag, jsonb_build_object(
                'en', jsonb_build_object('title', '⚠️ Payment due', 'body',
                    format('Your plan ended on %s. Pay under More → Plan and usage within %s days to avoid limits.',
                        to_char(r.paid_until at time zone 'Asia/Dhaka', 'DD Mon'), past_due_days)),
                'bn', jsonb_build_object('title', '⚠️ পেমেন্ট বাকি', 'body',
                    format('%s তারিখে প্ল্যানের মেয়াদ শেষ হয়েছে। সীমাবদ্ধতা এড়াতে %s দিনের মধ্যে More → প্ল্যান ও ব্যবহার থেকে পরিশোধ করুন।',
                        to_char(r.paid_until at time zone 'Asia/Dhaka', 'DD-MM-YYYY'), past_due_days))));
        else
            perform private.set_institution_status(r.id, 'grace', 'cancelled');
            perform private.billing_notice(r.id, 'grace-' || tag,
                '{"en": {"title": "Your plan has ended", "body": "Auto-renew was off. Choose a plan to keep working."},
                  "bn": {"title": "আপনার প্ল্যানের মেয়াদ শেষ", "body": "স্বয়ংক্রিয় নবায়ন বন্ধ ছিল। কাজ চালু রাখতে একটি প্ল্যান বেছে নিন।"}}');
        end if;
        n := n + 1;
    end loop;
    -- past due long enough → grace
    for r in select id, paid_until from public.institutions
             where status = 'past_due' and status_changed_at <= now() - make_interval(days => past_due_days)
    loop
        perform private.set_institution_status(r.id, 'grace', 'unpaid');
        perform private.billing_notice(r.id, 'grace-' || coalesce(to_char(r.paid_until at time zone 'Asia/Dhaka', 'YYYYMMDD'), 'x'),
            '{"en": {"title": "Your plan has ended", "body": "Renew soon to keep working without interruption."},
              "bn": {"title": "আপনার প্ল্যানের মেয়াদ শেষ", "body": "কাজ চালু রাখতে দ্রুত নবায়ন করুন।"}}');
        n := n + 1;
    end loop;
    -- grace over → read-only (trial grace is shorter)
    for r in select i.id, i.paid_until from public.institutions i
             where i.status = 'grace'
               and i.status_changed_at <= now() - make_interval(days => case when i.paid_until is null then trial_grace else grace end)
    loop
        perform private.set_institution_status(r.id, 'read_only', 'grace_ended');
        perform private.billing_notice(r.id, 'read-only-' || coalesce(to_char(r.paid_until at time zone 'Asia/Dhaka', 'YYYYMMDD'), 'trial'),
            '{"en": {"title": "Your institution is read-only", "body": "Members can view and export. Renew to make changes again."},
              "bn": {"title": "আপনার প্রতিষ্ঠান এখন শুধু দেখা যাবে", "body": "সদস্যরা দেখতে ও এক্সপোর্ট করতে পারবেন। আবার পরিবর্তন করতে নবায়ন করুন।"}}');
        n := n + 1;
    end loop;
    -- read-only over, or a requested closing date reached → pending deletion
    for r in select id from public.institutions
             where (status = 'read_only' and status_changed_at <= now() - make_interval(days => read_only_days))
                or (status = 'closing' and closing_at <= now())
    loop
        perform private.set_institution_status(r.id, 'pending_deletion', 'scheduled');
        perform private.billing_notice(r.id, 'pending-deletion-start', jsonb_build_object(
            'en', jsonb_build_object('title', 'Your data will be deleted on ' ||
                  to_char((now() + make_interval(days => pending_days)) at time zone 'Asia/Dhaka', 'DD Mon') || '. Export it now.'),
            'bn', jsonb_build_object('title', to_char((now() + make_interval(days => pending_days)) at time zone 'Asia/Dhaka', 'DD-MM-YYYY')
                  || ' তারিখে আপনার ডেটা মুছে ফেলা হবে। এখনই এক্সপোর্ট করুন।')));
        n := n + 1;
    end loop;
    -- pending deletion over → delete (no export running)
    for r in select i.id from public.institutions i
             where i.status = 'pending_deletion' and i.status_changed_at <= now() - make_interval(days => pending_days)
               and not exists (select 1 from public.export_jobs j where j.institution_id = i.id and j.status in ('queued', 'running'))
    loop
        perform private.tenant_delete(r.id, null);
        n := n + 1;
    end loop;
    return n;
end
$$;

-- The console's institution page shows renewal and a waiting change.
create or replace function public.platform_institution_usage(p_institution uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.institutions.read') then
        raise exception 'You don''t have permission.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'plan', (select jsonb_build_object('key', p.key, 'name', p.name_en, 'version', v.version, 'period', s.period, 'renews_at', s.renews_at,
                    'auto_renew', s.auto_renew, 'next', (select np.name_en || ' · ' || s.next_period from public.plan_versions nv
                        join public.plans np on np.id = nv.plan_id where nv.id = s.next_plan_version_id), 'next_at', s.next_at)
                 from public.subscriptions s join public.plan_versions v on v.id = s.plan_version_id join public.plans p on p.id = v.plan_id
                 where s.institution_id = p_institution),
        'meters', private.plan_meters_of(p_institution),
        'flags', private.flags_for(p_institution),
        'grants', (select coalesce(jsonb_agg(private.support_grant_json(g) order by g.requested_at desc), '[]')
                   from (select * from public.support_grants g where g.institution_id = p_institution order by requested_at desc limit 20) g));
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke all on function private.plan_change(uuid, public.plan_versions, text), private.upgrade_amounts(jsonb),
    private.plan_version_for(text), private.subscription_apply(uuid, uuid, text, timestamptz) from public, anon, authenticated;
revoke all on function public.billing_plan_schedule(text, text), public.billing_plan_schedule_cancel(), public.billing_auto_renew(boolean)
    from public, anon;
grant execute on function public.billing_plan_schedule(text, text), public.billing_plan_schedule_cancel(), public.billing_auto_renew(boolean)
    to authenticated;
