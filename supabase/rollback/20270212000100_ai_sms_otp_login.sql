-- Rollback of 20270212000100_ai_sms_otp_login.
create or replace function private.ai_has_work()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from public.ai_provider_status where test_state = 'pending')
        or exists (select 1 from public.lead_chances c where c.status = 'pending' and c.due_at <= now()
                   and private.ai_chance_ready(c.institution_id)
                   and (c.queue_kind in ('check', 'group_now') or (private.ai_chance_plan(c.institution_id) ->> 'budget_ok')::boolean
                        or (private.ai_chance_plan(c.institution_id) ->> 'free')::boolean))
        or exists (select 1 from public.admission_credits c where c.status = 'pending' and c.due_at <= now()
                   and private.ai_credit_ready(c.institution_id)
                   and (c.queue_kind = 'redo' or (private.ai_credit_plan(c.institution_id) ->> 'budget_ok')::boolean
                        or (private.ai_credit_plan(c.institution_id) ->> 'free')::boolean))
        or exists (select 1 from public.supervisor_ai_jobs j where j.status = 'pending' and j.due_at <= now()
                   and private.sup_ai_ready(j.institution_id))
        or exists (select 1 from public.supervisor_chat_messages m where m.status = 'pending' and private.sup_chat_ready(m.institution_id))
$$;

create or replace function private.mfa_codes_cleanup()
returns void
language sql
security definer
set search_path = ''
as $$
    delete from public.mfa_codes where sent_at < now() - interval '7 days'
$$;

drop function public.otp_login_check(text, text, text);
drop function public.otp_login_start(text, text);
drop function public.otp_login_ready();
drop function private.otp_login_person(text);
drop function private.sms_sign_in_on(uuid);
drop table public.login_otps;
drop function public.sms_ai_save(uuid, jsonb, text);
drop function public.sms_ai_claim(integer);
drop function public.sms_ai_result(uuid);
drop function public.sms_ai_ask(jsonb);
drop function public.sms_ai_can();
drop function private.sms_ai_providers(uuid);
drop table public.sms_ai_jobs;
update public.app_settings set value = value - 'sms_sign_in' where key = 'security_policy';
update public.setting_definitions set schema = schema #- '{properties,sms_sign_in}', default_value = default_value - 'sms_sign_in'
where key = 'security_policy';
