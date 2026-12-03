-- Working days, office hours and holidays (spec §2.46).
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


select pg_temp.as_user('c');
set local role authenticated;
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01711000001"}'));
select public.schedule_follow_up(pg_temp.s('l1'), ('2027-03-31 10:00'::timestamp at time zone 'Asia/Dhaka'));

select is(public.office_calendar('2027-01-01', '2027-12-31') -> 'working_days', '[1, 2, 3, 4, 6, 7]'::jsonb, 'Friday off by default');
select throws_ok($$select public.holiday_save(null, '{"name": "Eid", "start_date": "2027-03-30"}')$$, '42501',
    'Only an admin can change holidays.', 'counsellors cannot');

select pg_temp.as_user('a');
select throws_ok($$select public.holiday_save(null, '{"name": " ", "start_date": "2027-03-30"}')$$, '22023',
    'Please enter a name for the holiday.', 'name needed');
select throws_ok($$select public.holiday_save(null, '{"name": "Eid", "start_date": "30/03/2027"}')$$, '22023',
    'Start date must look like 2026-03-30.', 'date format');
select throws_ok($$select public.holiday_save(null, '{"name": "Eid", "start_date": "2027-03-30", "end_date": "2027-03-29"}')$$, '22023',
    'End date cannot be before the start date.', 'end before start');
insert into k values ('h1', (public.holiday_save(null, '{"name": "Eid", "start_date": "2027-03-30", "end_date": "2027-04-01"}') ->> 'id')::uuid);
select is((public.holiday_save(pg_temp.s('h1'), '{"name": "Eid-ul-Fitr", "start_date": "2027-03-30", "end_date": "2027-04-01"}') ->> 'follow_ups')::int, 1,
    'the next call on it is counted');
select is((public.holiday_save(null, '{"name": "Bank day", "start_date": "2027-04-01"}') ->> 'overlaps'), 'Eid-ul-Fitr', 'an overlap is named');
select throws_ok($$select public.holiday_save(null, '{"name": "Half", "start_date": "2027-05-01", "kind": "half_day", "opens": "13:00", "closes": "09:00"}')$$,
    '22023', 'Closing time must be after opening time.', 'half day hours');
select is(jsonb_array_length(public.office_calendar('2027-03-01', '2027-04-30') -> 'holidays'), 2, 'listed for the period');
reset role;
select is(private.is_working_day('11111111-1111-4111-8111-111111111111', '2027-03-31'), false, 'a holiday is not a working day');
select is(private.is_working_day('11111111-1111-4111-8111-111111111111', '2027-03-26'), false, 'nor is a Friday');
select is(private.is_working_day('11111111-1111-4111-8111-111111111111', '2027-03-27'), true, 'a Saturday is');

select * from finish();
rollback;
