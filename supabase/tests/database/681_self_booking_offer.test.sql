-- The applicant books a time for the admission test and answers the offer (§6.4.4 4-5, D317).
begin;
create extension if not exists pgtap with schema extensions;
select plan(52);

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

insert into public.institution_modules (institution_id, module_key, enabled) values
    ('11111111-1111-4111-8111-111111111111', 'self_service', true);
create temp table t (name text primary key, v text);
grant all on t to authenticated, anon;
set local role authenticated;
select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Afsana Akter", "phone": "01300000401"}'));
insert into k values ('l2', public.create_lead('{"name": "Babul Mia", "phone": "01300000402"}'));
insert into k values ('l3', public.create_lead('{"name": "Chaity Roy", "phone": "01300000403"}'));
insert into t select 'tok' || n, public.self_link_issue(pg_temp.s('l' || n)) ->> 'token' from generate_series(1, 3) n;
reset role;
insert into public.courses (id, institution_id, name) values
    ('c0a00000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Science'),
    ('c0a00000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'Arts');
update public.leads set assigned_to = 'c0000000-0000-4000-8000-00000000000c',
    course_ids = array[case when name = 'Chaity Roy' then 'c0a00000-0000-4000-8000-000000000002' else 'c0a00000-0000-4000-8000-000000000001' end::uuid]
where id in (select id from k);
insert into public.self_service_sessions (institution_id, link_id, session_hash, expires_at)
select x.institution_id, x.id, private.sha256_hex('session-secret-' || k.name), now() + interval '1 day'
from public.self_service_links x join k on k.id = x.lead_id;
create function pg_temp.info(n integer) returns jsonb language sql as $$
    select public.self_info((select v from t where name = 'tok' || n), 'session-secret-l' || n) $$;
create function pg_temp.slot(n integer, i integer) returns text language sql as $$ select pg_temp.info(n) #>> array['tests', '0', 'slots', i::text, 'key'] $$;
create function pg_temp.book(n integer, p text) returns text language sql as $$
    select coalesce(r ->> 'error', 'ok') from (select public.self_book_slot((select v from t where name = 'tok' || n), 'session-secret-l' || n, p) r) x $$;
create function pg_temp.cancel(n integer) returns text language sql as $$
    select coalesce(r ->> 'error', 'ok') from (select public.self_cancel_slot((select v from t where name = 'tok' || n), 'session-secret-l' || n,
        pg_temp.info(n) #>> '{tests,0,key}') r) x $$;
create function pg_temp.answer(n integer, yes boolean, p text) returns text language sql as $$
    select coalesce(r ->> 'error', 'ok') from (select public.self_offer_answer((select v from t where name = 'tok' || n), 'session-secret-l' || n, yes, p) r) x $$;
grant execute on all functions in schema pg_temp to anon, authenticated;

-- The office makes the times
set local role authenticated;
select pg_temp.as_user('a');
insert into k values ('test', public.test_save(null, '{"name": "Science test", "course_id": "c0a00000-0000-4000-8000-000000000001", "centre": "Main campus", "card_prefix": "S"}'));
select throws_ok($$ select public.test_slots_save(pg_temp.s('test'), '{"open": true, "slots": []}') $$, '22023', 'Add a time first.', 'booking cannot open without a time');
select throws_ok($$ select public.test_slots_save(pg_temp.s('test'), '{"open": true, "slots": [{"capacity": 3}]}') $$, '22023', null, 'a time needs its date');
select lives_ok($$ select public.test_slots_save(pg_temp.s('test'), jsonb_build_object('open', true, 'change_hours', 24, 'slots', jsonb_build_array(
    jsonb_build_object('starts_at', now() + interval '3 days', 'capacity', 1),
    jsonb_build_object('starts_at', now() + interval '4 days', 'capacity', 5, 'place', 'Room 2'),
    jsonb_build_object('starts_at', now() + interval '5 hours', 'capacity', 5)))) $$, 'times are saved');
select is(jsonb_array_length(public.test_get(pg_temp.s('test')) -> 'slots'), 3, 'the test lists its times');
select pg_temp.as_user('c');
select throws_ok($$ select public.test_slots_save(pg_temp.s('test'), '{"open": false, "slots": []}') $$, '42501', null, 'a counsellor cannot change the times');

-- The applicant books
set local role anon;
select set_config('request.jwt.claims', '', true);
select is(pg_temp.info(1) ->> 'tests_to_book', '1', 'the page says there is a test to book');
select is(jsonb_array_length(pg_temp.info(1) #> '{tests,0,slots}'), 3, 'the three times are offered');
select is(pg_temp.info(1) #>> '{tests,0,slots,1,left}', '1', 'with the seats left');
select is(pg_temp.info(1) #>> '{tests,0,slots,1,place}', 'Main campus', 'and the test centre when the time has no place');
select is(pg_temp.info(3) -> 'tests', '[]'::jsonb, 'a test of another course is not offered');
select ok(coalesce(public.self_info((select v from t where name = 'tok1'), null) -> 'tests', 'null') = 'null', 'nothing before the code');
insert into t values ('first', pg_temp.slot(1, 1)), ('second', pg_temp.slot(1, 2)), ('soon', pg_temp.slot(1, 0)), ('first2', pg_temp.slot(2, 1));
select is(public.self_book_slot((select v from t where name = 'tok1'), 'wrong', (select v from t where name = 'first')) ->> 'error', 'code', 'booking needs the code');
select is(pg_temp.book(2, (select v from t where name = 'first')), 'closed', 'a key of another link does not work');
select is(pg_temp.book(1, (select v from t where name = 'first')), 'ok', 'the applicant books');
select is(pg_temp.info(1) #>> '{tests,0,booked,card}', 'S0001', 'and gets an admit card number');
select is(pg_temp.info(1) #>> '{tests,0,booked,can_change}', 'true', 'the time can still change');
select is(pg_temp.book(2, (select v from t where name = 'first2')), 'full', 'the last seat goes to one person');
select is(pg_temp.book(1, (select v from t where name = 'second')), 'ok', 'the applicant moves to another time');
select is(pg_temp.info(1) #>> '{tests,0,booked,place}', 'Room 2', 'and sees the new place');
select is(pg_temp.book(2, (select v from t where name = 'first2')), 'ok', 'the seat that was given back can be booked');
select is(pg_temp.cancel(2), 'ok', 'a booking can be cancelled');
select is(pg_temp.info(2) #> '{tests,0,booked}', null, 'then it is gone');
select is(pg_temp.book(2, pg_temp.slot(2, 0)), 'ok', 'a time that starts soon can be booked');
select is(pg_temp.cancel(2), 'late', 'but not cancelled within the change hours');
select is(pg_temp.book(2, pg_temp.slot(2, 1)), 'late', 'nor changed');

reset role;
select is((select count(*)::int from public.lead_activity where lead_id = pg_temp.s('l1') and action in ('self_slot_booked', 'self_slot_changed')), 2, 'the timeline has both');
set local role authenticated;
select pg_temp.as_user('a');
select throws_ok($$ select public.test_slots_save(pg_temp.s('test'), jsonb_build_object('open', true, 'slots',
    jsonb_build_array(jsonb_build_object('starts_at', now() + interval '9 days', 'capacity', 1)))) $$, '55000', null, 'a booked time cannot be removed');
select is((select x ->> 'self_booked' from jsonb_array_elements(public.lead_selection(pg_temp.s('l1')) -> 'tests') x), 'true', 'the lead card shows who booked');

-- The offer
select public.test_marks_save(pg_temp.s('test'), jsonb_build_array(jsonb_build_object('lead_id', pg_temp.s('l1'), 'marks', 90),
    jsonb_build_object('lead_id', pg_temp.s('l2'), 'marks', 80)));
select public.merit_publish(pg_temp.s('test'), '{"seats": 2, "offer_days": 7}');
set local role anon;
select set_config('request.jwt.claims', '', true);
select is(pg_temp.info(1) #>> '{offer,can_answer}', 'true', 'the offer can be answered');
select is(public.self_info((select v from t where name = 'tok1'), null) #>> '{offer,can_answer}', 'false', 'not before the code');
-- the letter and the conditions (D365)
select ok(pg_temp.info(1) #> '{offer,letter}' is null and pg_temp.info(1) #> '{offer,terms}' is null, 'no letter and no conditions until the institution sets them');
select is(public.self_document((select v from t where name = 'tok1'), 'session-secret-l1', 'offer'), null, 'and the letter cannot be opened');
set local role authenticated;
select pg_temp.as_user('a');
select lives_ok($$ select public.set_setting('self_service', '{"expiry_days": 30, "offer_letter": true, "offer_terms_bn": "ফি ফেরত নেই", "offer_terms_en": " "}', 0) $$, 'an admin turns the letter on and writes the conditions');
set local role anon;
select set_config('request.jwt.claims', '', true);
select is(pg_temp.info(1) #>> '{offer,letter}', 'true', 'a selected applicant can open the letter');
select is(pg_temp.info(1) #> '{offer,terms}', '{"bn": "ফি ফেরত নেই"}', 'and sees the conditions that were written');
select ok(x #> '{offer,letter}' is null and x #> '{offer,terms}' is null, 'neither before the code')
from public.self_info((select v from t where name = 'tok1'), null) x;
select is(public.self_document((select v from t where name = 'tok1'), null, 'offer'), null, 'nor the letter itself');
insert into t select 'letter', public.self_document((select v from t where name = 'tok1'), 'session-secret-l1', 'offer') ->> 'number';
select ok((select v from t where name = 'letter') <> '', 'opening it makes a numbered letter');
select is(public.self_document((select v from t where name = 'tok1'), 'session-secret-l1', 'offer') ->> 'number', (select v from t where name = 'letter'), 'the same one the next time');
select is(pg_temp.answer(1, true, 'x'), 'name', 'accepting needs the full name');
select is(pg_temp.answer(2, false, ' '), 'reason', 'declining needs a reason');
select is(pg_temp.answer(1, true, 'Afsana Akter'), 'ok', 'the applicant accepts');
select is(pg_temp.answer(1, false, 'changed my mind'), 'answered', 'one answer only');
select is(pg_temp.info(1) #>> '{offer,answer}', 'accepted', 'the page shows the answer');
select is(pg_temp.answer(2, false, 'Going to another college'), 'ok', 'the other applicant declines');
reset role;
select is((select s.kind || '/' || r.name from public.leads l join public.pipeline_stages s on s.id = l.stage_id join public.lost_reasons r on r.id = l.lost_reason_id
           where l.id = pg_temp.s('l2')), 'lost/Declined offer', 'declining moves the lead to Not Now');
select is((select typed_name from public.offer_answers where lead_id = pg_temp.s('l1')), 'Afsana Akter', 'the typed name is kept');
select is((select terms ->> 'bn' from public.offer_answers where lead_id = pg_temp.s('l1')), 'ফি ফেরত নেই', 'with the conditions as they were');
select ok(private.self_offer_letter(l, 'selected', 'accepted', now() - interval '1 day') and not private.self_offer_letter(l, 'selected', 'declined', null)
    and not private.self_offer_letter(l, 'selected', null, now() - interval '1 day') and not private.self_offer_letter(l, 'waitlist', null, null)
    and not private.self_offer_letter(l, null, null, null), 'the letter stays after accepting, and is not for a late, declined or waiting applicant')
from public.leads l where l.id = pg_temp.s('l1');
select is((select count(*)::int from public.notifications where user_id = 'c0000000-0000-4000-8000-00000000000c' and kind = 'self_service' and data ->> 'lead_id' = pg_temp.s('l1')::text
           and (title like '%offer%' or title like '%প্রস্তাব%')), 1, 'the counsellor hears about it');
select is((select count(*)::int from public.notifications where user_id = 'b0000000-0000-4000-8000-00000000000b' and kind = 'self_service'), 2, 'and the Team Lead');
update public.merit_lists set offer_until = now() - interval '1 hour';
delete from public.offer_answers;
set local role anon;
select is(pg_temp.answer(1, true, 'Afsana Akter'), 'late', 'after the deadline it is too late');

select * from finish();
rollback;
