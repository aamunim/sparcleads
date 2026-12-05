-- Rollback of 20261205002000_supervisor_chat.sql: the Supervisor chat goes; ai_has_work goes back to its
-- 7-E version.
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('supervisor-chat-cleanup');
    end if;
exception when others then
    null;
end
$$;
drop function if exists public.supervisor_chat_list();
drop function if exists public.supervisor_chat_get(uuid);
drop function if exists public.supervisor_chat_edit(uuid, text, boolean, boolean);
drop function if exists public.supervisor_chat_send(uuid, text);
drop function if exists public.supervisor_chat_act(uuid, integer, boolean);
drop function if exists public.sup_chat_claim(integer);
drop function if exists public.sup_chat_read(uuid, jsonb);
drop function if exists public.sup_chat_save(uuid, text, text, jsonb, jsonb);
drop function if exists public.sup_chat_fail(uuid, text, boolean);
drop function if exists public.sup_chat_release(uuid, text);
drop function if exists private.sup_chat_read_one(uuid, uuid, text, text);
drop function if exists private.sup_chat_mine(uuid);
drop function if exists private.sup_chat_require();
drop function if exists private.sup_chat_daily(uuid);
drop function if exists private.sup_chat_ready(uuid);
drop table if exists public.supervisor_chat_messages;
drop table if exists public.supervisor_chats;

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
$$;
