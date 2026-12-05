-- Rollback for 20261205000200_sms_gateway.sql
do $$ begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('sms-tick');
    end if;
end $$;
drop trigger if exists sms_messages_on_sent on public.sms_messages;
drop function if exists public.sms_balance_get(), public.sms_balance_ask(boolean), public.sms_test_result(bigint),
    public.sms_send_test(text, text, uuid), public.sms_check_now(), public.sms_senders_list(), public.sms_sender_delete(uuid),
    public.sms_sender_save(uuid, jsonb), public.sms_provider_delete(uuid), public.sms_provider_remove_key(uuid),
    public.sms_provider_save(uuid, jsonb), public.sms_admin_get(), public.sms_can_send(), public.sms_parts(text);
drop function if exists private.sms_messages_on_sent(), private.sms_tick(), private.sms_close_batches(), private.sms_send_some(uuid),
    private.sms_dispatch(bigint), private.sms_read_answers(), private.sms_problem(integer, text, text, boolean, text),
    private.sms_admin(), private.sms_ready(uuid), private.sms_cfg(uuid), private.sms_number(text, text), private.url_encode(text),
    private.web_answer(bigint), private.web_request(text, text, integer), private.web_ready();
drop table if exists public.sms_balance_cache, public.sms_messages, public.sms_batches, public.sms_senders, private.sms_provider_keys,
    public.sms_providers;
delete from public.app_settings where key = 'sms';
delete from public.setting_definitions where key = 'sms';
