-- A switch the app shows does something: offers wait for a holiday, and lists offer only what is in use (D393).
begin;
create extension if not exists pgtap with schema extensions;
select plan(11);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'a@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key, status) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner', 'active');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
insert into public.holidays (institution_id, name, start_date, end_date, kind) values
    ('11111111-1111-4111-8111-111111111111', 'Long break', '2027-03-08', '2027-03-20', 'closed');

-- 8 March 2027 is a Monday; 10:00 in Dhaka
select is(private.next_window('11111111-1111-4111-8111-111111111111', 'promotional', '2027-03-08 04:00+00'),
    '2027-03-08 04:00+00'::timestamptz, 'switch off: an offer goes on a holiday');
insert into public.app_settings (institution_id, key, value)
select '11111111-1111-4111-8111-111111111111', 'messaging_policy', jsonb_set(default_value, '{promo_window,hold_on_holidays}', 'true')
from public.setting_definitions where key = 'messaging_policy';
select is(private.next_window('11111111-1111-4111-8111-111111111111', 'promotional', '2027-03-08 04:00+00'),
    '2027-03-21 03:00+00'::timestamptz, 'switch on: it waits for the first day after, at the opening hour');
select is(private.next_window('11111111-1111-4111-8111-111111111111', 'transactional', '2027-03-08 04:00+00'),
    '2027-03-08 04:00+00'::timestamptz, 'a message about their own admission does not wait');
update public.holidays set is_active = false;
select is(private.next_window('11111111-1111-4111-8111-111111111111', 'promotional', '2027-03-08 04:00+00'),
    '2027-03-08 04:00+00'::timestamptz, 'a holiday switched off does not count');

select isnt(private.notify('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'form_held', 'Held'),
    null, 'held form entries are told without the public forms module');

select set_config('request.jwt.claims', '{"sub": "a0000000-0000-4000-8000-00000000000a", "role": "authenticated", "session_id": "5e550000-0000-4000-8000-00000000000a"}', true);
set local role authenticated;
select is((select count(*)::int from jsonb_array_elements(public.get_modules()) m where m ->> 'key' in ('calendar_sync', 'lottery', 'credits')),
    0, 'a module without effect is not offered');
select is((select count(*)::int from jsonb_array_elements(public.get_modules()) m where m ->> 'key' in ('fees', 'sms', 'self_service')),
    3, 'the others are');
select is((public.set_module('self_service', true) ->> 'on')::boolean, true, 'the applicant''s link needs no hidden module');
select is((select count(*)::int from jsonb_array_elements(public.roles_overview() -> 'permissions') p where p ->> 'key' in ('website.manage', 'config.fees')),
    0, 'a permission nothing asks for is not offered');
select is((select count(*)::int from jsonb_array_elements(public.roles_overview() -> 'permissions') p where p ->> 'key' = 'security.manage'),
    1, 'the others are (permissions)');
select is((select count(*)::int from public.notification_kinds where key in ('training', 'signup', 'form_held')), 1,
    'a notice that is never sent is not listed');

reset role;
select * from finish();
rollback;
