-- My account (D226): save my profile, record a password change, turn off two-step sign-in, delete my account.
begin;
create extension if not exists pgtap with schema extensions;
select plan(19);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'bina@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111');
update auth.users set encrypted_password = extensions.crypt('Right-Pass-2026', extensions.gen_salt('bf'))
where id = 'b0000000-0000-4000-8000-00000000000b';
update public.profiles set phone = '01300000222', must_change_password = true where id = 'b0000000-0000-4000-8000-00000000000b';
insert into public.leads (id, institution_id, name, phone, stage_id, assigned_to) values
    ('1ead0000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Rahim Uddin', '01300000101',
     (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'new'),
     'b0000000-0000-4000-8000-00000000000b');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true)
$$;

select pg_temp.as_user('a');
set local role authenticated;

select is(public.update_my_profile(' Asha Rahman ', '+880 1300-000111', '01300000111') ->> 'phone', '01300000111',
    'the profile is saved and the number tidied');
select is(public.my_profile() ->> 'full_name', 'Asha Rahman', 'my profile reads it back');
select throws_ok($$select public.update_my_profile('A', null, null)$$, '22023', null, 'a one-letter name is refused');
select throws_ok($$select public.update_my_profile('Asha', '12345', null)$$, '22023', null, 'a wrong mobile number is refused');
select throws_ok($$select public.update_my_profile('Asha', '01300000222', null)$$, '23505', null,
    'a number someone else has is refused');
select throws_ok($$select public.delete_my_account('', 'test')$$, '55000', null, 'the only owner cannot delete the account');
select lives_ok($$select public.mfa_turned_off()$$, 'two-step sign-in can be turned off when nothing requires it');

select pg_temp.as_user('b');
select is(public.password_changed(false), 0, 'a password change is recorded');
reset role;
select is((select must_change_password from public.profiles where id = 'b0000000-0000-4000-8000-00000000000b'), false,
    'it clears "must change password"');
select pg_temp.as_user('b');
set local role authenticated;

select is(public.delete_my_account('wrong-password', null) ->> 'wrong_password', 'true', 'a wrong password stops it');
select is(public.check_my_password('wrong-password'), false, 'a wrong password is reported');
select is(public.check_my_password('Right-Pass-2026'), true, 'the right password passes');
select is((public.delete_my_account('Right-Pass-2026', 'Leaving the job')) ->> 'leads_unassigned', '1', 'an admin deletes their account');
reset role;
select is((select full_name || '|' || coalesce(phone, '-') || '|' || coalesce(email, '-') from public.profiles
           where id = 'b0000000-0000-4000-8000-00000000000b'), 'Deleted user|-|-', 'the name, phone and email are gone');
select ok((select deleted_at is not null from public.profiles where id = 'b0000000-0000-4000-8000-00000000000b'),
    'the profile is marked deleted');
select is((select status from public.memberships where user_id = 'b0000000-0000-4000-8000-00000000000b'), 'removed',
    'the membership ends');
select is((select assigned_to from public.leads where id = '1ead0000-0000-4000-8000-000000000001'), null::uuid,
    'the lead stays, unassigned');
select is((select details ->> 'reason' from public.user_events
           where user_id = 'b0000000-0000-4000-8000-00000000000b' and action = 'account_deleted'), 'Leaving the job',
    'the deletion is logged with the reason');
select pg_temp.as_user('b');
set local role authenticated;
select throws_ok($$select public.delete_my_account('Right-Pass-2026', null)$$, '55000', null, 'a deleted account cannot be deleted again');

select * from finish();
rollback;
