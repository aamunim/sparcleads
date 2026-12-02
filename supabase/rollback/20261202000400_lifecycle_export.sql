-- Rollback for 20261202000400_lifecycle_export.sql
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('subscription-lifecycle');
        perform cron.unschedule('export-tick');
    end if;
exception when others then
    null;
end
$$;
do $$
begin
    if to_regclass('storage.buckets') is not null then
        execute 'drop policy if exists exports_read on storage.objects';
        delete from storage.buckets where id = 'exports';
    end if;
end
$$;
drop function if exists public.export_report(uuid, text, integer, jsonb, jsonb, text), public.export_claim(),
    public.export_page(uuid, text, text, integer), public.export_tables(), public.export_mark_downloaded(uuid),
    public.export_cancel(uuid), public.export_start(jsonb, text), public.platform_restore_institution(uuid, text),
    public.cancel_closing(), public.request_closing(text, boolean);
drop function if exists private.export_tick(), private.tenant_delete(uuid, uuid), private.subscription_lifecycle(),
    private.billing_notice(uuid, text, jsonb), private.set_institution_status(uuid, text, text);
drop table if exists public.export_jobs, public.deletion_certificates;
delete from public.app_settings where key = 'export_keep_days';
delete from public.setting_definitions where key = 'export_keep_days';
delete from public.platform_config where key in ('grace_days', 'trial_grace_days', 'read_only_days', 'pending_deletion_days');
alter table public.institutions drop column if exists status_changed_at, drop column if exists paid_until,
    drop column if exists closing_at, drop column if exists status_before_closing;
update public.institutions set status = 'pending_deletion' where status = 'deleting';
alter table public.institutions drop constraint institutions_status_check;
alter table public.institutions add constraint institutions_status_check check (status in (
    'trial', 'active', 'past_due', 'grace', 'read_only', 'pending_deletion', 'deleted', 'suspended', 'closing'));

-- audit_row() and roles_guard() as they were before this migration
create or replace function private.audit_row()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    rec jsonb := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
begin
    -- rows removed together with their institution leave no audit line
    if not exists (select 1 from public.institutions i where i.id = (rec ->> 'institution_id')::uuid) then
        return null;
    end if;
    perform private.audit(
        (rec ->> 'institution_id')::uuid,
        tg_table_name || '.' || lower(tg_op),
        tg_table_name,
        rec ->> 'id',
        case when tg_op = 'INSERT' then null else to_jsonb(old) end,
        case when tg_op = 'DELETE' then null else to_jsonb(new) end);
    return null;
end
$$;

create or replace function private.roles_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if tg_op = 'DELETE' then
        if old.is_system then
            raise exception 'A built-in role cannot be deleted.' using errcode = '42501';
        end if;
        return old;
    end if;
    if old.is_system and (new.key <> old.key or new.is_system <> old.is_system) then
        raise exception 'A built-in role cannot be renamed.' using errcode = '42501';
    end if;
    if old.key = 'owner' and new.permissions <> old.permissions then
        raise exception 'The Owner role always has every permission.' using errcode = '42501';
    end if;
    if new.institution_id <> old.institution_id then
        raise exception 'A role cannot move to another institution.' using errcode = '42501';
    end if;
    return new;
end
$$;
