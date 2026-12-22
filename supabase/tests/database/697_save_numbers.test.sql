-- D337: many numbers picked on the phone become leads in one go.
begin;
create extension if not exists pgtap with schema extensions;
select plan(19);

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

insert into public.courses (id, institution_id, name) values ('c0a00000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Science');
create temp table r (name text primary key, v jsonb);
grant all on r to authenticated;
create function pg_temp.save(p_rows jsonb, p_options jsonb default '{"course_ids": ["c0a00000-0000-4000-8000-000000000001"], "rating": "warm"}', p_batch uuid default null)
returns jsonb language sql as $$ select public.save_numbers_as_leads(p_batch, p_rows, p_options) $$;
grant execute on function pg_temp.save(jsonb, jsonb, uuid) to authenticated;

set local role authenticated;
select pg_temp.as_user('d');
select public.create_lead('{"name": "Old one", "phone": "01300009999"}', array['c0a00000-0000-4000-8000-000000000001'::uuid]);
select pg_temp.as_user('c');
select throws_ok($$select pg_temp.save('[{"phone": "01300001111"}]', '{}')$$, '23514', null, 'A course is needed');
select throws_ok($$select pg_temp.save('[{"phone": "01300001111"}]', '{"course_ids": ["c0a00000-0000-4000-8000-000000000009"]}')$$, '22023', null, 'one of this institution');
select throws_ok($$select pg_temp.save('[{"phone": "01300001111"}]', '{"course_ids": ["c0a00000-0000-4000-8000-000000000001"], "rating": "super"}')$$, '22023', null, 'A known rating');
select throws_ok($$select pg_temp.save((select jsonb_agg('{}'::jsonb) from generate_series(1, 201)))$$, '22023', null, 'At most 200 at a time');
insert into r values ('one', pg_temp.save('[{"name": "Rima", "phone": "+880 1300-001111", "intro": "Cousin of Tania"}, {"name": "", "phone": "01300002222"},
    {"name": "Rima again", "phone": "01300001111"}, {"name": "Old", "phone": "01300009999"}, {"name": "Shop", "phone": "029123456"}]'));
select is((select v - array['batch_id', 'saved', 'error'] from r), '{"already": 2, "failed": 1}'::jsonb, 'A number twice, a lead of a colleague and a land line are left out');
select is((select jsonb_path_query_array(v, '$.saved[*].name') from r), '["Rima", "01300002222"]'::jsonb, 'Without a name the number is the name');
reset role;
select is((select array[phone_intro, rating, assigned_to::text] from public.leads where phone = '01300001111'), array['Cousin of Tania', 'warm', 'c0000000-0000-4000-8000-00000000000c'], 'The details, and the assignment rules');
select is((select count(*)::int from public.leads where import_batch_id is not null and course_ids = array['c0a00000-0000-4000-8000-000000000001'::uuid]), 2, 'the course on both');
set local role authenticated;
select pg_temp.as_user('c');
select is((select jsonb_array_length(pg_temp.save('[{"name": "Next", "phone": "01300003333"}]', '{}', (v ->> 'batch_id')::uuid) -> 'saved') from r), 1, 'The next part joins the batch');
select pg_temp.as_user('b');
select throws_ok($$select pg_temp.save('[]', '{}', (select (v ->> 'batch_id')::uuid from r))$$, 'P0002', null, 'Nobody else adds to it');
select throws_ok($$select public.undo_import((select (v ->> 'batch_id')::uuid from r))$$, 'P0002', null, 'nor undoes it');

-- taking it back
select pg_temp.as_user('c');
select throws_ok($$select public.import_history()$$, '42501', null, 'The person has no import right');
reset role;
insert into public.call_logs (institution_id, lead_id, user_id, called_at, channel, direction, outcome)
    select institution_id, id, assigned_to, now(), 'phone', 'outgoing', 'connected' from public.leads where phone = '01300002222';
set local role authenticated;
select is((select public.undo_import((v ->> 'batch_id')::uuid) from r), '{"removed": 2, "kept": 1}'::jsonb, 'but takes back what was saved, except a lead somebody called');
select throws_ok($$select public.undo_import((select (v ->> 'batch_id')::uuid from r))$$, '55000', null, 'once');
select throws_ok($$select pg_temp.save('[]', '{}', (select (v ->> 'batch_id')::uuid from r))$$, '55000', null, 'and adds no more to it');

-- who may
reset role;
insert into public.app_settings (institution_id, key, value) values ('11111111-1111-4111-8111-111111111111', 'contacts_import', '{"who": {"mode": "roles", "roles": ["team_leader"], "user_ids": []}}')
on conflict (institution_id, key) do update set value = excluded.value;
set local role authenticated;
select throws_ok($$select pg_temp.save('[{"phone": "01300004444"}]')$$, '42501', null, 'Phonebook access can be off');
select is(jsonb_array_length(pg_temp.save('[{"phone": "01300004444"}]', '{"from": "calls", "course_ids": ["c0a00000-0000-4000-8000-000000000001"]}') -> 'saved'), 1, 'the call log is not the phonebook');
select pg_temp.as_user('b');
select is(jsonb_array_length(pg_temp.save('[{"phone": "01300005555"}]') -> 'saved'), 1, 'Somebody with access');
set local role anon;
select throws_ok($$select public.save_numbers_as_leads(null, '[]')$$, '42501', null, 'Nobody signed out');
select * from finish();
rollback;
