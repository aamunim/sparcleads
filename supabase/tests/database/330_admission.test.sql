-- Admission: academic years, sections, Mark admitted, Cancel admission, student IDs (spec §3.2, §3.3, §3.5).
begin;
create extension if not exists pgtap with schema extensions;
select plan(30);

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
insert into k select 'won', id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and kind = 'won';
insert into k select 'year', id from public.academic_years where institution_id = '11111111-1111-4111-8111-111111111111' and is_current;
insert into public.courses (institution_id, name, short_code) values ('11111111-1111-4111-8111-111111111111', 'HSC Science', 'sci');
insert into k select 'course', id from public.courses where name = 'HSC Science';
insert into public.batches (institution_id, course_id, name, seat_capacity, start_date)
select '11111111-1111-4111-8111-111111111111', id, 'Morning 2027', 2, '2027-01-10' from public.courses where name = 'HSC Science';
insert into k select 'batch', id from public.batches where name = 'Morning 2027';
set local role authenticated;

select ok(pg_temp.s('year') is not null, 'every institution starts with a current year');

-- admin: a section, a second year
select pg_temp.as_user('a');
insert into k values ('sec', public.batch_section_save(null, pg_temp.s('batch'), 'A'));
select throws_ok($$select public.batch_section_save(null, pg_temp.s('batch'), ' a ')$$, '23505',
    'This batch already has a section with this name.', 'section names are unique per batch');
insert into k values ('y2', public.academic_year_save(null, '{"name": "Next", "start_date": "2031-01-01", "end_date": "2031-12-31"}'));
select throws_ok($$select public.academic_year_save(null, '{"name": "Bad", "start_date": "2031-01-01", "end_date": "2030-12-31"}')$$,
    '22023', 'The end date must be after the start date.', 'the end comes after the start');
select is(jsonb_array_length(public.academic_years_list()), 2, 'two years listed');

-- counsellor
select pg_temp.as_user('c');
select throws_ok($$select public.academic_year_save(null, '{"name": "X", "start_date": "2032-01-01", "end_date": "2032-12-31"}')$$,
    '42501', null, 'counsellors cannot change years');
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000001"}', array[pg_temp.s('course')]));
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01300000002"}', array[pg_temp.s('course')]));
insert into k values ('l3', public.create_lead('{"name": "Selim", "phone": "01300000003"}', array[pg_temp.s('course')]));
select is((select academic_year_id from public.leads where id = pg_temp.s('l1')), pg_temp.s('year'), 'new leads join the current year');
select throws_ok($$update public.leads set student_ref = 'X1' where id = pg_temp.s('l1')$$, '42501',
    'Use Mark admitted or Cancel admission for this.', 'admission columns are guarded');
select is(public.preview_student_ref(pg_temp.s('course'), pg_temp.s('batch'), pg_temp.s('sec')) ->> 'ref',
    to_char(pg_temp.today(), 'YY') || '001', 'the preview shows the first ID');
select throws_ok($$select public.mark_admitted(pg_temp.s('l1'), pg_temp.s('course'), pg_temp.s('batch'))$$, '22023',
    'Please choose a section.', 'a batch with sections needs one');
select is(public.mark_admitted(pg_temp.s('l1'), pg_temp.s('course'), pg_temp.s('batch'), null, null, 'paid', pg_temp.s('sec')) ->> 'student_ref',
    to_char(pg_temp.today(), 'YY') || '001', 'admitted with the first ID');
select is(public.preview_student_ref(pg_temp.s('course')) ->> 'ref', to_char(pg_temp.today(), 'YY') || '002', 'the counter moved on');
select throws_ok($$select public.mark_admitted(pg_temp.s('l1'), pg_temp.s('course'))$$, '55000', 'This lead is already admitted.',
    'admitted twice is refused');
select throws_ok($$select public.mark_admitted(pg_temp.s('l2'), pg_temp.s('course'), null, null, to_char(pg_temp.today(), 'YY') || '001')$$,
    '23505', null, 'a used ID is refused');
select is(public.mark_admitted(pg_temp.s('l2'), pg_temp.s('course'), pg_temp.s('batch'), null, 'S-77', null, pg_temp.s('sec')) ->> 'seats_left',
    '0', 'a typed ID; the batch is now full');
select throws_ok($$select public.mark_admitted(pg_temp.s('l3'), pg_temp.s('course'), pg_temp.s('batch'), null, null, null, pg_temp.s('sec'))$$,
    '55000', 'Morning 2027 is full (2 of 2 seats).', 'no seat left');
select is((select l.stage_id from public.leads l where l.id = pg_temp.s('l1')), pg_temp.s('won'), 'the lead is in the Admitted stage');
select ok(exists (select 1 from public.lead_activity where lead_id = pg_temp.s('l1') and action = 'admitted'), 'an activity line');
select is(public.lead_pipeline(pg_temp.s('l1')) -> 'admission' ->> 'section', 'A', 'the pipeline card shows the place');
select throws_ok($$select public.cancel_admission(pg_temp.s('l1'), 'Family moved')$$, '42501', null,
    'counsellors cannot cancel by default');
select throws_ok($$select public.set_lead_year(pg_temp.s('l1'), pg_temp.s('y2'))$$, '55000', null, 'an admitted student stays in the year');
select lives_ok($$select public.set_lead_year(pg_temp.s('l3'), pg_temp.s('y2'))$$, 'defer a lead to the next year');

-- admin cancels; the seat is free and the ID stays
select pg_temp.as_user('a');
select ok(exists (select 1 from public.notifications where user_id = 'a0000000-0000-4000-8000-00000000000a' and kind = 'lead_admitted'),
    'the admin was told');
select throws_ok($$select public.cancel_admission(pg_temp.s('l1'), ' ')$$, '22023', 'Please write why the admission is cancelled.',
    'a reason is needed');
select lives_ok($$select public.cancel_admission(pg_temp.s('l1'), 'Family moved')$$, 'admin cancels');
select is((select student_ref || '/' || coalesce(admitted_batch_id::text, '-') from public.leads where id = pg_temp.s('l1')),
    to_char(pg_temp.today(), 'YY') || '001/-', 'the ID stays, the seat is freed');
select is((select jsonb_path_query_first(public.admission_batches(pg_temp.s('course')), '$[0].left')), '1'::jsonb, 'one seat free again');

-- student ID rules
select lives_ok($$select public.student_id_rule_save('batch', pg_temp.s('batch'), '{"kind": "range", "start": 1001, "end": 1003}')$$,
    'a range for the batch');
reset role;
insert into public.courses (institution_id, name) values ('11111111-1111-4111-8111-111111111111', 'Other');
insert into k select 'c2', id from public.courses where name = 'Other';
set local role authenticated;
select pg_temp.as_user('a');
select throws_ok($$select public.student_id_rule_save('course', pg_temp.s('c2'), '{"kind": "range", "start": 1003, "end": 1010}')$$,
    '23P01', 'This range overlaps the range of Morning 2027.', 'ranges never overlap');
select is(public.preview_student_ref(pg_temp.s('course'), pg_temp.s('batch'), pg_temp.s('sec')) ->> 'ref', '1001', 'the range gives 1001');
select throws_ok($$select public.academic_year_set_current(gen_random_uuid())$$, 'P0002', null, 'unknown year');

select * from finish();
rollback;
