-- Feedback after an admission test, and by email (D363).
begin;
create extension if not exists pgtap with schema extensions;
select plan(19);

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

create function pg_temp.st(p text) returns text language sql security definer as $$
    select concat_ws(':', status, channel, skip_reason) from public.applicant_feedback_requests where lead_id = (select id from k where name = p) $$;
grant execute on function pg_temp.st(text) to authenticated;
insert into private.platform_config (key, value) values ('web_host', 'example.test') on conflict (key) do update set value = excluded.value;

set local role authenticated;
select pg_temp.as_user('a');
insert into k select n, public.create_lead(jsonb_build_object('name', n, 'phone', '0130000080' || i))
from unnest(array['Afsana', 'Babul', 'Chaity', 'Dina', 'Ela']) with ordinality x(n, i);
reset role;
insert into public.courses (id, institution_id, name) values
    ('c0a00000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Science');
set local role authenticated;
insert into k values ('test', public.test_save(null, jsonb_build_object('name', 'Science test', 'centre', 'Main campus', 'card_prefix', 'S',
    'course_id', 'c0a00000-0000-4000-8000-000000000001', 'held_at', now() - interval '3 hours')));
insert into k values ('later', public.test_save(null, jsonb_build_object('name', 'Old test', 'card_prefix', 'L',
    'course_id', 'c0a00000-0000-4000-8000-000000000001', 'held_at', now() - interval '40 days')));
select public.test_candidates_add(pg_temp.s('test'), array[pg_temp.s('Afsana'), pg_temp.s('Babul'), pg_temp.s('Chaity'), pg_temp.s('Dina')]);
select public.test_candidates_add(pg_temp.s('later'), array[pg_temp.s('Ela')]);



select throws_ok($$ select public.applicant_feedback_save('{"enabled": true, "channel": "email"}', 0) $$, '22023',
    'Set up email first (Settings → Email), or choose SMS.', 'email must be ready first');
select throws_ok($$ select public.applicant_feedback_save('{"test_message_en": "Hi"}', 0) $$, '22023',
    'Both messages must contain {feedback_link}.', 'the text after a test needs the link too');
insert into k values ('p1', public.sms_provider_save(null, '{"name": "Bulk SMS", "send_url": "https://sms.example/send?key={api_key}&from={sender_id}&to={number}&text={message}",
    "api_key": "secret-key-1234", "is_active": true}'));
select public.sms_sender_save(null, jsonb_build_object('provider_id', pg_temp.s('p1'), 'sender_id', 'SPARC', 'kind', 'masking', 'is_default', true));
select public.set_setting('sms', '{"enabled": true, "send": {"all": false, "roles": ["admin"], "user_ids": []}, "per_minute": 60}', 0);
select lives_ok($$ select public.applicant_feedback_save('{"enabled": true, "ask_after": ["visit"]}', 0) $$, 'on, after visits only');
select public.test_marks_save(pg_temp.s('test'), jsonb_build_array(jsonb_build_object('lead_id', pg_temp.s('Dina'), 'marks', 40)));
select is(pg_temp.st('Dina'), null, 'marks ask nobody while tests are not chosen');

-- an email account, put in directly
reset role;
insert into public.email_providers (id, institution_id, kind, from_name, from_address, is_active)
values ('ee000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'resend', 'Test One', 'office@example.test', true);
insert into private.email_provider_keys (provider_id, api_key) values ('ee000000-0000-4000-8000-000000000001', 'key-1234567890');
insert into public.app_settings (institution_id, key, value, version) values ('11111111-1111-4111-8111-111111111111', 'email', '{"enabled": true}', 1)
on conflict (institution_id, key) do update set value = excluded.value;
update public.leads set email = 'afsana@example.test' where id = (select id from k where name = 'Afsana');
set local role authenticated;
select pg_temp.as_user('a');
select is(public.applicant_feedback_settings() ->> 'email_ready', 'true', 'the screen sees email ready');
select lives_ok($$ select public.applicant_feedback_save('{"enabled": true, "ask_after": ["test"], "channel": "email_sms", "cap_days": 30}', 1) $$,
    'after tests, by email or else SMS');

select public.test_marks_save(pg_temp.s('test'), jsonb_build_array(
    jsonb_build_object('lead_id', pg_temp.s('Afsana'), 'marks', 70), jsonb_build_object('lead_id', pg_temp.s('Babul'), 'marks', 55),
    jsonb_build_object('lead_id', pg_temp.s('Chaity'), 'absent', true)));
select public.test_marks_save(pg_temp.s('later'), jsonb_build_array(jsonb_build_object('lead_id', pg_temp.s('Ela'), 'marks', 61)));
select is(pg_temp.st('Afsana'), 'waiting', 'marks queue a request');
select is(pg_temp.st('Chaity'), null, 'nobody absent is asked');
select is(pg_temp.st('Ela'), null, 'a test of 40 days ago asks nobody');
select public.test_marks_save(pg_temp.s('test'), jsonb_build_array(jsonb_build_object('lead_id', pg_temp.s('Afsana'), 'marks', 71)));
reset role;
select is((select count(*)::int from public.applicant_feedback_requests), 2, 'corrected marks ask nobody again');

update public.applicant_feedback_requests set deliver_after = now() - interval '1 minute';
select is(private.feedback_tick(), 2, 'both go out');
select is(pg_temp.st('Afsana'), 'sent:email', 'by email where there is one');
select is(pg_temp.st('Babul'), 'sent:sms', 'else by SMS');
select is((select subject from public.email_messages where to_email = 'afsana@example.test'),
    'টেস্ট কলেজ-এর ভর্তি পরীক্ষার ব্যবস্থা কেমন ছিল?', 'the question is the subject');
select ok((select body like 'টেস্ট কলেজ-এর ভর্তি পরীক্ষায় অংশ নেওয়ার জন্য ধন্যবাদ।%https://example.test/i/test-one/f/%' from public.email_messages
    where to_email = 'afsana@example.test'), 'the text after a test, with the link');

create temp table tok as select substring(body from '/f/([A-Za-z0-9_-]+)') as v from public.email_messages where to_email = 'afsana@example.test';
grant select on tok to anon;
set local role anon;
select set_config('request.jwt.claims', '{"role": "anon"}', true);
select is(public.public_feedback_info((select v from tok)) ->> 'question_en', 'How was the admission test at Test One?', 'the page asks about the test');
select is(public.public_feedback_submit((select v from tok), 1, 'No fan in the room.', false), '{"ok": true}'::jsonb, 'answered');
reset role;
select is((select title from public.notifications where kind = 'applicant_feedback' limit 1) ~ 'test|পরীক্ষা', true, 'the low rating names the test');

-- email only, and no email: not sent, with the reason
update public.app_settings set value = value || '{"channel": "email"}' where key = 'applicant_feedback';
insert into public.applicant_feedback_requests (institution_id, lead_id, kind, source_id, deliver_after)
values ('11111111-1111-4111-8111-111111111111', (select id from k where name = 'Dina'), 'test', gen_random_uuid(), now() - interval '1 minute');
select private.feedback_tick();
select is(pg_temp.st('Dina'), 'skipped:no_email', 'email only, without an address');

select * from finish();
rollback;
