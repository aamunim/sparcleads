-- Duplicates, merge, unmerge and Add a number (spec §2.11).
begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin'),
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111');

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.k(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.k(text) to authenticated;

select set_config('request.jwt.claims',
    '{"sub": "c0000000-0000-4000-8000-00000000000c", "session_id": "5e550000-0000-4000-8000-00000000000c", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
insert into k values ('a', public.create_lead('{"name": "Rahim", "phone": "01711000001", "notes": "From the fair"}'));
insert into k values ('b', public.create_lead('{"name": "Rahim Uddin", "phone": "01811000002", "alt_phone": "01711000001", "rating": "hot", "notes": "Wants hostel"}'));
insert into k values ('c', public.create_lead('{"name": "Karim", "phone": "01911000003"}'));
select public.log_call(pg_temp.k('b'), 'connected', 'Talked');
select public.schedule_follow_up(pg_temp.k('b'), now() + interval '1 day');
select public.star_lead(pg_temp.k('b'), true);
select throws_ok($$select public.lead_duplicate_groups()$$, '42501', null, 'a counsellor does not see the duplicates screen');
select is(jsonb_array_length(public.lead_duplicates_of(pg_temp.k('a'))), 1, 'but the lead page warns about the other lead');

-- Add a number
select throws_ok($$select public.add_lead_phone(pg_temp.k('c'), '01911000003')$$, '55000', 'This number is already on this lead.', 'not twice');
select throws_ok($$select public.add_lead_phone(pg_temp.k('c'), '123')$$, '22023', 'Not a valid mobile number.', 'only mobiles');
select lives_ok($$select public.add_lead_phone(pg_temp.k('c'), '01611000004')$$, 'a number is added');

select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
select is(((public.lead_duplicate_groups()) ->> 'total')::int, 1, 'one group shares a number');
select is(jsonb_array_length((public.lead_duplicate_groups()) #> '{groups,0,leads}'), 2, 'with both leads');
select is((public.merge_preview(pg_temp.k('a'), array[pg_temp.k('b')])) ->> 'calls', '1', 'the preview counts what moves');
select ok((public.merge_preview(pg_temp.k('a'), array[pg_temp.k('b')])) -> 'differs' ? 'rating', 'and where the leads differ');
select throws_ok($$select public.merge_leads(pg_temp.k('a'), array[pg_temp.k('b')], ('{"rating": "' || pg_temp.k('c') || '"}')::jsonb)$$,
    '22023', null, 'values come from one of the leads');

-- Merge
insert into k values ('m1', public.merge_leads(pg_temp.k('a'), array[pg_temp.k('b')], ('{"rating": "' || pg_temp.k('b') || '"}')::jsonb));
select is((select rating from public.leads where id = pg_temp.k('a')), 'hot', 'the chosen value applies');
select is((select extra_phones from public.leads where id = pg_temp.k('a')), array['01811000002'], 'the other numbers are collected');
select ok((select notes like '%— Rahim Uddin: Wants hostel%' from public.leads where id = pg_temp.k('a')), 'notes are joined with the name');
select is((select count(*)::int from public.call_logs where lead_id = pg_temp.k('a')), 1, 'calls move');
select ok((select next_follow_up_at is not null from public.leads where id = pg_temp.k('a')), 'the next call moves');
reset role;
select is((select count(*)::int from public.lead_stars where lead_id = (select id from k where name = 'a')), 1, 'stars move');
set local role authenticated;
select is((public.lead_get(pg_temp.k('b'))) ->> 'redirect', pg_temp.k('a')::text, 'the other lead opens the main one');
select is(((public.lead_duplicate_groups()) ->> 'total')::int, 0, 'and no longer shows as a duplicate');

-- Unmerge
select lives_ok($$select public.unmerge_lead(pg_temp.k('m1'))$$, 'the merge is undone');
select is((select merged_into from public.leads where id = pg_temp.k('b')), null, 'the other lead is back');
select is((select count(*)::int from public.call_logs where lead_id = pg_temp.k('b')), 1, 'with its calls');
select is((select rating || '|' || cardinality(extra_phones) from public.leads where id = pg_temp.k('a')), null, 'and the main lead''s values');
select throws_ok($$select public.unmerge_lead(pg_temp.k('m1'))$$, 'P0002', null, 'once');

-- Not the same person
select public.lead_duplicates_ignore(array[pg_temp.k('a'), pg_temp.k('b')]);
select is(((public.lead_duplicate_groups()) ->> 'total')::int, 0, '"Not the same" hides the group');

select * from finish();
rollback;
