-- Rollback of 20261223000100_campaign_stats.sql: drops campaign_stats and puts back lookup_delete
-- as it was in 20261202002800_not_now_reasons.sql.
drop function if exists public.campaign_stats();

create or replace function public.lookup_delete(p_table text, p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    n integer;
    stage_name text;
begin
    if not public.can_write() or not public.has_permission('settings.manage') then
        raise exception 'You don''t have permission to change lists.' using errcode = '42501';
    end if;
    if p_table = 'pipeline_stages' then
        select count(*), max(s.name) into n, stage_name from public.leads l join public.pipeline_stages s on s.id = l.stage_id
        where l.stage_id = p_id and l.institution_id = inst;
        if n > 0 then
            raise exception '% leads are in "%". Move them to another stage first.', n, stage_name using errcode = '23503';
        end if;
    end if;
    if p_table = 'lost_reasons' then
        select count(*) into n from public.leads l
        where l.institution_id = inst and (l.lost_reason_id = p_id or l.lost_sub_reason_id = p_id);
        if n > 0 then
            raise exception '% leads use this reason. Switch it off instead.', n using errcode = '23503';
        end if;
    end if;
    if p_table not in ('lead_sources', 'campaigns', 'courses', 'pipeline_stages', 'lost_reasons', 'tags', 'lead_types',
                       'course_fees', 'batches') then
        raise exception 'Unknown list.' using errcode = '22023';
    end if;
    begin
        execute format('delete from public.%I where id = $1 and institution_id = $2', p_table) using p_id, inst;
    exception when foreign_key_violation then
        execute format('update public.%I set is_active = false where id = $1 and institution_id = $2', p_table) using p_id, inst;
    end;
    perform private.config_version(inst, 'lookups', p_table || ':' || p_id, null, null);
end
$$;
