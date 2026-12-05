-- Rollback of 20261206000400_webhooks_api_keys.sql: webhooks, their deliveries and API keys go (keys stop working at once).
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('webhooks-tick');
    end if;
exception when others then
    null;
end
$$;
drop trigger if exists leads_webhook_insert on public.leads;
drop trigger if exists leads_webhook_update on public.leads;
drop trigger if exists fee_payments_webhook on public.fee_payments;
drop function if exists public.integrations_get();
drop function if exists public.webhook_save(uuid, text, text, text[], boolean);
drop function if exists public.webhook_rotate(uuid);
drop function if exists public.webhook_delete(uuid);
drop function if exists public.webhook_test(uuid);
drop function if exists public.webhook_deliveries_list(uuid, integer);
drop function if exists public.webhook_redeliver(uuid);
drop function if exists public.api_key_create(text, text);
drop function if exists public.api_key_revoke(uuid);
drop function if exists public.api_lead_create(text, jsonb);
drop function if exists private.webhooks_tick();
drop function if exists private.webhook_failed(public.webhook_deliveries, integer, text);
drop function if exists private.webhook_payment_trigger();
drop function if exists private.webhook_lead_trigger();
drop function if exists private.webhook_emit(uuid, text, jsonb);
drop function if exists private.webhook_lead_json(uuid);
drop function if exists private.webhook_require(uuid);
drop function if exists private.webhook_url_ok(text);
drop function if exists private.webhook_events();
drop table if exists private.api_key_hits;
drop table if exists private.api_key_hashes;
drop table if exists public.api_keys;
drop table if exists public.webhook_deliveries;
drop table if exists private.webhook_secrets;
drop table if exists public.webhooks;
delete from public.notifications where kind = 'webhook_failing';
delete from public.notification_kinds where key = 'webhook_failing';
