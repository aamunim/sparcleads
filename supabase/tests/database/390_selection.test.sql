-- Selection before admission (§3.1 0.9.3): lotteries, admission tests and merit lists, portal applications.
begin;
create extension if not exists pgtap with schema extensions;
select plan(42);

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

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create temp table v (name text primary key, val jsonb);
grant all on v to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create function pg_temp.entry(p_lottery text, p_lead text) returns public.lottery_entries language sql as $$
    select * from public.lottery_entries where lottery_id = pg_temp.s(p_lottery) and lead_id = pg_temp.s(p_lead) $$;
grant execute on function pg_temp.entry(text, text) to authenticated;

reset role;
insert into public.courses (institution_id, name) values ('11111111-1111-4111-8111-111111111111', 'Class 6');
insert into k select 'course', id from public.courses where name = 'Class 6';
set local role authenticated;
select pg_temp.as_user('a');
insert into k select 'l' || n, public.create_lead(jsonb_build_object('name', 'Child ' || n, 'phone', '0130000007' || n), array[pg_temp.s('course')])
    from generate_series(1, 5) n;

-- ---------------------------------------------------------------- lottery: in-app draw
insert into k values ('lot', public.lottery_save(null, jsonb_build_object('course_id', pg_temp.s('course'), 'name', 'Class 6 lottery',
    'seats', 2, 'quotas', '[{"key": "ff", "label": "Freedom fighter", "seats": 1}]'::jsonb, 'confirm_by', now() + interval '3 days')));
select is(public.lottery_entries_add(pg_temp.s('lot'), jsonb_build_array(
    jsonb_build_object('lead_id', pg_temp.s('l1'), 'quota', 'ff'), jsonb_build_object('lead_id', pg_temp.s('l2')),
    jsonb_build_object('lead_id', pg_temp.s('l3')), jsonb_build_object('lead_id', pg_temp.s('l4')),
    jsonb_build_object('lead_id', pg_temp.s('l5')))), 5, 'five applicants');
select is((pg_temp.entry('lot', 'l5')).serial, '5', 'serials are numbered');
select throws_ok($$select public.lottery_publish(pg_temp.s('lot'))$$, '55000', 'Draw or import the result first.', 'publish needs a result');
select lives_ok($$insert into v values ('draw1', public.lottery_draw(pg_temp.s('lot')))$$, 'drawn');
select is(((select val from v where name = 'draw1') ->> 'won')::int, 2, 'two seats won');
select is(((select val from v where name = 'draw1') ->> 'waitlist')::int, 3, 'the rest wait');
select is((pg_temp.entry('lot', 'l1')).won_quota, 'ff', 'the only quota applicant gets the quota seat');
select is(length((select seed from public.lottery_draws where lottery_id = pg_temp.s('lot'))), 64, 'a 256-bit seed is kept');
select is(public.lottery_verify((select id from public.lottery_draws where lottery_id = pg_temp.s('lot'))),
    jsonb_build_object('entries_same', true, 'order_same', true, 'seed', (select seed from public.lottery_draws where lottery_id = pg_temp.s('lot')),
        'algorithm', 'sha256-serial-v1'), 're-running the seed gives the same order');
select throws_ok($$select public.lottery_draw(pg_temp.s('lot'))$$, '22023', 'Please write a reason (at least 5 letters).', 'a re-draw needs a reason');
select lives_ok($$select public.lottery_draw(pg_temp.s('lot'), 'The projector failed')$$, 're-drawn with a reason');
select is((select count(*)::int from public.lottery_draws where lottery_id = pg_temp.s('lot') and superseded_at is not null), 1,
    'the first draw is kept, marked as replaced');
select lives_ok($$insert into v values ('token', to_jsonb(public.lottery_publish(pg_temp.s('lot'))))$$, 'published');
select throws_ok($$select public.lottery_draw(pg_temp.s('lot'), 'Try once more')$$, '55000',
    'A draw can''t be repeated after the result is published.', 'no draw after publishing');
select is(jsonb_array_length(public.public_results((select val #>> '{}' from v where name = 'token')) -> 'rows'), 5,
    'the public page lists winners and the waitlist');
select ok(not (public.public_results((select val #>> '{}' from v where name = 'token'))::text ~ 'Child'), 'and no names');
select is(public.lead_selection(pg_temp.s('l1')) -> 'lotteries' -> 0 ->> 'result', 'won', 'the lead page shows the result');

-- a winner gives the seat up: the first person waiting is called
insert into k select 'wait1', lead_id from public.lottery_entries where lottery_id = pg_temp.s('lot') and wait_no = 1;
insert into k select 'winner', lead_id from public.lottery_entries where lottery_id = pg_temp.s('lot') and result = 'won' and won_quota is null;
select lives_ok($$select public.lottery_entry_set((pg_temp.entry('lot', (select name from k where id = pg_temp.s('winner') and name like 'l%'))).id, 'withdrawn')$$,
    'the winner withdrew');
select is((select result from public.lottery_entries where lottery_id = pg_temp.s('lot') and lead_id = pg_temp.s('wait1')), 'won',
    'waitlist number 1 is called');

-- a winner who does not confirm in time moves out; the next one is called
reset role;
update public.lottery_entries set confirm_by = now() - interval '1 minute' where lottery_id = (select id from k where name = 'lot') and lead_id = (select id from k where name = 'l1');
select private.selection_tick();
select is((select result from public.lottery_entries where lottery_id = (select id from k where name = 'lot') and lead_id = (select id from k where name = 'l1')),
    'expired', 'the deadline passed');
select is((select count(*)::int from public.lottery_entries where lottery_id = (select id from k where name = 'lot') and result = 'won'), 2,
    'two seats are won again');
set local role authenticated;

-- ---------------------------------------------------------------- lottery: imported government result
insert into k values ('gov', public.lottery_save(null, jsonb_build_object('course_id', pg_temp.s('course'), 'name', 'DSHE lottery',
    'seats', 1, 'source', 'government')));
select public.lottery_entries_add(pg_temp.s('gov'), jsonb_build_array(jsonb_build_object('lead_id', pg_temp.s('l1'), 'serial', 'A1'),
    jsonb_build_object('lead_id', pg_temp.s('l2'), 'serial', 'A2'), jsonb_build_object('lead_id', pg_temp.s('l3'), 'serial', 'A3')));
select is(public.lottery_import(pg_temp.s('gov'), '{"winners": ["A2", "X9"], "waitlist": ["A1"]}') - 'others_lost',
    '{"matched": 2, "not_found": ["X9"], "duplicate": []}'::jsonb, 'the preview counts');
select throws_ok($$select public.lottery_import(pg_temp.s('gov'), '{"winners": ["A2"], "waitlist": ["A2"]}', false)$$, '22023',
    'Some serials are listed twice. Fix the list first.', 'duplicates stop the import');
select lives_ok($$select public.lottery_import(pg_temp.s('gov'), '{"winners": ["A2"], "waitlist": ["A1"]}', false)$$, 'imported');
select is(array[(pg_temp.entry('gov', 'l2')).result, (pg_temp.entry('gov', 'l1')).result, (pg_temp.entry('gov', 'l3')).result],
    array['won', 'waitlist', 'lost'], 'winners, waitlist and the rest');

-- ---------------------------------------------------------------- admission test and merit list
insert into k values ('test', public.test_save(null, jsonb_build_object('course_id', pg_temp.s('course'), 'name', 'Class 6 test',
    'card_prefix', 'T', 'tie_rule', 'dob', 'total_marks', 100, 'rooms', '[{"name": "Room 1", "seats": 2}, {"name": "Room 2", "seats": 5}]'::jsonb)));
select is(public.test_candidates_add(pg_temp.s('test'), array[pg_temp.s('l1'), pg_temp.s('l2'), pg_temp.s('l3'), pg_temp.s('l4')]), 4,
    'four candidates');
select is((select array_agg(admit_card_no || ' ' || room order by admit_card_no) from public.test_marks where test_id = pg_temp.s('test')),
    array['T0001 Room 1', 'T0002 Room 1', 'T0003 Room 2', 'T0004 Room 2'], 'admit cards and rooms in order');
select throws_ok($$select public.test_marks_save(pg_temp.s('test'), jsonb_build_array(jsonb_build_object('lead_id', pg_temp.s('l1'), 'marks', 101)))$$,
    '22023', 'Marks must be between 0 and 100.00.', 'marks within the total');
select is(public.test_marks_save(pg_temp.s('test'), jsonb_build_array(
    jsonb_build_object('lead_id', pg_temp.s('l1'), 'marks', 80), jsonb_build_object('lead_id', pg_temp.s('l2'), 'marks', 90),
    jsonb_build_object('lead_id', pg_temp.s('l3'), 'marks', 80), jsonb_build_object('lead_id', pg_temp.s('l4'), 'absent', true))), 4, 'marks entered');
reset role;
insert into public.custom_field_defs (institution_id, entity, key, type, label_en, label_bn)
values ('11111111-1111-4111-8111-111111111111', 'lead', 'dob', 'date', 'Date of birth', 'জন্ম তারিখ');
update public.leads set custom = custom || '{"dob": "2014-05-01"}' where id = (select id from k where name = 'l1');
update public.leads set custom = custom || '{"dob": "2013-02-01"}' where id = (select id from k where name = 'l3');
set local role authenticated;
select is((select array_agg(x ->> 'lead') from jsonb_array_elements(public.test_get(pg_temp.s('test')) -> 'candidates') x),
    array['Child 2', 'Child 3', 'Child 1', 'Child 4'], 'equal marks: the older child first; the absent one last');
select is(public.merit_preview(pg_temp.s('test'), 50, 1, 1) - 'last_selected_marks',
    '{"selected": 1, "waitlist": 1, "below": 1, "absent": 1}'::jsonb, 'the preview');
select lives_ok($$insert into v values ('mtoken', to_jsonb(public.merit_publish(pg_temp.s('test'), '{"cut_off": 50, "seats": 1, "waitlist": 1, "offer_days": 7}')))$$,
    'the merit list is published');
select is((select array_agg(x ->> 'no' order by (x ->> 'rank')::int) from jsonb_array_elements(
    public.public_results((select val #>> '{}' from v where name = 'mtoken')) -> 'rows') x), array['T0002', 'T0003'],
    'the public page shows admit card numbers only');
select throws_ok($$select public.test_marks_save(pg_temp.s('test'), jsonb_build_array(jsonb_build_object('lead_id', pg_temp.s('l1'), 'marks', 95)))$$,
    '22023', 'Please write a reason (at least 5 letters).', 'changing marks after publishing needs a reason');
select lives_ok($$select public.test_marks_save(pg_temp.s('test'), jsonb_build_array(jsonb_build_object('lead_id', pg_temp.s('l1'), 'marks', 95)), 'Re-checked script')$$,
    'changed with a reason');
select is((select details ->> 'reason' from public.lead_activity where lead_id = pg_temp.s('l1') and action = 'test_marks_changed'), 'Re-checked script',
    'the change is on the lead''s timeline');
select throws_ok($$select public.merit_publish(pg_temp.s('test'), '{"cut_off": 50, "seats": 1}')$$, '22023',
    'Please write a reason (at least 5 letters).', 'publishing again needs a reason');

-- ---------------------------------------------------------------- portal applications
insert into k values ('app', public.external_app_save(pg_temp.s('l1'), null, '{"portal": "board", "application_no": "B-1", "roll": "১২৩৪৫৬", "choices": ["Our college", "City college"]}'));
select is((select roll from public.external_applications where id = pg_temp.s('app')), '123456', 'Bangla digits are read');
select throws_ok($$select public.external_app_save(pg_temp.s('l2'), null, '{"portal": "board", "application_no": "B-1"}')$$, '23505',
    'This application number is already on another lead.', 'one application number per portal');
select is(public.external_apps_import('board', '[{"roll": "123456", "result": "nominated"}, {"roll": "999999", "result": "nominated"}]') - 'bad_result',
    '{"matched": 1, "unmatched": ["999999"], "conflicting": []}'::jsonb, 'the import preview');
select public.external_apps_import('board', '[{"roll": "123456", "result": "nominated", "round": 1}]', false);
select is(public.lead_selection(pg_temp.s('l1')) -> 'applications' -> 0 ->> 'result', 'nominated', 'the result is on the lead');

-- a counsellor can't run tests or import portal results
select pg_temp.as_user('c');
select throws_ok($$select public.test_save(null, jsonb_build_object('course_id', pg_temp.s('course'), 'name', 'X'))$$, '42501',
    'You can''t manage tests.', 'tests need tests.manage');

select * from finish();
rollback;
