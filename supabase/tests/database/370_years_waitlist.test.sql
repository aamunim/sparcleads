-- Admission years (§3.2 0.10.2–0.10.4) and seats with a waitlist (§3.1 0.9.2 item 1).
begin;
create extension if not exists pgtap with schema extensions;
select plan(32);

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
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create function pg_temp.lead(p text) returns public.leads language sql as $$ select * from public.leads where id = pg_temp.s(p) $$;
grant execute on function pg_temp.lead(text) to authenticated;
create function pg_temp.wl(p text) returns public.waitlist_entries language sql as $$
    select * from public.waitlist_entries where lead_id = pg_temp.s(p) order by added_at desc limit 1 $$;
grant execute on function pg_temp.wl(text) to authenticated;

reset role;
insert into k select 'year', id from public.academic_years where institution_id = '11111111-1111-4111-8111-111111111111' and is_current;
update public.academic_years set name = '2026' where id = (select id from k where name = 'year');
insert into public.courses (institution_id, name) values ('11111111-1111-4111-8111-111111111111', 'Class 6');
insert into k select 'course', id from public.courses where name = 'Class 6';
insert into public.batches (institution_id, course_id, name, seat_capacity) values
    ('11111111-1111-4111-8111-111111111111', (select id from k where name = 'course'), 'Morning 2026', 1);
insert into k select 'batch', id from public.batches where name = 'Morning 2026';
select is((select academic_year_id from public.batches where id = (select id from k where name = 'batch')),
    (select id from k where name = 'year'), 'a new batch joins the current year');
set local role authenticated;

-- seats: one seat, then the waitlist
select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000051"}', array[pg_temp.s('course')]));
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01300000052"}', array[pg_temp.s('course')]));
insert into k values ('l3', public.create_lead('{"name": "Nila", "phone": "01300000053"}', array[pg_temp.s('course')]));
insert into k values ('l4', public.create_lead('{"name": "Tuli", "phone": "01300000054", "rating": "hot"}', array[pg_temp.s('course')]));
insert into k values ('l5', public.create_lead('{"name": "Babu", "phone": "01300000055", "rating": "cold"}', array[pg_temp.s('course')]));
select pg_temp.as_user('a');
select lives_ok($$select public.mark_admitted(pg_temp.s('l1'), pg_temp.s('course'), pg_temp.s('batch'))$$, 'the one seat');
select throws_ok($$select public.mark_admitted(pg_temp.s('l2'), pg_temp.s('course'), pg_temp.s('batch'))$$, '55000',
    'Morning 2026 is full (1 of 1 seats).', 'full');
select is((public.waitlist_add(pg_temp.s('l2'), pg_temp.s('course'), pg_temp.s('batch')) ->> 'position')::int, 1, 'first in the queue');
select is((public.waitlist_add(pg_temp.s('l3'), pg_temp.s('course'), pg_temp.s('batch')) ->> 'position')::int, 2, 'second');
select throws_ok($$select public.waitlist_add(pg_temp.s('l3'), pg_temp.s('course'), pg_temp.s('batch'))$$, '23505',
    'This lead is already on the waitlist.', 'once');
select throws_ok($$select public.waitlist_add(pg_temp.s('l1'), pg_temp.s('course'), pg_temp.s('batch'))$$, '55000',
    'This lead is already admitted.', 'not an admitted lead');
select is((public.admission_batches(pg_temp.s('course')) -> 0 ->> 'waiting')::int, 2, 'the batch shows two waiting');

-- a cancel frees the seat: held for the first person waiting
select lives_ok($$select public.cancel_admission(pg_temp.s('l1'), 'Left')$$, 'cancelled');
select is((pg_temp.wl('l2')).status, 'offered', 'the seat is offered to the first');
select ok((pg_temp.wl('l2')).offer_expires_at > now() + interval '47 hours', 'held for 48 hours');
select pg_temp.as_user('c');
select is((select count(*)::int from public.notifications where kind = 'waitlist'), 1, 'the person who has the lead is told');
select pg_temp.as_user('a');
select is((public.admission_batches(pg_temp.s('course')) -> 0 ->> 'left')::int, 0, 'no seat left for others');
select throws_ok($$select public.mark_admitted(pg_temp.s('l4'), pg_temp.s('course'), pg_temp.s('batch'))$$, '55000',
    'Morning 2026 is full: the free seats are held for the waitlist.', 'the held seat is not for others');
select lives_ok($$select public.mark_admitted(pg_temp.s('l2'), pg_temp.s('course'), pg_temp.s('batch'))$$, 'the offered lead takes it');
select is((pg_temp.wl('l2')).status, 'admitted', 'the entry closes as admitted');

-- an offer that runs out goes to the next
reset role;
update public.batches set seat_capacity = 2 where id = (select id from k where name = 'batch');
set local role authenticated;
select is((pg_temp.wl('l3')).status, 'offered', 'more seats: offered to the next');
reset role;
update public.waitlist_entries set offer_expires_at = now() - interval '1 minute' where lead_id = (select id from k where name = 'l3');
select private.waitlist_tick();
set local role authenticated;
select is((pg_temp.wl('l3')).status, 'expired', 'the offer ran out');

-- next year from this one
select pg_temp.as_user('c');
select throws_ok($$select public.year_create_next(pg_temp.s('year'), '{"name": "2027"}')$$, '42501',
    'Only an admin can change academic years.', 'admins only');
select pg_temp.as_user('a');
select is(public.year_create_next(pg_temp.s('year'), '{"name": "2027", "start_date": "2027-01-01", "end_date": "2027-12-31",
    "seats_pct": 50}') -> 'batches' -> 0 ->> 'name', 'Morning 2027', 'the dry run renames the batch');
insert into k select 'y2', (public.year_create_next(pg_temp.s('year'), '{"name": "2027", "start_date": "2027-01-01",
    "end_date": "2027-12-31", "seats_pct": 50}', false) ->> 'id')::uuid;
select is((select status from public.academic_years where id = pg_temp.s('y2')), 'planning', 'the new year starts in Planning');
select is((select seat_capacity from public.batches where academic_year_id = pg_temp.s('y2')), 3, 'seats copied +50%');
select is(jsonb_array_length(public.admission_batches(pg_temp.s('course'), pg_temp.s('y2'))), 1, 'one batch in the new year');
select lives_ok($$select public.year_open(pg_temp.s('y2'), false)$$, 'admission opens');

-- close the old year: hot leads carry over, cold ones go to Not Now
select is((public.year_close_preview(pg_temp.s('year')) -> 'stages' -> 0 ->> 'leads')::int, 3, 'preview: three open leads');
insert into k select 'close', (public.year_close(pg_temp.s('year'), jsonb_build_object('to_year_id', pg_temp.s('y2'),
    'rules', jsonb_build_array(jsonb_build_object('stage_id', (pg_temp.lead('l4')).stage_id, 'action', 'carry',
        'ratings', '["hot"]'::jsonb, 'else', 'not_now')))) ->> 'id')::uuid;
select is((pg_temp.lead('l4')).academic_year_id, pg_temp.s('y2'), 'the hot lead carried over');
select is((select kind from public.pipeline_stages where id = (pg_temp.lead('l5')).stage_id), 'lost', 'the cold lead is Not Now');
select is((select status from public.academic_years where id = pg_temp.s('year')), 'closed', 'the year is closed');
select throws_ok($$select public.mark_admitted(pg_temp.s('l5'), pg_temp.s('course'), pg_temp.s('batch'))$$, '55000',
    null, 'admitting into a closed year is blocked');

-- undo within 7 days
select is((public.year_close_undo(pg_temp.s('close')) ->> 'back')::int, 3, 'three leads back');
select ok((pg_temp.lead('l4')).academic_year_id = pg_temp.s('year')
    and (select kind from public.pipeline_stages where id = (pg_temp.lead('l5')).stage_id) = 'open', 'back where they were');
select throws_ok($$select public.year_close_undo(pg_temp.s('close'))$$, '55000', 'This close was already undone.', 'once');

select * from finish();
rollback;
