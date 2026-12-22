-- Profile photo path and the sign-in email following auth (D301).
begin;
create extension if not exists pgtap with schema extensions;
select plan(7);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');

select set_config('request.jwt.claims', '{"sub": "a0000000-0000-4000-8000-00000000000a", "role": "authenticated"}', true);
set local role authenticated;
select is(public.set_my_photo(true), 'a0000000-0000-4000-8000-00000000000a/photo.jpg', 'the path is my own folder');
select is(public.my_profile() ->> 'avatar_url', 'a0000000-0000-4000-8000-00000000000a/photo.jpg', 'my profile has it');
select is(public.set_my_photo(false), null, 'removing clears it');
reset role;

update auth.users set email = 'new@test.invalid' where id = 'a0000000-0000-4000-8000-00000000000a';
select is((select email from public.profiles where id = 'a0000000-0000-4000-8000-00000000000a'), 'new@test.invalid',
    'the profile follows the sign-in email');
select is((select count(*)::int from public.user_events
           where user_id = 'a0000000-0000-4000-8000-00000000000a' and action = 'email_changed'), 1, 'and it is recorded');

update public.profiles set deleted_at = now(), email = null where id = 'a0000000-0000-4000-8000-00000000000a';
update auth.users set email = 'deleted-a@deleted.invalid' where id = 'a0000000-0000-4000-8000-00000000000a';
select is((select email from public.profiles where id = 'a0000000-0000-4000-8000-00000000000a'), null,
    'a deleted account stays empty');
set local role anon;
select throws_ok($$select public.set_my_photo(true)$$, '42501', null, 'not for the public');

select * from finish();
rollback;
