-- Rollback of 20270302000100_sms_ai_plan. Suggestions that were not used yet are lost.
create or replace function public.sms_ai_result(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    j public.sms_ai_jobs;
begin
    select * into j from public.sms_ai_jobs where id = p_id and user_id = auth.uid() and institution_id = public.current_institution_id();
    if j.id is null then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object('status', case when j.status in ('pending', 'working') and j.created_at < now() - interval '5 minutes'
        then 'failed' else j.status end, 'drafts', j.drafts);
end
$$;

drop function public.sms_ai_plan_ask(jsonb);
drop function public.sms_ai_group_ids(text, boolean);
drop function public.sms_ai_plan_save(uuid, jsonb, text);
drop function private.sms_ai_group_rows(uuid, integer);
delete from public.sms_ai_jobs where ask ->> 'mode' = 'plan';
alter table public.sms_ai_jobs drop column plan;
