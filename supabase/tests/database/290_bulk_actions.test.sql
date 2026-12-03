-- Bulk actions on marked leads: rating, note, tags (spec §2.4.11, §2.4.12).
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
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01711000002"}'));
select pg_temp.as_user('d');
insert into k values ('l3', public.create_lead('{"name": "Dipa lead", "phone": "01711000003"}'));
reset role;
insert into public.tags (id, institution_id, name) values
    ('7a000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Fee asked'),
    ('7a000000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'Hostel');
set local role authenticated;

-- Kamal marks all three: Dipa's lead is skipped (not his)
select pg_temp.as_user('c');
select is(public.bulk_set_rating(array[pg_temp.s('l1'), pg_temp.s('l2'), pg_temp.s('l3')], 'hot'), '{"done": 2, "skipped": 1}'::jsonb,
    'rating: two done, one skipped');
select is((select count(*)::int from public.lead_activity where action = 'rating' and lead_id in (pg_temp.s('l1'), pg_temp.s('l2'))), 2,
    'a rating line per lead');
select throws_ok($$select public.bulk_set_rating(array[pg_temp.s('l1')], 'boiling')$$, '22023', 'Unknown rating.', 'unknown rating');

select is(public.add_lead_note(array[pg_temp.s('l1'), pg_temp.s('l2')], 'Asked about the hostel'), '{"done": 2, "skipped": 0}'::jsonb, 'note added');
select ok((select notes from public.leads where id = pg_temp.s('l1')) like '— % · Kamal' || E'\n' || 'Asked about the hostel', 'with the date and name');
select public.add_lead_note(array[pg_temp.s('l1')], 'Second');
select ok((select notes from public.leads where id = pg_temp.s('l1')) like '%hostel' || E'\n\n— %Second', 'old notes stay');
select throws_ok($$select public.add_lead_note(array[pg_temp.s('l1')], '  ')$$, '22023', 'Please write the note.', 'empty note');

select is(public.bulk_tags(array[pg_temp.s('l1'), pg_temp.s('l2')], array['7a000000-0000-4000-8000-000000000001'::uuid]),
    '{"done": 2, "skipped": 0}'::jsonb, 'tag added');
select public.bulk_tags(array[pg_temp.s('l1')], array['7a000000-0000-4000-8000-000000000001'::uuid]);
select is((select count(*)::int from public.lead_tags where tag_id = '7a000000-0000-4000-8000-000000000001'), 2, 'adding again does not duplicate');
select public.bulk_tags(array[pg_temp.s('l1')], '{}', array['7a000000-0000-4000-8000-000000000001'::uuid]);
select is((select count(*)::int from public.lead_tags where tag_id = '7a000000-0000-4000-8000-000000000001'), 1, 'removed from one');
select is((select count(*)::int from public.lead_activity where action in ('tag_added', 'tag_removed')), 3, 'tag lines');
select throws_ok(format('select public.bulk_set_rating(%L, null)', (select array_agg(gen_random_uuid()) from generate_series(1, 2001))),
    '54000', 'At most 2,000 leads at a time.', 'at most 2,000');

select * from finish();
rollback;
