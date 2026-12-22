-- D336: a saved view of the Leads list decides which leads a Google Sheet gets. No call leaves the database.
begin;
create extension if not exists pgtap with schema extensions;
select plan(15);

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
insert into t values ('hot', public.saved_filter_save(null, 'Hot ones', '{"ratings": ["hot"]}', true)),
    ('mine', public.saved_filter_save(null, 'My cold ones', '{"ratings": ["cold"]}', false)),
    ('out', public.sheet_add('BBBBBBBBBBBBBBBBBBBBBBBB', 'out'));
set local role service_role;
select public.sheet_opened(pg_temp.v('out'), 'Weekly', '{}', null, null);
set local role authenticated;
create function pg_temp.save(p_filters jsonb) returns void language sql as $$
    select public.sheet_save(pg_temp.v('out'), jsonb_build_object('on', true, 'columns', '["name"]'::jsonb, 'filters', p_filters)) $$;
create function pg_temp.names() returns text language sql as $$
    select string_agg(x ->> 0, ',' order by x ->> 0) from jsonb_array_elements(public.sheet_rows_out(pg_temp.v('out'), 0)) x $$;
grant execute on function pg_temp.save(jsonb), pg_temp.names() to authenticated, service_role;
create function pg_temp.used() returns text language sql as $$
    select x #>> '{filters,view_id}' from jsonb_array_elements(public.sheets_get() -> 'links') x where x ->> 'direction' = 'out' $$;
select is((select string_agg(x ->> 'name', ',') from jsonb_array_elements(public.sheets_get() -> 'views') x), 'Hot ones,My cold ones', 'The views to choose from');
select pg_temp.save(jsonb_build_object('view_id', pg_temp.v('hot')));
select is(pg_temp.used(), pg_temp.v('hot')::text, 'A view is chosen');
set local role service_role;
select is(pg_temp.names(), 'Rima,Tania', 'Only the leads of the view go out');
select is(public.sheet_rows_out(pg_temp.v('out'), 1000), '[]'::jsonb, 'until there are no more');
set local role authenticated;
select pg_temp.as_user('a');
select public.saved_filter_save(pg_temp.v('hot'), 'Hot ones', '{"ratings": ["cold"]}', true);
set local role service_role;
select is(pg_temp.names(), 'Sumon', 'A changed view changes the sheet');

set local role authenticated;
select pg_temp.as_user('a');
select public.sheet_save(pg_temp.v('out'), '{"on": true, "columns": ["name"], "filters": {"stage_id": null, "source_id": null}}');
select is(pg_temp.used(), pg_temp.v('hot')::text, 'An older app does not lose the view');
select pg_temp.save('{"view_id": null}');
select is(pg_temp.used(), null, 'All leads again');
set local role service_role;
select is(pg_temp.names(), 'Rima,Sumon,Tania', 'and they all go out');

-- whose view it is
set local role authenticated;
select pg_temp.as_user('a');
select pg_temp.save(jsonb_build_object('view_id', pg_temp.v('mine')));
reset role;
update public.session_context set institution_id = '11111111-1111-4111-8111-111111111111' where user_id = 'd0000000-0000-4000-8000-00000000000d';
set local role authenticated;
select pg_temp.as_user('d');
select is((select string_agg(x ->> 'name', ',') from jsonb_array_elements(public.sheets_get() -> 'views') x), 'Hot ones,My cold ones', 'Another admin sees the name of the one in use');
select throws_ok($$select pg_temp.save(jsonb_build_object('view_id', pg_temp.v('mine')))$$, 'P0002', null, 'but cannot use somebody''s own view');
select throws_ok($$select public.export_leads(jsonb_build_object('view_id', pg_temp.v('mine')))$$, 'P0002', null, 'nor export with it');
select is(jsonb_array_length(public.export_leads(jsonb_build_object('view_id', pg_temp.v('hot')))), 1, 'A shared one can be exported');
select pg_temp.as_user('c');
select throws_ok($$select private.view_filters(pg_temp.v('hot'))$$, '42501', null, 'The helper is not for the app');

-- a view that is gone stops the sheet, it does not send every lead
select pg_temp.as_user('a');
select public.saved_filter_delete(pg_temp.v('mine'));
set local role service_role;
select throws_ok($$select public.sheet_rows_out(pg_temp.v('out'), 0)$$, 'P0002', 'The list view is gone, or no longer shared with you. Choose another.', 'A deleted view says so');
reset role;
select is((select count(*)::int from public.session_context where user_id = 'a0000000-0000-4000-8000-00000000000a'), 1, 'No session is left behind');
select * from finish();
rollback;
