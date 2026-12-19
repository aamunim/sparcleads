-- Applicant feedback report (D243, §2.59 9): totals, the period before, by host, skipped reasons,
-- answers, and who sees what.
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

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
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111'),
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

select set_config('request.jwt.claims', '', true);
insert into public.leads (id, institution_id, name, phone, stage_id, assigned_to, created_by)
select ('1e000000-0000-4000-8000-00000000000' || v.n)::uuid, '11111111-1111-4111-8111-111111111111', 'Lead ' || v.n,
    '0130000629' || v.n, s.id, 'c0000000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c'
from generate_series(1, 7) v(n)
join public.pipeline_stages s on s.institution_id = '11111111-1111-4111-8111-111111111111' and s.key = 'new';
insert into public.applicant_feedback_requests (institution_id, lead_id, kind, source_id, host_user_id, status, skip_reason,
    deliver_after, sent_at, expires_at, rating, comment, contact_ok, submitted_at, created_at)
select '11111111-1111-4111-8111-111111111111', ('1e000000-0000-4000-8000-00000000000' || v.n)::uuid, 'visit', gen_random_uuid(),
    v.host::uuid, v.status, v.skip, now() - v.ago, case when v.status <> 'skipped' then now() - v.ago end,
    now() - v.ago + interval '14 days', v.rating, v.comment, v.ok, case when v.status = 'answered' then now() - v.ago end,
    now() - v.ago - interval '1 hour'
from (values
    (1, 'c0000000-0000-4000-8000-00000000000c', 'answered', null, 2, 'Office was closed at noon.', true, interval '1 hour'),
    (2, 'c0000000-0000-4000-8000-00000000000c', 'answered', null, 5, null, null, interval '2 hours'),
    (3, 'b0000000-0000-4000-8000-00000000000b', 'answered', null, 4, null, null, interval '3 hours'),
    (4, null, 'answered', null, 3, null, null, interval '4 hours'),
    (5, 'c0000000-0000-4000-8000-00000000000c', 'sent', null, null, null, null, interval '20 days'),
    (6, 'c0000000-0000-4000-8000-00000000000c', 'skipped', 'opted_out', null, null, null, interval '5 hours'),
    (7, 'c0000000-0000-4000-8000-00000000000c', 'answered', null, 1, null, null, interval '40 days')
) v(n, host, status, skip, rating, comment, ok, ago);
set local role authenticated;

-- 1–9. the admin sees everyone, the last 30 days
select pg_temp.as_user('a');
create temp table rep as
select public.feedback_report((now() at time zone 'Asia/Dhaka')::date - 29, (now() at time zone 'Asia/Dhaka')::date) as v;
select is((select (v ->> 'sent')::int from rep), 5, 'sent in the period');
select is((select (v ->> 'answered')::int from rep), 4, 'answered in the period');
select is((select (v ->> 'average')::numeric from rep), 3.5, 'the average');
select is((select (v ->> 'before')::numeric from rep), 1.0, 'the average of the 30 days before');
select is((select v -> 'counts' from rep), '[0, 1, 1, 1, 1]'::jsonb, 'the 1–5 counts');
select is((select jsonb_build_array(v -> 'low', v -> 'contact_ok', v -> 'comments_n', v -> 'expired') from rep), '[1, 1, 1, 1]'::jsonb,
    'low ratings, call-me, comments and expired links');
select is((select v -> 'skipped' from rep), '[{"n": 1, "reason": "opted_out"}]'::jsonb, 'why requests were skipped');
select is((select v #>> '{answers,0,lead}' from rep), 'Lead 1', 'low answers come first');
select is((select jsonb_array_length(v -> 'hosts') from rep), 3, 'one line per host, and one for no host');

-- 10–12. a counsellor sees their own visits, a team lead the team
select pg_temp.as_user('c');
select is((public.feedback_report(current_date - 29, current_date + 1) ->> 'answered')::int, 2, 'a counsellor: own visits');
select is(jsonb_array_length(public.feedback_report(current_date - 29, current_date + 1) -> 'hosts'), 1, 'only their own line');
select pg_temp.as_user('b');
select is((public.feedback_report(current_date - 29, current_date + 1) ->> 'answered')::int, 3, 'a team lead: the team and own');

-- 13–16. limits
select pg_temp.as_user('c');
select throws_ok($$ select public.feedback_report(current_date - 29, current_date, 'a0000000-0000-4000-8000-00000000000a') $$,
    '42501', 'You can see only your own report.', 'not someone else''s');
select throws_ok($$ select public.feedback_report(current_date, current_date - 1) $$, '22023', 'Choose dates up to a year apart.',
    'a broken period');
select pg_temp.as_user('a');
select is((public.feedback_report(current_date - 29, current_date + 1, 'c0000000-0000-4000-8000-00000000000c') ->> 'answered')::int, 2,
    'an admin can look at one person');
reset role;
select ok(not has_function_privilege('anon', 'public.feedback_report(date, date, uuid)', 'execute'), 'not for anon');

select * from finish();
rollback;
