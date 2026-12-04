-- Papers: the list, ticks, the kept-at place, originals, the paper rule at admission (spec §3.7).
begin;
create extension if not exists pgtap with schema extensions;
select plan(18);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'dipa@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor'),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000d', 'd0000000-0000-4000-8000-00000000000d', '11111111-1111-4111-8111-111111111111');
update public.profiles set full_name = 'Kamal' where id = 'c0000000-0000-4000-8000-00000000000c';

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

reset role;
insert into public.courses (institution_id, name) values ('11111111-1111-4111-8111-111111111111', 'HSC Science'),
    ('11111111-1111-4111-8111-111111111111', 'Diploma');
insert into k select 'course', id from public.courses where name = 'HSC Science';
insert into k select 'diploma', id from public.courses where name = 'Diploma';
insert into k select 'ssc', id from public.admission_papers where name = 'SSC certificate';
insert into k select 'photos', id from public.admission_papers where name = 'Passport size photos (4)';
insert into k select 'testimonial', id from public.admission_papers where name = 'Testimonial';
set local role authenticated;

select pg_temp.as_user('a');
select is((select count(*)::int from public.admission_papers), 5, 'five papers to start with');
insert into k values ('diploma_paper', public.admission_paper_save(null,
    jsonb_build_object('name', 'Diploma marksheet', 'course_ids', jsonb_build_array(pg_temp.s('diploma')))));
select throws_ok($$select public.admission_paper_save(null, '{"name": "ssc certificate"}')$$, '23505',
    'A paper with this name already exists.', 'names are unique');
select throws_ok($$select public.admission_paper_save(null, '{"name": "X", "some_courses": true, "course_ids": []}')$$, '22023',
    'Choose at least one course.', 'some courses needs a course');

select pg_temp.as_user('c');
select throws_ok($$select public.admission_paper_save(null, '{"name": "Y"}')$$, '42501', null, 'counsellors cannot change the list');
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000021"}', array[pg_temp.s('course')]));
select is((public.lead_papers(pg_temp.s('l1')) ->> 'missing')::int, 4, 'four required papers missing');
select is(jsonb_array_length(public.lead_papers(pg_temp.s('l1')) -> 'papers'), 5, 'the diploma paper does not apply');
select is((public.set_lead_paper(pg_temp.s('l1'), pg_temp.s('ssc'), '{"status": "received", "copy_type": "original"}') ->> 'missing')::int,
    3, 'one ticked');
select lives_ok($$select public.set_paper_returned(pg_temp.s('l1'), pg_temp.s('ssc'), true)$$, 'original handed back');
select ok((select returned_at is not null from public.lead_papers where paper_id = pg_temp.s('ssc')), 'returned day kept');
select throws_ok($$select public.set_paper_returned(pg_temp.s('l1'), pg_temp.s('testimonial'), true)$$, '55000', null,
    'only a received original');
select lives_ok($$select public.set_paper_folder(pg_temp.s('l1'), 'Almirah 2 · Shelf 3')$$, 'file place set');
select is(public.paper_place_suggestions() ->> 0, 'Almirah 2 · Shelf 3', 'the place is suggested later');
select ok(exists (select 1 from public.lead_activity where lead_id = pg_temp.s('l1') and action = 'paper_received'), 'timeline line');

-- the block rule at admission
select pg_temp.as_user('a');
select lives_ok($$select public.set_setting('admission', '{"papers_on_admit": "block"}',
    coalesce((select version from public.app_settings where key = 'admission' and institution_id = '11111111-1111-4111-8111-111111111111'), 0))$$,
    'block admissions with missing papers');
select throws_ok($$select public.mark_admitted(pg_temp.s('l1'), pg_temp.s('course'))$$, '55000',
    '3 required papers are missing. Tick them on the Papers card first.', 'blocked');
select is((public.set_lead_paper(pg_temp.s('l1'), pg_temp.s('photos'), '{"status": "not_needed"}') ->> 'missing')::int, 2,
    'not needed counts as done');
select lives_ok($$select public.set_lead_paper(pg_temp.s('l1'), p.id, '{"status": "received"}') from public.admission_papers p
    where p.is_required and cardinality(p.course_ids) = 0 and p.id not in (pg_temp.s('ssc'), pg_temp.s('photos'), pg_temp.s('testimonial'))$$,
    'one more ticked');
select is(public.set_lead_paper(pg_temp.s('l1'), pg_temp.s('testimonial'), '{"status": "received"}') -> 'ready' ->> 'name',
    'Ready for admission', 'all in: the ready stage is offered');

select * from finish();
rollback;
