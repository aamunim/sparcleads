-- Admission contribution (§4.3) and the weekly scorecard (§4.4).
begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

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
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin', null),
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
create function pg_temp.person(p jsonb, u text) returns jsonb language sql as $$
    select e from jsonb_array_elements(p -> 'people') e where e ->> 'user_id' = u $$;
grant execute on function pg_temp.person(jsonb, text) to authenticated;
set local role authenticated;


-- Kamal calls and notes a lead; Dipu presses Admitted
select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000097"}', '{}'));
select public.log_call(pg_temp.s('l1'), 'connected', null, 300);
select public.log_call(pg_temp.s('l1'), 'connected', null, 120);
reset role;
select set_config('app.lead_system_write', 'on', true);
update public.leads set admitted_at = now(), admitted_by = 'd0000000-0000-4000-8000-00000000000d', student_ref = 'S-1'
where id = (select id from k where name = 'l1');
select set_config('app.lead_system_write', 'off', true);
set local role authenticated;

select pg_temp.as_user('c');
select throws_ok($$select public.contrib_summary(pg_temp.today(), pg_temp.today())$$, '42501',
    'Only admins and people who see every lead can see admission contribution.', 'a counsellor cannot see contribution');

select pg_temp.as_user('a');
select is((public.contrib_summary(pg_temp.today(), pg_temp.today()) ->> 'admissions')::int, 1, 'one admission');
select is((public.contrib_summary(pg_temp.today(), pg_temp.today()) ->> 'worked_out')::int, 1, 'worked out from the work');
select is(jsonb_array_length(public.contrib_student(pg_temp.s('l1')) -> 'shares' -> 'shares'), 2, 'two people share it');
-- Kamal: 2 calls + 2×2 talked + 7 min = 13; Dipu: 20 for pressing Admitted
select is((public.contrib_student(pg_temp.s('l1')) -> 'shares' -> 'shares' -> 0 ->> 'name'), 'Dipu', 'the biggest share first');
select is((select sum((e ->> 'share')::numeric) from jsonb_array_elements(public.contrib_student(pg_temp.s('l1')) -> 'shares' -> 'shares') e),
    1.0000, 'the shares add up to one admission');
select throws_ok($$select public.contrib_set_manual(pg_temp.s('l1'), '[{"user_id": "c0000000-0000-4000-8000-00000000000c", "percent": 60}]')$$,
    '22023', 'The shares must add up to 100%.', 'by hand shares must add up');
select is(public.contrib_set_manual(pg_temp.s('l1'), '[{"user_id": "c0000000-0000-4000-8000-00000000000c", "percent": 70},
    {"user_id": "d0000000-0000-4000-8000-00000000000d", "percent": 30, "reason": "Paperwork"}]') ->> 'method', 'manual', 'set by hand');
select is((public.contrib_person('c0000000-0000-4000-8000-00000000000c', pg_temp.today(), pg_temp.today()) ->> 'worth')::numeric, 0.70,
    'a person''s admissions'' worth');
select is((public.contrib_summary(pg_temp.today(), pg_temp.today()) ->> 'by_hand')::int, 1, 'counted as by hand');
select is(jsonb_array_length(public.contrib_students(pg_temp.today(), pg_temp.today(), null, 'S-1')), 1, 'search by College ID');

-- the weekly scorecard
select pg_temp.as_user('c');
select is((select array_agg(e ->> 'name') from jsonb_array_elements(public.scorecard(pg_temp.today()) -> 'people') e), array['Kamal'],
    'a counsellor sees only themselves');
select is((public.scorecard(pg_temp.today()) -> 'people' -> 0 -> 'now' ->> 'calls')::int, 2, 'their calls this week');
select pg_temp.as_user('b');
select ok((select bool_and(e ->> 'name' in ('Bina', 'Kamal')) from jsonb_array_elements(public.scorecard(pg_temp.today()) -> 'people') e),
    'a Team Lead sees their team');

select * from finish();
rollback;
