-- Rollback of 20261206000600_billing.sql: invoices, payments and coupons go (export them first if any are real).
-- Institutions keep their paid_until and status.
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('billing-renewals');
    end if;
exception when others then
    null;
end
$$;
drop function if exists public.billing_status();
drop function if exists public.billing_quote(text, text, text);
drop function if exists public.billing_checkout(text, text, text, jsonb);
drop function if exists public.billing_page(text);
drop function if exists public.billing_payment_settle(text, text, text, text, text, numeric, text);
drop function if exists public.platform_invoices(text, uuid);
drop function if exists public.platform_billing_confirm(uuid, text, text);
drop function if exists public.platform_billing_adjust(uuid, text, integer, text, uuid);
drop function if exists public.platform_coupons();
drop function if exists public.platform_coupon_save(jsonb);
drop function if exists private.billing_daily();
drop function if exists private.invoice_paid(uuid);
drop function if exists private.invoice_create(uuid, text, public.plan_versions, text, public.coupons, timestamptz, jsonb);
drop function if exists private.invoice_json(public.invoices);
drop function if exists private.billing_amounts(public.plan_versions, text, public.coupons);
drop function if exists private.coupon_for(text, text, uuid);
drop function if exists private.invoice_number();
drop function if exists private.billing_cfg();
drop table if exists public.billing_payments;
drop table if exists public.invoices;
drop table if exists private.invoice_counters;
drop table if exists public.coupons;
