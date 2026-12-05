-- Rollback for 20261205000500_email.sql
do $$ begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('email-tick');
    end if;
end $$;
drop trigger if exists email_messages_on_done on public.email_messages;
drop function if exists public.lead_emails(uuid), public.email_status(bigint), public.email_send_test(), public.email_send(jsonb),
    public.email_unsuppress(text), public.email_provider_delete(uuid), public.email_provider_save(uuid, jsonb),
    public.email_admin_get(), public.email_can_send();
drop function if exists private.email_messages_on_done(), private.email_tick(), private.email_read_answers(),
    private.email_dispatch(bigint), private.email_problem(integer, text, text, boolean), private.email_html(text, text, text),
    private.email_admin(), private.email_class(text), private.email_ready(uuid), private.email_cfg(uuid), private.email_norm(text),
    private.web_post_json(text, jsonb, jsonb, integer);
drop table if exists public.email_suppressions, public.email_messages, private.email_provider_keys, public.email_providers,
    private.platform_config;
drop function if exists public.template_set_subject(uuid, text);
create or replace function private.template_row(t public.message_templates)
returns jsonb
language sql
stable
set search_path = ''
as $$
    select jsonb_build_object('id', t.id, 'name', t.name, 'body', t.body, 'lang', t.lang, 'channels', to_jsonb(t.channels),
        'category', t.category, 'course_ids', to_jsonb(t.course_ids), 'is_shared', t.is_shared, 'mine', t.owner_id = auth.uid(),
        'sort_order', t.sort_order, 'is_active', t.is_active, 'use_count', t.use_count, 'version', t.version)
$$;
alter table public.message_templates drop column if exists subject;
delete from public.app_settings where key = 'email';
delete from public.setting_definitions where key = 'email';
