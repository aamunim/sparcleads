-- Rollback for 20261205000400_sync_health.sql
drop trigger if exists memberships_sync_required_guard on public.memberships;
drop function if exists public.set_call_sync_required(uuid, boolean), public.nudge_seen(uuid), public.my_open_nudge(),
    public.send_sync_nudge(uuid[], text), public.forget_sync_device(uuid, text), public.call_sync_health();
drop function if exists private.memberships_sync_required_guard(), private.sync_nudge_send(uuid, uuid, text, text),
    private.sync_health_people(uuid), private.sync_nudge_reason(uuid, uuid);
drop table if exists public.app_nudges;

-- report_sync_status as 20261202001300 left it
create or replace function public.report_sync_status(p_device_id text, p_status jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    insert into public.call_sync_devices as d (institution_id, user_id, device_id, device_label, app_version, permission, enabled,
        last_sync_at, last_error, waiting, directory_size, updated_at)
    values (public.current_institution_id(), auth.uid(), p_device_id, left(p_status ->> 'device_label', 120),
        left(p_status ->> 'app_version', 40), coalesce(p_status ->> 'permission', 'unknown'), coalesce((p_status ->> 'enabled')::boolean, false),
        (p_status ->> 'last_sync_at')::timestamptz, left(p_status ->> 'last_error', 300), (p_status ->> 'waiting')::int,
        (p_status ->> 'directory_size')::int, now())
    on conflict (institution_id, user_id, device_id) do update set device_label = excluded.device_label, app_version = excluded.app_version,
        permission = excluded.permission, enabled = excluded.enabled, last_sync_at = coalesce(excluded.last_sync_at, d.last_sync_at),
        last_error = excluded.last_error, waiting = excluded.waiting, directory_size = excluded.directory_size, updated_at = now();
end
$$;

alter table public.call_sync_devices drop column if exists sim_label;
