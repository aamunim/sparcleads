-- Rollback for 20261207000600_billing_gateways.sql. Payments made through a gateway stay; only the
-- transaction id column and the event log go.

drop function if exists public.platform_gateway_events(text);
drop function if exists public.billing_gateway_note(text, text, jsonb);
drop function if exists public.billing_gateway_finish(text, text, numeric, text, text);
drop function if exists public.billing_gateway_lookup(text);
drop function if exists public.billing_gateway_started(text, text, text, numeric);
drop function if exists public.billing_gateway_begin(text, text);
drop function if exists private.gateway_method(text);
drop table if exists public.billing_gateway_events;
alter table public.billing_payments drop column if exists gateway_txn;
