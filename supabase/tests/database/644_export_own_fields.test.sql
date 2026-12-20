-- Own fields in the lead CSV export (D260): the extra columns and their text cells.
begin;
create extension if not exists pgtap with schema extensions;
select plan(6);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
select set_config('request.jwt.claims', '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
insert into k values ('l1', public.create_lead('{"name": "Ayaan", "phone": "01300000061"}', '{}'));

insert into k values ('l2', public.create_lead('{"name": "Borna", "phone": "01300000062"}', '{}'));
select public.save_field('lead', 'blood_group', 'dropdown', 'Blood group', 'রক্তের গ্রুপ',
    '{"options": [{"key": "b_pos", "label_en": "B+", "label_bn": "বি+"}]}');
select public.save_field('lead', 'hostel', 'yes_no', 'Needs hostel', 'হোস্টেল লাগবে');
select public.save_field('student', 'birth_reg', 'text', 'Birth reg', 'জন্ম নিবন্ধন');
select public.save_field('guardian', 'job_kind', 'dropdown', 'Job kind', 'চাকরির ধরন',
    '{"options": [{"key": "govt", "label_en": "Government", "label_bn": "সরকারি"}]}');
select public.guardian_save(pg_temp.s('l1'), null, '{"name": "Karim", "custom": {"job_kind": "govt"}}');
reset role;
update public.leads set custom = '{"blood_group": "b_pos", "hostel": true}', student_custom = '{"birth_reg": "2010"}'
where id = (select id from k where name = 'l1');
create function pg_temp.row_of(p text) returns jsonb language sql as $$
    select x from jsonb_array_elements(public.export_leads('{}', 0, 1000, true)) x where x ->> 0 = p $$;
grant execute on function pg_temp.row_of(text) to authenticated;
set local role authenticated;

-- 1–2. the extra headers, in order
select is((select array_agg(c ->> 'header' order by n) from jsonb_array_elements(public.export_own_columns()) with ordinality as e(c, n)),
    array['Blood group', 'Needs hostel', 'Student: Birth reg', 'Guardian: Job kind'], 'lead, student, then guardian fields');
select is(public.export_own_columns() -> 2 ->> 'header_bn', 'শিক্ষার্থী: জন্ম নিবন্ধন', 'Bangla headers too');

-- 3–4. older apps get the old columns; asked, the own ones follow
select is(jsonb_array_length(public.export_leads('{}', 0, 1) -> 0), 26, 'without own fields: 26 columns');
select is(jsonb_array_length(pg_temp.row_of('Ayaan')), 30, 'with own fields: 30 columns');

-- 5–6. the cells as text
select is((select array[c ->> 26, c ->> 27, c ->> 28, c ->> 29] from pg_temp.row_of('Ayaan') c),
    array['B+', 'Yes', '2010', 'Government'], 'choices by label, yes / no as words, the guardian''s value');
select ok((select c -> 26 = 'null'::jsonb and c -> 29 = 'null'::jsonb from pg_temp.row_of('Borna') c), 'empty values are empty cells');

select * from finish();
rollback;
