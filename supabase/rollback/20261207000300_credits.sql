-- Rollback of 20261207000300_credits.sql: wallets, the credit ledger and packs go (export them first if any are real);
-- paid top-up invoices stay as manual invoices.
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('credits-daily') where exists (select 1 from cron.job where jobname = 'credits-daily');
    end if;
end
$$;
drop function if exists public.platform_institution_credits(uuid);
drop function if exists public.platform_plan_credits(text, integer, integer);
drop function if exists public.platform_credit_pack_save(jsonb);
drop function if exists public.platform_credit_packs();
drop function if exists public.platform_credit_adjust(uuid, text, integer, text);
drop function if exists public.credits_status();
drop function if exists public.credit_topup_checkout(text);
drop function if exists private.credits_daily();
drop function if exists private.credit_expire_now(uuid, text);
drop function if exists private.credit_use(uuid, text, integer, text);
drop function if exists private.credit_take(uuid, text, integer, text, text);
drop function if exists private.credit_add(uuid, text, integer, text, text, timestamptz);
drop trigger if exists plan_versions_keep_credits on public.plan_versions;
drop function if exists private.plan_version_credits_trigger();

-- The 8-C and 8-F versions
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
                'price_yearly_bdt', v.price_yearly_bdt, 'limits', v.limits, 'modules', v.modules,
                'subscribers', (select count(*) from public.subscriptions s join public.plan_versions pv on pv.id = s.plan_version_id
                                where pv.plan_id = p.id)) order by p.sort), '[]')
            from public.plans p
            cross join lateral (select * from public.plan_versions pv where pv.plan_id = p.id order by pv.version desc limit 1) v);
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

update public.invoices set kind = 'manual' where kind = 'topup';
alter table public.invoices drop column if exists pack_id;
alter table public.invoices drop constraint invoices_kind_check;
alter table public.invoices add constraint invoices_kind_check check (kind in ('subscription', 'renewal', 'manual'));
drop table if exists public.credit_ledger;
drop table if exists public.credit_wallets;
drop table if exists public.credit_packs;
alter table public.plan_versions drop column if exists included_credits;
