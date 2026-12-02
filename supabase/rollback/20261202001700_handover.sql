-- Rollback for 20261202001700_handover.sql
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('handover-reminders');
    end if;
end
$$;
drop trigger if exists leads_7_handovers_on_reassign on public.leads;
drop trigger if exists memberships_handovers_on_deactivate on public.memberships;
drop function if exists public.handover_people(), public.hand_over_leads(uuid[], uuid, text, jsonb, boolean),
    public.handover_seen(uuid), public.handover_ack(uuid), public.handover_task_toggle(uuid, boolean),
    public.handover_cancel(uuid), public.handover_detail(uuid), public.my_handovers(text, text, uuid),
    private.handover_json(public.lead_handovers, boolean), private.handover_get(uuid, boolean),
    private.handover_reminders_tick(), private.handovers_on_reassign(), private.handovers_on_deactivate(),
    private.handover_when(uuid, timestamptz), private.user_sees_courses(uuid, uuid, uuid[]),
    private.user_has_permission(uuid, uuid, text), private.person_name(uuid);
drop table if exists public.lead_handover_tasks, public.lead_handovers;
delete from public.app_settings where key = 'handover_tasks';
delete from public.setting_definitions where key = 'handover_tasks';

create or replace function private.leads_log_activity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    who uuid := auth.uid();
    changed jsonb := '{}';
    k text;
begin
    if tg_op = 'INSERT' then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.id, who, 'created',
            jsonb_build_object('source_id', new.source_id, 'stage_id', new.stage_id, 'assigned_to', new.assigned_to,
                               'method', new.assignment_method));
        if new.assigned_to is not null and new.assigned_to is distinct from who then
            perform private.notify_i18n(new.institution_id, new.assigned_to, 'auto_assigned',
                jsonb_build_object('en', jsonb_build_object('title', '👥 A new lead for you', 'body', new.name || coalesce(' · ' || new.phone, '')),
                                   'bn', jsonb_build_object('title', '👥 আপনার জন্য নতুন লিড', 'body', new.name || coalesce(' · ' || new.phone, ''))),
                jsonb_build_object('lead_id', new.id), 'assigned:' || new.id, false);
        end if;
        return new;
    end if;
    if new.stage_id is distinct from old.stage_id then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.id, who, 'stage', jsonb_build_object('from', old.stage_id, 'to', new.stage_id));
    end if;
    if new.rating is distinct from old.rating then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.id, who, 'rating', jsonb_build_object('from', old.rating, 'to', new.rating));
    end if;
    if new.assigned_to is distinct from old.assigned_to then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.id, who, 'assigned', jsonb_build_object('from', old.assigned_to, 'to', new.assigned_to));
        if new.assigned_to is not null and new.assigned_to is distinct from who then
            perform private.notify_i18n(new.institution_id, new.assigned_to, 'assigned',
                jsonb_build_object('en', jsonb_build_object('title', '👥 ' || coalesce((select full_name from public.profiles where id = who), 'Someone')
                                       || ' gave you a lead', 'body', new.name || coalesce(' · ' || new.phone, '')),
                                   'bn', jsonb_build_object('title', '👥 ' || coalesce((select full_name from public.profiles where id = who), 'একজন')
                                       || ' আপনাকে একটি লিড দিয়েছেন', 'body', new.name || coalesce(' · ' || new.phone, ''))),
                jsonb_build_object('lead_id', new.id), 'assigned:' || new.id || ':' || new.version, false);
        end if;
    end if;
    if new.deleted_at is distinct from old.deleted_at then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.id, who, case when new.deleted_at is null then 'restored' else 'deleted' end, '{}');
    end if;
    foreach k in array array['name', 'phone', 'alt_phone', 'extra_phones', 'whatsapp_number', 'whatsapp_username', 'email', 'area',
                             'workplace', 'guardian_name', 'guardian_phone', 'guardian_relation', 'source_id', 'campaign_id',
                             'lead_type_id', 'referred_by', 'preferred_language', 'custom'] loop
        if to_jsonb(new) -> k is distinct from to_jsonb(old) -> k then
            changed := changed || jsonb_build_object(k, jsonb_build_object('from', to_jsonb(old) -> k, 'to', to_jsonb(new) -> k));
        end if;
    end loop;
    if changed <> '{}' then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.id, who, 'fields', changed);
    end if;
    return new;
end
$$;
