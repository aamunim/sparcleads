-- Profile photo and changing the sign-in email (spec §1.13, D301).

-- ---------------------------------------------------------------------------
-- Photo: the private bucket `avatars`, one file per person at <user_id>/photo.jpg. profiles.avatar_url
-- holds that path (null = no photo). Only the person reads it; the app shows it to them alone.
-- ---------------------------------------------------------------------------
create or replace function public.set_my_photo(p_has boolean)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    uid uuid := auth.uid();
    path text;
begin
    if uid is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    path := case when p_has then uid::text || '/photo.jpg' end;
    update public.profiles set avatar_url = path, updated_at = now() where id = uid and deleted_at is null;
    return path;
end
$$;
revoke execute on function public.set_my_photo(boolean) from public, anon;
grant execute on function public.set_my_photo(boolean) to authenticated;

create or replace function public.account_is_deleted(p_user_id text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from public.profiles where id::text = p_user_id and deleted_at is not null)
        and public.has_platform_permission('platform.delete')
$$;
revoke execute on function public.account_is_deleted(text) from public, anon;
grant execute on function public.account_is_deleted(text) to authenticated;

do $$
begin
    if to_regclass('storage.buckets') is not null then
        insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
        values ('avatars', 'avatars', false, 2097152, array['image/jpeg'])
        on conflict (id) do nothing;
        execute $p$
            create policy avatars_own on storage.objects for all to authenticated
            using (bucket_id = 'avatars' and name = (select auth.uid())::text || '/photo.jpg')
            with check (bucket_id = 'avatars' and name = (select auth.uid())::text || '/photo.jpg')
        $p$;
        -- after deleting an account from the console, its photo can be removed
        execute $p$
            create policy avatars_purge_read on storage.objects for select to authenticated
            using (bucket_id = 'avatars' and (select public.has_platform_permission('platform.delete'))
                and public.account_is_deleted((storage.foldername(name))[1]))
        $p$;
        execute $p$
            create policy avatars_purge on storage.objects for delete to authenticated
            using (bucket_id = 'avatars' and (select public.has_platform_permission('platform.delete'))
                and public.account_is_deleted((storage.foldername(name))[1]))
        $p$;
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Email change: Auth sends the confirm link; the profile follows when auth.users changes. A deleted
-- account keeps its empty profile.
-- ---------------------------------------------------------------------------
create or replace function private.email_changed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.profiles set email = new.email, updated_at = now() where id = new.id and deleted_at is null;
    if found then
        perform private.user_event(new.id, 'email_changed');
    end if;
    return new;
end
$$;

create trigger on_auth_user_email_changed
    after update of email on auth.users
    for each row when (new.email is distinct from old.email)
    execute function private.email_changed();

create or replace function public.my_profile()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('full_name', p.full_name, 'email', p.email, 'phone', p.phone, 'whatsapp_number', p.whatsapp_number,
        'list_design', p.list_design,
        'avatar_url', p.avatar_url)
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
            'id', r.id, 'user_id', r.user_id, 'name', r.name, 'contact', r.contact, 'note', r.note, 'status', r.status,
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
