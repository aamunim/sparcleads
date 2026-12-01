-- Notifications and push (spec §1.15 and its additions).
begin;
create extension if not exists pgtap with schema extensions;
select plan(25);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('0a000000-0000-4000-8000-00000000000b', 'omar@test.invalid'),
    ('3a000000-0000-4000-8000-00000000000c', 'outsider@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', '0a000000-0000-4000-8000-00000000000b', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'counsellor'),
    ('22222222-2222-4222-8222-222222222222', 'a0000000-0000-4000-8000-00000000000a', 'counsellor');
-- quiet hours off in One so notices are due at once
insert into public.app_settings (institution_id, key, value) values
    ('11111111-1111-4111-8111-111111111111', 'quiet_hours', '{"start": "00:00", "end": "00:00"}');

-- Quiet hours (institution time zone, crossing midnight)
select is(private.quiet_until('22222222-2222-4222-8222-222222222222', '2026-12-01 23:30+06'),
    '2026-12-02 08:00+06'::timestamptz, 'a notice at 23:30 waits until 08:00 Dhaka');
select is(private.quiet_until('22222222-2222-4222-8222-222222222222', '2026-12-02 07:59+06'),
    '2026-12-02 08:00+06'::timestamptz, 'a notice at 07:59 waits one minute');
select is(private.quiet_until('22222222-2222-4222-8222-222222222222', '2026-12-02 12:00+06'),
    '2026-12-02 12:00+06'::timestamptz, 'a notice at noon goes at once');
select is(private.quiet_until('11111111-1111-4111-8111-111111111111', '2026-12-01 23:30+06'),
    '2026-12-01 23:30+06'::timestamptz, 'start = end switches quiet hours off');

-- notify()
select isnt(private.notify('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a',
    'assigned', 'Omar gave you a lead', 'Rafi · 01300000001', '{"lead_id": "x"}', 'assign:1'), null::uuid, 'notify creates a notice');
select is(private.notify('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a',
    'assigned', 'Again', '', '{}', 'assign:1'), null::uuid, 'the same dedupe key is sent once');
select is(private.notify('11111111-1111-4111-8111-111111111111', '3a000000-0000-4000-8000-00000000000c',
    'assigned', 'Hi', ''), null::uuid, 'people outside the institution get nothing');
select alike((select title from public.notifications where dedupe = 'assign:1'), 'Test One: %',
    'a person in two institutions sees which one it is from');
select is((select push_status from public.notifications where dedupe = 'assign:1'), 'no_push_service',
    'without the push service the notice is still kept for the inbox');
update public.app_settings set value = '{"kinds": {"visit": false}}'
    where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'notifications';
insert into public.app_settings (institution_id, key, value)
    values ('11111111-1111-4111-8111-111111111111', 'notifications', '{"kinds": {"visit": false}}')
    on conflict (institution_id, key) do nothing;
select is(private.notify('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a',
    'visit', 'Visit', ''), null::uuid, 'a kind switched off in Settings sends nothing');
select isnt(private.notify('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a',
    'security', 'New sign-in', ''), null::uuid, 'security notices cannot be switched off');
select isnt(private.notify('22222222-2222-4222-8222-222222222222', 'a0000000-0000-4000-8000-00000000000a',
    'follow_up', 'Call Rafi', ''), null::uuid, 'a notice in another institution');
select ok((select deliver_after > now() or extract(hour from now() at time zone 'Asia/Dhaka') between 8 and 21
           from public.notifications where kind = 'follow_up'),
    'outside quiet hours it is due now, inside it waits');

-- The app: Asha in One
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated"}', true);
set local role authenticated;
select is((select count(*)::int from public.my_notifications()), 2, 'the inbox shows only the current institution');
select is((public.my_unread_counts() ->> 'current')::int, 2, 'unread here');
select is((public.my_unread_counts() -> 'elsewhere' -> 0 ->> 'unread')::int, 1, 'unread in my other institution');
select is(public.mark_notifications_read(null), 2, 'mark all read');
select is((public.my_unread_counts() ->> 'current')::int, 0, 'nothing unread after that');
select throws_ok($$select public.set_my_muted_notifications(array['visit'])$$, '42501', null,
    'only an Owner can mute kinds for themselves');

-- Devices: one phone, one owner
select lives_ok($$select public.push_check_in('phone-1', 'granted', true, 'fcm-token-aaaaaaaaaaaaaaaaaaaa', '0.1.0', 1, 'Pixel 7')$$,
    'a phone checks in with its token');
reset role;
select set_config('request.jwt.claims',
    '{"sub": "0a000000-0000-4000-8000-00000000000b", "role": "authenticated"}', true);
set local role authenticated;
select lives_ok($$select public.push_check_in('phone-1', 'granted', true, 'fcm-token-bbbbbbbbbbbbbbbbbbbb', '0.1.0', 1, 'Pixel 7')$$,
    'another person signs in on the same phone');
reset role;
select is((select array_agg(user_id::text) from public.push_tokens where device_id = 'phone-1'),
    array['0a000000-0000-4000-8000-00000000000b'], 'the phone now belongs only to the new person');

-- Dispatch and the push-send round trip (service role)
update public.notifications set push_status = 'pending' where dedupe = 'assign:1';
insert into public.push_tokens (token, user_id, device_id) values
    ('fcm-token-cccccccccccccccccccc', 'a0000000-0000-4000-8000-00000000000a', 'phone-2'),
    ('fcm-token-dddddddddddddddddddd', 'a0000000-0000-4000-8000-00000000000a', 'phone-3');
set local role service_role;
select is(jsonb_array_length((public.push_claim_batch(10)) -> 0 -> 'tokens'), 2, 'a claimed notice carries the person''s tokens');
select is(public.push_report(jsonb_build_array(jsonb_build_object(
        'id', (select id from public.notifications where dedupe = 'assign:1'),
        'accepted', 1, 'failed', 1, 'message_id', 'projects/x/messages/1',
        'ok_tokens', jsonb_build_array('fcm-token-cccccccccccccccccccc'),
        'bad_tokens', jsonb_build_array('fcm-token-dddddddddddddddddddd')))), 1, 'push-send reports the result');
reset role;
select is((select push_status || ' ' || (select count(*) from public.push_tokens where token = 'fcm-token-dddddddddddddddddddd')
           from public.notifications where dedupe = 'assign:1'), 'partly 0',
    'one phone got it, the unregistered token is deleted');

select * from finish();
rollback;
