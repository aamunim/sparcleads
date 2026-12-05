-- Rollback for 20261205001400_events.sql: drops fair / event mode.
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('event-tick');
    end if;
exception when others then
    null;
end
$$;
drop function if exists private.event_tick();
drop function if exists public.public_event_register(text, jsonb, text);
drop function if exists public.public_event_info(text);
drop function if exists public.event_report(uuid);
drop function if exists public.event_close(uuid, boolean);
drop function if exists private.event_share(public.events, boolean);
drop function if exists public.event_leads(uuid, integer);
drop function if exists public.event_phone_hint(text);
drop function if exists public.event_capture(uuid, jsonb);
drop function if exists public.event_delete(uuid);
drop function if exists public.event_save(uuid, jsonb);
drop function if exists public.event_get(uuid);
drop function if exists public.events_list(text);
drop function if exists public.events_access();
drop function if exists private.event_record(public.events, jsonb, text, uuid);
drop function if exists private.event_known_lead(uuid, text);
drop function if exists private.event_source(uuid);
drop function if exists private.event_live(public.events);
drop function if exists private.event_code_new();
drop table if exists public.lead_events;
alter table public.leads drop column if exists event_id;
drop table if exists public.event_staff;
drop table if exists public.events;
drop function if exists private.event_visible(uuid);
drop function if exists private.events_can(text);
drop trigger if exists roles_events_default on public.roles;
drop function if exists private.roles_events_default();
update public.roles set permissions = array(select p from unnest(permissions) p
    where p not in ('events.manage', 'events.capture', 'events.report'));
delete from public.permissions where key in ('events.manage', 'events.capture', 'events.report');
delete from public.public_form_hits where form_key like 'event:%';
