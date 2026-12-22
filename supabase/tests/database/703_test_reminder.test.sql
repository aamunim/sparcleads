-- An SMS the day before the admission test (D360): off until switched on, once for each start, never after the marks are in.
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, name_bn, status)
values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'টেস্ট কলেজ', 'active');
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
create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
insert into public.institution_modules (institution_id, module_key, enabled, plan_allowed)
values ('11111111-1111-4111-8111-111111111111', 'sms', true, true)
on conflict (institution_id, module_key) do update set enabled = true, plan_allowed = true;

-- the sample numbers never get a message, and the night never holds one back here
create or replace function public.is_fake_mobile(p_mobile text) returns boolean language sql immutable as $$ select false $$;
create or replace function private.next_window(p_institution_id uuid, p_class text, p_at timestamptz)
returns timestamptz language sql as $$ select p_at $$;

set local role authenticated;
select pg_temp.as_user('a');
insert into k select n, public.create_lead(jsonb_build_object('name', n, 'phone', '0130000080' || i))
from unnest(array['Afsana', 'Babul', 'Chaity', 'Dina', 'Ela']) with ordinality x(n, i);
reset role;
insert into public.courses (id, institution_id, name) values
    ('c0a00000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Science');
set local role authenticated;
insert into k values ('test', public.test_save(null, jsonb_build_object('name', 'Science test', 'centre', 'Main campus', 'card_prefix', 'S',
    'course_id', 'c0a00000-0000-4000-8000-000000000001', 'held_at', now() + interval '3 hours')));
insert into k values ('later', public.test_save(null, jsonb_build_object('name', 'Later test', 'card_prefix', 'L',
    'course_id', 'c0a00000-0000-4000-8000-000000000001', 'held_at', now() + interval '47 hours')));
select public.test_candidates_add(pg_temp.s('test'), array[pg_temp.s('Afsana'), pg_temp.s('Babul'), pg_temp.s('Chaity'), pg_temp.s('Dina')]);
select public.test_candidates_add(pg_temp.s('later'), array[pg_temp.s('Ela')]);

select throws_ok($$ select public.test_reminder_set(pg_temp.s('test'), true) $$, '22023', 'Set up SMS first (Settings → SMS).',
    'it cannot be switched on without SMS');
insert into k values ('p1', public.sms_provider_save(null, '{"name": "Bulk SMS", "send_url": "https://sms.example/send?key={api_key}&from={sender_id}&to={number}&text={message}",
    "api_key": "secret-key-1234", "is_active": true}'));
select public.sms_sender_save(null, jsonb_build_object('provider_id', pg_temp.s('p1'), 'sender_id', 'SPARC',
    'kind', 'masking', 'is_default', true));
select public.set_setting('sms', '{"enabled": true, "send": {"all": false, "roles": ["admin"], "user_ids": []}, "per_minute": 60}', 0);
select is(public.test_get(pg_temp.s('test')) ->> 'remind_sms', 'false', 'off at first');
reset role;
select is(private.test_reminder_tick(), 0, 'and then nobody hears');
set local role authenticated;
select pg_temp.as_user('c');
select throws_ok($$ select public.test_reminder_set(pg_temp.s('test'), true) $$, null, null, 'a counsellor cannot switch it on');
select pg_temp.as_user('a');
select public.test_reminder_set(pg_temp.s('test'), true);
select public.test_reminder_set(pg_temp.s('later'), true);
select is(public.test_get(pg_temp.s('test')) ->> 'remind_sms', 'true', 'the test says it is on');
reset role;
set local session_replication_role = replica;
update public.leads set lost_at = now() where id = pg_temp.s('Chaity');
set local session_replication_role = origin;
update public.test_marks set marks = 50 where lead_id = pg_temp.s('Dina');

select is(private.test_reminder_tick(), 2, 'two people hear: not a Not Now lead, not one with marks');
select is((select array_agg(name order by name) from public.sms_messages), array['Afsana', 'Babul'], 'and nobody of the test two days away');
select is((select body from public.sms_messages where name = 'Afsana'),
    'টেস্ট কলেজ: আপনার Science test ' || translate(to_char((now() + interval '3 hours') at time zone 'Asia/Dhaka', 'DD/MM/YYYY, '), '0123456789', '০১২৩৪৫৬৭৮৯')
    || case when h < 12 then 'সকাল' when h < 15 then 'দুপুর' when h < 18 then 'বিকাল' else 'সন্ধ্যা' end || ' '
    || translate(to_char((now() + interval '3 hours') at time zone 'Asia/Dhaka', 'FMHH12:MI'), '0123456789', '০১২৩৪৫৬৭৮৯')
    || ', Main campus। প্রবেশপত্র নম্বর S0001। প্রবেশপত্র সঙ্গে আনুন।', 'with the day, time, place and card number')
from (select extract(hour from (now() + interval '3 hours') at time zone 'Asia/Dhaka') h) x;
select is((select count(*)::int from public.sms_batches where audience = 'test_reminder'), 1, 'one line in the SMS history');
select is(private.test_reminder_tick(), 0, 'once only');

update public.admission_tests set held_at = now() + interval '4 hours' where id = pg_temp.s('test');
select is(private.test_reminder_tick(), 2, 'a test that moves is told again');
update public.admission_tests set held_at = now() + interval '1 hour' where id = pg_temp.s('test');
select is(private.test_reminder_tick(), 0, 'too late to be of use');
select is((select count(*)::int from public.message_ledger where class <> 'transactional'), 0, 'all are service messages');
select ok(not has_function_privilege('authenticated', 'private.test_reminder_tick()', 'execute'), 'only the clock runs it');
select * from finish();
rollback;
