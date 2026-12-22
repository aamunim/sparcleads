-- Rolls back 20270201000100. Stored photos stay in the bucket; delete it in the dashboard if wanted.
drop trigger if exists on_auth_user_email_changed on auth.users;
drop function if exists private.email_changed();
do $$
begin
    if to_regclass('storage.objects') is not null then
        execute 'drop policy if exists avatars_own on storage.objects';
        execute 'drop policy if exists avatars_purge_read on storage.objects';
        execute 'drop policy if exists avatars_purge on storage.objects';
    end if;
end
$$;
drop function if exists public.account_is_deleted(text);
drop function if exists public.set_my_photo(boolean);
update public.profiles set avatar_url = null where avatar_url is not null;

create or replace function public.my_profile()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('full_name', p.full_name, 'email', p.email, 'phone', p.phone, 'whatsapp_number', p.whatsapp_number,
        'list_design', p.list_design)
    from public.profiles p where p.id = auth.uid()
$$;

create or replace function public.platform_account_deletions()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.delete') then
        raise exception 'You don''t have permission to delete accounts.' using errcode = '42501';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object(
            'id', r.id, 'name', r.name, 'contact', r.contact, 'note', r.note, 'status', r.status,
            'created_at', r.created_at, 'decided_at', r.decided_at, 'decision_note', r.decision_note,
            'account', case when p.id is null or p.deleted_at is not null then null
                else jsonb_build_object('name', p.full_name, 'email', p.email, 'phone', p.phone) end,
            'institutions', coalesce((select jsonb_agg(i.name || ' (' || m.role_key || ')' order by i.name)
                from public.memberships m join public.institutions i on i.id = m.institution_id
                where m.user_id = r.user_id and m.status = 'active'), '[]'))
            order by (r.status = 'open') desc, r.created_at desc)
        from (select * from public.account_deletion_requests where status = 'open'
              union all
              (select * from public.account_deletion_requests where status <> 'open' order by decided_at desc limit 50)) r
        left join public.profiles p on p.id = r.user_id), '[]');
end
$$;
