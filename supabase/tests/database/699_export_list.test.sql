-- D347: leads are exported as the website's Leads page shows them.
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

insert into public.institutions (id, slug, name, status) values ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key) values ('22222222-2222-4222-8222-222222222222', 'd0000000-0000-4000-8000-00000000000d', 'owner');
update public.session_context set institution_id = '22222222-2222-4222-8222-222222222222' where user_id = 'd0000000-0000-4000-8000-00000000000d';

create temp table t (name text primary key, v uuid);
grant all on t to authenticated, service_role;
create function pg_temp.v(p text) returns uuid language sql as $$ select v from t where name = p $$;
grant execute on function pg_temp.v(text) to authenticated, service_role;
insert into public.courses (id, institution_id, name) values ('c0a00000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Science');

insert into public.memberships (institution_id, user_id, role_key) select '11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'admin'
    where not exists (select 1 from public.memberships where institution_id = '11111111-1111-4111-8111-111111111111' and user_id = 'd0000000-0000-4000-8000-00000000000d');
update public.memberships set role_key = 'admin' where institution_id = '11111111-1111-4111-8111-111111111111' and user_id = 'd0000000-0000-4000-8000-00000000000d';
set local role authenticated;
select pg_temp.as_user('a');
insert into t select x ->> 'name', public.create_lead(x, array['c0a00000-0000-4000-8000-000000000001'::uuid]) from jsonb_array_elements('[{"name": "Rima", "phone": "01300001111", "rating": "hot"},
    {"name": "Sumon", "phone": "01300002222", "rating": "cold"}, {"name": "Tania", "phone": "01300003333", "rating": "hot"}]') x;
select public.create_lead('{"name": "Kona", "phone": "01300004444", "rating": "hot"}', array['c0a00000-0000-4000-8000-000000000001'::uuid]);
create function pg_temp.names(p jsonb) returns text language sql as $$
    select string_agg(x ->> 0, ',' order by x ->> 0) from jsonb_array_elements(public.export_leads(p)) x $$;
grant execute on function pg_temp.names(jsonb) to authenticated;
select is(pg_temp.names('{"list": {"ratings": ["hot"]}}'), 'Kona,Rima,Tania', 'the leads of the page');
select is(pg_temp.names('{"list": {"q": "Tania"}}'), 'Tania', 'also what was searched');
select is(pg_temp.names('{"list": {"ratings": ["hot"], "limit": 1, "offset": 2, "sort": "name", "group": "stage"}}'), 'Kona,Rima,Tania', 'all pages of it');
select is(public.export_count('{"list": {"ratings": ["hot"]}}'), 3, 'and their number');
select is(public.export_count('{"list": {}}'), 4, 'nothing chosen is every lead');
select is(public.export_count('{"list": "x"}'), 4, 'something else is no filter');
select is(pg_temp.names('{"stage_id": null, "list": {"ratings": ["cold"]}}'), 'Sumon', 'one more lead by its own filter');
-- a team leader who may export gets only what they may see
reset role;
update public.roles set permissions = permissions || 'leads.export'::text
    where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'team_leader';
set local role authenticated;
select pg_temp.as_user('b');
select is(public.export_count('{"list": {}}'), (public.leads_list('{}') ->> 'total')::int, 'never more than the list itself shows');
select pg_temp.as_user('c');
select throws_ok($$select public.export_count('{"list": {}}')$$, '42501', 'Your role cannot export leads.', 'the right to export is still needed');
select * from finish();
rollback;
