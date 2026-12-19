-- Applicant feedback (D241, §2.59): settings, a request after a visit, the SMS, the public page and
-- the low-rating notice.
begin;
create extension if not exists pgtap with schema extensions;
select plan(25);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'bilal@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, name_bn, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'টেস্ট ওয়ান', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'team_leader');
insert into public.memberships (institution_id, user_id, role_key, team_lead_id) values
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor', 'b0000000-0000-4000-8000-00000000000b');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
update public.profiles set full_name = 'Kamal' where id = 'c0000000-0000-4000-8000-00000000000c';

create temp table k (name text primary key, id uuid);
grant all on k to authenticated, anon;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated, anon;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;

insert into public.institution_modules (institution_id, module_key, enabled, plan_allowed)
values ('11111111-1111-4111-8111-111111111111', 'sms', true, true)
on conflict (institution_id, module_key) do update set enabled = true, plan_allowed = true;
-- the sample range (0130000…) is never messaged; here it stands for real numbers
create or replace function public.is_fake_mobile(p_mobile text) returns boolean language sql immutable set search_path = '' as $$ select false $$;
insert into private.platform_config (key, value) values ('web_host', 'example.test')
on conflict (key) do update set value = excluded.value;
set local role authenticated;

-- 1–3. saving checks the link placeholder and SMS
select pg_temp.as_user('a');
select is((public.applicant_feedback_settings() -> 'value' ->> 'enabled')::boolean, false, 'off by default');
select throws_ok($$ select public.applicant_feedback_save('{"message_en": "How was it?"}', 0) $$, '22023',
    'Both messages must contain {feedback_link}.', 'the link is required in the message');
select throws_ok($$ select public.applicant_feedback_save('{"enabled": true}', 0) $$, '22023',
    'Set up SMS first (Settings → SMS), or keep feedback requests off.', 'SMS must be ready before switching on');

insert into k values ('p1', public.sms_provider_save(null, '{"name": "Bulk SMS", "send_url": "https://sms.example/send?key={api_key}&from={sender_id}&to={number}&text={message}",
    "api_key": "secret-key-1234", "is_active": true}'));
insert into k values ('s1', public.sms_sender_save(null, jsonb_build_object('provider_id', pg_temp.s('p1'), 'sender_id', 'SPARC',
    'kind', 'masking', 'is_default', true)));
select public.set_setting('sms', '{"enabled": true, "send": {"all": false, "roles": ["admin", "counsellor"], "user_ids": []}, "per_minute": 60}', 0);

-- 4–5. switched on
select lives_ok($$ select public.applicant_feedback_save('{"enabled": true, "ask_after": ["visit"], "delay": "3h", "low_alert": 2}', 0) $$,
    'switched on once SMS is ready');
select is((public.applicant_feedback_settings() ->> 'sms_ready')::boolean, true, 'the screen sees SMS ready');

reset role;
select set_config('request.jwt.claims', '', true);
insert into public.leads (id, institution_id, name, phone, stage_id, assigned_to, created_by)
select v.id::uuid, '11111111-1111-4111-8111-111111111111', v.name, v.phone, s.id,
    'c0000000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c'
from (values
    ('1e000000-0000-4000-8000-000000000001', 'Rahim Uddin', '01300006271'),
    ('1e000000-0000-4000-8000-000000000002', 'Nila Akter', '01300006272')) v(id, name, phone)
join public.pipeline_stages s on s.institution_id = '11111111-1111-4111-8111-111111111111' and s.key = 'new';
insert into k values ('l1', '1e000000-0000-4000-8000-000000000001'), ('l2', '1e000000-0000-4000-8000-000000000002');

-- 6–8. a visit marked Visited queues one request after the delay
insert into public.lead_visits (id, institution_id, lead_id, status, visited_at, created_by)
values ('71000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', pg_temp.s('l1'), 'planned', null,
    'c0000000-0000-4000-8000-00000000000c');
select is((select count(*)::int from public.applicant_feedback_requests), 0, 'a planned visit asks nothing');
update public.lead_visits set status = 'visited', visited_at = now(), updated_by = 'c0000000-0000-4000-8000-00000000000c'
where id = '71000000-0000-4000-8000-000000000001';
select is((select count(*)::int from public.applicant_feedback_requests where lead_id = pg_temp.s('l1') and status = 'waiting'), 1,
    'Visited queues one request');
select ok((select deliver_after between now() + interval '2 hours 59 minutes' and now() + interval '3 hours 1 minute'
           from public.applicant_feedback_requests where lead_id = pg_temp.s('l1')), 'it waits three hours');

-- 9. a second visit inside the cap asks nothing more
insert into public.lead_visits (institution_id, lead_id, status, visited_at, created_by)
values ('11111111-1111-4111-8111-111111111111', pg_temp.s('l1'), 'visited', now(), 'c0000000-0000-4000-8000-00000000000c');
select is((select count(*)::int from public.applicant_feedback_requests where lead_id = pg_temp.s('l1')), 1, 'once per lead within the cap');

-- 10–13. the tick sends it when due
select is(private.feedback_tick(), 0, 'nothing is due yet');
update public.applicant_feedback_requests set deliver_after = now() - interval '1 minute';
select is(private.feedback_tick(), 1, 'the due request goes out');
select is((select status from public.applicant_feedback_requests where lead_id = pg_temp.s('l1')), 'sent', 'marked sent');
create temp table msg as
select m.body, substring(m.body from '/f/([A-Za-z0-9_-]+)') as tok
from public.sms_messages m join public.sms_batches b on b.id = m.batch_id
where b.audience = 'feedback' and m.lead_id = pg_temp.s('l1');
grant select on msg to anon, authenticated;
select ok((select body like 'টেস্ট ওয়ান-এ আসার জন্য ধন্যবাদ। আপনার অভিজ্ঞতা জানান: https://example.test/i/test-one/f/%' from msg),
    'the Bangla SMS carries the link');
select is((select count(*)::int from public.lead_activity where lead_id = pg_temp.s('l1') and action = 'feedback_sent'), 1,
    'a timeline line for the request');

-- 15–17. the public page
set local role anon;
select set_config('request.jwt.claims', '{"role": "anon"}', true);
create temp table info as select public.public_feedback_info((select tok from msg)) as v;
select is((select v ->> 'state' from info), 'open', 'the link opens');
select is((select v ->> 'question_bn' from info), 'টেস্ট ওয়ান-এ আপনার ভিজিট কেমন ছিল?', 'the question names the institution');
select ok((select not (v ? 'lead_id') and not (v::text like '%Rahim%') from info), 'no lead id or name on the page');

-- 18–20. answering
select is(public.public_feedback_submit((select tok from msg), 6, null, false) ->> 'error', 'invalid', 'ratings are 1 to 5');
select is(public.public_feedback_submit((select tok from msg), 2, 'Office was closed at noon.', true), '{"ok": true}'::jsonb, 'answered');
select is(public.public_feedback_submit((select tok from msg), 5, null, false) ->> 'error', 'done', 'single use');
select is(public.public_feedback_info('no-such-token-0000000') ->> 'state', 'invalid', 'an unknown token');

-- 21–23. timeline, notice, screen
reset role;
select is((select details ->> 'rating' from public.lead_activity where lead_id = pg_temp.s('l1') and action = 'feedback_received'), '2',
    'the answer is on the timeline');
select is((select array_agg(user_id order by user_id)::text from public.notifications where kind = 'applicant_feedback'),
    '{a0000000-0000-4000-8000-00000000000a,b0000000-0000-4000-8000-00000000000b}', 'a 2/5 tells the Team Lead and the admin');
set local role authenticated;
select pg_temp.as_user('a');
select is(public.applicant_feedback_settings() -> 'summary',
    '{"sent": 1, "answered": 1, "average": 2.0, "counts": [0, 1, 0, 0, 0]}'::jsonb, 'the last 30 days on the screen');

-- 24. an opted-out number is never asked
reset role;
insert into public.contact_consent (contact_point_id, channel, institution_id, status)
values (private.contact_point('11111111-1111-4111-8111-111111111111', 'phone', '01300006272', true), 'sms',
    '11111111-1111-4111-8111-111111111111', 'opted_out');
insert into public.lead_visits (institution_id, lead_id, status, visited_at, created_by)
values ('11111111-1111-4111-8111-111111111111', pg_temp.s('l2'), 'visited', now(), 'c0000000-0000-4000-8000-00000000000c');
update public.applicant_feedback_requests set deliver_after = now() - interval '1 minute' where lead_id = pg_temp.s('l2');
select private.feedback_tick();
select is((select status || ':' || skip_reason from public.applicant_feedback_requests where lead_id = pg_temp.s('l2')), 'skipped:opted_out',
    'an opted-out number is skipped');

select * from finish();
rollback;
