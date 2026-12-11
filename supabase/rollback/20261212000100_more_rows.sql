-- Rollback for 20261212000100_more_rows.sql: drops the new functions, puts back my_profile and optouts_list
-- as they were, and removes the two What's new entries and the speed_check flag.

drop function if exists public.form_entries_held_count();
drop function if exists public.set_my_list_design(text);
drop function if exists public.whats_new_list(integer);
drop function if exists public.push_health();
drop function if exists public.my_push_status();
delete from public.whats_new where key in ('my-account', 'more-tools');
delete from public.feature_flags where key = 'speed_check';

create or replace function public.my_profile()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('full_name', p.full_name, 'email', p.email, 'phone', p.phone, 'whatsapp_number', p.whatsapp_number)
    from public.profiles p where p.id = auth.uid()
$$;

-- More → Opted out: 50 per page, keyset by date; numbers masked unless consent.manage (§1.25.7 item 3).
create or replace function public.optouts_list(p_channel text default null, p_before timestamptz default null, p_limit integer default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    full_numbers boolean := public.has_permission('consent.manage');
begin
    if not public.has_permission('consent.view') then
        raise exception 'You don''t have permission to see consent.' using errcode = '42501';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object(
            'contact_point_id', x.contact_point_id, 'kind', x.kind, 'channel', x.channel, 'status', x.status,
            'method', x.last_method, 'at', x.updated_at,
            'value', case when full_numbers then x.value_norm
                          else private.mask_target(case x.kind when 'email' then 'email' else 'phone' end, x.value_norm) end)
            order by x.updated_at desc)
        from (select c.*, p.kind, p.value_norm from public.contact_consent c join public.contact_points p on p.id = c.contact_point_id
              where c.institution_id = inst and c.status in ('opted_out', 'opted_out_all')
                and (p_channel is null or c.channel = p_channel) and (p_before is null or c.updated_at < p_before)
              order by c.updated_at desc limit least(greatest(p_limit, 1), 50)) x), '[]');
end
$$;
