-- Rollback for 20261205000800_report_builder.sql
drop function if exists public.builder_save(uuid, text, jsonb, boolean), public.builder_report(jsonb),
    private.builder_label(uuid, text, text), private.builder_key(text, timestamptz, text, uuid, uuid, uuid, uuid, uuid, uuid, text),
    private.builder_rows(uuid, text, timestamptz, timestamptz, jsonb, interval);
delete from public.saved_reports where kind = 'builder';
alter table public.saved_reports drop constraint saved_reports_kind_check;
alter table public.saved_reports add constraint saved_reports_kind_check check (kind in ('compare'));
drop policy saved_reports_select on public.saved_reports;
create policy saved_reports_select on public.saved_reports for select to authenticated
    using (institution_id = (select public.current_institution_id())
           and (owner_id = (select auth.uid()) or (shared and (select public.can_compare()))));

create or replace function public.saved_report_save(p_id uuid, p_name text, p_config jsonb, p_shared boolean default false)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    rid uuid;
begin
    if not public.can_compare() then
        raise exception 'You may not compare people.' using errcode = '42501';
    end if;
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    if coalesce(p_shared, false) and not (public.has_permission('settings.manage') or public.has_permission('reports.share')) then
        raise exception 'You may not share reports.' using errcode = '42501';
    end if;
    if p_id is null then
        if (select count(*) from public.saved_reports where institution_id = inst and owner_id = auth.uid()) >= 50 then
            raise exception 'Up to 50 saved reports each.' using errcode = '22023';
        end if;
        insert into public.saved_reports (institution_id, owner_id, name, config, shared)
        values (inst, auth.uid(), btrim(p_name), coalesce(p_config, '{}'), coalesce(p_shared, false))
        returning id into rid;
    else
        update public.saved_reports set name = btrim(p_name), config = coalesce(p_config, '{}'), shared = coalesce(p_shared, false),
            updated_at = now()
        where id = p_id and institution_id = inst and owner_id = auth.uid()
        returning id into rid;
        if rid is null then
            raise exception 'Only the person who saved a report can change it.' using errcode = '42501';
        end if;
    end if;
    return rid;
end
$$;
