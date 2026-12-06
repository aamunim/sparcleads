-- Rollback for 20261207000400_plan_changes.sql: the 8-F billing functions, the 8-I invoice_paid and the 1-G3
-- lifecycle come back; upgrade invoices are kept as manual invoices.

drop function if exists public.billing_plan_schedule(text, text);
drop function if exists public.billing_plan_schedule_cancel();
drop function if exists public.billing_auto_renew(boolean);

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
begin
    -- trial ended, or the paid period ended unpaid → grace
    for r in select id, status from public.institutions
             where (status = 'trial' and trial_ends_at <= now())
                or (status in ('active', 'past_due') and paid_until <= now())
    loop
        perform private.set_institution_status(r.id, 'grace', case when r.status = 'trial' then 'trial_ended' else 'unpaid' end);
        perform private.billing_notice(r.id, 'grace-start',
            '{"en": {"title": "Your plan has ended", "body": "Renew soon to keep working without interruption."},
              "bn": {"title": "আপনার প্ল্যানের মেয়াদ শেষ", "body": "কাজ চালু রাখতে দ্রুত নবায়ন করুন।"}}');
        n := n + 1;
    end loop;
    -- grace over → read-only (trial grace is shorter)
    for r in select i.id from public.institutions i
             where i.status = 'grace'
               and i.status_changed_at <= now() - make_interval(days => case when i.paid_until is null then trial_grace else grace end)
    loop
        perform private.set_institution_status(r.id, 'read_only', 'grace_ended');
        perform private.billing_notice(r.id, 'read-only-start',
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
        'plan', (select jsonb_build_object('key', p.key, 'name', p.name_en, 'version', v.version, 'period', s.period, 'renews_at', s.renews_at)
                 from public.subscriptions s join public.plan_versions v on v.id = s.plan_version_id join public.plans p on p.id = v.plan_id
                 where s.institution_id = p_institution),
        'meters', private.plan_meters_of(p_institution),
        'flags', private.flags_for(p_institution),
        'grants', (select coalesce(jsonb_agg(private.support_grant_json(g) order by g.requested_at desc), '[]')
                   from (select * from public.support_grants g where g.institution_id = p_institution order by requested_at desc limit 20) g));
end
$$;

drop function if exists private.subscription_apply(uuid, uuid, text, timestamptz);
drop function if exists private.plan_version_for(text);
drop function if exists private.upgrade_amounts(jsonb);
drop function if exists private.plan_change(uuid, public.plan_versions, text);

update public.invoices set kind = 'manual' where kind = 'upgrade';
alter table public.invoices drop constraint invoices_kind_check;
alter table public.invoices add constraint invoices_kind_check check (kind in ('subscription', 'renewal', 'manual', 'topup'));

alter table public.subscriptions
    drop column if exists auto_renew,
    drop column if exists next_plan_version_id,
    drop column if exists next_period,
    drop column if exists next_at;
