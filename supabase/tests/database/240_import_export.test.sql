-- Import and export (spec §2.13).
begin;
create extension if not exists pgtap with schema extensions;
select plan(18);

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
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');
insert into public.courses (id, institution_id, name, short_code) values
    ('cccccccc-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'BBA', 'BBA'),
    ('cccccccc-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'Computer Science', 'CSE');
create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;

-- a counsellor cannot import
select set_config('request.jwt.claims',
    '{"sub": "c0000000-0000-4000-8000-00000000000c", "session_id": "5e550000-0000-4000-8000-00000000000c", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
select throws_ok($$select public.import_leads(null, 'x.csv', '{}', '[]')$$, '42501', 'Your role cannot import leads.', 'import needs import.run');
select throws_ok($$select public.export_count()$$, '42501', null, 'export needs leads.export');
insert into k values ('kamal_lead', public.create_lead('{"name": "Old Rahim", "phone": "01711000001"}',
    array['cccccccc-0000-4000-8000-000000000001']::uuid[]));

select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
select throws_ok($$select public.import_leads(null, 'x.csv', '{"assign": "share", "user_ids": ["c0000000-0000-4000-8000-00000000000c"]}', '[]')$$,
    '22023', 'Choose at least two people to share the leads.', 'sharing needs two people');

create temp table res (r jsonb);
grant all on res to authenticated;
insert into res select public.import_leads(null, 'leads.csv',
    '{"on_duplicate": "update", "assign": "share", "user_ids": ["c0000000-0000-4000-8000-00000000000c", "d0000000-0000-4000-8000-00000000000d"],
      "course_id": "cccccccc-0000-4000-8000-000000000001"}',
    '[{"name": "Karim", "phone": "1711000002", "course": "cse"},
      {"name": "Sumi", "phone": "01711000003 01811000003"},
      {"name": "", "phone": "01711000004"},
      {"name": "Bad", "phone": "12345"},
      {"name": "Nobody"},
      {"name": "Rahim again", "phone": "01711000001", "email": "rahim@example.com"},
      {"name": "Wa only", "whatsapp_number": "+447700900123"}]');
select is((select (r ->> 'created')::int from res), 3, 'three new leads');
select is((select (r ->> 'updated')::int from res), 1, 'one existing lead filled in');
select is((select jsonb_array_length(r -> 'errors') from res), 3, 'three rows with problems');
select is((select r -> 'errors' -> 0 ->> 'row' from res), '4', 'errors carry the file row number');
select is((select phone from public.leads where name = 'Karim'), '01711000002', 'a number without its 0 is fixed');
select is((select c.short_code from public.leads l join public.courses c on c.id = l.pipeline_course_id where l.name = 'Karim'), 'CSE',
    'the course matched by short code');
select is((select alt_phone from public.leads where name = 'Sumi'), '01811000003', 'the second number goes to Alt phone');
select is((select email from public.leads where id = pg_temp.s('kamal_lead')), 'rahim@example.com', 'update fills empty details');
select is((select count(distinct assigned_to)::int from public.leads where import_batch_id = (select (r ->> 'batch_id')::uuid from res)), 2,
    'shared between two people');

-- a second chunk continues the batch; skip duplicates there too
select is((public.import_leads((select (r ->> 'batch_id')::uuid from res), null, null,
    '[{"name": "Karim twice", "phone": "01711000002"}]', 9)) ->> 'created', '0', 'a later chunk updates the duplicate instead');
select is(jsonb_array_length(public.import_history()), 1, 'the import is in the history');

-- export
select is(public.export_count(), 4, 'four leads can be exported');
select is(jsonb_array_length(public.export_leads('{}', 0, 2)), 2, 'a page of two rows');
select lives_ok($$select public.log_export(4, '{}', array['Name'])$$, 'the export is logged');

-- undo: the new leads are hidden
select is((public.undo_import((select (r ->> 'batch_id')::uuid from res))) ->> 'removed', '3', 'undo removes the new leads');

select * from finish();
rollback;
