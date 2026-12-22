-- Colleagues' photos in lists, and an admin changing a member's sign-in email (D310, §1.13, §1.20).

-- May I see this person's photo: we are both active in the institution I am in now.
create or replace function public.can_see_staff_photo(p_user_id text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.is_active_member() and exists (
        select 1 from public.memberships m
        where m.institution_id = public.current_institution_id() and m.user_id::text = p_user_id and m.status = 'active')
$$;
revoke execute on function public.can_see_staff_photo(text) from public, anon;
grant execute on function public.can_see_staff_photo(text) to authenticated;

-- The colleagues who have a photo: user id to a version that changes with the profile, so a new photo is fetched.
create or replace function public.staff_photos()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(jsonb_object_agg(p.id, extract(epoch from p.updated_at)::bigint::text), '{}'::jsonb)
    from public.memberships m
    join public.profiles p on p.id = m.user_id
    where public.is_active_member() and m.institution_id = public.current_institution_id() and m.status = 'active'
      and p.avatar_url is not null and p.deleted_at is null
$$;
revoke execute on function public.staff_photos() from public, anon;
grant execute on function public.staff_photos() to authenticated;

do $$
begin
    if to_regclass('storage.objects') is not null then
        execute $p$
            create policy avatars_colleagues on storage.objects for select to authenticated
            using (bucket_id = 'avatars' and name like '%/photo.jpg'
                and public.can_see_staff_photo((storage.foldername(name))[1]))
        $p$;
    end if;
end
$$;

-- Changes a member's sign-in email at once, without a confirm link. Only for an account that belongs to this
-- institution alone, and only by someone who holds every right that member's role has: whoever controls the
-- email can reset the password.
create or replace function public.admin_set_user_email(p_user_id uuid, p_email text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    m public.memberships;
    new_email text := lower(btrim(coalesce(p_email, '')));
    old_email text;
begin
    m := private.check_member_target(p_user_id, 'users.manage');
    if not private.can_offer_role(inst, m.role_key) then
        raise exception 'You can only do this for a role whose rights you have yourself.' using errcode = '42501';
    end if;
    if exists (select 1 from public.memberships where user_id = p_user_id and institution_id <> inst and status <> 'removed')
       or exists (select 1 from public.platform_admins where user_id = p_user_id) then
        raise exception 'This person also uses other institutions. They can change the email themselves in My profile.'
            using errcode = '42501';
    end if;
    if length(new_email) > 254 or new_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
        raise exception 'Write a valid email.' using errcode = '22023';
    end if;
    select lower(u.email) into old_email from auth.users u where u.id = p_user_id for update;
    if not found then
        raise exception 'This person is not a member here.' using errcode = 'P0002';
    end if;
    if old_email is not distinct from new_email then
        return;
    end if;
    if exists (select 1 from auth.users u where lower(u.email) = new_email and u.id <> p_user_id) then
        raise exception 'Another account uses this email.' using errcode = '23505';
    end if;
    -- a half-done change or reset link of the old address must not work any more
    update auth.users
    set email = new_email, email_confirmed_at = now(), email_change = '', email_change_token_new = '',
        email_change_token_current = '', email_change_confirm_status = 0, recovery_token = '', updated_at = now()
    where id = p_user_id;
    delete from auth.one_time_tokens where user_id = p_user_id;
    update auth.identities
    set identity_data = coalesce(identity_data, '{}') || jsonb_build_object('email', new_email, 'email_verified', true), updated_at = now()
    where user_id = p_user_id and provider = 'email';
    perform private.audit(inst, 'member.email_changed', 'member', p_user_id::text,
        jsonb_build_object('email', old_email), jsonb_build_object('email', new_email));
    perform private.notify_i18n(inst, p_user_id, 'security',
        jsonb_build_object(
            'en', jsonb_build_object('title', 'Your sign-in email was changed', 'body', 'An admin changed it. Sign in with ' || new_email || ' from now on.'),
            'bn', jsonb_build_object('title', 'আপনার সাইন-ইন ইমেইল বদলানো হয়েছে', 'body', 'একজন অ্যাডমিন বদলেছেন। এখন থেকে ' || new_email || ' দিয়ে সাইন ইন করুন।')),
        '{}', null, true);
end
$$;
revoke execute on function public.admin_set_user_email(uuid, text) from public, anon;
grant execute on function public.admin_set_user_email(uuid, text) to authenticated;
