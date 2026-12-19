-- Settings → Institution → Data & closing (§1.27; decisions D244): one call for the app screen. The
-- institution's status, paid-until and closing dates, whether this person may export or close, whether
-- this sign-in is already confirmed with two-step (aal2 or a second-factor grant), how many exports
-- were started in the last day, how long files are kept, and the last 10 exports with their files.

create or replace function public.institution_lifecycle()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst public.institutions;
    can_export boolean := public.has_permission('institution.export');
    can_close boolean := public.has_permission('institution.close');
    pending_days integer := private.platform_number('pending_deletion_days', 7);
begin
    select * into inst from public.institutions where id = public.current_institution_id();
    if inst.id is null or not public.is_active_member() or not (can_export or can_close) then
        raise exception 'Only the account owner can see this.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'name', inst.name,
        'name_bn', inst.name_bn,
        'status', inst.status,
        'paid_until', inst.paid_until,
        'closing_at', inst.closing_at,
        'deletion_after', inst.closing_at + make_interval(days => pending_days),
        'pending_days', pending_days,
        'can_export', can_export,
        'can_close', can_close,
        'can_close_now', can_close and inst.status in ('trial', 'active', 'past_due', 'grace', 'read_only'),
        'confirmed', coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2'
            or exists (select 1 from public.mfa_session_grants where session_id = private.current_session_id()),
        'keep_days', coalesce((private.setting(inst.id, 'export_keep_days'))::text::int, 7),
        'exports_today', case when can_export then (select count(*) from public.export_jobs j
            where j.institution_id = inst.id and j.created_at > now() - interval '1 day') else 0 end,
        'jobs', case when not can_export then '[]'::jsonb else coalesce((
            select jsonb_agg(jsonb_build_object(
                'id', j.id, 'status', j.status, 'progress', j.progress, 'format', j.format,
                'files', (select coalesce(jsonb_agg(jsonb_build_object('path', p ->> 'path', 'table', p ->> 'table',
                              'rows', coalesce((p ->> 'rows')::int, 0), 'bytes', coalesce((p ->> 'bytes')::bigint, 0))), '[]')
                          from jsonb_array_elements(case when j.status = 'ready' then j.parts else '[]' end) p),
                'rows', (select coalesce(sum(value::text::bigint), 0) from jsonb_each(j.row_counts)),
                'error', j.error, 'created_at', j.created_at, 'ready_at', j.ready_at, 'expires_at', j.expires_at,
                'downloads', j.download_count, 'by', coalesce(pr.full_name, '')) order by j.created_at desc)
            from (select * from public.export_jobs where institution_id = inst.id order by created_at desc limit 10) j
            left join public.profiles pr on pr.id = j.requested_by), '[]') end
    );
end
$$;
revoke execute on function public.institution_lifecycle() from public, anon;
grant execute on function public.institution_lifecycle() to authenticated;
