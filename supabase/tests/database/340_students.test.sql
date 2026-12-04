-- The Students tab: list, search, chips, summary and who sees it (spec §3.4).
begin;
create extension if not exists pgtap with schema extensions;
select plan(12);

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
insert into public.courses (institution_id, name, short_code) values ('11111111-1111-4111-8111-111111111111', 'HSC Science', 'sci');
insert into k select 'course', id from public.courses where name = 'HSC Science';
insert into public.batches (institution_id, course_id, name, seat_capacity)
select '11111111-1111-4111-8111-111111111111', id, 'Morning', 40 from public.courses where name = 'HSC Science';
insert into k select 'batch', id from public.batches where name = 'Morning';
set local role authenticated;

select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000011"}', array[pg_temp.s('course')]));
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01300000012"}', array[pg_temp.s('course')]));
insert into k values ('l3', public.create_lead('{"name": "Selim", "phone": "01300000013"}', array[pg_temp.s('course')]));
select lives_ok($$select public.mark_admitted(pg_temp.s('l1'), pg_temp.s('course'), pg_temp.s('batch'), null, 'S-1')$$, 'admit Rahim');
select lives_ok($$select public.mark_admitted(pg_temp.s('l2'), pg_temp.s('course'), pg_temp.s('batch'), now() - interval '40 days', 'S-2')$$,
    'admit Karim last month');
select ok(public.can_see_students(), 'everyone sees the tab by default');
select is((public.students_list() ->> 'total')::int, 2, 'two students, the open lead is not one');
select is(public.students_list() -> 'rows' -> 0 ->> 'name', 'Rahim', 'newest admission first');
select is(public.students_list('{"sort": "oldest"}') -> 'rows' -> 0 ->> 'name', 'Karim', 'oldest first');
select is((public.students_list('{"q": "s-2"}') ->> 'total')::int, 1, 'search by student ID');
select is((public.students_list('{"q": "0130000001"}') ->> 'total')::int, 2, 'search by phone');
select is((public.students_list('{"chip": "new_month"}') ->> 'total')::int, 1, 'new this month');
select is(public.students_summary() -> 'seats' -> 0 ->> 'taken', '2', 'seats taken in the summary');

-- the admin limits the tab to admins
select pg_temp.as_user('a');
select lives_ok($$select public.set_setting('students', '{"enabled": true, "who": {"mode": "roles", "roles": ["admin"]}}',
    coalesce((select version from public.app_settings where key = 'students' and institution_id = '11111111-1111-4111-8111-111111111111'), 0))$$,
    'only admins');
select pg_temp.as_user('c');
select throws_ok($$select public.students_list()$$, '42501', null, 'a counsellor no longer sees it');

select * from finish();
rollback;
