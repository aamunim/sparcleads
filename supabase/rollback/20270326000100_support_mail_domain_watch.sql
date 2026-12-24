-- Undo 20270326000100: no emails to support staff, no daily look at the senders' domains.
do $$
begin
    if to_regnamespace('cron') is not null then
        perform cron.unschedule(jobname) from cron.job where jobname in ('platform-mail', 'email-domain');
    end if;
end
$$;

create or replace function public.email_admin_get()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.email_admin();
begin
    return jsonb_build_object(
        'settings', private.email_cfg(inst),
        'module_on', private.module_enabled(inst, 'email'),
        'pg_net', private.web_ready(),
        'unsubscribe_link', exists (select 1 from private.platform_config where key = 'web_host'),
        'providers', coalesce((
            select jsonb_agg(jsonb_build_object('id', p.id, 'kind', p.kind, 'from_name', p.from_name, 'from_address', p.from_address,
                    'reply_to', p.reply_to, 'is_active', p.is_active,
                    'domain_checks', p.domain_checks, 'domain_checked_at', p.domain_checked_at,
                    'smtp_host', p.smtp_host, 'smtp_port', p.smtp_port, 'smtp_user', p.smtp_user,
                    'key_set', exists (select 1 from private.email_provider_keys k where k.provider_id = p.id), 'key_hint', p.key_hint,
                    'hook_token', h.token, 'hook_signed', h.signing_key is not null, 'last_event_at', h.last_event_at)
                order by p.created_at)
            from public.email_providers p left join private.email_hooks h on h.provider_id = p.id where p.institution_id = inst), '[]'),
        'suppressed', coalesce((
            select jsonb_agg(jsonb_build_object('email', s.email, 'reason', s.reason, 'until', s.until, 'at', s.created_at)
                order by s.created_at desc)
            from (select * from public.email_suppressions s where s.institution_id = inst order by s.created_at desc limit 200) s), '[]'),
        'sent_today', (select count(*) from public.email_messages m where m.institution_id = inst and m.status in ('sent', 'sending', 'queued')
            and m.created_at >= (date_trunc('day', now() at time zone private.inst_tz(inst)) at time zone private.inst_tz(inst))));
end
$$; 


drop function private.email_domain_kick();
drop function public.email_domain_result(uuid, text, jsonb);
drop function public.email_domain_due(integer);
drop function private.email_domain_waiting();
drop trigger email_providers_domain_reset on public.email_providers;
drop function private.email_domain_reset();
alter table public.email_providers drop column domain_checked_at;
alter table public.email_providers drop column domain_checks;

drop function public.support_mail_set(boolean);
drop function public.support_mail_get();
drop function private.platform_mail_tick();
drop function public.platform_mail_done(bigint, text, boolean);
drop function public.platform_mail_claim(integer);
drop trigger feedback_messages_mail on public.feedback_messages;
drop function private.support_mail_on_message();
drop table private.platform_mail;
alter table public.platform_admins drop column support_email;
