-- Rollback for 20261205001300_self_service.sql: drops the applicant self-service link.
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('self-service-expire');
    end if;
exception when others then
    null;
end
$$;
drop trigger if exists leads_self_service_revoke on public.leads;
drop function if exists public.self_verify_otp(text, text, text);
drop function if exists public.self_request_otp(text, text);
drop function if exists public.self_info(text, text, text);
drop function if exists public.self_link_status(uuid);
drop function if exists public.self_sessions_end(uuid);
drop function if exists public.self_link_revoke(uuid);
drop function if exists public.self_link_issue(uuid);
drop function if exists private.self_staff_lead(uuid);
drop function if exists private.self_service_expire();
drop function if exists private.leads_self_service_revoke();
drop function if exists private.self_revoke(uuid, text);
drop function if exists private.self_sms(uuid, uuid, text, text);
drop function if exists private.self_session_ok(uuid, text);
drop function if exists private.self_targets(uuid);
drop function if exists private.self_link(text);
drop function if exists private.mask_phone(text);
drop function if exists private.self_cfg(uuid);
drop table if exists public.self_service_otps;
drop table if exists public.self_service_sessions;
drop table if exists public.self_service_links;
delete from public.sms_messages m using public.sms_batches b where m.batch_id = b.id and b.audience = 'otp';
delete from public.sms_batches where audience = 'otp';
alter table public.sms_batches drop constraint sms_batches_audience_check;
alter table public.sms_batches add constraint sms_batches_audience_check check (audience in ('leads', 'test'));
delete from public.app_settings where key = 'self_service';
delete from public.setting_definitions where key = 'self_service';
