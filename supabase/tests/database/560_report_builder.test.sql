-- The Report Builder (§4.7): sources, grouping, measures, previous year, visibility, money and saving.
begin;
create extension if not exists pgtap with schema extensions;
select plan(20);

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
create function pg_temp.person(p jsonb, u text) returns jsonb language sql as $$
    select e from jsonb_array_elements(p -> 'people') e where e ->> 'user_id' = u $$;
grant execute on function pg_temp.person(jsonb, text) to authenticated;
set local role authenticated;


reset role;
insert into public.courses (id, institution_id, name) values
    ('c1000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'B.Ed'),
    ('c1000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'M.Ed');
set local role authenticated;

-- Kamal: two B.Ed leads and one M.Ed lead, three calls (one connected)
select pg_temp.as_user('c');
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000091"}', array['c1000000-0000-4000-8000-000000000001'::uuid]));
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01300000092"}', array['c1000000-0000-4000-8000-000000000001'::uuid]));
insert into k values ('l3', public.create_lead('{"name": "Salma", "phone": "01300000093"}', array['c1000000-0000-4000-8000-000000000002'::uuid]));
insert into k values ('old', public.create_lead('{"name": "Old", "phone": "01300000094"}', array['c1000000-0000-4000-8000-000000000002'::uuid]));
select public.log_call(pg_temp.s('l1'), 'connected', null, 120);
select public.log_call(pg_temp.s('l1'), 'no_answer', null, 0);
select public.log_call(pg_temp.s('l2'), 'busy', null, 0);
reset role;
-- one lead moved a year back, one admitted two days after it came, and one admission-time payment
select set_config('app.lead_system_write', 'on', true);
set local session_replication_role = replica;
update public.leads set created_at = now() - interval '1 year' where id = pg_temp.s('old');
set local session_replication_role = origin;
update public.leads set admitted_at = created_at + interval '2 days', admitted_course_id = 'c1000000-0000-4000-8000-000000000001'
    where id = pg_temp.s('l1');
select set_config('app.lead_system_write', 'off', true);
insert into public.fee_payments (institution_id, lead_id, course_id, kind, receipt_no, amount, method, received_by)
values ('11111111-1111-4111-8111-111111111111', pg_temp.s('l1'), 'c1000000-0000-4000-8000-000000000001', 'payment', 'R-1', 5000, 'cash',
        'a0000000-0000-4000-8000-00000000000a');
set local role authenticated;

create function pg_temp.b(p jsonb) returns jsonb language sql as $$
    select public.builder_report(jsonb_build_object('from', pg_temp.today() - 3, 'to', pg_temp.today() + 3) || p) $$;
grant execute on function pg_temp.b(jsonb) to authenticated;

select pg_temp.as_user('a');
select is((pg_temp.b('{"source": "leads"}') -> 'total' ->> 'n')::int, 3, 'leads made in the period');
select is(jsonb_array_length(pg_temp.b('{"source": "leads", "group_by": ["course"]}') -> 'rows'), 2, 'grouped by course');
select is(pg_temp.b('{"source": "leads", "group_by": ["course"]}') -> 'rows' -> 0 -> 'l1' ->> 'name', 'B.Ed', 'biggest group first, named');
select is((pg_temp.b('{"source": "leads", "measure": "rate"}') -> 'total' ->> 'v')::numeric, 33.3, 'conversion % of the period''s leads');
select is((pg_temp.b('{"source": "admissions", "measure": "median_days"}') -> 'total' ->> 'v')::numeric, 2.0, 'median days to admit');
select is((pg_temp.b('{"source": "calls", "measure": "rate", "group_by": ["person"]}') -> 'rows' -> 0 ->> 'v')::numeric, 33.3,
    'connected % per person');
select is((pg_temp.b('{"source": "calls", "group_by": ["detail"], "filters": {"course_ids": ["c1000000-0000-4000-8000-000000000002"]}}')
    -> 'total' ->> 'n')::int, 0, 'filters narrow the calls');
select is((pg_temp.b('{"source": "payments", "measure": "sum"}') -> 'total' ->> 'v')::numeric, 5000.00, 'admission-time money');
select is((select (pg_temp.b('{"source": "leads", "prev_year": true}') -> 'total' ->> 'pn')::int), 1, 'the same period a year before');
select throws_ok($$ select pg_temp.b('{"source": "payments", "measure": "rate"}') $$, '22023', null, 'a measure must fit the source');
select throws_ok($$ select pg_temp.b('{"source": "leads", "group_by": ["stage", "stage"]}') $$, '22023', null, 'two different groupings');

-- Dipu sees only his own leads, and no money
select pg_temp.as_user('d');
select is((pg_temp.b('{"source": "leads"}') -> 'total' ->> 'n')::int, 0, 'a counsellor counts only leads they may see');
select throws_ok($$ select pg_temp.b('{"source": "payments", "measure": "sum"}') $$, '42501', null, 'money needs the money right');

-- the event filter (D366): everybody met at the event, the first time or later
reset role;
insert into public.events (id, institution_id, name, start_at, end_at, code) values
    ('e0000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Fair', now(), now(), 'ABCDEFGH'),
    ('e0000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'Open day', now(), now(), 'ABCDEFGJ');
insert into public.lead_events (institution_id, lead_id, event_id, channel, is_new) values
    ('11111111-1111-4111-8111-111111111111', pg_temp.s('l1'), 'e0000000-0000-4000-8000-000000000001', 'staff', true),
    ('11111111-1111-4111-8111-111111111111', pg_temp.s('l1'), 'e0000000-0000-4000-8000-000000000002', 'qr', false),
    ('11111111-1111-4111-8111-111111111111', pg_temp.s('l3'), 'e0000000-0000-4000-8000-000000000001', 'staff', false);
set local role authenticated;
select pg_temp.as_user('a');
create function pg_temp.at(p text, e jsonb) returns integer language sql as $$
    select (pg_temp.b(jsonb_build_object('source', p, 'filters', jsonb_build_object('event_ids', e))) -> 'total' ->> 'n')::int $$;
select is(pg_temp.at('leads', '["e0000000-0000-4000-8000-000000000001"]'), 2, 'the leads met at the event');
select is(pg_temp.at('leads', '["e0000000-0000-4000-8000-000000000001", "e0000000-0000-4000-8000-000000000002"]'), 2, 'somebody met at two events counts once');
select is(pg_temp.at('calls', '["e0000000-0000-4000-8000-000000000002"]'), 2, 'the calls to them');
select is(pg_temp.at('leads', '["e0000000-0000-4000-8000-00000000000f"]'), 0, 'a deleted event matches nobody');
select is(pg_temp.at('leads', '[]'), (pg_temp.b('{"source": "leads"}') -> 'total' ->> 'n')::int, 'no event picked is no filter');
select pg_temp.as_user('d');
select is(pg_temp.at('leads', '["e0000000-0000-4000-8000-000000000001"]'), 0, 'and it shows nobody more than they may see');
select pg_temp.as_user('a');

-- saving: a builder report is listed with its kind; compare saves cannot change it
select pg_temp.as_user('a');
insert into k values ('r1', public.builder_save(null, 'Calls by course', '{"source": "calls"}', true));
select is((select s ->> 'kind' from jsonb_array_elements(public.saved_reports_list()) s where s ->> 'id' = pg_temp.s('r1')::text),
    'builder', 'saved as builder');

select * from finish();
rollback;
