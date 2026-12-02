-- Rollback for 20261202000800_help_practice.sql
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('practice-cleanup');
    end if;
end
$$;
drop trigger if exists memberships_practice_follow on public.memberships;
drop function if exists public.practice_progress_of(uuid), public.practice_reset(text), public.practice_enter(),
    public.platform_help_feedback(text), public.platform_help_save(text, jsonb), public.help_note_save(uuid, jsonb),
    public.help_vote(text, boolean, text), public.mark_tour_seen(text, integer), public.help_bundle(integer, timestamptz);
drop function if exists private.practice_cleanup(), private.practice_follow_membership(), private.practice_task_done(uuid, uuid, text),
    private.practice_copy_config(uuid, uuid);
-- practice spaces go with the columns that mark them
delete from public.memberships m using public.institutions i where i.id = m.institution_id and i.practice_of is not null;
delete from public.institutions where practice_of is not null;
drop table if exists public.practice_progress, public.help_feedback, public.help_notes, public.help_tours, public.help_tips,
    public.help_articles;
delete from public.app_settings where key = 'help';
delete from public.setting_definitions where key = 'help';
create or replace function public.institution_status()
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select i.status from public.institutions i where i.id = public.current_institution_id()
$$;
create or replace function public.institution_readable()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1 from public.institutions i
        where i.id = public.current_institution_id()
          and (i.status in ('trial', 'active', 'past_due', 'grace', 'read_only', 'closing')
               or (i.status = 'pending_deletion' and i.account_owner_id = auth.uid()))
    )
$$;
create or replace function public.platform_list_institutions(p_search text default null, p_status text default null)
returns table (
    id uuid, slug text, name text, status text, created_at timestamptz,
    account_owner_email text, active_members integer, pending_invites integer)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.institutions.read') then
        raise exception 'Platform access only.' using errcode = '42501';
    end if;
    return query
    select i.id, i.slug, i.name, i.status, i.created_at,
           (select u.email::text from auth.users u where u.id = i.account_owner_id),
           (select count(*)::int from public.memberships m where m.institution_id = i.id and m.status = 'active'),
           (select count(*)::int from public.invitations v
            where v.institution_id = i.id and v.status = 'pending' and v.expires_at > now())
    from public.institutions i
    where (p_status is null or i.status = p_status)
      and (p_search is null or p_search = ''
           or i.name ilike '%' || p_search || '%' or i.slug ilike '%' || p_search || '%'
           or i.id::text = p_search)
    order by i.created_at desc
    limit 200;
end
$$;
drop index if exists public.institutions_practice_of_key;
alter table public.institutions drop column if exists practice_of, drop column if exists last_used_at;
