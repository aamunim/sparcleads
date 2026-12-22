-- Scheduled reports (D330): the report as Excel and PDF with the email.
begin;
create extension if not exists pgtap with schema extensions;
select plan(17);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('b0000000-0000-4000-8000-00000000000b', 'bina@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'dipu@test.invalid');
insert into public.profiles (id, full_name) values
    ('a0000000-0000-4000-8000-00000000000a', 'Asha'), ('b0000000-0000-4000-8000-00000000000b', 'Bina'),
    ('c0000000-0000-4000-8000-00000000000c', 'Kamal'), ('d0000000-0000-4000-8000-00000000000d', 'Dipu')
on conflict (id) do update set full_name = excluded.full_name;
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
-- Bina leads a team of Kamal; Dipu is on no team
insert into public.memberships (institution_id, user_id, role_key, team_lead_id) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner', null),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'team_leader', null),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor', 'b0000000-0000-4000-8000-00000000000b'),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor', null);
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000b', 'b0000000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000d', 'd0000000-0000-4000-8000-00000000000d', '11111111-1111-4111-8111-111111111111');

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
create function pg_temp.person(p jsonb, u text) returns jsonb language sql as $$
    select e from jsonb_array_elements(p -> 'people') e where e ->> 'user_id' = u $$;
grant execute on function pg_temp.person(jsonb, text) to authenticated;
set local role authenticated;


reset role;
insert into public.courses (id, institution_id, name) values
    ('c1000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'B.Ed');
set local role authenticated;

-- Kamal adds two leads; Dipu adds one
select pg_temp.as_user('c');
select public.create_lead('{"name": "Rahim", "phone": "01300000096"}', array['c1000000-0000-4000-8000-000000000001'::uuid]);
select public.create_lead('{"name": "Karim", "phone": "01300000097"}', array['c1000000-0000-4000-8000-000000000001'::uuid]);
select pg_temp.as_user('d');
select public.create_lead('{"name": "Salma", "phone": "01300000098"}', array['c1000000-0000-4000-8000-000000000001'::uuid]);

-- Asha's report: this month's leads by course
select pg_temp.as_user('a');
insert into k values ('r', public.builder_save(null, 'Leads by course', '{"source": "leads", "measure": "count", "group_by": ["course"], "period": "today"}', true));
create function pg_temp.sched(p jsonb) returns uuid language sql as $$
    select public.report_schedule_save(null, jsonb_build_object('report_id', pg_temp.s('r'),
        'hour', extract(hour from now() at time zone 'Asia/Dhaka')::int,
        'recipients', jsonb_build_array('a0000000-0000-4000-8000-00000000000a', 'b0000000-0000-4000-8000-00000000000b',
            'd0000000-0000-4000-8000-00000000000d')) || p) $$;
grant execute on function pg_temp.sched(jsonb) to authenticated;

insert into k values ('p', public.email_provider_save(null, '{"kind": "resend", "from_name": "Test One", "from_address": "office@example.org",
    "api_key": "test-key-1234", "is_active": true}'));
select public.set_setting('email', '{"enabled": true, "per_minute": 60, "daily_cap": 500, "free_text": true}', 0);
create function pg_temp.files(p text) returns jsonb language sql as $$
    select e -> 'files' from jsonb_array_elements(public.report_schedules_list(pg_temp.s('r'))) e where e ->> 'id' = pg_temp.s(p)::text $$;
grant execute on function pg_temp.files(text) to authenticated;

select throws_ok($$ select pg_temp.sched('{"frequency": "daily", "by_email": true, "files": ["docx"]}') $$, '22023', 'A report goes as Excel or PDF.', 'only two kinds');
insert into k values ('d', pg_temp.sched('{"frequency": "daily", "by_email": true, "files": ["pdf", "xlsx", "pdf"]}'));
select is(pg_temp.files('d'), '["xlsx", "pdf"]'::jsonb, 'both are kept, once each');
insert into k values ('n', pg_temp.sched('{"frequency": "daily", "files": ["pdf"]}'));
select is(pg_temp.files('n'), '[]'::jsonb, 'no files without the email');
-- an app from before the files
select public.report_schedule_save(pg_temp.s('d'), jsonb_build_object('report_id', pg_temp.s('r'), 'frequency', 'daily', 'by_email', true,
    'hour', extract(hour from now() at time zone 'Asia/Dhaka')::int, 'recipients', jsonb_build_array('a0000000-0000-4000-8000-00000000000a')));
select is(pg_temp.files('d'), '["xlsx", "pdf"]'::jsonb, 'an older app does not take them away');

reset role;
update auth.users set email_confirmed_at = now() where id = 'a0000000-0000-4000-8000-00000000000a';
select private.report_schedule_tick();
create temp table m as select * from public.email_messages;
select is((select count(*)::int from m), 1, 'one email');
select is((select jsonb_agg(f - 'table') from m, jsonb_array_elements(attachments) f), jsonb_build_array(
    jsonb_build_object('make', 'xlsx', 'name', 'Leads by course ' || pg_temp.today() || '.xlsx',
        'mime', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'),
    jsonb_build_object('make', 'pdf', 'name', 'Leads by course ' || pg_temp.today() || '.pdf', 'mime', 'application/pdf')), 'with both files');
select is((select (attachments -> 0 -> 'table') - 'sub' from m),
    '{"title": "Leads by course", "head": ["কোর্স", "সংখ্যা", "রেকর্ড"], "rows": [["B.Ed", 3, 3]], "total": ["মোট", 3, 3]}'::jsonb, 'the table, in the person''s language');
select ok((select attachments -> 0 -> 'table' ->> 'sub' like 'লিড · __/__/____ – __/__/____' from m), 'what and when');

-- the worker gets the table, and it is dropped once the email is over
select private.email_dispatch((select id from m));
create temp table j as select public.email_worker_claim(5) as v;
select is((select v -> 0 -> 'files' -> 1 ->> 'make' from j), 'pdf', 'the worker takes it with its files');
select public.email_worker_done((select id from m), 503, 'busy');
select ok((select jsonb_path_exists(attachments, '$[*].table') from public.email_messages), 'kept while it is tried again');
update public.email_messages set status = 'sending', via_worker = true;
select public.email_worker_done((select id from m), 200, 'ok');
select is((select jsonb_agg(f ->> 'make') from public.email_messages, jsonb_array_elements(attachments) f where not f ? 'table'), '["xlsx", "pdf"]'::jsonb,
    'dropped after it was sent');

-- the words
select is(private.report_table('11111111-1111-4111-8111-111111111111', 'R', '{"source": "calls", "measure": "rate", "group_by": ["weekday", "detail"], "prev_year": true,
    "from": "2026-12-01", "to": "2026-12-22", "truncated": true, "total": {"n": 9, "v": 50.0, "pn": 4, "pv": null},
    "rows": [{"k1": "5", "k2": "answered", "n": 9, "v": 50.0, "pn": 4, "pv": null}]}', true), '{"title": "R",
    "sub": "কল · 01/12/2026 – 22/12/2026 · প্রথম 500টি সারি দেখানো হচ্ছে।",
    "head": ["সপ্তাহের দিন", "কলের ফল", "কানেক্টেড %", "রেকর্ড", "কানেক্টেড % · এক বছর আগে", "রেকর্ড · এক বছর আগে"],
    "rows": [["শুক্রবার", "answered", 50.0, 9, null, 4]], "total": ["মোট", "", 50.0, 9, null, 4]}'::jsonb, 'Bangla, two groups and the year before');
select is(private.report_table('11111111-1111-4111-8111-111111111111', 'R', '{"source": "payments", "measure": "sum", "group_by": [], "from": "2026-12-01",
    "to": "2026-12-01", "total": {"n": 2, "v": 500}, "rows": []}', false) - 'sub', '{"title": "R", "head": ["Total taka", "Records"], "rows": [], "total": [500, 2]}'::jsonb,
    'only a total');
insert into public.custom_field_defs (institution_id, entity, key, type, label_en, label_bn, config) values
    ('11111111-1111-4111-8111-111111111111', 'lead', 'shift', 'dropdown', 'Shift', 'শিফট', '{"options": [{"key": "day", "en": "Day", "bn": "দিন"}]}');
select is(private.report_word('11111111-1111-4111-8111-111111111111', 'leads', 'field:lead.shift', true), 'শিফট', 'an own field by its name');
select is((select count(*)::int from (values ('leads', 'rate'), ('leads', 'median_days'), ('admissions', 'avg_days'), ('followups', 'avg_days'), ('calls', 'avg'),
    ('payments', 'avg'), ('payments', 'detail'), ('followups', 'detail'), ('followups', 'rate')) x (s, k)
    where private.report_word(null, x.s, x.k, false) is null), 0, 'every measure has a name');
select is(private.report_word(null, 'followups', 'avg_days', false), 'Average days late', 'and the right one');
select is(private.report_files('11111111-1111-4111-8111-111111111111', E'a/b\\"c:', '{"source": "leads", "measure": "count", "group_by": [], "from": "2026-12-01",
    "to": "2026-12-01", "total": {"n": 2, "v": 2}, "rows": []}', false, '{pdf}') -> 0 ->> 'name', 'a b c 2026-12-01.pdf', 'a safe file name');
select * from finish();
rollback;
