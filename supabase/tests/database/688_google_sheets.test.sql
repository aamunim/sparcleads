-- Google Sheets: rows that become leads, and leads written to a sheet (§2.13, D326). No call leaves the database.
begin;
create extension if not exists pgtap with schema extensions;
select plan(33);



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

insert into public.institutions (id, slug, name, status) values ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values ('22222222-2222-4222-8222-222222222222', 'd0000000-0000-4000-8000-00000000000d', 'owner');
update public.session_context set institution_id = '22222222-2222-4222-8222-222222222222' where user_id = 'd0000000-0000-4000-8000-00000000000d';

create temp table t (name text primary key, v uuid);
grant all on t to authenticated, service_role;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from t where name = p $$;
grant execute on function pg_temp.v(text) to authenticated, service_role;
insert into public.courses (id, institution_id, name) values ('c0a00000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Science');

select is((select string_agg(private.sheet_guess(x), ',' order by n) from unnest(array['Timestamp', 'আপনার নাম', 'Mobile number', 'মোবাইল নম্বর', 'Email address',
    'Guardian phone', 'Father''s name', 'WhatsApp number', 'কোন ক্লাস?', 'ঠিকানা', 'How did you hear?']) with ordinality u(x, n)),
    'skip,name,phone,phone,email,guardian_phone,guardian_name,alt_phone,course,area,note', 'The columns are guessed from their headers');

set local role authenticated;
select pg_temp.as_user('c');
select throws_ok($$select public.sheets_get()$$, '42501', null, 'A counsellor does not see the setting');
select throws_ok($$select public.sheet_add('https://docs.google.com/spreadsheets/d/AAAAAAAAAAAAAAAAAAAAAAAA/edit', 'in')$$, '42501', null, 'nor add a sheet');
select throws_ok($$select public.sheets_claim('x')$$, '42501', null, 'and nobody signed in can take the work');
select pg_temp.as_user('a');
select throws_ok($$select public.sheet_add('https://example.com/x', 'in')$$, '22023', null, 'Only a Google Sheet');
insert into t values ('in', public.sheet_add('https://docs.google.com/spreadsheets/d/AAAAAAAAAAAAAAAAAAAAAAAA/edit#gid=0', 'in'));
select throws_ok($$select public.sheet_save(pg_temp.v('in'), '{"on": true}')$$, '22023', null, 'It has to be opened first');
select pg_temp.as_user('d');
select throws_ok($$select public.sheet_add('AAAAAAAAAAAAAAAAAAAAAAAA', 'out')$$, '22023', null, 'Another institution cannot use the same sheet');
select is(public.sheets_get() -> 'links', '[]'::jsonb, 'or see it');

set local role service_role;
select is(public.sheets_claim('robot@example.iam'), jsonb_build_array(jsonb_build_object('id', pg_temp.v('in'), 'direction', 'in',
    'sheet_id', 'AAAAAAAAAAAAAAAAAAAAAAAA', 'tab', null, 'do', 'open')), 'The worker opens it');
select is(public.sheets_claim('robot@example.iam'), '[]'::jsonb, 'once');
select public.sheet_opened(pg_temp.v('in'), 'Form answers', '{Form Responses 1,Other}', 'Form Responses 1', '["Timestamp", "Name", "Mobile", "Class", "SSC GPA"]');

set local role authenticated;
select pg_temp.as_user('a');
select is((select x -> 'fields' from jsonb_array_elements(public.sheets_get() -> 'links') x), '["skip", "name", "phone", "course", "note"]'::jsonb, 'Its columns are shown');
select is(public.sheets_get() ->> 'email', 'robot@example.iam', 'with the address to share it with');
select throws_ok($$select public.sheet_save(pg_temp.v('in'), '{"on": true, "fields": ["skip", "name", "note", "course", "note"]}')$$, '22023', null, 'A number is needed');
select lives_ok($$select public.sheet_save(pg_temp.v('in'), '{"on": true}')$$, 'It is switched on');

-- first run: what is there already is only remembered
set local role service_role;
select is(public.sheet_rows_in(pg_temp.v('in'), '["Timestamp", "Name", "Mobile", "Class", "SSC GPA"]', '[["1", "Old", "01300001111", "", ""]]'),
    '{"new": 0, "again": 0, "waiting": 0, "more": false}'::jsonb, 'Old rows are left out');
select public.sheet_done(pg_temp.v('in'), 0);
-- a column was put in front of the others, and the sheet dropped the first zero
select is(public.sheet_rows_in(pg_temp.v('in'), '["Timestamp", "Remark", "Name", "Mobile", "Class", "SSC GPA"]',
    '[["1", "", "Old", "01300001111", "", ""], ["2", "ok", "Rima", "1300002222", "science", "4.8"], ["3", "", "Half", "", "", ""]]'),
    '{"new": 1, "again": 0, "waiting": 1, "more": false}'::jsonb, 'A new row becomes a lead; one without a number waits');
select is(public.sheet_rows_in(pg_temp.v('in'), '["Timestamp", "Remark", "Name", "Mobile", "Class", "SSC GPA"]', '[["2", "changed", "Rima", "1300002222", "science", "4.8"]]') ->> 'new',
    '0', 'once, also when a cell changes');
reset role;
select is((select l.name || '|' || l.phone || '|' || l.notes || '|' || s.key || '|' || (select string_agg(c.name, ',') from public.courses c where c.id = any (l.course_ids))
    from public.leads l join public.lead_sources s on s.id = l.source_id), E'Rima|01300002222|Remark: ok\nSSC GPA: 4.8|website|Science', 'with its answers and program');
update private.sheet_links set is_on = false;
set local role service_role;
select is(public.sheet_rows_in(pg_temp.v('in'), '["Timestamp"]', '[]'), '{"stop": true}'::jsonb, 'A sheet that is off takes nothing');

-- writing leads to a sheet
set local role authenticated;
select pg_temp.as_user('a');
insert into t values ('out', public.sheet_add('BBBBBBBBBBBBBBBBBBBBBBBB', 'out'));
select ok(not (select (x -> 'columns') ?| array['phone', 'email', 'whatsapp'] from jsonb_array_elements(public.sheets_get() -> 'links') x where x ->> 'direction' = 'out'),
    'Numbers are not among the first choices');
set local role service_role;
select public.sheet_opened(pg_temp.v('out'), 'Weekly', '{}', null, null);
set local role authenticated;
select pg_temp.as_user('a');
select throws_ok($$select public.sheet_save(pg_temp.v('out'), '{"on": true, "columns": ["password"]}')$$, '22023', null, 'Only known columns');
select public.sheet_save(pg_temp.v('out'), '{"on": true, "every": "hour", "columns": ["phone", "name", "courses"]}');
set local role service_role;
select is(public.sheet_columns_of(pg_temp.v('out')), '{name,phone,courses}'::text[], 'The columns have their order');
select is(public.sheet_rows_out(pg_temp.v('out'), 0), '[["Rima", "01300002222", "Science"]]'::jsonb, 'The leads go out');
select is(public.sheet_rows_out(pg_temp.v('out'), 1000), '[]'::jsonb, 'until there are no more');
select public.sheet_done(pg_temp.v('out'), 1);
reset role;
select is((select row_count || device from public.export_logs), '1Google Sheets', 'Each time is in the export log');
select ok((select next_at between now() + interval '59 minutes' and now() + interval '61 minutes' from private.sheet_links where id = pg_temp.v('out')), 'and the next is in an hour');
select is((select count(*)::int from public.session_context where user_id = 'a0000000-0000-4000-8000-00000000000a'), 1, 'No session is left behind');

-- trouble
set local role service_role;
select public.sheet_done(pg_temp.v('out'), 0, 0, false, 'Share the sheet');
reset role;
select is((select error from private.sheet_links where id = pg_temp.v('out')), 'Share the sheet', 'Staff see what is wrong');
select is((select count(*)::int from public.notifications), 0, 'One bad moment tells nobody');
update private.sheet_links set tries = 5 where id = pg_temp.v('out');
set local role service_role;
select public.sheet_done(pg_temp.v('out'), 0, 0, false, 'Share the sheet');
reset role;
select is((select count(*)::int from public.notifications where kind = 'webhook_failing'), 1, 'five in a row tell the admins');
set local role authenticated;
select pg_temp.as_user('d');
select throws_ok($$select public.sheet_do(pg_temp.v('in'), 'remove')$$, 'P0002', null, 'Another institution removes nothing');
select pg_temp.as_user('a');
select public.sheet_do(pg_temp.v('in'), 'remove');
reset role;
select is((select count(*)::int from private.sheet_rows), 0, 'Removing forgets the rows');
select is((select count(*)::int from public.leads), 1, 'and keeps the lead');
select * from finish();
rollback;
