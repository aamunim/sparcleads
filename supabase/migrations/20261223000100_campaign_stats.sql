-- Leads part ছ (D240): Settings → Lists → Campaigns ("Ads, seminars and their cost", §2.12, §1.3).
-- campaign_stats() gives each campaign its leads, open leads and admissions (still admitted, not
-- cancelled), so the list can show cost per lead and per admission (§0 "cost per admission").
-- Security invoker: only leads the person may see are counted (admins see all).
-- lookup_delete no longer deletes a campaign that leads came from (leads.campaign_id is set null on
-- delete, so their history would be lost); it asks to switch it off instead, like Not Now reasons.

create or replace function public.campaign_stats()
returns jsonb
language plpgsql
stable
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    return coalesce((
        select jsonb_agg(jsonb_build_object('campaign_id', x.campaign_id, 'leads', x.leads, 'open', x.open,
            'admitted', x.admitted) order by x.campaign_id)
        from (
            select l.campaign_id,
                count(*)::int as leads,
                count(*) filter (where l.closed_at is null)::int as open,
                count(*) filter (where l.admitted_at is not null and l.cancelled_at is null)::int as admitted
            from public.leads l
            where l.institution_id = inst and l.campaign_id is not null
              and l.deleted_at is null and l.merged_into is null
            group by l.campaign_id) x), '[]');
end
$$;
revoke all on function public.campaign_stats() from public;
grant execute on function public.campaign_stats() to authenticated;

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
    if p_table = 'campaigns' then
        select count(*) into n from public.leads l where l.institution_id = inst and l.campaign_id = p_id;
        if n > 0 then
            raise exception '% leads came from this campaign. Switch it off instead.', n using errcode = '23503';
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
