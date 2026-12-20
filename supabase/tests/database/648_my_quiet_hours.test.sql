-- Per-person quiet hours (D265): joined to the institution's, never narrower; urgent notices go at once.
begin;
create extension if not exists pgtap with schema extensions;
select plan(8);

insert into auth.users (id, email) values ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
update public.institutions set time_zone = 'Asia/Dhaka' where id = '11111111-1111-4111-8111-111111111111';
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
insert into public.app_settings (institution_id, key, value) values
    ('11111111-1111-4111-8111-111111111111', 'quiet_hours', '{"start": "22:00", "end": "08:00"}');

create function pg_temp.at(p text) returns timestamptz language sql as $$ select (p::timestamp) at time zone 'Asia/Dhaka' $$;
create function pg_temp.until(p text) returns text language sql as $$
    select to_char(private.quiet_until_for('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', pg_temp.at(p))
        at time zone 'Asia/Dhaka', 'YYYY-MM-DD HH24:MI') $$;

-- 1. with no own hours, only the institution's count
select is(pg_temp.until('2027-01-05 23:00'), '2027-01-06 08:00', 'the institution''s quiet hours hold a notice');

select set_config('request.jwt.claims', '{"sub": "c0000000-0000-4000-8000-00000000000c", "session_id": "5e550000-0000-4000-8000-00000000000c", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;

-- 2. a person sets wider hours
select is(public.set_my_quiet_hours('21:00', '09:00') -> 'mine', '{"start": "21:00", "end": "09:00"}'::jsonb, 'own quiet hours are saved');
reset role;

-- 3–4. both windows hold: before the institution's start, and after its end
select is(pg_temp.until('2027-01-05 21:30'), '2027-01-06 09:00', 'own hours start earlier');
select is(pg_temp.until('2027-01-06 08:30'), '2027-01-06 09:00', 'own hours end later');

-- 5. a narrower own window cannot shorten the institution's
update public.notification_prefs set quiet_start = '23:00', quiet_end = '07:00'
where user_id = 'c0000000-0000-4000-8000-00000000000c';
select is(pg_temp.until('2027-01-05 22:30'), '2027-01-06 08:00', 'never narrower than the institution''s');

-- 6. outside both, at once
select is(pg_temp.until('2027-01-05 12:00'), '2027-01-05 12:00', 'outside the windows a notice goes at once');

-- 7. notify(): an urgent notice goes now even in own quiet hours
update public.notification_prefs set quiet_start = '00:00', quiet_end = '23:59'
where user_id = 'c0000000-0000-4000-8000-00000000000c';
select ok((select deliver_after <= now() + interval '1 second' from public.notifications
           where id = private.notify('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c',
                                     'assigned', 'Test', '', '{}', 'u1', true)), 'urgent notices go at once');

-- 8. bad times are refused
set local role authenticated;
select throws_ok($$ select public.set_my_quiet_hours('25:00', '08:00') $$, '22023', 'Times are like 22:00.', 'a bad time is refused');

select * from finish();
rollback;
