-- Events side by side and the poster's institution (§6.5.6, D320).
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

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
set local role authenticated;



reset role;
insert into public.institution_modules (institution_id, module_key, enabled) values
    ('11111111-1111-4111-8111-111111111111', 'events', true);
insert into public.courses (id, institution_id, name) values
    ('c1000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'B.Ed');
set local role authenticated;

select pg_temp.as_user('a');
insert into k values ('e1', public.event_save(null, jsonb_build_object('name', 'Dhaka Education Fair', 'start_at', now() - interval '3 hours',
    'end_at', now() + interval '5 hours', 'staff', jsonb_build_array('c0000000-0000-4000-8000-00000000000c'), 'cost', 3000)));
insert into k values ('e2', public.event_save(null, jsonb_build_object('name', 'Old Fair', 'start_at', now() - interval '800 days',
    'end_at', now() - interval '799 days', 'cost', 500)));
insert into k values ('e3', public.event_save(null, jsonb_build_object('name', 'Next Fair', 'start_at', now() + interval '3 days',
    'end_at', now() + interval '4 days')));
select public.create_lead('{"name": "Old Lead", "phone": "01300000522"}', array['c1000000-0000-4000-8000-000000000001'::uuid]);
select public.event_capture(pg_temp.s('e1'), '{"phone": "01300000521", "name": "Rina"}');
select public.event_capture(pg_temp.s('e1'), '{"phone": "01300000522", "name": "Old Lead"}');
select public.event_capture(pg_temp.s('e1'), '{"phone": "01300000523", "name": "Mina"}');
reset role;
select set_config('app.lead_system_write', 'on', true);
update public.leads set admitted_at = now() where phone = '01300000521';
select set_config('app.lead_system_write', 'off', true);
set local role authenticated;

create function pg_temp.row1() returns jsonb language sql as $$ select public.events_compare() -> 'rows' -> 0 $$;
grant execute on function pg_temp.row1() to authenticated;
select is(jsonb_array_length(public.events_compare() -> 'rows'), 2, 'Events that did not start yet are left out');
select is(pg_temp.row1() ->> 'name', 'Dhaka Education Fair', 'The newest comes first');
select is((select row(r ->> 'total', r ->> 'new', r ->> 'met_again', r ->> 'admitted')::text from pg_temp.row1() r), '(3,2,1,1)',
    'It counts new, met again and admitted');
select is((select row((r ->> 'cost_per_lead')::numeric, (r ->> 'cost_per_admission')::numeric)::text from pg_temp.row1() r),
    '(1000.00,3000.00)', '... and the cost of a lead and of an admission');
select is((select row(r -> 'total', r -> 'new', r -> 'cost_per_lead', r -> 'cost_per_admission')::text from public.event_report(pg_temp.s('e1')) r),
    (select row(r -> 'total', r -> 'new', r -> 'cost_per_lead', r -> 'cost_per_admission')::text from pg_temp.row1() r),
    'The numbers are the ones of the event''s own report');
select is(jsonb_array_length(public.events_compare(extract(year from now() at time zone 'Asia/Dhaka')::int) -> 'rows'), 1, 'One year only');
select is(jsonb_array_length(public.events_compare() -> 'years') >= 2, true, 'The years to choose from');
select is(public.event_get(pg_temp.s('e1')) -> 'institution' ->> 'name', 'Test One', 'The poster gets the institution''s name');
select pg_temp.as_user('c');
select throws_ok($$ select public.events_compare() $$, '42501', null, 'A counsellor cannot compare events');

select * from finish();
rollback;
