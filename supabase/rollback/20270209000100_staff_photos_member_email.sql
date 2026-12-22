-- reversible: emails that were changed stay changed
do $$
begin
    if to_regclass('storage.objects') is not null then
        execute 'drop policy if exists avatars_colleagues on storage.objects';
    end if;
end
$$;
drop function if exists public.admin_set_user_email(uuid, text);
drop function if exists public.staff_photos();
drop function if exists public.can_see_staff_photo(text);
