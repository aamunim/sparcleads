-- Academic years per level (§3.2 0.10, D328).
begin;
create extension if not exists pgtap with schema extensions;
select plan(37);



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

insert into public.institutions (id, slug, name, status) values ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.institution_levels (id, institution_id, key, name, institution_type, sort) values
    ('e1000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'school', 'School', 'high_school', 1),
    ('e1000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'college', 'College', 'college', 2),
    ('e2000000-0000-4000-8000-000000000001', '22222222-2222-4222-8222-222222222222', 'school', 'School', 'high_school', 1);
insert into public.courses (id, institution_id, name) values
    ('c0a00000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Class 6'),
    ('c0a00000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'HSC Science');
insert into public.batches (id, institution_id, course_id, name) values
    ('ba000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'c0a00000-0000-4000-8000-000000000001', 'Morning'),
    ('ba000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'c0a00000-0000-4000-8000-000000000001', 'Day');
create function pg_temp.year(p text) returns text language sql security definer as $$
    select y.name || coalesce('/' || v.name, '') from public.leads l join public.academic_years y on y.id = l.academic_year_id
    left join public.institution_levels v on v.id = y.level_id where l.id = (select id from k where name = p) $$;
insert into k values ('shared', (select id from public.academic_years where institution_id = '11111111-1111-4111-8111-111111111111' and is_current));
update public.academic_years set name = 'Shared' where id = pg_temp.s('shared');

set local role authenticated;
select pg_temp.as_user('c');
select throws_ok($$select public.year_levels()$$, '42501', null, 'A counsellor does not see the setting');
select throws_ok($$select public.level_courses_set('e1000000-0000-4000-8000-000000000001', '{}')$$, '42501', null, 'nor change the classes of a level');
select pg_temp.as_user('a');
select throws_ok($$select public.level_courses_set('e2000000-0000-4000-8000-000000000001', '{}')$$, '22023', null, 'A level of another institution is refused');
select is(public.level_courses_set('e1000000-0000-4000-8000-000000000001', array['c0a00000-0000-4000-8000-000000000001', 'c0a00000-0000-4000-8000-000000000002']::uuid[]),
    2, 'Two classes go to School');
select is(public.level_courses_set('e1000000-0000-4000-8000-000000000001', array['c0a00000-0000-4000-8000-000000000001']::uuid[]), 1, 'and one leaves it');
select is(public.level_courses_set('e1000000-0000-4000-8000-000000000002', array['c0a00000-0000-4000-8000-000000000002']::uuid[]), 1, 'to College');

insert into k values ('l1', public.create_lead('{"name": "Rahim Uddin", "phone": "01300000091"}', array['c0a00000-0000-4000-8000-000000000001']::uuid[]));
insert into k values ('l2', public.create_lead('{"name": "Karim Mia", "phone": "01300000092"}', array['c0a00000-0000-4000-8000-000000000002']::uuid[]));
insert into k values ('l3', public.create_lead('{"name": "Salma Begum", "phone": "01300000093"}', array['c0a00000-0000-4000-8000-000000000001']::uuid[]));
select is(pg_temp.year('l1'), 'Shared', 'Without level years everybody uses the shared year');
select lives_ok($$select public.mark_admitted(pg_temp.s('l3'), 'c0a00000-0000-4000-8000-000000000001', 'ba000000-0000-4000-8000-000000000002', null, 'S-3')$$, 'Salma is admitted in the shared year');

select throws_ok($$select public.academic_year_save(null, '{"name": "2027", "start_date": "2027-01-01", "end_date": "2027-12-31", "level_id": "e2000000-0000-4000-8000-000000000001"}')$$,
    '22023', null, 'A year for a level of another institution is refused');
insert into k values ('y1', public.academic_year_save(null, '{"name": "2027", "start_date": "2027-01-01", "end_date": "2027-12-31", "level_id": "e1000000-0000-4000-8000-000000000001"}'));
select lives_ok($$select public.academic_year_save(null, '{"name": "2027", "start_date": "2027-01-01", "end_date": "2027-12-31", "level_id": "e1000000-0000-4000-8000-000000000002", "status": "planning"}')$$,
    'Two levels may have a year with the same name');
select is(public.year_levels() -> 'levels' -> 0 ->> 'own', 'false', 'School still uses the shared year');
select lives_ok($$select public.academic_year_set_current(pg_temp.s('y1'))$$, 'Its own year is made current');
select is((select count(*)::int from jsonb_array_elements(public.academic_years_list()) x where x ->> 'is_current' = 'true'), 2, 'next to the shared current year');
select is(public.year_levels() -> 'levels' -> 0 ->> 'year', '2027', 'School now uses 2027');
select is(public.year_levels() -> 'levels' -> 1 ->> 'year', 'Shared', 'and College the shared one');

insert into k values ('l4', public.create_lead('{"name": "Nila Akter", "phone": "01300000094"}', array['c0a00000-0000-4000-8000-000000000001']::uuid[]));
insert into k values ('l5', public.create_lead('{"name": "Jamal Khan", "phone": "01300000095"}', array['c0a00000-0000-4000-8000-000000000002']::uuid[]));
select is(pg_temp.year('l4'), '2027/School', 'A new school lead goes to the school year');
select is(pg_temp.year('l5'), 'Shared', 'a college lead to the shared one');

select is(public.year_level_move(pg_temp.s('y1')), '{"leads": 1, "batches": 1}'::jsonb, 'The move counts first: the open lead and the empty batch');
select is(pg_temp.year('l1'), 'Shared', 'and changes nothing');
select throws_ok($$select public.year_level_move(pg_temp.s('shared'))$$, '22023', null, 'A shared year has nothing to move');
select is(public.year_level_move(pg_temp.s('y1'), false), '{"leads": 1, "batches": 1}'::jsonb, 'Then it moves them');
select is(pg_temp.year('l1') || ', ' || pg_temp.year('l2') || ', ' || pg_temp.year('l3'), '2027/School, Shared, Shared', 'The college lead and the admitted student stay');

select is((select string_agg(x ->> 'name', ',') from jsonb_array_elements(public.admission_batches('c0a00000-0000-4000-8000-000000000001', pg_temp.s('shared'))) x),
    'Morning', 'The batches of a school class come from the school year');
select is((select string_agg(x ->> 'name', ',' order by x ->> 'name') from jsonb_array_elements(public.lead_year_options(pg_temp.s('l4'))) x), '2027,Shared',
    'A school lead can move to a shared or a school year');
select throws_ok($$select public.set_lead_year(pg_temp.s('l2'), pg_temp.s('y1'))$$, '22023', 'This year is for School.', 'not a college lead to a school year');
select lives_ok($$select public.mark_admitted(pg_temp.s('l5'), 'c0a00000-0000-4000-8000-000000000001', 'ba000000-0000-4000-8000-000000000001', null, 'S-5')$$, 'A college lead is admitted to a school class');
select is(pg_temp.year('l5'), '2027/School', 'and is in the school year');

reset role;
insert into public.batches (id, institution_id, course_id, name) values
    ('ba000000-0000-4000-8000-000000000003', '11111111-1111-4111-8111-111111111111', 'c0a00000-0000-4000-8000-000000000002', 'HSC Day');
set local role authenticated;
select lives_ok($$select public.set_admission_placement(pg_temp.s('l5'), 'c0a00000-0000-4000-8000-000000000002', 'ba000000-0000-4000-8000-000000000003', null)$$, 'He moves to the college class');
select is(pg_temp.year('l5'), 'Shared', 'and to its year');

select throws_ok($$select public.academic_year_save(pg_temp.s('y1'), '{"name": "2027", "start_date": "2027-01-01", "end_date": "2027-12-31", "level_id": null}')$$,
    '55000', null, 'The level of a year in use stays');
select lives_ok($$select public.academic_year_save(pg_temp.s('y1'), '{"name": "2027", "start_date": "2027-01-01", "end_date": "2027-12-30"}')$$, 'An older app that sends no level can still save');
select is((select x ->> 'level' from jsonb_array_elements(public.academic_years_list()) x where x ->> 'id' = pg_temp.s('y1')::text), 'School', 'and the level is kept');
insert into k values ('y2', (public.year_create_next(pg_temp.s('y1'), '{"name": "2028", "start_date": "2028-01-01", "end_date": "2028-12-31"}', false) ->> 'id')::uuid);
select is((select x ->> 'level' from jsonb_array_elements(public.academic_years_list()) x where x ->> 'id' = pg_temp.s('y2')::text), 'School', 'The next year is of the same level');
select ok(not exists (select 1 from jsonb_array_elements(public.year_close_preview(pg_temp.s('shared')) -> 'next_years') x where x ->> 'name' in ('2027', '2028')),
    'A shared year is not carried into a level''s year');
select is((select string_agg(x ->> 'name', ',') from jsonb_array_elements(public.year_close_preview(pg_temp.s('y1')) -> 'next_years') x), '2028', 'a school year into the next school year');
select lives_ok($$select public.year_close(pg_temp.s('y1'), jsonb_build_object('to_year_id', pg_temp.s('y2')))$$, 'The school year closes');
select is(public.year_levels() -> 'levels' -> 0 ->> 'year', 'Shared', 'Until the next one is current, School uses the shared year');

select * from finish();
rollback;
