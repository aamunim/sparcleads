-- Lead Bank (spec §2.14).
begin;
create extension if not exists pgtap with schema extensions;
select plan(34);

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
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
grant execute on function pg_temp.as_user(text) to authenticated;
create function pg_temp.b(p text) returns public.lead_bank language sql as $$
    select * from public.lead_bank where phone = p $$;
grant execute on function pg_temp.b(text) to authenticated;

select ok((select 'bank.manage' = any (permissions) from public.roles
           where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'admin'), 'new institutions: Admin has bank.manage');

-- a counsellor cannot use the bank
select pg_temp.as_user('c');
set local role authenticated;
insert into k values ('kl', public.create_lead('{"name": "Kamal lead", "phone": "01811000009"}'));
select throws_ok($$select public.bank_summary()$$, '42501', 'Only an admin can do this.', 'counsellors are refused');
select throws_ok($$select public.bank_import(null, '[]')$$, '42501', 'Only an admin can do this.', 'every bank call is refused');
select is((select count(*)::int from public.lead_bank), 0, 'and cannot read the table');

-- lists
select pg_temp.as_user('a');
insert into k values ('fair', public.bank_list_save(null, 'Education fair 2026'));
select throws_ok($$select public.bank_list_save(null, 'education FAIR 2026')$$, '23505', null, 'list names are unique ignoring case');

-- numbers into the bank
select is(public.bank_import(pg_temp.s('fair'), '[
    {"name": "Rahim", "phone": "01711000001", "area": "Mirpur"},
    {"name": "Karim", "phone": "+8801711000002"},
    {"name": "Again", "phone": "01711000001"},
    {"name": "Lead", "phone": "01811000009"},
    {"name": "Bad", "phone": "12345"},
    {"phone": "01711000003"}]'),
    '{"added": 3, "in_bank": 1, "in_leads": 1, "bad": 1}'::jsonb, 'added, already in the bank, already a lead, not a mobile');
select is((public.bank_summary('new')) -> 'new', '3'::jsonb, 'three new numbers');
select is(jsonb_array_length(public.bank_list('new', pg_temp.s('fair'))), 3, 'all three in the list');
select is(jsonb_array_length(public.bank_list('new', null, false, 'mirpur')), 1, 'search finds the area');
select is(jsonb_array_length(public.bank_list('new', null, false, '000002')), 1, 'search finds part of a number');

-- the claim: a new lead with a bank number takes it out of the bank
insert into k values ('claimed', public.create_lead('{"name": "Typed", "phone": "01711000003"}'));
select is((pg_temp.b('01711000003')).status, 'in_leads', 'a typed lead claims the bank number');

-- into the leads: a course is needed for new numbers when courses exist
reset role;
insert into public.courses (institution_id, name) values ('11111111-1111-4111-8111-111111111111', 'CSE');
insert into k select 'cse', id from public.courses where name = 'CSE';
set local role authenticated;
select throws_ok(format($$select public.bank_pull(array['%s'::uuid])$$, (pg_temp.b('01711000001')).id),
    '22023', 'Choose a course for the new numbers.', 'a course is needed');
select is(public.bank_pull(array[(pg_temp.b('01711000001')).id, (pg_temp.b('01711000002')).id, (pg_temp.b('01711000003')).id],
    pg_temp.s('cse'), array['c0000000-0000-4000-8000-00000000000c'::uuid]) - 'lead_ids',
    '{"created": 2, "back": 0, "skipped": 1}'::jsonb, 'two new leads, the claimed one skipped');
select is((select count(*)::int from public.leads where phone in ('01711000001', '01711000002')
           and assigned_to = 'c0000000-0000-4000-8000-00000000000c' and pipeline_course_id = pg_temp.s('cse')), 2,
    'given to Kamal with the course');
select is((pg_temp.b('01711000001')).times_pulled, 1, 'times pulled goes up');
reset role;
select is((select count(*)::int from public.notifications where user_id = 'c0000000-0000-4000-8000-00000000000c'
           and kind = 'assigned'), 1, 'one notice for the person, not one per lead');
set local role authenticated;
insert into k select 'rahim', id from public.leads where phone = '01711000001';

-- back to the bank
select public.schedule_follow_up(pg_temp.s('rahim'), now() + interval '1 day');
select is(public.bank_return(array[pg_temp.s('rahim')], 'Not reachable', 7), '{"sent": 1, "skipped": 0}'::jsonb, 'sent back');
select is((pg_temp.b('01711000001')).status, 'returned', 'the row is returned');
select is((pg_temp.b('01711000001')).lead_id, pg_temp.s('rahim'), 'and keeps its lead');
select ok((select banked_at is not null and deleted_at is not null from public.leads where id = pg_temp.s('rahim')), 'the lead is hidden');
select is((select count(*)::int from public.follow_ups where lead_id = pg_temp.s('rahim') and status = 'pending'), 0,
    'its follow-ups are closed');
select is((select count(*)::int from public.lead_activity where lead_id = pg_temp.s('rahim') and action = 'bank_returned'), 1, 'on the timeline');
select throws_ok($$select public.bank_return(array[pg_temp.s('rahim')], 'x', 5)$$, '22023', null, 'rest is 0, 7, 30 or 90');
select ok((pg_temp.b('01711000001')).cooldown_until > now() + interval '6 days', 'it rests for 7 days');

-- a resting number is skipped, then comes back with its history
select is(public.bank_pull(array[(pg_temp.b('01711000001')).id]) -> 'skipped', '1'::jsonb, 'a resting number is skipped');
reset role;
update public.lead_bank set cooldown_until = now() - interval '1 minute' where phone = '01711000001';
set local role authenticated;
select is(public.bank_pull(array[(pg_temp.b('01711000001')).id]) - 'lead_ids', '{"created": 0, "back": 1, "skipped": 0}'::jsonb,
    'the returned number comes back');
select ok((select banked_at is null and deleted_at is null and assigned_to = 'c0000000-0000-4000-8000-00000000000c'
           from public.leads where id = pg_temp.s('rahim')), 'its own lead, to its old person');
select ok((select count(*) > 1 from public.lead_activity where lead_id = pg_temp.s('rahim')), 'with its history');

-- do not call, history, delete
select public.bank_return(array[pg_temp.s('rahim')], 'Wrong number', 0);
select is(public.bank_set(array[(pg_temp.b('01711000001')).id], 'dnc_on'), 1, 'do not call on');
select is(public.bank_pull(array[(pg_temp.b('01711000001')).id]) -> 'skipped', '1'::jsonb, 'a do-not-call number is skipped');
select is((public.bank_history((pg_temp.b('01711000001')).id)) -> 'lead' ->> 'id', pg_temp.s('rahim')::text, 'the peek shows its lead');
select is(public.bank_delete(array[(pg_temp.b('01711000001')).id]), 1, 'deleted for good');
select ok((select banked_at is null and deleted_at is not null from public.leads where id = pg_temp.s('rahim')),
    'its lead becomes a normal deleted lead');

-- the caller card directory is for every member
select pg_temp.as_user('c');
select ok(jsonb_array_length(public.bank_directory() -> 'rows') >= 1, 'members get the directory');

select * from finish();
rollback;
