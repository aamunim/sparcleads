-- Opted-out CSV export (§1.25.7 item 3, D298): every opted-out number or email in one call, for the
-- Export button on More → Opted out. Needs consent.view and data.export; numbers are masked unless the
-- caller also has consent.manage, as in optouts_list. Each export is written to the audit log.

create or replace function public.optouts_export(p_channel text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    full_numbers boolean := public.has_permission('consent.manage');
    rows jsonb;
begin
    if not public.has_permission('consent.view') or not public.has_permission('data.export') then
        raise exception 'You don''t have permission to export this list.' using errcode = '42501';
    end if;
    if p_channel is not null and p_channel not in ('sms', 'whatsapp', 'email') then
        raise exception 'Unknown channel.' using errcode = '22023';
    end if;
    rows := coalesce((select jsonb_agg(jsonb_build_object(
            'kind', x.kind, 'channel', x.channel, 'status', x.status, 'method', x.last_method, 'at', x.updated_at,
            'value', case when full_numbers then x.value_norm
                          else private.mask_target(case x.kind when 'email' then 'email' else 'phone' end, x.value_norm) end,
            'lead_name', l.name)
            order by x.updated_at desc)
        from (select c.*, p.kind, p.value_norm from public.contact_consent c join public.contact_points p on p.id = c.contact_point_id
              where c.institution_id = inst and c.status in ('opted_out', 'opted_out_all')
                and (p_channel is null or c.channel = p_channel)
              order by c.updated_at desc limit 20000) x
        left join lateral (
            select le.name from public.leads le
            where le.institution_id = inst and x.kind <> 'email' and x.value_norm is not null
              and le.phone_hash = private.sha256_hex(x.value_norm) and le.deleted_at is null and le.merged_into is null
              and public.lead_visible(le.institution_id, le.assigned_to, le.created_by, le.course_ids, le.deleted_at,
                                      le.merged_into, le.banked_at)
            order by le.created_at desc limit 1) l on true), '[]');
    insert into public.audit_log (institution_id, actor_id, action, object_kind, after)
    values (inst, auth.uid(), 'optouts.export', 'contact_consent',
            jsonb_build_object('count', jsonb_array_length(rows), 'channel', p_channel, 'full_numbers', full_numbers));
    return rows;
end
$$;

revoke execute on function public.optouts_export(text) from public, anon;
grant execute on function public.optouts_export(text) to authenticated;
