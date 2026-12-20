-- Staff SMS alerts (D267): off by default; when on, an urgent notice also goes by SMS to the person's
-- profile number, at most the daily cap; non-urgent notices and people not chosen get none.
begin;
create extension if not exists pgtap with schema extensions;
select plan(11);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true)
$$;
create function pg_temp.alert(p_n int, p_urgent boolean) returns uuid language sql as $$
    select private.notify('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'rule_notify',
        'Needs you: Rahim', 'Rule "Late"', '{}', 'staff-sms-' || p_n, p_urgent)
$$;
create function pg_temp.sent() returns int language sql as $$
    select count(*)::int from public.sms_messages where user_id = 'c0000000-0000-4000-8000-00000000000c'
$$;
create temp table k (name text primary key, id uuid);
grant all on k to authenticated;

insert into public.institution_modules (institution_id, module_key, enabled, plan_allowed)
values ('11111111-1111-4111-8111-111111111111', 'sms', true, true)
on conflict (institution_id, module_key) do update set enabled = true, plan_allowed = true;
-- the sample range (0130000…) is never messaged; here it stands for real numbers
create or replace function public.is_fake_mobile(p_mobile text) returns boolean language sql immutable set search_path = '' as $$ select false $$;

set local role authenticated;
select pg_temp.as_user('a');
insert into k values ('p1', public.sms_provider_save(null, '{"name": "Bulk SMS", "send_url": "https://sms.example/send?key={api_key}&from={sender_id}&to={number}&text={message}",
    "api_key": "secret-key-1234", "is_active": true}'));
insert into k select 's1', public.sms_sender_save(null, jsonb_build_object('provider_id', (select id from k where name = 'p1'),
    'sender_id', 'SPARC', 'kind', 'masking', 'is_default', true));
select public.set_setting('sms', '{"enabled": true, "send": {"all": false, "roles": ["admin"], "user_ids": []}, "per_minute": 60}', 0);
reset role;

select pg_temp.alert(1, true);
select is(pg_temp.sent(), 0, 'off by default: an urgent notice sends no SMS');
select is(private.staff_sms('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'x', ''), 'off', 'and says so');

set local role authenticated;
select pg_temp.as_user('a');
select public.set_setting('staff_sms', '{"enabled": true, "daily_cap": 2, "who": {"mode": "all", "roles": [], "user_ids": []}}', 0);
reset role;
select is(private.staff_sms('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'x', ''), 'no_phone',
    'a person with no phone number on the profile gets none');

update public.profiles set phone = '01300006500' where id = 'c0000000-0000-4000-8000-00000000000c';
select pg_temp.alert(2, true);
select is(pg_temp.sent(), 1, 'turned on: an urgent notice also goes by SMS');
select is((select b.audience from public.sms_messages m join public.sms_batches b on b.id = m.batch_id
           where m.user_id = 'c0000000-0000-4000-8000-00000000000c' limit 1), 'staff', 'in the day''s staff alerts batch');
select is((select body from public.sms_messages where user_id = 'c0000000-0000-4000-8000-00000000000c' limit 1),
    'Needs you: Rahim: Rule "Late"', 'with the title and the text');
select pg_temp.alert(3, false);
select is(pg_temp.sent(), 1, 'a notice that is not urgent sends no SMS');
select pg_temp.alert(4, true);
select pg_temp.alert(5, true);
select is(pg_temp.sent(), 2, 'at most the daily cap per person');

set local role authenticated;
select pg_temp.as_user('a');
select public.set_setting('staff_sms', '{"enabled": true, "daily_cap": 20, "who": {"mode": "users", "roles": [], "user_ids": ["a0000000-0000-4000-8000-00000000000a"]}}',
    1);
reset role;
select is(private.staff_sms('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'x', ''), 'not_chosen',
    'only the people chosen get them');

set local role authenticated;
select pg_temp.as_user('c');
select throws_ok($$select public.staff_sms_status()$$, '42501', null, 'a counsellor cannot see the settings');
select pg_temp.as_user('a');
select is((public.staff_sms_status() ->> 'today')::int, 2, 'the screen shows today''s staff alerts');
reset role;

select * from finish();
rollback;
