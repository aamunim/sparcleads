-- Call sync health, reminders and "Sync required" (§5.3 5.8–5.9).
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);
insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'dipa@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000d', 'd0000000-0000-4000-8000-00000000000d', '11111111-1111-4111-8111-111111111111');
update public.profiles set full_name = 'Kamal', whatsapp_number = '01300000999' where id = 'c0000000-0000-4000-8000-00000000000c';
update public.profiles set full_name = 'Asha' where id = 'a0000000-0000-4000-8000-00000000000a';

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create function pg_temp.today() returns date language sql as $$ select (now() at time zone 'Asia/Dhaka')::date $$;
grant execute on function pg_temp.today() to authenticated;

reset role;
insert into public.institution_modules (institution_id, module_key, enabled, plan_allowed)
values ('11111111-1111-4111-8111-111111111111', 'call_sync', true, true)
on conflict (institution_id, module_key) do update set enabled = true, plan_allowed = true;
-- Dipa is in the Owner's team
update public.memberships set team_lead_id = 'a0000000-0000-4000-8000-00000000000a'
where user_id = 'd0000000-0000-4000-8000-00000000000d';
set local role authenticated;

-- Kamal's phone reports a problem
select pg_temp.as_user('c');
select public.report_sync_status('phone-k', '{"enabled": true, "permission": "denied", "waiting": 3, "app_version": "2.7", "device_label": "Redmi"}');
reset role;
select is(private.sync_nudge_reason('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c'),
    'permission_off', 'permission off is the reason');
select is(private.sync_nudge_reason('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d'),
    'not_set_up', 'no phone yet');
set local role authenticated;
select throws_ok($$select public.call_sync_health()$$, '42501', 'Only admins and Team Leaders can see sync health.', 'counsellors cannot see it');

select pg_temp.as_user('a');
select is(jsonb_array_length(public.call_sync_health() -> 'rows'), 3, 'the owner sees everyone');
select is((select x ->> 'device_label' from jsonb_array_elements(public.call_sync_health() -> 'rows') x where x ->> 'name' = 'Kamal'),
    'Redmi', 'the phone is listed');

-- reminders, with a cooldown
select is(public.send_sync_nudge(array['c0000000-0000-4000-8000-00000000000c'::uuid], 'Please turn it on') ->> 'sent', '1', 'one reminder sent');
select is(public.send_sync_nudge(array['c0000000-0000-4000-8000-00000000000c'::uuid]) ->> 'cooldown', '1', 'not again within 15 minutes');

select pg_temp.as_user('c');
select is(public.my_open_nudge() -> 'nudge' ->> 'reason', 'permission_off', 'the phone sees the reminder');
select throws_ok($$select public.send_sync_nudge(array['d0000000-0000-4000-8000-00000000000d'::uuid])$$, '42501',
    'Only Owners and admins can send reminders.', 'counsellors cannot remind');
select public.nudge_seen((public.my_open_nudge() -> 'nudge' ->> 'id')::uuid);
select ok((public.my_open_nudge() -> 'nudge' ->> 'seen')::boolean, 'marked seen');
-- a healthy report closes it
select public.report_sync_status('phone-k', '{"enabled": true, "permission": "granted", "waiting": 0, "last_sync_at": "2026-12-05T10:00:00Z"}');
select ok(public.my_open_nudge() -> 'nudge' = 'null'::jsonb, 'closed after a healthy sync');

-- only an Owner makes sync required
select throws_ok($$select public.set_call_sync_required('d0000000-0000-4000-8000-00000000000d', true)$$, '42501',
    'Only an Owner can make call sync required.', 'not for counsellors');
select pg_temp.as_user('a');
select public.set_call_sync_required('d0000000-0000-4000-8000-00000000000d', true);
select pg_temp.as_user('d');
select ok((public.my_open_nudge() ->> 'required')::boolean, 'Dipa must sync now');
select is(public.my_open_nudge() -> 'nudge' ->> 'reason', 'required', 'and is told so');

select * from finish();
rollback;
