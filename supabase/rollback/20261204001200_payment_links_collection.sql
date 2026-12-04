-- Rollback for 20261204001200_payment_links_collection.sql
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('payment-links');
    end if;
end
$$;
drop function if exists public.collection_report(date, date), public.payment_link_public(text), public.payment_link_cancel(uuid),
    public.payment_link_create(uuid, numeric, text), public.lead_payment_links(uuid);
drop function if exists private.payment_links_tick(), private.payment_link_settle(text, text, text, numeric),
    private.payment_link_row(public.payment_links), private.gateway_label(jsonb), private.gateway_cfg(uuid);
drop table if exists public.payment_links;
delete from public.notification_kinds where key = 'payment_link';
update public.setting_definitions set schema = schema #- '{properties,payments,properties,gateway}' where key = 'fees';
-- A saved fees setting holding payments.gateway must have that key removed before this rollback.
